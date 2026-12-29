import type Stripe from "stripe";
import type { SupabaseClient } from "@supabase/supabase-js";
import { createAdminClient } from "@/lib/supabase/admin";
import { fromStripeAmount, stripe, stripeErrorMessage } from "@/lib/stripe";
import { syncConnectedAccount } from "@/features/payments/stripe";
import { markRefundFromStripe } from "@/features/payments/stripe-worker";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

/*
 * Stripe → Get Your Top. In Stripe → Developers → Webhooks, add TWO destinations,
 * both to https://YOUR-DOMAIN/api/stripe/webhook:
 *   1. "Your account" events:
 *        checkout.session.completed, checkout.session.async_payment_succeeded,
 *        payment_intent.succeeded, payment_intent.payment_failed,
 *        refund.updated, refund.failed
 *      → its signing secret in STRIPE_WEBHOOK_SECRET
 *   2. "Connected accounts" events:  account.updated
 *      → its signing secret in STRIPE_CONNECT_WEBHOOK_SECRET
 *
 * Every event is checked against that secret, so nobody can fake a payment
 * by posting here. Repeats are harmless: handled events are remembered in
 * stripe_events, and the database functions ignore what they've already seen.
 */
export async function POST(request: Request) {
  const secrets = [process.env.STRIPE_WEBHOOK_SECRET, process.env.STRIPE_CONNECT_WEBHOOK_SECRET].filter((s): s is string => !!s);
  if (!secrets.length) return Response.json({ error: "STRIPE_WEBHOOK_SECRET is not set" }, { status: 500 });

  const body = await request.text();          // the raw body: the signature is over these exact bytes
  const signature = request.headers.get("stripe-signature") ?? "";
  let event: Stripe.Event | null = null;
  for (const secret of secrets) {
    try { event = stripe().webhooks.constructEvent(body, signature, secret); break; } catch { /* try the other endpoint's secret */ }
  }
  if (!event) return Response.json({ error: "Bad signature" }, { status: 400 });

  const admin = createAdminClient();
  const { data: seen } = await admin.from("stripe_events").select("id").eq("id", event.id).maybeSingle();
  if (seen) return Response.json({ received: true, duplicate: true });

  try {
    await handle(admin, event);
  } catch (e) {
    // Our side failed (database unreachable…): 500 makes Stripe retry later.
    console.error("[stripe] webhook", event.type, event.id, stripeErrorMessage(e));
    return Response.json({ error: "Handler failed" }, { status: 500 });
  }
  await admin.from("stripe_events").upsert({ id: event.id, type: event.type }, { onConflict: "id", ignoreDuplicates: true });
  return Response.json({ received: true });
}

/**
 * Database functions raise a plain exception (P0001) when Stripe's news no
 * longer fits — e.g. a card saved after the booking expired. That's logged,
 * not retried: retrying would never succeed.
 */
async function call(admin: SupabaseClient, fn: string, args: Record<string, unknown>) {
  const { error } = await admin.rpc(fn, args);
  if (!error) return;
  if (error.code === "P0001") { console.warn(`[stripe] ${fn} refused:`, error.message, args); return; }
  throw new Error(`${fn}: ${error.message}`);
}

async function recordPaid(admin: SupabaseClient, bookingId: string, pi: string, amount: number, currency: string) {
  await call(admin, "record_payment", {
    p_booking: bookingId, p_provider: "stripe", p_provider_payment_id: pi,
    p_amount_cents: fromStripeAmount(amount, currency), p_currency: currency.toUpperCase(), p_status: "succeeded",
  });
}

async function handle(admin: SupabaseClient, event: Stripe.Event) {
  switch (event.type) {
    case "checkout.session.completed":
    case "checkout.session.async_payment_succeeded": {
      const s = event.data.object;
      const bookingId = s.metadata?.booking_id;
      if (!bookingId) return;
      if (s.mode === "payment" && s.payment_status === "paid" && s.payment_intent && s.amount_total != null && s.currency) {
        const pi = typeof s.payment_intent === "string" ? s.payment_intent : s.payment_intent.id;
        await recordPaid(admin, bookingId, pi, s.amount_total, s.currency);
      }
      if (s.mode === "setup" && s.setup_intent && s.customer) {
        const si = await stripe().setupIntents.retrieve(typeof s.setup_intent === "string" ? s.setup_intent : s.setup_intent.id);
        const customer = typeof s.customer === "string" ? s.customer : s.customer.id;
        const pm = si.payment_method ? (typeof si.payment_method === "string" ? si.payment_method : si.payment_method.id) : null;
        // the card the worker charges 30 days before the booking
        if (pm) await stripe().customers.update(customer, { invoice_settings: { default_payment_method: pm } });
        await call(admin, "record_card_saved", { p_booking: bookingId, p_provider_customer_id: customer });
      }
      return;
    }

    case "payment_intent.succeeded": {
      const pi = event.data.object;
      const bookingId = pi.metadata?.booking_id;
      if (bookingId) await recordPaid(admin, bookingId, pi.id, pi.amount_received, pi.currency);
      return;
    }

    case "payment_intent.payment_failed": {
      // Only the automatic saved-card charge counts as failed; a customer
      // retrying a card inside Checkout hasn't failed yet.
      const pi = event.data.object;
      const bookingId = pi.metadata?.booking_id;
      if (!bookingId || pi.metadata?.purpose !== "scheduled") return;
      await call(admin, "record_payment", {
        p_booking: bookingId, p_provider: "stripe", p_provider_payment_id: pi.id,
        p_amount_cents: fromStripeAmount(pi.amount, pi.currency), p_currency: pi.currency.toUpperCase(),
        p_status: "failed", p_failure: pi.last_payment_error?.message ?? "Payment failed",
      });
      return;
    }

    case "refund.updated":
    case "refund.failed": {
      const refund = event.data.object;
      const id = refund.metadata?.refund_id;
      if (id) await markRefundFromStripe(admin, id, refund);
      return;
    }

    case "account.updated": {
      await syncConnectedAccount(event.data.object);
      return;
    }

    default:
      return;
  }
}
