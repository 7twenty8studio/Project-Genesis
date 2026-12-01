// supporter-sync: records the person's Founder's pass and tips (VRS-26).
//
// POST /functions/v1/supporter-sync with the user's access token and
//   { signedTransactions: [JWS, ...] }   (StoreKit 2 transactions for the
//                                         pass and tips; may be empty)
// or, from Android,
//   { playPurchases: [{ productId, purchaseToken }, ...] }
// returns { level }   "founder" | "supporter" | null
//
// Play purchases are checked with the Play Developer API (_shared/playIO.ts,
// rules in _shared/play.ts), recorded as "play:<order id>", then the pass is
// acknowledged and a tip consumed so it can be given again. Refunds arrive
// through play-notifications (voided purchases).
//
// The app calls it after a purchase, after Restore Purchases, and on sign-in.
// Each transaction is checked against Apple's chain (_shared/appstore.ts) and
// the supporter rules (_shared/supporters.ts); the first account to present a
// purchase keeps it. Refunds arrive through appstore-notifications.
//
// Deploy: supabase functions deploy supporter-sync   (JWT verification on)
import { createClient } from "jsr:@supabase/supabase-js@2";
import { transactionFromPayload, verifySignedData, VerificationError } from "../_shared/appstore.ts";
import { ALLOW_XCODE_STOREKIT, appleRootCertificate, BUNDLE_ID } from "../_shared/premium.ts";
import { supportPurchaseFor, SupportRejected, FOUNDER_PRODUCT_ID, SUPPORT_PRODUCT_IDS } from "../_shared/supporters.ts";
import { evaluateProductPurchase, isPurchaseToken, PlayVerificationError } from "../_shared/play.ts";
import { fetchProductPurchase, playConfigured, settleProductPurchase, tokenHash } from "../_shared/playIO.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY")!;
const SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
/** More than anyone tips; keeps one call small. */
const MAX_TRANSACTIONS = 50;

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
    const userID = userData.user.id;

    const body = await req.json().catch(() => null);
    const signed: string[] = Array.isArray(body?.signedTransactions)
      ? body.signedTransactions.filter((t: unknown) => typeof t === "string" && t.length > 0).slice(0, MAX_TRANSACTIONS)
      : [];

    if (signed.length > 0) {
      const root = await appleRootCertificate();
      for (const jws of signed) {
        try {
          const payload = await verifySignedData(jws, { appleRoot: root, now: new Date(), allowXcode: ALLOW_XCODE_STOREKIT });
          const purchase = supportPurchaseFor(transactionFromPayload(payload), { bundleId: BUNDLE_ID, userID });
          // The first account keeps a purchase: an existing row is left as it is.
          const { error } = await admin.from("supporter_purchases").upsert({
            transaction_id: purchase.transactionId,
            user_id: userID,
            product_id: purchase.productId,
            environment: purchase.environment,
          }, { onConflict: "transaction_id", ignoreDuplicates: true });
          if (error) console.error("supporter-sync: save", error);
        } catch (error) {
          if (error instanceof VerificationError || error instanceof SupportRejected) {
            console.warn("supporter-sync: skipped", error.message);
          } else {
            throw error;
          }
        }
      }
    }

    const play: { productId: string; purchaseToken: string }[] = Array.isArray(body?.playPurchases)
      ? body.playPurchases
        .filter((p: { productId?: unknown; purchaseToken?: unknown }) =>
          typeof p?.productId === "string" && SUPPORT_PRODUCT_IDS.includes(p.productId) && isPurchaseToken(p?.purchaseToken)
        )
        .slice(0, MAX_TRANSACTIONS)
      : [];
    if (play.length > 0 && !playConfigured()) console.warn("supporter-sync: GOOGLE_PLAY_SERVICE_ACCOUNT isn't set; Play purchases not checked.");
    for (const item of playConfigured() ? play : []) {
      try {
        const purchase = evaluateProductPurchase(await fetchProductPurchase(item.productId, item.purchaseToken), {
          productId: item.productId,
          productIds: SUPPORT_PRODUCT_IDS,
          userID,
          tokenHash: await tokenHash(item.purchaseToken),
        });
        const { error } = await admin.from("supporter_purchases").upsert({
          transaction_id: purchase.transactionId,
          user_id: userID,
          product_id: purchase.productId,
          environment: purchase.environment,
        }, { onConflict: "transaction_id", ignoreDuplicates: true });
        if (error) {
          console.error("supporter-sync: save", error);
          continue;
        }
        // Only once it's recorded: the pass is kept, a tip can be given again.
        if (purchase.productId === FOUNDER_PRODUCT_ID) {
          if (!purchase.acknowledged) await settleProductPurchase(item.productId, item.purchaseToken, "acknowledge");
        } else if (!purchase.consumed) {
          await settleProductPurchase(item.productId, item.purchaseToken, "consume");
        }
      } catch (error) {
        if (error instanceof PlayVerificationError) {
          console.warn("supporter-sync: Play purchase skipped", error.reason);
        } else {
          throw error;
        }
      }
    }

    const { data: level, error } = await admin.rpc("genesis_supporter_level", { p_user: userID });
    if (error) throw error;
    return json({ level: level ?? null });
  } catch (error) {
    console.error("supporter-sync", error);
    return json({ error: "Couldn't check just now." }, 500);
  }
});

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}
