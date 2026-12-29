import { createAdminClient } from "@/lib/supabase/admin";
import { paymentsProvider } from "@/lib/env";
import { runStripeJobs } from "@/features/payments/stripe-worker";

/**
 * Run every 15 minutes (Hostinger cron, cron-job.org…) with
 * `Authorization: Bearer $CRON_SECRET`. Or skip this route and use Supabase
 * pg_cron: select cron.schedule('payments','*\/15 * * * *','select public.run_payment_jobs()').
 *
 * Expires unanswered/unpaid bookings, cancels failed card charges and
 * releases finished jobs. In test mode it also "sends" queued refunds and
 * payouts and charges saved cards that are due, so the whole flow can be
 * tried without a provider. With PAYMENTS_PROVIDER=stripe it charges the
 * saved cards that are due and sends refunds and payouts through Stripe.
 */
export async function GET(request: Request) {
  const secret = process.env.CRON_SECRET;
  if (!secret || request.headers.get("authorization") !== `Bearer ${secret}`) {
    return Response.json({ error: "Unauthorised" }, { status: 401 });
  }
  const admin = createAdminClient();
  const { data: jobs, error } = await admin.rpc("run_payment_jobs");
  if (error) return Response.json({ error: error.message }, { status: 500 });

  const simulated = { charged: 0, refunds: 0, payouts: 0 };
  if (paymentsProvider() === "test") {
    const { data: due } = await admin.from("charges_due").select("booking_id,amount_cents,currency");
    for (const c of due ?? []) {
      await admin.rpc("record_payment", {
        p_booking: c.booking_id, p_provider: "test", p_provider_payment_id: `test_charge_${c.booking_id}_${Date.now()}`,
        p_amount_cents: c.amount_cents, p_currency: c.currency, p_status: "succeeded",
      });
      simulated.charged++;
    }
    const [{ data: refunds }, { data: payouts }] = await Promise.all([
      admin.from("refunds").select("id").eq("status", "queued"),
      admin.from("payouts").select("id").eq("status", "queued"),
    ]);
    for (const r of refunds ?? []) { await admin.rpc("mark_refund", { p_refund: r.id, p_status: "done", p_provider_id: `test_re_${r.id.slice(0, 8)}` }); simulated.refunds++; }
    for (const p of payouts ?? []) { await admin.rpc("mark_payout", { p_payout: p.id, p_status: "done", p_provider_id: `test_tr_${p.id.slice(0, 8)}` }); simulated.payouts++; }
  }
  const stripe = paymentsProvider() === "stripe" ? await runStripeJobs() : undefined;
  if (stripe?.errors.length) console.error("[stripe] cron", stripe.errors);
  return Response.json({ jobs, simulated: paymentsProvider() === "test" ? simulated : undefined, stripe });
}
