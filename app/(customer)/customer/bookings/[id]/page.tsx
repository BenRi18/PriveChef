import Link from "next/link";
import { notFound } from "next/navigation";
import { requireCustomer } from "@/features/auth/session";
import { getBooking } from "@/features/bookings/queries";
import { countryName } from "@/features/countries/queries";
import { confirmAllWentWell } from "@/features/bookings/actions";
import { CancelForm, PayButton, ProblemForm } from "@/features/bookings/components/booking-actions";
import { PageHeading } from "@/components/layout/portal-shell";
import { StatusBadge } from "@/components/ui/status-badge";
import { dateLong, dateTime, isPerUnit, money, pct, time } from "@/lib/format";
import { customerCancelPreview, hasStarted } from "@/lib/policy";
import { ensureOnThisSite } from "@/features/verticals/guards";

const ENDED: Record<string, string> = {
  declined: "can't make this date",
  expired: "", cancelled: "",
};

export default async function CustomerBooking({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<{ sent?: string; done?: string }> }) {
  const [{ id }, sp, { profile }] = await Promise.all([params, searchParams, requireCustomer()]);
  const d = await getBooking(id, "customer");
  if (!d || d.booking.customer_id !== profile.id) notFound();
  await ensureOnThisSite({ verticalId: d.booking.vertical_id }, `/customer/bookings/${d.booking.id}`);
  const { booking: b, address, arrivalCode, counterpart: fr, whatsapp, payments, refunds, disputes, collected } = d;
  const place = await countryName(b.country_code);
  const name = b.freelancer_name ?? "your freelancer";
  const first = name.split(" ")[0];
  const started = hasStarted(b);
  const openDispute = disputes.find((x) => x.status === "open");
  const wa = whatsapp?.replace(/[^0-9]/g, "");
  const cur = b.currency;

  let consequence = "Nothing has been charged, so there's nothing to refund.";
  if (b.status === "confirmed") {
    const p = customerCancelPreview(b, collected);
    consequence = collected === 0
      ? "Your card hasn't been charged yet, so nothing is taken."
      : p.tier === "full" ? `You'll get ${money(p.refund, cur)} back — everything you paid${p.keeps ? ", apart from travel already paid to " + first : ""}.`
      : p.tier === "partial" ? `It's less than ${b.full_refund_days} days away, so you'll get ${money(p.refund, cur)} back. ${first} keeps ${100 - b.partial_refund_pct}% of their price for holding the date.`
      : `It's less than ${b.no_refund_hours} hours away, so there's no refund — ${first} has kept the date for you.`;
  }

  return (
    <>
      <Link href="/customer/bookings" className="back-link">← All bookings</Link>
      <PageHeading title={`${b.service_title ?? "Booking"} with ${name}`} lede={`${b.reference} · requested ${dateLong(b.created_at)}`} action={<StatusBadge status={b.status} />} />

      {sp.sent ? <p className="form-msg ok">Request sent. {first} will reply by {dateTime(b.respond_by)} with the full price. Nothing has been charged.</p> : null}
      {sp.done === "paid" && b.status === "accepted" ? (
        <>
          {/* Stripe tells us by webhook, usually within seconds of the redirect back. */}
          <meta httpEquiv="refresh" content="4" />
          <p className="form-msg ok">Thanks — we&apos;re confirming your payment. This page updates in a few seconds.</p>
        </>
      ) : null}
      {sp.done === "paid" && b.status === "confirmed" ? <p className="form-msg ok">{b.card_saved_at && b.charge_on ? `Booking confirmed. Your card is saved and will be charged on ${dateLong(b.charge_on)}.` : "Paid — your booking is confirmed."}</p> : null}
      {sp.done === "cancelled" ? <p className="form-msg ok">Booking cancelled.{refunds.length ? ` A refund of ${money(refunds.reduce((t, r) => t + r.amount_cents, 0), cur)} is on its way.` : ""}</p> : null}

      <div className="profile-layout" style={{ gridTemplateColumns: "1fr 340px", gap: 28 }}>
        <div className="stack">
          {b.status === "requested" ? <p className="note">Waiting for {first} to confirm the price. They have until <strong>{dateTime(b.respond_by)}</strong>.</p> : null}

          {b.status === "accepted" ? (
            <div className="card">
              <h3 style={{ marginBottom: 6 }}>{first} can do it — confirm to book</h3>
              <p className="small muted" style={{ marginBottom: 14 }}>
                {b.charge_on
                  ? `Your booking is more than a month away, so we only save your card now. It's charged ${money(b.total_cents, cur)} on ${dateLong(b.charge_on)}.`
                  : `We hold your payment and only pass it to ${first} ${b.release_hours} hours after the booking, once it's gone well.`}
                {" "}Confirm by {dateTime(b.pay_by)} or the request expires.
              </p>
              <PayButton bookingId={b.id} label={b.charge_on ? "Save card and confirm" : `Pay ${money(b.total_cents, cur)} and confirm`} />
            </div>
          ) : null}

          {b.status === "confirmed" && arrivalCode ? (
            <div className="card" style={{ textAlign: "center" }}>
              <h3>Your arrival code</h3>
              <div className="code-box" aria-label={`Arrival code ${arrivalCode.split("").join(" ")}`}>{arrivalCode}</div>
              <p className="small muted">Give this to {first} when they arrive{b.arrived_at ? "" : " — not before"}. It confirms they turned up.</p>
              {b.arrived_at ? <p className="badge badge-ok" style={{ marginTop: 10 }}>{first} checked in {dateTime(b.arrived_at)}</p> : null}
            </div>
          ) : null}
          {b.status === "confirmed" && b.charge_retry_by ? (
            <div className="card">
              <p className="form-msg error" style={{ marginBottom: 12 }}>We couldn&apos;t charge your saved card. Pay by {dateTime(b.charge_retry_by)} to keep this booking.</p>
              <PayButton bookingId={b.id} label={`Pay ${money(b.total_cents - collected, cur)} now`} />
            </div>
          ) : null}
          {b.status === "confirmed" && b.card_saved_at && b.charge_on && !b.charge_retry_by ? (
            <p className="note">Your card is saved and will be charged {money(b.total_cents, cur)} on {dateLong(b.charge_on)}.</p>
          ) : null}

          <div className="card">
            <dl className="kv">
              <dt>Date</dt><dd>{dateLong(b.event_date)}{b.start_time ? ` at ${time(b.start_time)}` : ""}</dd>
              <dt>Where</dt><dd>{[address, b.city, place].filter(Boolean).join(", ")}</dd>
              <dt>{isPerUnit(b.price_unit) ? "Guests" : "Quantity"}</dt><dd>{b.quantity}</dd>
              {b.requirements ? <><dt>Requirements</dt><dd>{b.requirements}</dd></> : null}
              {b.notes ? <><dt>Notes</dt><dd style={{ whiteSpace: "pre-line" }}>{b.notes}</dd></> : null}
              {b.cancel_reason ? <><dt>Cancelled</dt><dd>{b.cancel_reason}</dd></> : null}
            </dl>
          </div>

          {(b.status === "confirmed" || b.status === "completed") && fr ? (
            <div className="card">
              <h3 style={{ marginBottom: 8 }}>Contact {first}</h3>
              <div className="row">
                {wa ? (
                  <a className="btn btn-primary" href={`https://wa.me/${wa}?text=${encodeURIComponent(`Hi ${first}, it's ${profile.first_name} about booking ${b.reference}`)}`} target="_blank" rel="noreferrer">Message on WhatsApp</a>
                ) : null}
                {fr.email ? <a className="btn btn-quiet" href={`mailto:${fr.email}`}>Email</a> : null}
              </div>
            </div>
          ) : null}

          {openDispute ? (
            <p className="note note-warn"><strong>We&apos;re looking into the problem you reported.</strong> Payment to {first} is on hold until we&apos;ve decided.</p>
          ) : null}
          {disputes.filter((x) => x.status === "resolved" && x.resolution_note).map((x) => (
            <p key={x.id} className="note"><strong>Our decision:</strong> {x.resolution_note}</p>
          ))}

          {b.status === "confirmed" && started && !b.released_at && !openDispute ? (
            <div className="card">
              <h3 style={{ marginBottom: 6 }}>How did it go?</h3>
              <p className="small muted" style={{ marginBottom: 12 }}>
                {first} is paid {b.release_after ? `from ${dateTime(b.release_after)}` : "soon"} unless you report a problem before then.
              </p>
              <div className="row">
                {!b.customer_confirmed_at ? (
                  <form action={confirmAllWentWell.bind(null, b.id)}><button className="btn btn-primary" type="submit">All went well</button></form>
                ) : <span className="badge badge-ok">You confirmed it went well</span>}
                <ProblemForm bookingId={b.id} arrived={!!b.arrived_at} />
              </div>
            </div>
          ) : null}

          {b.status === "completed" ? <p className="note">Completed. Thanks for booking with us.</p> : null}
          {b.status === "declined" ? (
            <p className="note">{first} {ENDED.declined}. <Link href={`/browse?country=${b.country_code}&city=${encodeURIComponent(b.city)}`}>See who else is available</Link>.</p>
          ) : null}
          {b.status === "expired" ? <p className="note">This request expired without being confirmed. Nothing was charged.</p> : null}

          {(b.status === "requested" || b.status === "accepted" || (b.status === "confirmed" && !started)) ? (
            <div><CancelForm bookingId={b.id} back={`/customer/bookings/${b.id}`} consequence={consequence} /></div>
          ) : null}
        </div>

        <aside className="card">
          <h3 style={{ marginBottom: 10 }}>Price</h3>
          {b.total_cents ? (
            <div className="lines">
              <div className="line"><span>{b.service_title ?? `${first}'s price`}{isPerUnit(b.price_unit) && b.unit_price_cents ? ` × ${b.quantity}` : ""}</span><span>{money(b.subtotal_cents, cur)}</span></div>
              {b.travel_cost_cents ? <div className="line"><span>Travel</span><span>{money(b.travel_cost_cents, cur)}</span></div> : null}
              <div className="line"><span>Booking fee ({pct(b.customer_fee_bps)})</span><span>{money(b.customer_fee_cents, cur)}</span></div>
              <div className="line total"><span>Total</span><span>{money(b.total_cents, cur)}</span></div>
            </div>
          ) : <p className="muted small">{first} sends the full price, including any travel, when they reply. Nothing is charged before you confirm.</p>}
          {payments.filter((p) => p.status === "succeeded").length || refunds.length ? (
            <div style={{ marginTop: 14 }}>
              <h3 style={{ fontSize: 14, marginBottom: 6 }}>Payments</h3>
              {payments.filter((p) => p.status !== "pending").map((p) => (
                <div key={p.id} className="row-between small" style={{ padding: "4px 0" }}><span>Paid {money(p.amount_cents, p.currency)}</span><StatusBadge status={p.status} /></div>
              ))}
              {refunds.map((r) => (
                <div key={r.id} className="row-between small" style={{ padding: "4px 0" }}><span>Refund {money(r.amount_cents, r.currency)}</span><StatusBadge status={r.status} /></div>
              ))}
            </div>
          ) : null}
        </aside>
      </div>
    </>
  );
}
