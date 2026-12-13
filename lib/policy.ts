import { bookingStart } from "./format";
import type { Booking } from "./types";

/**
 * What a customer would get back if they cancelled now. Mirrors
 * cancel_booking() in 0010_payment_functions.sql — the database is the one
 * that actually decides; this is only for showing it before they confirm.
 */
export function customerCancelPreview(b: Booking, collectedCents: number, now = new Date()) {
  if (b.status !== "confirmed") return { tier: "free" as const, refund: 0, keeps: 0 };
  const hrs = (bookingStart(b).getTime() - now.getTime()) / 36e5;
  const travelPaid = b.travel_release === "approved" ? b.travel_cost_cents : 0;
  if (hrs >= b.full_refund_days * 24) {
    return { tier: "full" as const, refund: Math.max(collectedCents - travelPaid, 0), keeps: travelPaid };
  }
  const keepService = hrs >= b.no_refund_hours
    ? Math.round((b.subtotal_cents * (100 - b.partial_refund_pct)) / 100)
    : b.subtotal_cents;
  const keepTravel = hrs >= b.no_refund_hours ? travelPaid : b.travel_cost_cents;
  const refund = Math.max(collectedCents - b.customer_fee_cents - keepService - keepTravel, 0);
  return { tier: hrs >= b.no_refund_hours ? ("partial" as const) : ("none" as const), refund, keeps: collectedCents - refund };
}

export function hasStarted(b: Booking, now = new Date()) {
  return now >= bookingStart(b);
}
