import "server-only";
import Stripe from "stripe";
import type { SupabaseClient } from "@supabase/supabase-js";
import { createAdminClient } from "@/lib/supabase/admin";
import { fromStripeAmount, stripe, stripeErrorMessage, toStripeAmount } from "@/lib/stripe";

/*
 * Runs after run_payment_jobs() on every cron tick (every 15 minutes).
 * The database decides WHAT should happen (charges due, refunds and payouts
 * queued); this only carries it out at Stripe and writes the result back.
 *
 * Every Stripe call carries an idempotency key built from our own row id, so
 * a retry after a crash or an overlapping run can never charge, refund or
 * pay twice — Stripe returns the first result instead.
 */

type Report = { charged: number; charge_failed: number; refunds: number; payouts: number; waiting: number; errors: string[] };

export async function runStripeJobs(): Promise<Report> {
  const admin = createAdminClient();
  const r: Report = { charged: 0, charge_failed: 0, refunds: 0, payouts: 0, waiting: 0, errors: [] };
  await chargeSavedCards(admin, r);
  await sendRefunds(admin, r);
  await sendPayouts(admin, r);
  return r;
}

async function rpc(admin: SupabaseClient, fn: string, args: Record<string, unknown>) {
  const { data, error } = await admin.rpc(fn, args);
  if (error) throw new Error(`${fn}: ${error.message}`);
  return data;
}

// ---------------------------------------------------------------- 1. saved cards due today

async function defaultCard(customer: string): Promise<string | null> {
  const c = await stripe().customers.retrieve(customer);
  if (!("deleted" in c) || !c.deleted) {
    const pm = (c as Stripe.Customer).invoice_settings?.default_payment_method;
    if (pm) return typeof pm === "string" ? pm : pm.id;
  }
  const list = await stripe().paymentMethods.list({ customer, type: "card", limit: 1 });
  return list.data[0]?.id ?? null;
}

async function chargeSavedCards(admin: SupabaseClient, r: Report) {
  const { data: due, error } = await admin.from("charges_due").select("booking_id,provider_customer_id,amount_cents,currency,charge_on");
  if (error) { r.errors.push(`charges_due: ${error.message}`); return; }

  for (const c of due ?? []) {
    const record = (id: string, amount: number, status: "succeeded" | "pending" | "failed", failure?: string) =>
      rpc(admin, "record_payment", {
        p_booking: c.booking_id, p_provider: "stripe", p_provider_payment_id: id,
        p_amount_cents: amount, p_currency: c.currency, p_status: status, p_failure: failure ?? null,
      });
    try {
      const customer = c.provider_customer_id as string | null;
      const card = customer?.startsWith("cus_") ? await defaultCard(customer) : null;
      if (!customer || !card) {
        await record(`nocard_${c.booking_id}_${c.charge_on}`, c.amount_cents, "failed", "No saved card on file");
        r.charge_failed++;
        continue;
      }
      try {
        const pi = await stripe().paymentIntents.create(
          {
            amount: toStripeAmount(c.amount_cents, c.currency),
            currency: String(c.currency).toLowerCase(),
            customer, payment_method: card, off_session: true, confirm: true,
            transfer_group: c.booking_id,
            metadata: { booking_id: c.booking_id, purpose: "scheduled" },
          },
          { idempotencyKey: `scheduled:${c.booking_id}:${c.charge_on}:${c.amount_cents}` },
        );
        if (pi.status === "succeeded") { await record(pi.id, fromStripeAmount(pi.amount_received, c.currency), "succeeded"); r.charged++; }
        else if (pi.status === "processing") { await record(pi.id, c.amount_cents, "pending"); }
        else { await record(pi.id, c.amount_cents, "failed", `Card needs the customer (${pi.status})`); r.charge_failed++; }
      } catch (e) {
        // Declined, or the bank wants the customer present (3-D Secure). The
        // database gives them 72 hours to pay from their booking page.
        if (e instanceof Stripe.errors.StripeCardError || e instanceof Stripe.errors.StripeInvalidRequestError) {
          const piId = (e.raw as { payment_intent?: { id?: string } })?.payment_intent?.id ?? `declined_${c.booking_id}_${c.charge_on}`;
          await record(piId, c.amount_cents, "failed", stripeErrorMessage(e));
          r.charge_failed++;
        } else throw e;
      }
    } catch (e) {
      r.errors.push(`charge ${c.booking_id}: ${stripeErrorMessage(e)}`);
    }
  }
}

// ---------------------------------------------------------------- 2. refunds

async function sendRefunds(admin: SupabaseClient, r: Report) {
  // queued, or claimed by a run that crashed before Stripe answered
  const { data: rows, error } = await admin.from("refunds")
    .select("id,booking_id,payment_id,amount_cents,currency,status,provider_refund_id")
    .or("status.eq.queued,and(status.eq.processing,provider_refund_id.is.null)")
    .order("created_at").limit(50);
  if (error) { r.errors.push(`refunds: ${error.message}`); return; }

  for (const row of rows ?? []) {
    try {
      const { data: pay } = row.payment_id
        ? await admin.from("payments").select("provider,provider_payment_id").eq("id", row.payment_id).single()
        : { data: null };
      if (!pay || pay.provider !== "stripe") {
        await rpc(admin, "mark_refund", { p_refund: row.id, p_status: "failed", p_failure: "Not a Stripe payment: refund it by hand" });
        continue;
      }
      await rpc(admin, "mark_refund", { p_refund: row.id, p_status: "processing" });
      const refund = await stripe().refunds.create(
        {
          payment_intent: pay.provider_payment_id,
          amount: toStripeAmount(row.amount_cents, row.currency),
          reason: "requested_by_customer",
          metadata: { refund_id: row.id, booking_id: row.booking_id },
        },
        { idempotencyKey: `refund:${row.id}` },
      );
      await markRefundFromStripe(admin, row.id, refund);
      r.refunds++;
    } catch (e) {
      const msg = stripeErrorMessage(e);
      // Network trouble: leave it for the next run. Anything else: an admin looks.
      const transient = e instanceof Stripe.errors.StripeConnectionError || e instanceof Stripe.errors.StripeAPIError;
      await admin.rpc("mark_refund", { p_refund: row.id, p_status: transient ? "queued" : "failed", p_failure: msg });
      r.errors.push(`refund ${row.id}: ${msg}`);
    }
  }
}

/** Shared with the webhook: Stripe refunds can finish later (pending → succeeded / failed). */
export async function markRefundFromStripe(admin: SupabaseClient, refundId: string, refund: Stripe.Refund) {
  const status = refund.status === "succeeded" ? "done"
    : refund.status === "failed" || refund.status === "canceled" ? "failed"
    : "processing";
  await rpc(admin, "mark_refund", {
    p_refund: refundId, p_status: status, p_provider_id: refund.id,
    p_failure: status === "failed" ? (refund.failure_reason ?? "Refund failed at Stripe") : null,
  });
}

// ---------------------------------------------------------------- 3. payouts to freelancers

async function sourceCharge(admin: SupabaseClient, bookingId: string): Promise<string | null> {
  const { data } = await admin.from("payments").select("provider_payment_id")
    .eq("booking_id", bookingId).eq("provider", "stripe").eq("status", "succeeded")
    .order("amount_cents", { ascending: false }).limit(1).maybeSingle();
  if (!data) return null;
  const pi = await stripe().paymentIntents.retrieve(data.provider_payment_id);
  const ch = pi.latest_charge;
  return ch ? (typeof ch === "string" ? ch : ch.id) : null;
}

async function sendPayouts(admin: SupabaseClient, r: Report) {
  const { data: rows, error } = await admin.from("payouts")
    .select("id,booking_id,freelancer_id,kind,amount_cents,currency,status,provider_transfer_id")
    .or("status.eq.queued,and(status.eq.processing,provider_transfer_id.is.null)")
    .order("created_at").limit(50);
  if (error) { r.errors.push(`payouts: ${error.message}`); return; }

  for (const p of rows ?? []) {
    try {
      const { data: f } = await admin.from("freelancers")
        .select("payout_provider,payout_account_id,payouts_enabled").eq("profile_id", p.freelancer_id).single();
      if (!f || f.payout_provider !== "stripe" || !f.payout_account_id) {
        await rpc(admin, "mark_payout", { p_payout: p.id, p_status: "queued", p_failure: "Freelancer has no Stripe payout account" });
        r.waiting++; continue;
      }
      if (!f.payouts_enabled) {
        // Stays queued and goes out as soon as Stripe re-enables their account.
        await rpc(admin, "mark_payout", { p_payout: p.id, p_status: "queued", p_failure: "Waiting for Stripe to verify the freelancer's account" });
        r.waiting++; continue;
      }
      const charge = await sourceCharge(admin, p.booking_id);
      if (!charge) {
        await rpc(admin, "mark_payout", { p_payout: p.id, p_status: "failed", p_failure: "No Stripe payment found for this booking" });
        continue;
      }
      await rpc(admin, "mark_payout", { p_payout: p.id, p_status: "processing" });
      const transfer = await stripe().transfers.create(
        {
          amount: toStripeAmount(p.amount_cents, p.currency),
          currency: String(p.currency).toLowerCase(),
          destination: f.payout_account_id,
          source_transaction: charge,          // ties it to the customer's payment, so it never waits on our balance
          transfer_group: p.booking_id,
          metadata: { payout_id: p.id, booking_id: p.booking_id, kind: p.kind },
        },
        { idempotencyKey: `payout:${p.id}` },
      );
      await rpc(admin, "mark_payout", { p_payout: p.id, p_status: "done", p_provider_id: transfer.id });
      r.payouts++;
    } catch (e) {
      const msg = stripeErrorMessage(e);
      const transient = e instanceof Stripe.errors.StripeConnectionError || e instanceof Stripe.errors.StripeAPIError;
      await admin.rpc("mark_payout", { p_payout: p.id, p_status: transient ? "queued" : "failed", p_failure: msg });
      r.errors.push(`payout ${p.id}: ${msg}`);
    }
  }
}
