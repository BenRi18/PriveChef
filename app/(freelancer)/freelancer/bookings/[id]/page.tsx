import Link from "next/link";
import { notFound } from "next/navigation";
import { requireFreelancer } from "@/features/auth/session";
import { getBooking } from "@/features/bookings/queries";
import { countryName } from "@/features/countries/queries";
import { CancelForm, CheckInForm, RespondForm, TravelProofForm } from "@/features/bookings/components/booking-actions";
import { PageHeading } from "@/components/layout/portal-shell";
import { StatusBadge } from "@/components/ui/status-badge";
import { dateLong, dateTime, isPerUnit, money, pct, time } from "@/lib/format";
import { hasStarted } from "@/lib/policy";
import { ensureOnThisSite } from "@/features/verticals/guards";

const DONE: Record<string, string> = {
  accepted: "Price sent. The customer now has time to pay — you'll see their details once they do.",
  declined: "Request declined.",
  cancelled: "Booking cancelled. The customer has been refunded in full.",
};

export default async function FreelancerBooking({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<{ done?: string }> }) {
  const [{ id }, sp, { profile, freelancer: f }] = await Promise.all([params, searchParams, requireFreelancer()]);
  const d = await getBooking(id, "freelancer");
  if (!d || d.booking.freelancer_id !== profile.id) notFound();
  await ensureOnThisSite({ verticalId: d.booking.vertical_id }, `/freelancer/bookings/${d.booking.id}`);
  const { booking: b, counterpart: customer, address, payouts, disputes } = d;
  const place = await countryName(b.country_code);
  const today = new Date().toISOString().slice(0, 10);
  const dayDiff = (Date.parse(today) - Date.parse(b.event_date)) / 864e5;
  const fullyPaid = b.status === "confirmed" && !b.charge_on;
  const openDispute = disputes.find((x) => x.status === "open");
  const estimate = b.unit_price_cents
    ? money(isPerUnit(b.price_unit) ? b.unit_price_cents * b.quantity : b.unit_price_cents, b.currency)
    : "";

  return (
    <>
      <Link href="/freelancer/bookings" className="back-link">← All bookings</Link>
      <PageHeading title={`${customer?.full_name ?? b.customer_name ?? "Customer"} · ${dateLong(b.event_date)}`} lede={`${b.reference} · ${b.service_title ?? "Priced by you"}`} action={<StatusBadge status={b.status} />} />
      {sp.done && DONE[sp.done] ? <p className="form-msg ok">{DONE[sp.done]}</p> : null}

      <div className="profile-layout" style={{ gridTemplateColumns: "1fr 340px", gap: 28 }}>
        <div className="stack">
          {b.status === "requested" ? (
            <>
              <p className="note">Reply by <strong>{dateTime(b.respond_by)}</strong> or the request expires.</p>
              {b.needs_travel ? <p className="note"><strong>Outside your base.</strong> This booking is in {b.city}, {place}; you&apos;re based in {f.base_city}.</p> : null}
              <RespondForm bookingId={b.id} needsTravel={b.needs_travel} currency={b.currency} needsPrice={!b.unit_price_cents} estimate={estimate} />
            </>
          ) : null}

          {b.status === "accepted" ? (
            <p className="note">Waiting for {b.customer_name} to pay — they have until <strong>{dateTime(b.pay_by)}</strong>. If they don&apos;t, the request expires and the date is free again.</p>
          ) : null}

          {openDispute ? (
            <p className="note note-warn"><strong>The customer reported a problem.</strong> Your payment is on hold while our team looks into it. They may contact you.</p>
          ) : null}

          <div className="card">
            <dl className="kv">
              <dt>Date</dt><dd>{dateLong(b.event_date)}{b.start_time ? ` at ${time(b.start_time)}` : ""}</dd>
              <dt>Where</dt><dd>{[address, b.city, place].filter(Boolean).join(", ")}{!address && b.status !== "confirmed" && b.status !== "completed" ? <span className="small muted"> (full address once paid)</span> : null}</dd>
              <dt>{isPerUnit(b.price_unit) ? "Guests" : "Quantity"}</dt><dd>{b.quantity}</dd>
              {b.requirements ? <><dt>Requirements</dt><dd>{b.requirements}</dd></> : null}
              {b.notes ? <><dt>Message</dt><dd style={{ whiteSpace: "pre-line" }}>{b.notes}</dd></> : null}
              {b.cancel_reason ? <><dt>Cancelled</dt><dd>{b.cancel_reason}</dd></> : null}
            </dl>
          </div>

          {customer && (b.status === "confirmed" || b.status === "completed") ? (
            <div className="card">
              <h3 style={{ marginBottom: 8 }}>Customer contact</h3>
              <p>{customer.full_name}</p>
              {customer.email ? <p><a href={`mailto:${customer.email}`}>{customer.email}</a></p> : null}
              {customer.phone ? <p><a href={`tel:${customer.phone}`}>{customer.phone}</a></p> : null}
              {b.card_saved_at && b.charge_on ? <p className="small muted" style={{ marginTop: 8 }}>The customer&apos;s card is saved and will be charged on {dateLong(b.charge_on)}.</p> : null}
            </div>
          ) : null}

          {b.status === "confirmed" && !b.arrived_at && dayDiff >= -1 && dayDiff <= 1 ? <CheckInForm bookingId={b.id} /> : null}
          {b.status === "confirmed" && !b.arrived_at && dayDiff < -1 ? (
            <p className="note">On the day, ask the customer for their <strong>arrival code</strong> and enter it here. It&apos;s what releases your payment.</p>
          ) : null}
          {b.arrived_at ? <p className="form-msg ok">Checked in {dateTime(b.arrived_at)}.</p> : null}

          {fullyPaid && b.travel_cost_cents > 0 && (b.travel_release === "none" || b.travel_release === "rejected") && !hasStarted(b) ? (
            <>
              {b.travel_release === "rejected" ? <p className="form-msg error">Your travel proof wasn&apos;t accepted. Upload the booking for this date and destination.</p> : null}
              <TravelProofForm bookingId={b.id} amount={money(b.travel_cost_cents, b.currency)} />
            </>
          ) : null}
          {b.travel_release === "requested" ? <p className="note">Travel proof sent — waiting for approval.</p> : null}
          {b.travel_release === "approved" ? <p className="note">Your travel ({money(b.travel_cost_cents, b.currency)}) has been paid early.</p> : null}

          {(b.status === "accepted" || (b.status === "confirmed" && !hasStarted(b))) ? (
            <CancelForm
              bookingId={b.id}
              back={`/freelancer/bookings/${b.id}`}
              consequence={b.status === "confirmed"
                ? "The customer is refunded in full and you get a strike. Two strikes in a year suspends your account."
                : "The customer hasn't paid yet, so nothing is refunded and there's no strike."}
            />
          ) : null}
        </div>

        <aside className="card">
          <h3 style={{ marginBottom: 10 }}>{b.status === "requested" ? "Estimate" : "You'll be paid"}</h3>
          {b.subtotal_cents ? (
            <div className="lines">
              <div className="line"><span>{b.service_title ?? "Your price"}{isPerUnit(b.price_unit) && b.unit_price_cents ? ` × ${b.quantity}` : ""}</span><span>{money(b.subtotal_cents, b.currency)}</span></div>
              <div className="line"><span>Commission ({pct(b.commission_bps)})</span><span>− {money(b.commission_cents, b.currency)}</span></div>
              {b.travel_cost_cents ? <div className="line"><span>Travel</span><span>{money(b.travel_cost_cents, b.currency)}</span></div> : null}
              <div className="line total"><span>You receive</span><span>{money(b.freelancer_cents, b.currency)}</span></div>
            </div>
          ) : <p className="muted">{estimate ? `${estimate} before commission` : "You set the price when you accept."}</p>}
          {b.status === "confirmed" ? (
            <p className="small muted" style={{ marginTop: 10 }}>
              Paid {b.release_hours} hours after the start time, once you&apos;ve checked in with the arrival code
              {b.release_after ? ` — from ${dateTime(b.release_after)}` : ""}.
            </p>
          ) : null}
          {payouts.length ? (
            <div style={{ marginTop: 14 }}>
              <h3 style={{ fontSize: 14, marginBottom: 6 }}>Payouts</h3>
              {payouts.filter((p) => p.status !== "cancelled").map((p) => (
                <div key={p.id} className="row-between small" style={{ padding: "4px 0" }}>
                  <span>{p.kind === "job" ? "Booking" : p.kind === "travel" ? "Travel" : "Cancellation"} · {money(p.amount_cents, p.currency)}</span>
                  <StatusBadge status={p.status} />
                </div>
              ))}
            </div>
          ) : null}
        </aside>
      </div>
    </>
  );
}
