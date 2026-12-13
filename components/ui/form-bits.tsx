"use client";
import { useFormStatus } from "react-dom";
import type { ActionState } from "@/lib/types";

export function SubmitButton({
  children, pending, className = "btn btn-primary", ...rest
}: React.ButtonHTMLAttributes<HTMLButtonElement> & { pending?: string }) {
  const { pending: busy } = useFormStatus();
  return (
    <button type="submit" className={className} disabled={busy || rest.disabled} {...rest}>
      {busy && pending ? pending : children}
    </button>
  );
}

export function FormMessage({ state }: { state: ActionState }) {
  if (!state) return null;
  if (state.error) return <p className="form-msg error" role="alert">{state.error}</p>;
  if (state.message) return <p className="form-msg ok" role="status">{state.message}</p>;
  return null;
}

export function FieldError({ state, name }: { state: ActionState; name: string }) {
  const msg = state?.fieldErrors?.[name];
  return msg ? <p className="field-error">{msg}</p> : null;
}
