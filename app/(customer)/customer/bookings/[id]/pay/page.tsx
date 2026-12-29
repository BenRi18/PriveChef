import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { requireCustomer } from "@/features/auth/session";
import { getBooking } from "@/features/bookings/queries";
import { completeTestPayment } from "@/features/payments/actions";
import { paymentsProvider } from "@/lib/env";
import { dateLong, money } from "@/lib/format";
import { PageHeading } from "@/components/layout/portal-shell";

/** Test-mode checkout. A real provider replaces this page with its own hosted checkout. */
export default async function TestPay({ params }: { params: Promise<{ id: string }> }) {
  const [{ id }, { profile }] = await Promise.all([params, requireCustomer()]);
  if (paymentsProvider() !== "test") redirect(`/customer/bookings/${id}`);
  const d = await getBooking(id, "customer");
  if (!d || d.booking.customer_id !== profile.id) notFound();
  const b = d.booking;
  const retry = b.status === "confirmed" && !!b.charge_retry_by;
  if (b.status !== "accepted" && !retry) redirect(`/customer/bookings/${id}`);
  const owed = retry ? b.total_cents - d.collected : b.total_cents;
  const saveCard = !retry && !!b.charge_on;

  return (
    <div style={{ maxWidth: 520 }}>
      <Link href={`/customer/bookings/${id}`} className="back-link">← Back to the booking</Link>
      <PageHeading title={saveCard ? "Save your card" : `Pay ${money(owed, b.currency)}`} lede={`${b.reference} · ${b.service_title ?? "Booking"} with ${b.freelancer_name}`} />
      <div className="card-lg">
        <p className="note note-warn" style={{ marginBottom: 16 }}><strong>Test mode.</strong> No card is needed and no money moves. This records a payment exactly as the real payment provider will.</p>
        <p style={{ marginBottom: 18 }}>
          {saveCard && b.charge_on
            ? `Your card would be saved now and charged ${money(b.total_cents, b.currency)} on ${dateLong(b.charge_on)}.`
            : `${money(owed, b.currency)} would be taken now and held until ${b.release_hours} hours after the booking.`}
        </p>
        <form action={completeTestPayment.bind(null, b.id)}>
          <button className="btn btn-primary btn-block" type="submit">{saveCard ? "Save card (test)" : "Pay (test)"}</button>
        </form>
      </div>
    </div>
  );
}
