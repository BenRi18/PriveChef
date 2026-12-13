"use client";
import { useActionState } from "react";
import { updatePassword } from "@/features/auth/actions";
import { FieldError, FormMessage, SubmitButton } from "@/components/ui/form-bits";

export default function ResetPassword() {
  const [state, action] = useActionState(updatePassword, null);
  return (
    <div className="card-lg">
      <h1 style={{ fontSize: 28, marginBottom: 22 }}>Choose a new password</h1>
      <form action={action} noValidate>
        <FormMessage state={state} />
        <div className="field">
          <label htmlFor="password">New password</label>
          <input id="password" name="password" type="password" autoComplete="new-password" minLength={8} required />
          <FieldError state={state} name="password" />
        </div>
        <div className="field">
          <label htmlFor="confirm">Confirm password</label>
          <input id="confirm" name="confirm" type="password" autoComplete="new-password" required />
          <FieldError state={state} name="confirm" />
        </div>
        <SubmitButton className="btn btn-primary btn-block" pending="Saving…">Save password</SubmitButton>
      </form>
    </div>
  );
}
