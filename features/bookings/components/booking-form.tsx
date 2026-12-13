"use client";
import { useActionState, useMemo, useState } from "react";
import { requestBooking } from "@/features/bookings/actions";
import { FieldError, FormMessage, SubmitButton } from "@/components/ui/form-bits";
import { CountrySelect } from "@/components/ui/country-select";
import { isPerUnit, money } from "@/lib/format";
import type { Country, Service } from "@/lib/types";

export function BookingForm({
  freelancerId, freelancerName, services, defaults, feeBps, countries, quantityLabel, travelNote, respondHours,
}: {
  freelancerId: string;
  freelancerName: string;
  services: Service[];
  defaults: { service?: string; country?: string | null; city?: string | null };
  feeBps: number;
  countries: Country[];
  quantityLabel: string;
  travelNote: string;
  respondHours: number;
}) {
  const [state, action] = useActionState(requestBooking, null);
  const [serviceId, setServiceId] = useState(defaults.service ?? services[0]?.id ?? "");
  const service = services.find((s) => s.id === serviceId);
  const [qty, setQty] = useState(Math.max(service?.min_quantity ?? 2, 2));
  const tomorrow = new Date(Date.now() + 864e5).toISOString().slice(0, 10);
  const first = freelancerName.split(" ")[0];

  const subtotal = useMemo(() => (service ? (isPerUnit(service.price_unit) ? service.price_cents * qty : service.price_cents) : null), [service, qty]);
  const fee = subtotal != null ? Math.round((subtotal * feeBps) / 10000) : null;

  return (
    <div className="profile-layout" style={{ gridTemplateColumns: "1fr 320px" }}>
      <form action={action} className="card-lg" noValidate>
        <FormMessage state={state} />
        <input type="hidden" name="freelancer_id" value={freelancerId} />

        <h2 style={{ fontSize: 20, marginBottom: 14 }}>When and where</h2>
        <div className="grid-2">
          <div className="field">
            <label htmlFor="event_date">Date</label>
            <input id="event_date" name="event_date" type="date" min={tomorrow} required />
            <FieldError state={state} name="event_date" />
          </div>
          <div className="field">
            <label htmlFor="start_time">Start time</label>
            <input id="start_time" name="start_time" type="time" defaultValue="19:00" />
          </div>
        </div>
        <div className="grid-2">
          <div className="field">
            <label htmlFor="country_code">Country</label>
            <CountrySelect countries={countries} defaultValue={defaults.country} required />
            <FieldError state={state} name="country_code" />
          </div>
          <div className="field">
            <label htmlFor="city">City or town</label>
            <input id="city" name="city" defaultValue={defaults.city ?? ""} required />
            <FieldError state={state} name="city" />
          </div>
        </div>
        <div className="field">
          <label htmlFor="address">Address</label>
          <input id="address" name="address" placeholder="Villa, street, apartment" />
          <p className="hint">Only shared with {first} once you&apos;ve paid.</p>
        </div>
        <p className="note" style={{ marginBottom: 16 }}>{travelNote}</p>

        <h2 style={{ fontSize: 20, margin: "26px 0 14px" }}>The booking</h2>
        <div className="grid-2">
          <div className="field">
            <label htmlFor="service_id">{services.length ? "Choose" : "Service"}</label>
            <select id="service_id" name="service_id" value={serviceId} onChange={(e) => setServiceId(e.target.value)}>
              {services.map((s) => (
                <option key={s.id} value={s.id}>{s.title} — {money(s.price_cents, s.currency)} {s.price_unit}</option>
              ))}
              <option value="">Something else — {first} will price it</option>
            </select>
          </div>
          <div className="field">
            <label htmlFor="quantity">{quantityLabel}</label>
            <input id="quantity" name="quantity" type="number" min={service?.min_quantity ?? 1} value={qty}
              onChange={(e) => setQty(Math.max(1, Number(e.target.value) || 1))} required />
            {service && qty < service.min_quantity ? <p className="field-error">The minimum is {service.min_quantity}.</p> : null}
            <FieldError state={state} name="quantity" />
          </div>
        </div>
        <div className="field">
          <label htmlFor="requirements">Special requirements</label>
          <input id="requirements" name="requirements" placeholder="Allergies, dietary needs, accessibility…" />
        </div>
        <div className="field">
          <label htmlFor="notes">Anything else {first} should know?</label>
          <textarea id="notes" name="notes" placeholder="The occasion, kitchen or venue, kids at the table…" />
        </div>
        <SubmitButton className="btn btn-primary btn-block" pending="Sending…">Send request</SubmitButton>
        <p className="small muted" style={{ textAlign: "center", marginTop: 12 }}>
          Free to send. {first} replies within {respondHours} hours with the full price — you pay only then.
        </p>
      </form>

      <aside className="card book-card">
        <h3 className="serif" style={{ fontSize: 19, fontWeight: 500 }}>Estimate</h3>
        <div className="lines" style={{ marginTop: 12 }}>
          <div className="line"><span>{service ? `${service.title}${isPerUnit(service.price_unit) ? ` × ${qty}` : ""}` : "Price"}</span><span>{subtotal != null ? money(subtotal, service?.currency) : `${first} sets it`}</span></div>
          <div className="line"><span>Travel</span><span>Added if needed</span></div>
          <div className="line"><span>Booking fee ({feeBps / 100}%)</span><span>{fee != null ? money(fee, service?.currency) : "—"}</span></div>
          <div className="line total"><span>Due now</span><span>{money(0, service?.currency ?? "EUR")}</span></div>
        </div>
        <p className="small muted" style={{ marginTop: 10 }}>The final price, including any travel, is confirmed by {first} before you pay.</p>
      </aside>
    </div>
  );
}
