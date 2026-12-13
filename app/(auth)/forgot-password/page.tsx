"use client";
import Link from "next/link";
import { useActionState } from "react";
import { requestPasswordReset } from "@/features/auth/actions";
import { FieldError, FormMessage, SubmitButton } from "@/components/ui/form-bits";

export default function ForgotPassword() {
  const [state, action] = useActionState(requestPasswordReset, null);
  return (
    <div className="card-lg">
      <Link href="/login" className="back-link">← Back to sign in</Link>
      <h1 style={{ fontSize: 28, marginBottom: 6 }}>Reset your password</h1>
      <p className="muted" style={{ marginBottom: 22 }}>We&apos;ll email you a link to choose a new one.</p>
      <form action={action} noValidate>
        <FormMessage state={state} />
        <div className="field">
          <label htmlFor="email">Email</label>
          <input id="email" name="email" type="email" autoComplete="email" required />
          <FieldError state={state} name="email" />
        </div>
        <SubmitButton className="btn btn-primary btn-block" pending="Sending…">Send reset link</SubmitButton>
      </form>
    </div>
  );
}
