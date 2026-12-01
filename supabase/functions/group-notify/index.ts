// group-notify: tells a group's members about a new announcement, or one
// member about a nudge ("read with me today?").
//
// POST /functions/v1/group-notify with the sender's access token and
//   { announcementID }   right after the app posts an announcement, or
//   { nudgeID }          right after send_group_nudge. Returns { sent, removed }.
//
// - Only the announcement's author (or the nudge's sender) can trigger it,
//   once, within an hour.
// - Members who turned notifications off for the group (or Group
//   Announcements off in Settings, profiles.accepts_announcements) are skipped; a nudge
//   goes only to someone who accepts nudges (profiles.accepts_nudges).
// - iPhones: the APNS_KEY (the .p8 file's text), APNS_KEY_ID and APNS_TEAM_ID
//   secrets. Android phones (public.android_push_tokens): Firebase Cloud
//   Messaging with FIREBASE_SERVICE_ACCOUNT (a service account's JSON key
//   with the Firebase Cloud Messaging API; its project_id names the
//   project). Without either it does nothing and says so; with one, only
//   that platform is sent to.
import { createClient } from "jsr:@supabase/supabase-js@2";
import { chunks, pushConfigured, pushToAccounts } from "../_shared/apnsPush.ts";
import { FCM_SCOPE, GoogleTokens, parseServiceAccount } from "../_shared/google.ts";
import { fcmMessage, fcmURL, isDeadFcmToken, notificationPayload, NotifyError, nudgePayload, parseNotifyRequest, parseNudgeRequest } from "./lib.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY")!;
const SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const FIREBASE = parseServiceAccount(Deno.env.get("FIREBASE_SERVICE_ACCOUNT"));
const firebaseTokens = FIREBASE?.project_id ? new GoogleTokens(FIREBASE, FCM_SCOPE) : undefined;
const APNS_READY = pushConfigured();

const admin = createClient(SUPABASE_URL, SERVICE_ROLE_KEY, { auth: { persistSession: false } });

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "Use POST." }, 405);
  try {
    const token = req.headers.get("Authorization")?.replace(/^Bearer\s+/i, "") ?? "";
    const userClient = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
      global: { headers: { Authorization: `Bearer ${token}` } },
      auth: { persistSession: false },
    });
    const { data: userData, error: userError } = await userClient.auth.getUser(token);
    if (userError || !userData.user) return json({ error: "Sign in first." }, 401);

    const body = await req.json().catch(() => null);
    const nudge = parseNudgeRequest(body);
    if (nudge) return json(await sendNudge(nudge.nudgeID, userData.user.id));
    const { announcementID } = parseNotifyRequest(body);

    // Claim the announcement: the author's own, recent, and not sent before.
    const since = new Date(Date.now() - 60 * 60 * 1000).toISOString();
    const { data: claimed, error: claimError } = await admin
      .from("group_announcements")
      .update({ notified_at: new Date().toISOString() })
      .eq("id", announcementID)
      .eq("user_id", userData.user.id)
      .is("notified_at", null)
      .is("deleted_at", null)
      .gte("created_at", since)
      .select("id, group_id, title, body")
      .maybeSingle();
    if (claimError) throw claimError;
    if (!claimed) return json({ sent: 0, removed: 0, reason: "not_found_or_already_sent" });

    if (!APNS_READY && !firebaseTokens) {
      console.warn("group-notify: neither APNs (APNS_KEY, APNS_KEY_ID, APNS_TEAM_ID) nor FIREBASE_SERVICE_ACCOUNT is set; nothing sent.");
      return json({ sent: 0, removed: 0, reason: "not_configured" });
    }

    // Still a leader of a group that's open, with groups switched on?
    const [{ data: group, error: groupError }, { data: leader, error: leaderError }, { data: flag, error: flagError }] = await Promise.all([
      admin.from("groups").select("name, deleted_at").eq("id", claimed.group_id).maybeSingle(),
      admin.from("group_members").select("role").eq("group_id", claimed.group_id).eq("user_id", userData.user.id).maybeSingle(),
      admin.from("feature_flags").select("enabled").eq("key", "groups").maybeSingle(),
    ]);
    if (groupError || leaderError || flagError) throw groupError ?? leaderError ?? flagError;
    if (!group || group.deleted_at || leader?.role !== "leader" || flag?.enabled !== true) {
      return json({ sent: 0, removed: 0, reason: "not_allowed" });
    }

    const { data: members, error: membersError } = await admin
      .from("group_members")
      .select("user_id")
      .eq("group_id", claimed.group_id)
      .eq("notifications", true)
      .neq("user_id", userData.user.id);
    if (membersError) throw membersError;
    let userIDs = (members ?? []).map((member) => member.user_id);
    // Members who turned Group Announcements off in Settings (kept on the
    // server so their devices can still take nudges).
    if (userIDs.length > 0) {
      const declined = new Set<string>();
      for (const batch of chunks(userIDs, 100)) {
        const { data, error } = await admin.from("profiles").select("user_id").in("user_id", batch).eq("accepts_announcements", false);
        if (error) throw error;
        for (const row of data ?? []) declined.add(row.user_id);
      }
      userIDs = userIDs.filter((id) => !declined.has(id));
    }
    if (userIDs.length === 0) return json({ sent: 0, removed: 0 });

    const payload = notificationPayload(group?.name ?? "Your group", claimed);
    return json(await deliver(userIDs, payload));
  } catch (error) {
    if (error instanceof NotifyError) return json({ error: error.message }, error.status);
    console.error("group-notify failed", error);
    return json({ error: "Couldn't send notifications." }, 500);
  }
});

/** Pushes one payload to every iPhone and Android phone of these accounts; forgets dead tokens. */
async function deliver(userIDs: string[], payload: Record<string, unknown>): Promise<{ sent: number; removed: number }> {
  const [apple, android] = await Promise.all([
    APNS_READY ? deliverToApple(userIDs, payload) : Promise.resolve({ sent: 0, removed: 0 }),
    firebaseTokens ? deliverToAndroid(userIDs, payload) : Promise.resolve({ sent: 0, removed: 0 }),
  ]);
  return { sent: apple.sent + android.sent, removed: apple.removed + android.removed };
}

/** Android phones, through Firebase Cloud Messaging (HTTP v1, one message per token). */
async function deliverToAndroid(userIDs: string[], payload: Record<string, unknown>): Promise<{ sent: number; removed: number }> {
  const tokens: { user_id: string; token: string }[] = [];
  for (const batch of chunks(userIDs, 100)) {
    const { data, error } = await admin.from("android_push_tokens").select("user_id, token").in("user_id", batch);
    if (error) throw error;
    tokens.push(...(data ?? []));
  }
  if (tokens.length === 0) return { sent: 0, removed: 0 };
  const access = await firebaseTokens!.token();
  const url = fcmURL(FIREBASE!.project_id!);
  let sent = 0;
  const dead: { user_id: string; token: string }[] = [];
  const queue = [...tokens];
  await Promise.all(Array.from({ length: Math.min(8, queue.length) }, async () => {
    for (let item = queue.shift(); item; item = queue.shift()) {
      const response = await fetch(url, {
        method: "POST",
        headers: { authorization: `Bearer ${access}`, "content-type": "application/json" },
        body: JSON.stringify(fcmMessage(item.token, payload)),
      });
      if (response.ok) {
        sent += 1;
        continue;
      }
      const error = (await response.json().catch(() => ({})))?.error;
      const code = error?.details?.find?.((detail: { errorCode?: string }) => detail?.errorCode)?.errorCode ?? error?.status;
      if (isDeadFcmToken(response.status, code)) {
        dead.push(item);
      } else {
        console.warn(`group-notify: FCM ${response.status} ${code ?? ""}`);
      }
    }
  }));
  for (const item of dead) {
    await admin.from("android_push_tokens").delete().eq("user_id", item.user_id).eq("token", item.token);
  }
  return { sent, removed: dead.length };
}

/** iPhones, through APNs (shared with the other functions that push). */
function deliverToApple(userIDs: string[], payload: Record<string, unknown>): Promise<{ sent: number; removed: number }> {
  return pushToAccounts(admin, userIDs, payload, "group-notify");
}

/** A nudge: claimed once by its sender, pushed to the one member it's for. */
async function sendNudge(nudgeID: string, senderID: string): Promise<Record<string, unknown>> {
  const since = new Date(Date.now() - 60 * 60 * 1000).toISOString();
  const { data: claimed, error: claimError } = await admin
    .from("group_nudges")
    .update({ notified_at: new Date().toISOString() })
    .eq("id", nudgeID)
    .eq("from_user", senderID)
    .is("notified_at", null)
    .gte("created_at", since)
    .select("id, group_id, to_user")
    .maybeSingle();
  if (claimError) throw claimError;
  if (!claimed) return { sent: 0, removed: 0, reason: "not_found_or_already_sent" };
  if (!APNS_READY && !firebaseTokens) {
    console.warn("group-notify: neither APNs nor FIREBASE_SERVICE_ACCOUNT is set; nothing sent.");
    return { sent: 0, removed: 0, reason: "not_configured" };
  }
  const [{ data: group }, { data: sender }, { data: profile }] = await Promise.all([
    admin.from("groups").select("name, deleted_at").eq("id", claimed.group_id).maybeSingle(),
    admin.from("group_members").select("display_name").eq("group_id", claimed.group_id).eq("user_id", senderID).maybeSingle(),
    admin.from("profiles").select("accepts_nudges").eq("user_id", claimed.to_user).maybeSingle(),
  ]);
  if (!group || group.deleted_at || !sender || profile?.accepts_nudges === false) {
    return { sent: 0, removed: 0, reason: "not_allowed" };
  }
  return await deliver([claimed.to_user], nudgePayload(group.name, claimed.group_id, sender.display_name));
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });
}
