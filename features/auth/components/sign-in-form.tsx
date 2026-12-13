"use client";
import Link from "next/link";
import { useActionState } from "react";
import { signIn } from "@/features/auth/actions";
import { FieldError, FormMessage, SubmitButton } from "@/components/ui/form-bits";

export function SignInForm({ side, next, submitLabel }: { side: "customer" | "freelancer"; next?: string; submitLabel: string }) {
  const [state, action] = useActionState(signIn.bind(null, side), null);
  return (
    <form action={action} noValidate>
      <FormMessage state={state} />
      {next ? <input type="hidden" name="next" value={next} /> : null}
      <div className="field">
        <label htmlFor="email">Email</label>
        <input id="email" name="email" type="email" autoComplete="email" required />
        <FieldError state={state} name="email" />
      </div>
      <div className="field">
        <label htmlFor="password">Password</label>
        <input id="password" name="password" type="password" autoComplete="current-password" required />
        <FieldError state={state} name="password" />
      </div>
      <SubmitButton className="btn btn-primary btn-block" pending="Signing in…">{submitLabel}</SubmitButton>
      <p className="small muted" style={{ textAlign: "center", marginTop: 14 }}>
        <Link href="/forgot-password">Forgot your password?</Link>
      </p>
    </form>
  );
}
