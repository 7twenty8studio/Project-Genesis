// ops-dashboard: the data behind the operations dashboard page (on the
// 7twenty8 website). Only people listed in public.ops_admins may use it.
//
// POST /functions/v1/ops-dashboard with the admin's access token and
//   { action: "overview" }                      → { items, sources, metrics, email, generatedAt }
//   { action: "update", source, id, status?, priority?, note?, ticket? }
//                                               → saves triage (priority null = back to automatic);
//                                               ticket (feedback only): open, in_progress,
//                                               waiting or resolved, shared with the app
//   { action: "reply", id, message, email?, waiting? }
//                                               → answers in-app feedback (VRS-25):
//                                               saved for the app, pushed when allowed,
//                                               emailed when asked and an address is on file;
//                                               waiting: it asks the person for more
//                                               → { ok, reply, pushed, emailed, ticket?, emailSkipped? }
//   { action: "testEmail" }                     → sends a test email through Resend
//
// Keys for Sentry, App Store Connect and Resend stay here as secrets; the
// page never sees them.
import { createClient } from "jsr:@supabase/supabase-js@2";
import { pushConfigured, pushToAccounts } from "../_shared/apnsPush.ts";
import {
  opsStatusForTicket,
  parseReplyRequest,
  parseTicket,
  PRIORITIES,
  replyEmail,
  replyPushPayload,
  SOURCES,
  type Status,
  type TicketStatus,
  ticketForOpsStatus,
  ticketForTeamReply,
} from "../_shared/ops.ts";
import { collect, emailConfigured, metrics, replyEmailConfigured, sendEmail, sendReplyEmail } from "../_shared/opsCollect.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY")!;
const SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
// Where the page is hosted, e.g. "https://7twenty8studio.com"; "*" allows any.
const ALLOWED_ORIGINS = (Deno.env.get("OPS_ALLOWED_ORIGINS") ?? "*").split(",").map((s) => s.trim()).filter(Boolean);

const admin = createClient(SUPABASE_URL, SERVICE_ROLE_KEY, { auth: { persistSession: false } });

/** A feedback ticket's status, or undefined before the tickets migration. */
async function currentTicket(id: string): Promise<TicketStatus | undefined> {
  const { data, error } = await admin.from("app_feedback").select("status").eq("id", id).maybeSingle();
  if (error) return undefined;
  return parseTicket(data?.status);
}

/** Saves a ticket's status (and "resolved"); false before the tickets migration. */
async function setTicket(id: string, ticket: TicketStatus): Promise<boolean> {
  const { error } = await admin
    .from("app_feedback")
    .update({ status: ticket, resolved: ticket === "resolved", status_changed_at: new Date().toISOString() })
    .eq("id", id);
  return !error;
}

function cors(req: Request): Record<string, string> {
  const origin = req.headers.get("Origin") ?? "";
  const allowed = ALLOWED_ORIGINS.includes("*") ? "*" : ALLOWED_ORIGINS.includes(origin) ? origin : ALLOWED_ORIGINS[0] ?? "";
  return {
    "Access-Control-Allow-Origin": allowed,
    "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    Vary: "Origin",
  };
}

Deno.serve(async (req) => {
  const headers = cors(req);
  const json = (body: unknown, status = 200) =>
    new Response(JSON.stringify(body), { status, headers: { ...headers, "content-type": "application/json" } });
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers });
  if (req.method !== "POST") return json({ error: "Use POST." }, 405);

  try {
    // Who's asking: a signed-in account whose email is in ops_admins.
    const token = req.headers.get("Authorization")?.replace(/^Bearer\s+/i, "") ?? "";
    const userClient = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, { auth: { persistSession: false } });
    const { data: userData, error: userError } = await userClient.auth.getUser(token);
    const email = userData?.user?.email?.toLowerCase();
    if (userError || !email) return json({ error: "Sign in first." }, 401);
    const { data: allowed, error: allowedError } = await admin.from("ops_admins").select("email").eq("email", email).maybeSingle();
    if (allowedError) throw allowedError;
    if (!allowed) return json({ error: "This account isn't on the dashboard's list.", email }, 403);

    const body = await req.json().catch(() => ({}));
    switch (body?.action) {
      case "overview": {
        const [{ items, sources }, usage] = await Promise.all([collect(admin), metrics(admin)]);
        return json({ items, sources, metrics: usage, email: emailConfigured() ? "ok" : "not_configured", generatedAt: new Date().toISOString(), viewer: email });
      }
      case "update": {
        const source = String(body.source ?? "");
        const id = String(body.id ?? "");
        if (!SOURCES.includes(source as never) || !id || id.length > 200) return json({ error: "Unknown item." }, 400);
        const row: Record<string, unknown> = { source, external_id: id, updated_at: new Date().toISOString() };
        // A feedback ticket's status (Studio OS's menu) sets the triage status too.
        const ticket = body.ticket === undefined ? undefined : parseTicket(body.ticket);
        if (body.ticket !== undefined && (!ticket || source !== "feedback")) return json({ error: "Unknown status." }, 400);
        if (ticket) row.status = opsStatusForTicket(ticket);
        if (body.status !== undefined && !ticket) {
          if (!["new", "seen", "resolved"].includes(body.status)) return json({ error: "Unknown status." }, 400);
          row.status = body.status;
        }
        if (body.priority !== undefined) {
          if (body.priority !== null && !PRIORITIES.includes(body.priority)) return json({ error: "Unknown priority." }, 400);
          row.priority = body.priority;
        }
        if (body.note !== undefined) row.note = body.note === null ? null : String(body.note).slice(0, 2000);
        const { error } = await admin.from("ops_items").upsert(row, { onConflict: "source,external_id" });
        if (error) throw error;
        // In-app feedback keeps its own "resolved" and ticket status too (the app reads them).
        if (source === "feedback" && (ticket || body.status !== undefined) && /^[0-9a-f-]{36}$/i.test(id)) {
          const next = ticket ?? ticketForOpsStatus(body.status as Status, await currentTicket(id));
          const saved = await setTicket(id, next);
          if (!saved) {
            // Before the tickets migration: only "resolved".
            const { error: feedbackError } = await admin.from("app_feedback").update({ resolved: next === "resolved" }).eq("id", id);
            if (feedbackError) throw feedbackError;
          }
          return json({ ok: true, ticket: next });
        }
        return json({ ok: true });
      }
      case "reply": {
        const request = parseReplyRequest(body);
        if ("error" in request) return json({ error: request.error }, 400);
        const { data: feedback, error: feedbackError } = await admin
          .from("app_feedback")
          .select("id, user_id, contact_email, message, language, notify")
          .eq("id", request.id)
          .maybeSingle();
        if (feedbackError) throw feedbackError;
        if (!feedback) return json({ error: "Unknown feedback." }, 404);
        const { data: reply, error: replyError } = await admin
          .from("app_feedback_replies")
          .insert({ feedback_id: feedback.id, message: request.message, sent_by: email })
          .select("id, created_at")
          .single();
        if (replyError) throw replyError;
        // Answered counts as seen (unless it's already resolved), and the
        // ticket moves on: waiting on the person, or in progress.
        const before = await currentTicket(feedback.id);
        const ticket = ticketForTeamReply(before, request.waiting);
        const ticketSaved = ticket !== before ? await setTicket(feedback.id, ticket) : before !== undefined;
        const { data: triage } = await admin.from("ops_items").select("status").eq("source", "feedback").eq("external_id", feedback.id).maybeSingle();
        if (!triage || triage.status === "new" || (ticketSaved && triage.status !== opsStatusForTicket(ticket))) {
          await admin.from("ops_items").upsert(
            { source: "feedback", external_id: feedback.id, status: ticketSaved ? opsStatusForTicket(ticket) : "seen", updated_at: new Date().toISOString() },
            { onConflict: "source,external_id" },
          );
        }

        let pushed = false;
        if (feedback.user_id && feedback.notify === true && pushConfigured()) {
          try {
            const result = await pushToAccounts(admin, [feedback.user_id], replyPushPayload(feedback.id), "ops-dashboard reply");
            pushed = result.sent > 0;
          } catch (error) {
            console.error("ops-dashboard: reply push failed", error);
          }
        }

        let emailed = false;
        let emailSkipped: string | undefined;
        if (request.email) {
          let address: string | undefined = feedback.contact_email?.trim() || undefined;
          if (!address && feedback.user_id) {
            const { data: account } = await admin.auth.admin.getUserById(feedback.user_id);
            address = account?.user?.email ?? undefined;
          }
          if (!address) {
            emailSkipped = "no_address";
          } else if (!replyEmailConfigured()) {
            emailSkipped = "not_configured";
          } else {
            try {
              const mail = replyEmail(request.message, feedback.message ?? "", feedback.language);
              emailed = await sendReplyEmail(address, mail.subject, mail.html, mail.text);
            } catch (error) {
              console.error("ops-dashboard: reply email failed", error);
              emailSkipped = "failed";
            }
          }
        }

        const stamp = new Date().toISOString();
        if (pushed || emailed) {
          await admin
            .from("app_feedback_replies")
            .update({ ...(pushed ? { pushed_at: stamp } : {}), ...(emailed ? { emailed_at: stamp } : {}) })
            .eq("id", reply.id);
        }
        return json({
          ok: true,
          reply: { id: reply.id, createdAt: reply.created_at, message: request.message, sentBy: email, pushed, emailed, fromSender: false },
          pushed,
          emailed,
          ...(ticketSaved ? { ticket } : {}),
          ...(emailSkipped ? { emailSkipped } : {}),
        });
      }
      case "testEmail": {
        const sent = await sendEmail(
          "[Versely] Test email from the operations dashboard",
          `<p style="font-family:-apple-system,Helvetica,Arial,sans-serif">Alerts reach you here. Requested by ${email} at ${new Date().toISOString()}.</p>`,
        );
        return sent ? json({ ok: true }) : json({ error: "Email isn't set up: add the RESEND_API_KEY and OPS_ALERT_EMAIL secrets." }, 400);
      }
      default:
        return json({ error: "Unknown action." }, 400);
    }
  } catch (error) {
    console.error("ops-dashboard failed", error);
    return json({ error: "Something went wrong on the server." }, 500);
  }
});
