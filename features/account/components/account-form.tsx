"use client";
import { useActionState } from "react";
import { updateAccount } from "@/features/account/actions";
import { FieldError, FormMessage, SubmitButton } from "@/components/ui/form-bits";
import { CountrySelect } from "@/components/ui/country-select";
import type { Country, Profile } from "@/lib/types";

export function AccountForm({ profile, marketing, countries }: { profile: Profile; marketing?: boolean; countries: Country[] }) {
  const [state, action] = useActionState(updateAccount, null);
  return (
    <form action={action} noValidate>
      <FormMessage state={state} />
      <div className="grid-2">
        <div className="field"><label htmlFor="first_name">First name</label><input id="first_name" name="first_name" defaultValue={profile.first_name} /><FieldError state={state} name="first_name" /></div>
        <div className="field"><label htmlFor="last_name">Last name</label><input id="last_name" name="last_name" defaultValue={profile.last_name} /><FieldError state={state} name="last_name" /></div>
      </div>
      <div className="grid-2">
        <div className="field"><label htmlFor="country_code">Country</label><CountrySelect countries={countries} defaultValue={profile.country_code} /></div>
        <div className="field"><label htmlFor="city">City or region</label><input id="city" name="city" defaultValue={profile.city ?? ""} /></div>
      </div>
      <div className="field"><label htmlFor="phone">Phone</label><input id="phone" name="phone" type="tel" defaultValue={profile.phone ?? ""} /></div>
      <div className="field"><label>Email</label><input value={profile.email} disabled /><p className="hint">Contact us to change your sign-in email.</p></div>
      {marketing !== undefined ? (
        <div className="field"><label className="checkbox"><input type="checkbox" name="marketing_opt_in" defaultChecked={marketing} /> Send me occasional offers and new arrivals</label></div>
      ) : null}
      <SubmitButton pending="Saving…">Save details</SubmitButton>
    </form>
  );
}
