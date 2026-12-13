"use client";
import Link from "next/link";
import { useActionState } from "react";
import { signUpCustomer, signUpFreelancer } from "@/features/auth/actions";
import { FieldError, FormMessage, SubmitButton } from "@/components/ui/form-bits";
import { CountrySelect } from "@/components/ui/country-select";
import type { Country } from "@/lib/types";

export function SignUpForm({
  side, next, submitLabel, cityHint, countries,
}: { side: "customer" | "freelancer"; next?: string; submitLabel: string; cityHint: string; countries: Country[] }) {
  const [state, action] = useActionState(side === "customer" ? signUpCustomer : signUpFreelancer, null);

  if (state?.message) {
    return (
      <div className="note" role="status">
        <strong>Nearly done.</strong> {state.message}
      </div>
    );
  }

  return (
    <form action={action} noValidate>
      <FormMessage state={state} />
      {next ? <input type="hidden" name="next" value={next} /> : null}
      <div className="grid-2">
        <div className="field">
          <label htmlFor="first_name">First name</label>
          <input id="first_name" name="first_name" autoComplete="given-name" required />
          <FieldError state={state} name="first_name" />
        </div>
        <div className="field">
          <label htmlFor="last_name">Last name</label>
          <input id="last_name" name="last_name" autoComplete="family-name" required />
          <FieldError state={state} name="last_name" />
        </div>
      </div>
      <div className="grid-2">
        <div className="field">
          <label htmlFor="country_code">Country</label>
          <CountrySelect countries={countries} required />
          <FieldError state={state} name="country_code" />
        </div>
        <div className="field">
          <label htmlFor="city">City or region</label>
          <input id="city" name="city" required />
          <FieldError state={state} name="city" />
        </div>
      </div>
      <p className="hint small muted" style={{ marginTop: -8, marginBottom: 14 }}>{cityHint}</p>
      <div className="field">
        <label htmlFor="su-email">Email</label>
        <input id="su-email" name="email" type="email" autoComplete="email" required />
        <FieldError state={state} name="email" />
      </div>
      {side === "freelancer" ? (
        <div className="field">
          <label htmlFor="phone">Mobile / WhatsApp</label>
          <input id="phone" name="phone" type="tel" autoComplete="tel" placeholder="+34 600 000 000" />
          <p className="hint">Only shared with customers once you confirm a booking.</p>
        </div>
      ) : null}
      <div className="field">
        <label htmlFor="su-password">Password</label>
        <input id="su-password" name="password" type="password" autoComplete="new-password" minLength={8} required />
        <FieldError state={state} name="password" />
      </div>
      <div className="field">
        <label className="checkbox">
          <input type="checkbox" name="terms" />
          <span>
            I agree to the <Link href="/terms">Terms</Link>
            {side === "freelancer" ? <> and the <Link href="/terms#freelancers">freelancer agreement</Link></> : null}, and
            the <Link href="/privacy">Privacy policy</Link>.
          </span>
        </label>
        <FieldError state={state} name="terms" />
      </div>
      <SubmitButton className="btn btn-primary btn-block" pending="Creating your account…">{submitLabel}</SubmitButton>
    </form>
  );
}
