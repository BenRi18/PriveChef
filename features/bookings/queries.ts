import "server-only";
import { createClient } from "@/lib/supabase/server";
import { BOOKING_COLUMNS, PAYMENT_COLUMNS, PAYOUT_COLUMNS, REFUND_COLUMNS } from "@/lib/db/columns";
import type { Booking, Dispute, Payment, Payout, Profile, Refund } from "@/lib/types";

const OPEN = ["requested", "accepted", "confirmed"];

export async function listBookings(opts: {
  as: "customer" | "freelancer";
  userId: string;
  /** Only bookings made on this site. */
  verticalId: string;
  scope?: "upcoming" | "past" | "requests" | "all";
  limit?: number;
}) {
  const supabase = await createClient();
  const today = new Date().toISOString().slice(0, 10);
  let q = supabase.from("bookings").select(BOOKING_COLUMNS).eq(opts.as === "customer" ? "customer_id" : "freelancer_id", opts.userId).eq("vertical_id", opts.verticalId);
  if (opts.scope === "upcoming") q = q.in("status", OPEN).gte("event_date", today).order("event_date");
  else if (opts.scope === "requests") q = q.eq("status", "requested").order("event_date");
  else if (opts.scope === "past")
    q = q.or(`status.in.(completed,declined,cancelled,expired),event_date.lt.${today}`).order("event_date", { ascending: false });
  else q = q.order("created_at", { ascending: false });
  if (opts.limit) q = q.limit(opts.limit);
  const { data, error } = await q;
  if (error) throw new Error(error.message);
  return (data ?? []) as unknown as Booking[];
}

export type BookingDetail = {
  booking: Booking;
  address: string | null;
  arrivalCode: string | null;
  counterpart: Pick<Profile, "id" | "full_name" | "email" | "phone"> | null;
  whatsapp: string | null;
  payments: Payment[];
  refunds: Refund[];
  payouts: Payout[];
  disputes: Dispute[];
  collected: number;
};

/** Everything the signed-in customer or freelancer may see about one booking. */
export async function getBooking(id: string, viewer: "customer" | "freelancer"): Promise<BookingDetail | null> {
  const supabase = await createClient();
  const { data } = await supabase.from("bookings").select(BOOKING_COLUMNS).eq("id", id).maybeSingle();
  if (!data) return null;
  const booking = data as unknown as Booking;
  const other = viewer === "customer" ? booking.freelancer_id : booking.customer_id;

  const [address, code, person, wa, pay, ref, out, dis] = await Promise.all([
    supabase.rpc("booking_address", { p_booking: id }),
    viewer === "customer" ? supabase.rpc("my_arrival_code", { p_booking: id }) : Promise.resolve({ data: null }),
    // contact details only come back once the booking is paid (database rule)
    supabase.from("profiles").select("id,full_name,email,phone").eq("id", other).maybeSingle(),
    viewer === "customer" ? supabase.from("freelancers").select("whatsapp").eq("profile_id", other).maybeSingle() : Promise.resolve({ data: null }),
    viewer === "customer" ? supabase.from("payments").select(PAYMENT_COLUMNS).eq("booking_id", id).order("created_at") : Promise.resolve({ data: [] }),
    viewer === "customer" ? supabase.from("refunds").select(REFUND_COLUMNS).eq("booking_id", id).order("created_at") : Promise.resolve({ data: [] }),
    viewer === "freelancer" ? supabase.from("payouts").select(PAYOUT_COLUMNS).eq("booking_id", id).order("created_at") : Promise.resolve({ data: [] }),
    supabase.from("disputes").select("*").eq("booking_id", id).order("created_at"),
  ]);
  const payments = (pay.data ?? []) as Payment[];
  return {
    booking,
    address: (address.data as string | null) ?? null,
    arrivalCode: (code.data as string | null) ?? null,
    counterpart: (person.data as BookingDetail["counterpart"]) ?? null,
    whatsapp: (wa.data as { whatsapp: string | null } | null)?.whatsapp ?? null,
    payments,
    refunds: (ref.data ?? []) as Refund[],
    payouts: (out.data ?? []) as Payout[],
    disputes: (dis.data ?? []) as Dispute[],
    collected: payments.filter((p) => p.status === "succeeded").reduce((t, p) => t + p.amount_cents, 0),
  };
}
