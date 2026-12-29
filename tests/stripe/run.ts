import http from "node:http";
import Stripe from "stripe";
import { calls, state } from "./fake-admin";
import { runStripeJobs } from "../../features/payments/stripe-worker";
import { createCheckoutSession, ensureConnectedAccount, onboardingLink } from "../../features/payments/stripe";
import { POST as webhook } from "../../app/api/stripe/webhook/route";

// ------------------------------------------------------------ fake Stripe
type Req = { method: string; path: string; body: Record<string, string>; idem?: string };
const reqs: Req[] = [];
const server = http.createServer((req, res) => {
  let raw = "";
  req.on("data", (d) => (raw += d));
  req.on("end", () => {
    const url = new URL(req.url!, "http://x");
    const body = Object.fromEntries(new URLSearchParams(raw || url.search.slice(1)));
    const r: Req = { method: req.method!, path: url.pathname, body, idem: req.headers["idempotency-key"] as string };
    reqs.push(r);
    const send = (code: number, obj: unknown) => { res.writeHead(code, { "content-type": "application/json" }); res.end(JSON.stringify(obj)); };
    const p = url.pathname;
    if (p === "/v1/customers" && r.method === "POST") return send(200, { id: "cus_new", object: "customer" });
    if (p.startsWith("/v1/customers/") && r.method === "GET")
      return send(200, { id: p.split("/")[3], object: "customer", invoice_settings: { default_payment_method: p.includes("nocard") ? null : "pm_card" } });
    if (p.startsWith("/v1/customers/") && r.method === "POST") return send(200, { id: p.split("/")[3], object: "customer" });
    if (p === "/v1/payment_methods") return send(200, { object: "list", data: [] });
    if (p === "/v1/payment_intents" && r.method === "POST") {
      if (body.customer === "cus_declined")
        return send(402, { error: { type: "card_error", code: "card_declined", message: "Your card was declined.", payment_intent: { id: "pi_declined", object: "payment_intent" } } });
      return send(200, { id: "pi_sched", object: "payment_intent", status: "succeeded", amount_received: Number(body.amount) });
    }
    if (p.startsWith("/v1/payment_intents/")) return send(200, { id: p.split("/")[3], object: "payment_intent", latest_charge: "ch_src" });
    if (p === "/v1/refunds") return send(200, { id: "re_1", object: "refund", status: "succeeded" });
    if (p === "/v1/transfers") return send(200, { id: "tr_1", object: "transfer" });
    if (p.startsWith("/v1/setup_intents/")) return send(200, { id: "seti_1", object: "setup_intent", payment_method: "pm_saved" });
    if (p === "/v1/accounts" && r.method === "POST") return send(200, { id: "acct_new", object: "account" });
    if (p === "/v1/account_links") return send(200, { object: "account_link", url: "https://connect.stripe.com/setup/x" });
    if (p.startsWith("/v1/accounts/")) return send(200, { id: p.split("/")[3], object: "account", payouts_enabled: true, capabilities: { transfers: "active" }, requirements: { currently_due: [] } });
    if (p === "/v1/checkout/sessions") return send(200, { id: "cs_1", object: "checkout.session", url: "https://checkout.stripe.com/c/cs_1" });
    send(404, { error: { type: "invalid_request_error", message: `fake: no route ${r.method} ${p}` } });
  });
});
await new Promise<void>((ok) => server.listen(12111, "127.0.0.1", ok));

// ------------------------------------------------------------ helpers
let failures = 0;
const check = (ok: unknown, label: string) => { console.log(`${ok ? "ok  " : "FAIL"} · ${label}`); if (!ok) failures++; };
const rpcs = (fn: string) => calls.filter((c) => c.kind === "rpc" && c.fn === fn).map((c) => c.args);
const reset = () => { calls.length = 0; reqs.length = 0; state.tables = {}; state.rpcError = {}; };
const B = "11111111-1111-4111-8111-111111111111";

// ============================================================ worker
console.log("\n== Saved cards charged 30 days before");
reset();
state.tables.charges_due = [
  { booking_id: B, provider_customer_id: "cus_ok", amount_cents: 60700, currency: "EUR", charge_on: "2027-01-10" },
  { booking_id: "b-declined", provider_customer_id: "cus_declined", amount_cents: 1000, currency: "EUR", charge_on: "2027-01-10" },
  { booking_id: "b-yen", provider_customer_id: "cus_ok", amount_cents: 500000, currency: "JPY", charge_on: "2027-01-10" },
  { booking_id: "b-nocus", provider_customer_id: null, amount_cents: 1000, currency: "EUR", charge_on: "2027-01-10" },
];
let rep = await runStripeJobs();
const pis = reqs.filter((r) => r.path === "/v1/payment_intents" && r.method === "POST");
check(pis[0]?.body.amount === "60700" && pis[0].body.currency === "eur" && pis[0].body.off_session === "true" && pis[0].body.confirm === "true", "charges the saved card off-session, amount in cents");
check(pis[0]?.body["metadata[booking_id]"] === B && pis[0].body["metadata[purpose]"] === "scheduled", "tags the charge with the booking");
check(pis[0]?.idem === `scheduled:${B}:2027-01-10:60700`, "idempotency key stops a double charge");
const rp = rpcs("record_payment");
check(rp.some((a) => a.p_booking === B && a.p_status === "succeeded" && a.p_provider_payment_id === "pi_sched" && a.p_amount_cents === 60700), "success recorded in the database");
check(rp.some((a) => a.p_booking === "b-declined" && a.p_status === "failed" && a.p_provider_payment_id === "pi_declined" && /declined/.test(a.p_failure)), "declined card recorded as failed (opens 72h to pay)");
check(pis.find((r) => r.body["metadata[booking_id]"] === "b-yen")?.body.amount === "5000", "JPY sent to Stripe in whole yen");
check(rp.some((a) => a.p_booking === "b-yen" && a.p_amount_cents === 500000), "JPY recorded back in hundredths");
check(rp.some((a) => a.p_booking === "b-nocus" && a.p_status === "failed") && !pis.some((r) => r.body["metadata[booking_id]"] === "b-nocus"), "no saved card: failed without calling Stripe");
check(rep.charged === 2 && rep.charge_failed === 2 && rep.errors.length === 0, `report counts (${JSON.stringify(rep)})`);

console.log("\n== Refunds");
reset();
state.tables.refunds = [
  { id: "r1", booking_id: B, payment_id: "pay1", amount_cents: 9450, currency: "EUR", status: "queued", provider_refund_id: null },
  { id: "r2", booking_id: B, payment_id: "pay-test", amount_cents: 100, currency: "EUR", status: "queued", provider_refund_id: null },
];
state.tables.payments = [
  { id: "pay1", provider: "stripe", provider_payment_id: "pi_paid" },
  { id: "pay-test", provider: "test", provider_payment_id: "test_x" },
];
rep = await runStripeJobs();
const rf = reqs.find((r) => r.path === "/v1/refunds");
check(rf?.body.payment_intent === "pi_paid" && rf.body.amount === "9450" && rf.idem === "refund:r1", "refunds the right payment, right amount, idempotent");
const mr = rpcs("mark_refund");
check(mr[0]?.p_refund === "r1" && mr[0].p_status === "processing" && mr[1]?.p_status === "done" && mr[1].p_provider_id === "re_1", "marked processing, then done with Stripe's id");
check(mr.some((a) => a.p_refund === "r2" && a.p_status === "failed") && reqs.filter((r) => r.path === "/v1/refunds").length === 1, "non-Stripe payment flagged for a manual refund");
const refQuery = calls.find((c) => c.table === "refunds")?.ops?.find((o: any) => o[0] === "or");
check(refQuery?.[1] === "status.eq.queued,and(status.eq.processing,provider_refund_id.is.null)", "picks up queued and crashed-in-flight refunds");

console.log("\n== Payouts to freelancers");
reset();
state.tables.payouts = [
  { id: "po1", booking_id: B, freelancer_id: "f-ok", kind: "job", amount_cents: 54920, currency: "EUR", status: "queued", provider_transfer_id: null },
  { id: "po2", booking_id: B, freelancer_id: "f-pending", kind: "job", amount_cents: 100, currency: "EUR", status: "queued", provider_transfer_id: null },
  { id: "po3", booking_id: B, freelancer_id: "f-none", kind: "job", amount_cents: 100, currency: "EUR", status: "queued", provider_transfer_id: null },
];
state.tables.freelancers = [
  { profile_id: "f-ok", payout_provider: "stripe", payout_account_id: "acct_ok", payouts_enabled: true },
  { profile_id: "f-pending", payout_provider: "stripe", payout_account_id: "acct_p", payouts_enabled: false },
  { profile_id: "f-none", payout_provider: null, payout_account_id: null, payouts_enabled: false },
];
state.tables.payments = [{ booking_id: B, provider: "stripe", status: "succeeded", provider_payment_id: "pi_paid" }];
rep = await runStripeJobs();
const tr = reqs.filter((r) => r.path === "/v1/transfers");
check(tr.length === 1 && tr[0].body.destination === "acct_ok" && tr[0].body.amount === "54920" && tr[0].body.currency === "eur", "transfers the freelancer's share to their account");
check(tr[0]?.body.source_transaction === "ch_src" && tr[0].body.transfer_group === B && tr[0].idem === "payout:po1", "tied to the customer's charge, idempotent");
const mp = rpcs("mark_payout");
check(mp.some((a) => a.p_payout === "po1" && a.p_status === "done" && a.p_provider_id === "tr_1"), "payout marked done");
check(mp.some((a) => a.p_payout === "po2" && a.p_status === "queued" && /verify/.test(a.p_failure)), "unverified account: stays queued with a reason");
check(mp.some((a) => a.p_payout === "po3" && a.p_status === "queued"), "no account: stays queued");
check(rep.payouts === 1 && rep.waiting === 2, "report counts");

// ============================================================ checkout
console.log("\n== Checkout");
reset();
state.tables.customers = [{ profile_id: "c1", provider_customer_id: null }];
process.env.SITE_URL = "https://getyourtopchef.example";
const booking: any = { id: B, reference: "BK-1001", currency: "EUR", total_cents: 60700, pay_by: new Date(Date.now() + 48 * 3600e3).toISOString(), service_title: "Dinner", freelancer_name: "Marco R", event_date: "2027-01-20" };
const profile: any = { id: "c1", email: "s@x.test", first_name: "Sarah", last_name: "B" };
const url = await createCheckoutSession({ booking, profile, purpose: "pay", amountCents: 60700 });
const cs = reqs.find((r) => r.path === "/v1/checkout/sessions")!;
check(url === "https://checkout.stripe.com/c/cs_1", "returns Stripe's checkout link");
check(reqs[0].path === "/v1/customers" && reqs[0].idem === "customer:c1", "creates the Stripe customer once (idempotent)");
check(calls.some((c) => c.table === "customers" && c.ops?.some((o: any) => o[0] === "update" && o[1].provider_customer_id === "cus_new")), "saves the customer id");
check(cs.body.mode === "payment" && cs.body["line_items[0][price_data][unit_amount]"] === "60700" && cs.body["line_items[0][price_data][currency]"] === "eur", "payment mode, full amount");
check(cs.body["payment_intent_data[metadata][booking_id]"] === B && cs.body["payment_intent_data[transfer_group]"] === B, "payment carries the booking id");
check(cs.body.success_url === `https://getyourtopchef.example/customer/bookings/${B}?done=paid`, "returns the customer to their booking");
check(Number(cs.body.expires_at) <= Date.now() / 1000 + 23 * 3600 + 5, "link expires within a day");
reset();
state.tables.customers = [{ profile_id: "c1", provider_customer_id: "cus_have" }];
await createCheckoutSession({ booking: { ...booking, charge_on: "2027-03-01" }, profile, purpose: "save_card", amountCents: 60700 });
const cs2 = reqs.find((r) => r.path === "/v1/checkout/sessions")!;
check(!reqs.some((r) => r.path === "/v1/customers") && cs2.body.customer === "cus_have", "reuses an existing Stripe customer");
check(cs2.body.mode === "setup" && cs2.body["setup_intent_data[metadata][booking_id]"] === B && !cs2.body["line_items[0][quantity]"], "far-off booking: save the card, charge nothing");

// ============================================================ webhook
console.log("\n== Webhook");
const SECRET = "whsec_test";
process.env.STRIPE_WEBHOOK_SECRET = SECRET;
const sx = new Stripe("sk_test_x");
let n = 0;
async function send(type: string, object: any, opts: { id?: string; badSig?: boolean } = {}) {
  const payload = JSON.stringify({ id: opts.id ?? `evt_${++n}`, object: "event", type, data: { object }, api_version: "x", created: 1 });
  const header = opts.badSig ? "t=1,v1=bad" : sx.webhooks.generateTestHeaderString({ payload, secret: SECRET });
  const res = await webhook(new Request("http://x/api/stripe/webhook", { method: "POST", body: payload, headers: { "stripe-signature": header } }));
  return { status: res.status, json: await res.json() };
}
reset();
let res = await send("checkout.session.completed", { mode: "payment", payment_status: "paid" }, { badSig: true });
check(res.status === 400 && calls.length === 0, "forged event rejected, database untouched");

reset();
const paid = { object: "checkout.session", mode: "payment", payment_status: "paid", payment_intent: "pi_paid", amount_total: 60700, currency: "eur", metadata: { booking_id: B } };
res = await send("checkout.session.completed", paid, { id: "evt_paid" });
let r1 = rpcs("record_payment")[0];
check(res.status === 200 && r1?.p_booking === B && r1.p_status === "succeeded" && r1.p_amount_cents === 60700 && r1.p_currency === "EUR" && r1.p_provider_payment_id === "pi_paid", "paid checkout recorded");
const before = calls.filter((c) => c.kind === "rpc").length;
res = await send("checkout.session.completed", paid, { id: "evt_paid" });
check(res.json.duplicate === true && calls.filter((c) => c.kind === "rpc").length === before, "same event again is skipped");

reset();
res = await send("checkout.session.completed", { object: "checkout.session", mode: "payment", payment_status: "unpaid", payment_intent: "pi_x", amount_total: 1, currency: "eur", metadata: { booking_id: B } });
check(res.status === 200 && rpcs("record_payment").length === 0, "unpaid checkout (bank transfer pending) records nothing yet");

reset();
res = await send("checkout.session.completed", { object: "checkout.session", mode: "setup", setup_intent: "seti_1", customer: "cus_have", metadata: { booking_id: B } });
const upd = reqs.find((r) => r.path === "/v1/customers/cus_have" && r.method === "POST");
check(upd?.body["invoice_settings[default_payment_method]"] === "pm_saved", "saved card becomes the customer's default");
check(rpcs("record_card_saved")[0]?.p_booking === B && rpcs("record_card_saved")[0]?.p_provider_customer_id === "cus_have", "card saved → booking confirmed");

reset();
await send("payment_intent.payment_failed", { object: "payment_intent", id: "pi_c", amount: 100, currency: "eur", metadata: { booking_id: B, purpose: "pay" } });
check(rpcs("record_payment").length === 0, "a failed try inside Checkout is not a failure");
await send("payment_intent.payment_failed", { object: "payment_intent", id: "pi_s", amount: 100, currency: "eur", metadata: { booking_id: B, purpose: "scheduled" }, last_payment_error: { message: "Insufficient funds" } });
check(rpcs("record_payment")[0]?.p_status === "failed" && rpcs("record_payment")[0]?.p_failure === "Insufficient funds", "failed scheduled charge recorded");

reset();
state.rpcError.record_card_saved = { code: "P0001", message: "Booking is not awaiting payment" };
res = await send("checkout.session.completed", { object: "checkout.session", mode: "setup", setup_intent: "seti_1", customer: "cus_have", metadata: { booking_id: B } });
check(res.status === 200, "booking already expired: logged, not retried forever");
reset();
state.rpcError.record_payment = { code: "08006", message: "connection failure" };
res = await send("payment_intent.succeeded", { object: "payment_intent", id: "pi_z", amount_received: 100, currency: "eur", metadata: { booking_id: B } });
check(res.status === 500 && !(state.tables.stripe_events ?? []).length, "database down: 500 so Stripe retries, event not marked handled");

reset();
await send("refund.updated", { object: "refund", id: "re_9", status: "failed", failure_reason: "expired_or_canceled_card", metadata: { refund_id: "r1" } });
check(rpcs("mark_refund")[0]?.p_status === "failed" && rpcs("mark_refund")[0]?.p_failure === "expired_or_canceled_card", "late refund failure recorded");

reset();
const CONNECT_SECRET = "whsec_connect";
process.env.STRIPE_CONNECT_WEBHOOK_SECRET = CONNECT_SECRET;
{
  const payload = JSON.stringify({ id: "evt_conn", object: "event", type: "account.updated", data: { object: { object: "account", id: "acct_ok", payouts_enabled: true, capabilities: { transfers: "active" } } }, api_version: "x", created: 1 });
  const r = await webhook(new Request("http://x", { method: "POST", body: payload, headers: { "stripe-signature": sx.webhooks.generateTestHeaderString({ payload, secret: CONNECT_SECRET }) } }));
  check(r.status === 200, "events signed by the Connect endpoint's secret are accepted too");
}
reset();
await send("account.updated", { object: "account", id: "acct_ok", payouts_enabled: true, capabilities: { transfers: "active" }, requirements: { currently_due: [] } });
const fu = calls.find((c) => c.table === "freelancers");
check(fu?.ops?.some((o: any) => o[0] === "update" && o[1].payouts_enabled === true) && fu.ops.some((o: any) => o[0] === "eq" && o[1] === "payout_account_id" && o[2] === "acct_ok"), "verified Stripe account makes the freelancer bookable");
reset();
await send("account.updated", { object: "account", id: "acct_ok", payouts_enabled: true, capabilities: { transfers: "inactive" } });
check(calls.find((c) => c.table === "freelancers")?.ops?.some((o: any) => o[0] === "update" && o[1].payouts_enabled === false), "transfers switched off → hidden from search again");

console.log("\n== Freelancer payout accounts");
process.env.STRIPE_PLATFORM_COUNTRY = "ES";
const v: any = { noun: "chef", site_name: "Get Your Top Chef" };
const fp: any = { id: "f1", email: "m@x.test", first_name: "Marco", last_name: "R", country_code: "ES" };
reset(); state.tables.freelancers = [{ profile_id: "f1", payout_provider: null, payout_account_id: null }];
const acct = await ensureConnectedAccount(fp, { base_country: "ES" } as any, v);
let ac = reqs.find((r) => r.path === "/v1/accounts")!;
check(acct === "acct_new" && ac.body.type === "express" && ac.body.country === "ES" && ac.idem === "account:f1", "creates an Express account in the freelancer's country, once");
check(ac.body["capabilities[transfers][requested]"] === "true" && ac.body["capabilities[card_payments][requested]"] === "true" && !ac.body["tos_acceptance[service_agreement]"], "same country as the platform: standard account");
check(calls.some((c) => c.table === "freelancers" && c.ops?.some((o: any) => o[0] === "update" && o[1].payout_account_id === "acct_new" && o[1].payouts_enabled === false)), "account saved, not bookable until Stripe verifies");
reset(); state.tables.freelancers = [{ profile_id: "f1", payout_provider: null, payout_account_id: null }];
await ensureConnectedAccount({ ...fp, country_code: "GB" }, { base_country: "GB" } as any, v);
ac = reqs.find((r) => r.path === "/v1/accounts")!;
check(ac.body.country === "GB" && ac.body["tos_acceptance[service_agreement]"] === "recipient" && !ac.body["capabilities[card_payments][requested]"], "other country: recipient account for cross-border transfers");
reset(); state.tables.freelancers = [{ profile_id: "f1", payout_provider: null, payout_account_id: null }];
let err = ""; try { await ensureConnectedAccount({ ...fp, country_code: "MX" }, { base_country: "MX" } as any, v); } catch (e: any) { err = e.message; }
check(err === "UNSUPPORTED_COUNTRY" && !reqs.length, "unsupported country: refused before calling Stripe");
reset(); state.tables.freelancers = [{ profile_id: "f1", payout_provider: "stripe", payout_account_id: "acct_have" }];
check(await ensureConnectedAccount(fp, { base_country: "ES" } as any, v) === "acct_have" && !reqs.length, "existing account reused");
reset();
await onboardingLink("acct_have");
const al = reqs.find((r) => r.path === "/v1/account_links")!;
check(al.body.type === "account_onboarding" && al.body.return_url === "https://getyourtopchef.example/freelancer/payouts?stripe=return" && al.body.refresh_url === "https://getyourtopchef.example/freelancer/payouts/connect", "onboarding link returns to the payouts page");

server.close();
console.log(failures ? `\n${failures} FAILED` : "\nALL STRIPE TESTS PASSED");
process.exit(failures ? 1 : 0);
