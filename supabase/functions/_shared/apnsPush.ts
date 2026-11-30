// Sends one push to every device of some accounts through Apple's push
// service, and forgets tokens Apple says are dead. Shared by group-notify
// (announcements, nudges) and ops-dashboard (replies to feedback, VRS-25).
//
// Needs the APNS_KEY (the .p8 file's text), APNS_KEY_ID and APNS_TEAM_ID
// secrets; `pushConfigured()` says whether they're set.
import { apnsHost, apnsToken, isDeadToken } from "../group-notify/lib.ts";

const APNS_KEY = Deno.env.get("APNS_KEY");
const APNS_KEY_ID = Deno.env.get("APNS_KEY_ID");
const APNS_TEAM_ID = Deno.env.get("APNS_TEAM_ID");
const BUNDLE_ID = Deno.env.get("GENESIS_BUNDLE_ID") ?? "com.7twenty8studio.versely";

// deno-lint-ignore no-explicit-any
type Admin = any;

let cachedToken: { value: string; issuedAt: number } | undefined;

export const pushConfigured = () => Boolean(APNS_KEY && APNS_KEY_ID && APNS_TEAM_ID);

/** Pushes one payload to every device of these accounts; forgets dead tokens. */
export async function pushToAccounts(admin: Admin, userIDs: string[], payload: Record<string, unknown>, label = "push"): Promise<{ sent: number; removed: number }> {
  // In batches, so a large group doesn't make an over-long request.
  const tokens: { user_id: string; token: string; environment: string }[] = [];
  for (const batch of chunks(userIDs, 100)) {
    const { data, error } = await admin.from("push_tokens").select("user_id, token, environment").in("user_id", batch);
    if (error) throw error;
    tokens.push(...(data ?? []));
  }
  if (tokens.length === 0) return { sent: 0, removed: 0 };
  const body = JSON.stringify(payload);
  const providerToken = await currentProviderToken();

  let sent = 0;
  const dead: { user_id: string; token: string }[] = [];
  // A few at a time keeps a large group from opening hundreds of connections.
  const queue = [...tokens];
  const send = (environment: string, token: string) =>
    fetch(`${apnsHost(environment)}/3/device/${token}`, {
      method: "POST",
      headers: {
        authorization: `bearer ${providerToken}`,
        "apns-topic": BUNDLE_ID,
        "apns-push-type": "alert",
        "apns-priority": "10",
        "content-type": "application/json",
      },
      body,
    });
  await Promise.all(Array.from({ length: Math.min(8, queue.length) }, async () => {
    for (let item = queue.shift(); item; item = queue.shift()) {
      let response = await send(item.environment, item.token);
      let reason = response.ok ? undefined : (await response.json().catch(() => ({})))?.reason;
      // A token from a differently signed build (e.g. a Release build run
      // from Xcode) belongs to the other service: try it there once.
      if (reason === "BadDeviceToken") {
        const other = item.environment === "sandbox" ? "production" : "sandbox";
        response = await send(other, item.token);
        reason = response.ok ? undefined : (await response.json().catch(() => ({})))?.reason;
        if (response.ok) {
          await admin.from("push_tokens").update({ environment: other }).eq("user_id", item.user_id).eq("token", item.token);
        }
      }
      if (response.ok) {
        sent += 1;
      } else if (isDeadToken(response.status, reason)) {
        dead.push({ user_id: item.user_id, token: item.token });
      } else {
        console.warn(`${label}: APNs ${response.status} ${reason ?? ""}`);
      }
    }
  }));

  for (const item of dead) {
    await admin.from("push_tokens").delete().eq("user_id", item.user_id).eq("token", item.token);
  }
  return { sent, removed: dead.length };
}

export function chunks<T>(items: T[], size: number): T[][] {
  const result: T[][] = [];
  for (let index = 0; index < items.length; index += size) result.push(items.slice(index, index + size));
  return result;
}

/** Provider tokens last an hour; Apple asks for reuse rather than one per push. */
async function currentProviderToken(): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cachedToken && now - cachedToken.issuedAt < 45 * 60) return cachedToken.value;
  const value = await apnsToken(APNS_KEY!, APNS_KEY_ID!, APNS_TEAM_ID!, now);
  cachedToken = { value, issuedAt: now };
  return value;
}
