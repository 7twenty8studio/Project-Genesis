// Tests for supporters.ts:
//   node --experimental-strip-types --test supabase/functions/_shared/supporters.test.ts
import assert from "node:assert/strict";
import { test } from "node:test";
import type { DecodedNotification, VerifiedTransaction } from "./appstore.ts";
import {
  FOUNDER_PRODUCT_ID,
  levelFor,
  supportNotificationAction,
  supportPurchaseFor,
  SupportRejected,
  TIP_PRODUCT_IDS,
} from "./supporters.ts";

const bundleId = "com.7twenty8studio.versely";
const account = "8c1f3e1e-1111-4a4a-9b9b-222233334444";

const pass: VerifiedTransaction = {
  familyShared: false,
  bundleId,
  productId: FOUNDER_PRODUCT_ID,
  originalTransactionId: "2000000500",
  transactionId: "2000000777",
  appAccountToken: account,
  environment: "Production",
};
const tip: VerifiedTransaction = { ...pass, productId: TIP_PRODUCT_IDS[1], originalTransactionId: "2000000900", transactionId: "2000000900" };

test("the pass is recorded under its original id, a tip under its own", () => {
  assert.deepEqual(supportPurchaseFor(pass, { bundleId, userID: account }), {
    transactionId: "2000000500", productId: FOUNDER_PRODUCT_ID, environment: "Production",
  });
  assert.equal(supportPurchaseFor(tip, { bundleId, userID: account.toUpperCase() }).transactionId, "2000000900");
});

test("purchases for another app, product or account, or refunded, are refused", () => {
  const refuse = (t: VerifiedTransaction) => assert.throws(() => supportPurchaseFor(t, { bundleId, userID: account }), SupportRejected);
  refuse({ ...pass, bundleId: "com.example.other" });
  refuse({ ...pass, productId: "com.7twenty8studio.versely.premium.monthly" });
  refuse({ ...pass, revocationDate: 1 });
  refuse({ ...pass, appAccountToken: "00000000-0000-4000-8000-000000000000" });
  refuse({ ...tip, transactionId: "" });
});

test("a purchase made signed out can be claimed by the account that sends it", () => {
  assert.equal(supportPurchaseFor({ ...pass, appAccountToken: undefined }, { bundleId, userID: account }).productId, FOUNDER_PRODUCT_ID);
});

test("the pass wins over tips; tips alone give the copper seal", () => {
  assert.equal(levelFor([TIP_PRODUCT_IDS[0], FOUNDER_PRODUCT_ID]), "founder");
  assert.equal(levelFor([TIP_PRODUCT_IDS[2]]), "supporter");
  assert.equal(levelFor([]), null);
  assert.equal(levelFor(["com.7twenty8studio.versely.premium.yearly"]), null);
});

function note(type: string, transaction: VerifiedTransaction = pass): DecodedNotification {
  return { notificationType: type, notificationUUID: "u", environment: "Production", bundleId, transaction };
}
const options = { bundleId, environments: ["Production", "Sandbox"] };

test("a refund takes the purchase away and a reversed refund gives it back", () => {
  assert.deepEqual(supportNotificationAction(note("REFUND"), options), { kind: "revoke", transactionId: "2000000500", environment: "Production" });
  assert.deepEqual(supportNotificationAction(note("REFUND", tip), options), { kind: "revoke", transactionId: "2000000900", environment: "Production" });
  assert.deepEqual(supportNotificationAction(note("REFUND_REVERSED"), options), { kind: "restore", transactionId: "2000000500", environment: "Production" });
});

test("other notifications and products change nothing", () => {
  assert.equal(supportNotificationAction(note("ONE_TIME_CHARGE"), options).kind, "ignore");
  assert.equal(supportNotificationAction(note("REFUND", { ...pass, productId: "com.7twenty8studio.versely.premium.monthly" }), options).kind, "ignore");
  assert.equal(supportNotificationAction({ ...note("REFUND"), environment: "Xcode" }, options).kind, "ignore");
  assert.equal(supportNotificationAction({ ...note("REFUND"), transaction: undefined }, options).kind, "ignore");
});
