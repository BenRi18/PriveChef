"use server";
import { randomUUID } from "node:crypto";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { createAdminClient } from "@/lib/supabase/admin";
import { requireCustomer, requireFreelancer } from "@/features/auth/session";
import { paymentsProvider } from "@/lib/env";
import { BOOKING_COLUMNS } from "@/lib/db/columns";
import type { ActionState, Booking } from "@/lib/types";

/*
 * Payment provider hook-up.
 *
 * PAYMENTS_PROVIDER unset → "off": bookings can be requested and accepted but
 *   not paid. The Pay button explains payments aren't switched on yet.
 * PAYMENTS_PROVIDER=test → simulated: the customer confirms on a test page and
 *   the server records the payment exactly as a real provider's webhook would.
 *
 * A real provider (Stripe Connect / Mangopay) replaces startPayment() with a
 * checkout redirect and records results from its webhook — see README.
 */

async function myAcceptedBooking(bookingId: string) {
  const { profile } = await requireCustomer();
  const supabase = await createClient();
  const { data } = await supabase.from("bookings").select(BOOKING_COLUMNS).eq("id", bookingId).maybeSingle();
  const b = data as unknown as Booking | null;
  if (!b || b.customer_id !== profile.id) throw new Error("Booking not found");
  return b;
}

export async function startPayment(bookingId: string, _prev: ActionState): Promise<ActionState> {
  const b = await myAcceptedBooking(bookingId);
  if (b.status !== "accepted") return { error: "This booking isn't waiting for payment." };
  if (b.pay_by && new Date(b.pay_by) < new Date()) return { error: "The time to pay has passed. Send a new request." };
  if (paymentsProvider() === "off") {
    return { error: "Payments aren't switched on yet. We'll email you as soon as you can pay." };
  }
  redirect(`/customer/bookings/${bookingId}/pay`);
}

/** Test mode only: record a simulated payment (or saved card) through the same database path a real webhook uses. */
export async function completeTestPayment(bookingId: string) {
  if (paymentsProvider() !== "test") throw new Error("Test payments are switched off");
  const b = await myAcceptedBooking(bookingId);
  if (b.status !== "accepted") redirect(`/customer/bookings/${bookingId}`);
  const admin = createAdminClient();
  const { error } = b.charge_on
    ? await admin.rpc("record_card_saved", { p_booking: b.id, p_provider_customer_id: `test_cus_${b.customer_id.slice(0, 8)}` })
    : await admin.rpc("record_payment", {
        p_booking: b.id, p_provider: "test", p_provider_payment_id: `test_${randomUUID()}`,
        p_amount_cents: b.total_cents, p_currency: b.currency, p_status: "succeeded",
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
