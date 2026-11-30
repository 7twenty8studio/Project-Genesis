// Supporting Versely (VRS-26): the Founder's pass and tips, bought in the app
// through the App Store. Pure rules shared by supporter-sync and
// appstore-notifications; no Deno APIs, so they run under Node for tests
// (supporters.test.ts).
//
// The pass and the tips are separate from Premium: they unlock the Founders'
// look (the gold seal, icon, Leather Bound theme) or the copper Supporter
// seal, and never any Premium feature.
import type { DecodedNotification, VerifiedTransaction } from "./appstore.ts";

export const FOUNDER_PRODUCT_ID = "com.7twenty8studio.versely.founder";
export const TIP_PRODUCT_IDS: readonly string[] = [
  "com.7twenty8studio.versely.tip.small",
  "com.7twenty8studio.versely.tip.medium",
  "com.7twenty8studio.versely.tip.large",
];
export const SUPPORT_PRODUCT_IDS: readonly string[] = [FOUNDER_PRODUCT_ID, ...TIP_PRODUCT_IDS];

/** The seal an account wears: gold for Founders, copper for anyone who tipped. */
export type SupporterLevel = "founder" | "supporter";

export class SupportRejected extends Error {}

/**
 * Checks a verified transaction the app sent for a supporter purchase made by
 * this account: this app, a support product, not refunded, an id to record,
 * and (when the purchase was made signed in) the same account.
 */
export function supportPurchaseFor(transaction: VerifiedTransaction, options: { bundleId: string; userID: string }): {
  transactionId: string;
  productId: string;
  environment: string;
} {
  if (transaction.bundleId !== options.bundleId) throw new SupportRejected("Wrong app.");
  if (!SUPPORT_PRODUCT_IDS.includes(transaction.productId)) throw new SupportRejected("Not a supporter product.");
  if (transaction.revocationDate) throw new SupportRejected("The purchase was refunded.");
  if (!transaction.transactionId) throw new SupportRejected("Missing transaction id.");
  if (transaction.appAccountToken && transaction.appAccountToken !== options.userID.toLowerCase()) {
    throw new SupportRejected("The purchase belongs to another account.");
  }
  // The pass is kept under its original id (a restore or a new device sends
  // the same purchase); each tip is its own purchase.
  const transactionId = transaction.productId === FOUNDER_PRODUCT_ID
    ? transaction.originalTransactionId || transaction.transactionId
    : transaction.transactionId;
  return { transactionId, productId: transaction.productId, environment: transaction.environment };
}

/** The seal for a set of (unrefunded) purchases. */
export function levelFor(productIds: readonly string[]): SupporterLevel | null {
  if (productIds.includes(FOUNDER_PRODUCT_ID)) return "founder";
  if (productIds.some((id) => TIP_PRODUCT_IDS.includes(id))) return "supporter";
  return null;
}

/**
 * What an App Store notification means for supporter purchases: a refund
 * (or a Family Sharing revoke) takes that purchase away; a reversed refund
 * gives it back. Anything else changes nothing.
 */
export type SupportNotificationAction =
  | { kind: "revoke"; transactionId: string; environment: string }
  | { kind: "restore"; transactionId: string; environment: string }
  | { kind: "ignore"; reason: string };

export function supportNotificationAction(
  notification: DecodedNotification,
  options: { bundleId: string; environments: readonly string[] },
): SupportNotificationAction {
  const transaction = notification.transaction;
  if (!transaction || transaction.bundleId !== options.bundleId || notification.bundleId !== options.bundleId) {
    return { kind: "ignore", reason: "other_app" };
  }
  if (!SUPPORT_PRODUCT_IDS.includes(transaction.productId)) return { kind: "ignore", reason: "other_product" };
  if (!options.environments.includes(notification.environment)) return { kind: "ignore", reason: "environment" };
  const transactionId = transaction.productId === FOUNDER_PRODUCT_ID
    ? transaction.originalTransactionId || transaction.transactionId
    : transaction.transactionId;
  if (!transactionId) return { kind: "ignore", reason: "no_transaction" };
  const base = { transactionId, environment: notification.environment };
  switch (notification.notificationType) {
    case "REFUND":
    case "REVOKE":
      return { kind: "revoke", ...base };
    case "REFUND_REVERSED":
      return { kind: "restore", ...base };
    default:
      return { kind: "ignore", reason: "not_relevant" };
  }
}
