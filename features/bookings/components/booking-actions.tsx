"use client";
import { useActionState, useState } from "react";
import {
  cancelBooking, checkIn, reportProblem, respondToBooking, submitTravelProof,
} from "@/features/bookings/actions";
import { startPayment } from "@/features/payments/actions";
import { REASONS } from "@/features/bookings/schema";
import { FieldError, FormMessage, SubmitButton } from "@/components/ui/form-bits";

/** Freelancer: accept with final price and travel, or decline. */
export function RespondForm({
  bookingId, needsTravel, currency, needsPrice, estimate,
}: { bookingId: string; needsTravel: boolean; currency: string; needsPrice: boolean; estimate: string }) {
  const [acceptState, accept] = useActionState(respondToBooking.bind(null, bookingId, true), null);
  const [declineState, decline] = useActionState(respondToBooking.bind(null, bookingId, false), null);
  return (
    <div className="card">
      <h3 style={{ marginBottom: 6 }}>Reply to this request</h3>
      <p className="small muted" style={{ marginBottom: 14 }}>
        Accepting fixes the price. The customer then pays, and only after that do you both get each other&apos;s contact details.
      </p>
      <FormMessage state={acceptState} />
      <FormMessage state={declineState} />
      <form action={accept} noValidate>
        {needsPrice ? (
          <div className="field">
            <label htmlFor="price">Your price for this booking ({currency})</label>
            <input id="price" name="price" inputMode="decimal" placeholder="e.g. 350" required />
            <p className="hint">They didn&apos;t pick one of your menus or services, so set the total for the job.</p>
            <FieldError state={acceptState} name="price" />
          </div>
        ) : <p className="small" style={{ marginBottom: 12 }}>Your price: <strong>{estimate}</strong></p>}
        {needsTravel ? (
          <div className="field">
            <label htmlFor="travel">Travel cost ({currency})</label>
            <input id="travel" name="travel" inputMode="decimal" placeholder="e.g. 250 for flights and transfers" />
            <p className="hint">This booking is outside your city. Add what you need for travel, or leave it blank. No commission is taken on travel.</p>
            <FieldError state={acceptState} name="travel" />
          </div>
        ) : null}
        <div className="row">
          <SubmitButton pending="Accepting…">Accept and send price</SubmitButton>
          <button formAction={decline} className="btn btn-danger" type="submit">Decline</button>
        </div>
      </form>
    </div>
  );
}

/** Customer: pay (or save card) after the freelancer has accepted. */
export function PayButton({ bookingId, label }: { bookingId: string; label: string }) {
  const [state, action] = useActionState(startPayment.bind(null, bookingId), null);
  return (
    <form action={action}>
      <FormMessage state={state} />
      <SubmitButton className="btn btn-primary btn-block" pending="One moment…">{label}</SubmitButton>
    </form>
  );
}

/** Either side: cancel, with the consequence spelled out first. */
export function CancelForm({ bookingId, back, consequence }: { bookingId: string; back: string; consequence: string }) {
  const [open, setOpen] = useState(false);
  const [state, action] = useActionState(cancelBooking.bind(null, bookingId, back), null);
  if (!open) return <button className="link-btn" onClick={() => setOpen(true)} type="button">Cancel this booking</button>;
  return (
    <form action={action} className="card" style={{ marginTop: 12 }} noValidate>
      <h3 style={{ marginBottom: 6 }}>Cancel this booking?</h3>
      <p className="small" style={{ marginBottom: 12 }}>{consequence}</p>
      <FormMessage state={state} />
      <div className="field">
        <label htmlFor="reason">Reason (the other side sees this)</label>
        <textarea id="reason" name="reason" required />
        <FieldError state={state} name="reason" />
      </div>
      <div className="row">
        <SubmitButton className="btn btn-danger" pending="Cancelling…">Cancel booking</SubmitButton>
        <button className="btn btn-quiet" type="button" onClick={() => setOpen(false)}>Keep it</button>
      </div>
    </form>
  );
}

/** Freelancer: enter the customer's arrival code. */
export function CheckInForm({ bookingId }: { bookingId: string }) {
  const [state, action] = useActionState(checkIn.bind(null, bookingId), null);
  return (
    <form action={action} className="card" noValidate>
      <h3 style={{ marginBottom: 6 }}>Check in when you arrive</h3>
      <p className="small muted" style={{ marginBottom: 12 }}>Ask the customer for the 4-digit code on their booking page. It confirms you turned up, which is what releases your payment.</p>
      <FormMessage state={state} />
      <div className="row" style={{ alignItems: "flex-start" }}>
        <div className="field" style={{ marginBottom: 0, flex: "0 1 160px" }}>
          <label htmlFor="code">Arrival code</label>
          <input id="code" name="code" inputMode="numeric" autoComplete="one-time-code" maxLength={4} placeholder="0000" style={{ fontSize: 20, letterSpacing: ".3em" }} />
          <FieldError state={state} name="code" />
        </div>
        <div style={{ paddingTop: 24 }}><SubmitButton pending="Checking…">Check in</SubmitButton></div>
      </div>
    </form>
  );
}

/** Customer: report a problem before the money is released. */
export function ProblemForm({ bookingId, arrived }: { bookingId: string; arrived: boolean }) {
  const [open, setOpen] = useState(false);
  const [state, action] = useActionState(reportProblem.bind(null, bookingId), null);
  if (state?.message) return <FormMessage state={state} />;
  if (!open) return <button className="btn btn-quiet" onClick={() => setOpen(true)} type="button">Report a problem</button>;
  return (
    <form action={action} className="card" noValidate>
      <h3 style={{ marginBottom: 6 }}>What went wrong?</h3>
      <p className="small muted" style={{ marginBottom: 12 }}>
        {arrived
          ? "Payment to the freelancer is paused while our team looks into it."
          : "If they didn't turn up, you'll be refunded in full straight away."}
      </p>
      <FormMessage state={state} />
      <fieldset className="field" style={{ border: "none" }}>
        {Object.entries(REASONS).map(([k, l]) => (
          <label key={k} className="checkbox" style={{ marginBottom: 6 }}><input type="radio" name="reason" value={k} /> {l}</label>
        ))}
        <FieldError state={state} name="reason" />
      </fieldset>
      <div className="field">
        <label htmlFor="details">Details</label>
        <textarea id="details" name="details" placeholder="What happened, and what you'd like us to do" />
        <FieldError state={state} name="details" />
      </div>
      <div className="row">
        <SubmitButton className="btn btn-danger" pending="Sending…">Report problem</SubmitButton>
        <button className="btn btn-quiet" type="button" onClick={() => setOpen(false)}>Back</button>
      </div>
    </form>
  );
}

/** Freelancer: upload travel booking to get travel paid early. */
export function TravelProofForm({ bookingId, amount }: { bookingId: string; amount: string }) {
  const [state, action] = useActionState(submitTravelProof.bind(null, bookingId), null);
  if (state?.message) return <FormMessage state={state} />;
  return (
    <form action={action} className="card" noValidate>
      <h3 style={{ marginBottom: 6 }}>Get your travel paid now</h3>
      <p className="small muted" style={{ marginBottom: 12 }}>Upload your flight or travel booking and we&apos;ll pay your {amount} travel early, instead of after the job.</p>
      <FormMessage state={state} />
      <div className="field">
        <label htmlFor="file">Travel booking (PDF or photo)</label>
        <input id="file" name="file" type="file" accept=".pdf,image/*" />
        <FieldError state={state} name="file" />
      </div>
      <SubmitButton className="btn btn-quiet" pending="Uploading…">Send for approval</SubmitButton>
    </form>
  );
}
