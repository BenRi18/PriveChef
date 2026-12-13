"use client";
import { useActionState } from "react";
import { saveLocation } from "@/features/freelancers/actions";
import { FieldError, FormMessage, SubmitButton } from "@/components/ui/form-bits";
import { CountrySelect } from "@/components/ui/country-select";
import type { Country, Freelancer } from "@/lib/types";

const SCOPES = [
  { v: "local", t: "Local only", d: "Bookings in and around your city or region." },
  { v: "national", t: "Nationwide", d: "Anywhere in your country. You add a travel cost when you accept a booking." },
  { v: "international", t: "International", d: "You'll travel abroad for the right booking — events, retreats, yacht weeks." },
] as const;

export function LocationForm({ f, phone, onboarding, countries }: { f: Freelancer; phone?: string | null; onboarding?: boolean; countries: Country[] }) {
  const [state, action] = useActionState(saveLocation, null);
  return (
    <form action={action} noValidate>
      <FormMessage state={state} />
      {onboarding ? <input type="hidden" name="onboarding" value="1" /> : null}
      <div className="grid-2">
        <div className="field">
          <label htmlFor="base_country">Country</label>
          <CountrySelect countries={countries} name="base_country" defaultValue={f.base_country} />
          <FieldError state={state} name="base_country" />
        </div>
        <div className="field">
          <label htmlFor="base_city">City or region</label>
          <input id="base_city" name="base_city" defaultValue={f.base_city ?? ""} />
          <FieldError state={state} name="base_city" />
        </div>
      </div>
      <fieldset className="field" style={{ border: "none" }}>
        <legend className="label">How far will you travel?</legend>
        <div style={{ display: "grid", gap: 10 }}>
          {SCOPES.map((s) => (
            <label key={s.v} className="checkbox card" style={{ padding: 14 }}>
              <input type="radio" name="travel_scope" value={s.v} defaultChecked={f.travel_scope === s.v} />
              <span><strong>{s.t}</strong><br /><span className="small muted">{s.d}</span></span>
            </label>
          ))}
        </div>
      </fieldset>
      <p className="note" style={{ marginBottom: 16 }}>
        <strong>Travelling widens your reach.</strong> When a city has no local freelancers, customers see the ones willing to travel there.
      </p>
      <div className="field">
        <label htmlFor="whatsapp">WhatsApp number</label>
        <input id="whatsapp" name="whatsapp" type="tel" defaultValue={f.whatsapp ?? phone ?? ""} placeholder="+34 600 000 000" />
        <p className="hint">Shared with a customer only after you confirm their booking.</p>
      </div>
      <SubmitButton pending="Saving…">{onboarding ? "Save and continue" : "Save location"}</SubmitButton>
    </form>
  );
}
