"use server";
import { randomUUID } from "node:crypto";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { createAdminClient } from "@/lib/supabase/admin";
import { requireCustomer, requireFreelancer } from "@/features/auth/session";
import { paymentsProvider } from "@/lib/env";
import { stripeErrorMessage } from "@/lib/stripe";
import { BOOKING_COLUMNS } from "@/lib/db/columns";
import type { ActionState, Booking } from "@/lib/types";
import { createCheckoutSession } from "./stripe";

/*
 * PAYMENTS_PROVIDER
 *   unset    → bookings can be requested and accepted, not paid
 *   "test"   → simulated: a test page records the payment the way a webhook would
 *   "stripe" → Stripe Checkout; results arrive at /api/stripe/webhook
 */

async function myBooking(bookingId: string) {
  const { profile } = await requireCustomer();
  const supabase = await createClient();
  const { data } = await supabase.from("bookings").select(BOOKING_COLUMNS).eq("id", bookingId).maybeSingle();
  const b = data as unknown as Booking | null;
  if (!b || b.customer_id !== profile.id) throw new Error("Booking not found");
  return { b, profile };
}

async function collected(bookingId: string) {
  const { data, error } = await createAdminClient().rpc("booking_collected", { p_booking: bookingId });
  if (error) throw new Error(error.message);
  return (data as number) ?? 0;
}

/**
 * What the customer can do now:
 *   accepted, near   → pay the total
 *   accepted, far    → save a card
 *   confirmed but the saved card failed → pay what's still owed
 */
async function whatIsDue(b: Booking): Promise<{ purpose: "pay" | "save_card"; amount: number } | { error: string }> {
  if (b.status === "accepted") {
    if (b.pay_by && new Date(b.pay_by) < new Date()) return { error: "The time to pay has passed. Send a new request." };
    return b.charge_on ? { purpose: "save_card", amount: b.total_cents } : { purpose: "pay", amount: b.total_cents };
  }
  if (b.status === "confirmed" && b.charge_retry_by) {
    if (new Date(b.charge_retry_by) < new Date()) return { error: "The time to pay has passed." };
    const owed = b.total_cents - (await collected(b.id));
    if (owed > 0) return { purpose: "pay", amount: owed };
  }
  return { error: "This booking isn't waiting for payment." };
}

export async function startPayment(bookingId: string, _prev: ActionState): Promise<ActionState> {
  const { b, profile } = await myBooking(bookingId);
  const due = await whatIsDue(b);
  if ("error" in due) return { error: due.error };

  const provider = paymentsProvider();
  if (provider === "off") return { error: "Payments aren't switched on yet. We'll email you as soon as you can pay." };
  if (provider === "test") redirect(`/customer/bookings/${bookingId}/pay`);

  let url: string;
  try {
    url = await createCheckoutSession({ booking: b, profile, purpose: due.purpose, amountCents: due.amount });
  } catch (e) {
    console.error("[stripe] checkout", b.id, stripeErrorMessage(e));
    return { error: "We couldn't open the payment page. Please try again in a minute." };
  }
  redirect(url);
}

/** Test mode only: record a simulated payment (or saved card) through the same database path a real webhook uses. */
export async function completeTestPayment(bookingId: string) {
  if (paymentsProvider() !== "test") throw new Error("Test payments are switched off");
  const { b } = await myBooking(bookingId);
  const due = await whatIsDue(b);
  if ("error" in due) redirect(`/customer/bookings/${bookingId}`);
  const admin = createAdminClient();
  const { error } = due.purpose === "save_card"
    ? await admin.rpc("record_card_saved", { p_booking: b.id, p_provider_customer_id: `test_cus_${b.customer_id.slice(0, 8)}` })
    : await admin.rpc("record_payment", {
        p_booking: b.id, p_provider: "test", p_provider_payment_id: `test_${randomUUID()}`,
        p_amount_cents: due.amount, p_currency: b.currency, p_status: "succeeded",
      });
  if (error) throw new Error(error.message);
  revalidatePath("/customer", "layout");
  redirect(`/customer/bookings/${bookingId}?done=paid`);
}

/** Test mode only: mark the freelancer's payout account as verified. */
export async function enableTestPayouts() {
  if (paymentsProvider() !== "test") throw new Error("Test payments are switched off");
  const { profile } = await requireFreelancer();
  const admin = createAdminClient();
  const { error } = await admin.from("freelancers").update({
    payouts_enabled: true, payout_provider: "test", payout_account_id: `test_acct_${profile.id}`,
  }).eq("profile_id", profile.id);
  if (error) throw new Error(error.message);
  revalidatePath("/freelancer", "layout");
  redirect("/freelancer/payouts?done=connected");
}
