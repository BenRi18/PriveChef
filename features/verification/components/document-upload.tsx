"use client";
import { useActionState } from "react";
import { uploadDocument } from "@/features/verification/actions";
import { FormMessage, SubmitButton } from "@/components/ui/form-bits";

export function DocumentUpload({
  typeId, hasExpiry, allowLink, replacing,
}: { typeId: string; hasExpiry: boolean; allowLink: boolean; replacing: boolean }) {
  const [state, action] = useActionState(uploadDocument.bind(null, typeId), null);
  const today = new Date().toISOString().slice(0, 10);
  return (
    <form action={action} style={{ marginTop: 12 }} noValidate>
      <FormMessage state={state} />
      <div className={hasExpiry ? "grid-2" : undefined}>
        <div className="field">
          <label htmlFor={`f-${typeId}`}>{replacing ? "Upload a new version" : "File (PDF or photo)"}</label>
          <input id={`f-${typeId}`} name="file" type="file" accept=".pdf,image/*" />
        </div>
        {hasExpiry ? (
          <div className="field">
            <label htmlFor={`e-${typeId}`}>Expiry date</label>
            <input id={`e-${typeId}`} name="expires_on" type="date" min={today} required />
          </div>
        ) : null}
      </div>
      {allowLink ? (
        <div className="field">
          <label htmlFor={`l-${typeId}`}>…or paste a link</label>
          <input id={`l-${typeId}`} name="link" type="url" placeholder="https://" />
        </div>
      ) : null}
      <SubmitButton className="btn btn-quiet btn-sm" pending="Uploading…">{replacing ? "Replace document" : "Upload"}</SubmitButton>
    </form>
  );
}
