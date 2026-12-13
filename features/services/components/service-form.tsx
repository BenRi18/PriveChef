"use client";
import { useActionState } from "react";
import { createService, updateService } from "@/features/services/actions";
import { FieldError, FormMessage, SubmitButton } from "@/components/ui/form-bits";
import type { Service } from "@/lib/types";

/** New service, or edit an existing one when `service` is given. */
export function ServiceForm({
  onboarding, priceUnit, currency, noun, service,
}: { onboarding?: boolean; priceUnit: string; currency: string; noun: string; service?: Service }) {
  const [state, action] = useActionState(service ? updateService.bind(null, service.id) : createService, null);
  const k = service?.id ?? "new";
  return (
    <form action={action} noValidate>
      <FormMessage state={state} />
      {onboarding ? <input type="hidden" name="onboarding" value="1" /> : null}
      <div className="field">
        <label htmlFor={`title-${k}`}>Name</label>
        <input id={`title-${k}`} name="title" defaultValue={service?.title} placeholder={noun === "chef" ? "e.g. Atlantic tasting menu" : "e.g. Two-hour live set"} required />
        <FieldError state={state} name="title" />
      </div>
      <div className="field">
        <label htmlFor={`desc-${k}`}>What&apos;s included</label>
        <textarea id={`desc-${k}`} name="description" defaultValue={service?.description} placeholder="List the courses, songs, hours or deliverables. Detail wins bookings." />
      </div>
      <div className="grid-2">
        <div className="field">
          <label htmlFor={`price-${k}`}>Price ({service?.currency ?? currency})</label>
          <input id={`price-${k}`} name="price" inputMode="decimal" defaultValue={service ? (service.price_cents / 100).toString() : ""} placeholder="85" required />
          <FieldError state={state} name="price" />
        </div>
        <div className="field">
          <label htmlFor={`unit-${k}`}>Charged</label>
          <select id={`unit-${k}`} name="price_unit" defaultValue={service?.price_unit ?? priceUnit}>
            {Array.from(new Set([service?.price_unit ?? priceUnit, "per person", "per event", "per hour", "per session"])).map((u) => (
              <option key={u} value={u}>{u}</option>
            ))}
          </select>
        </div>
      </div>
      <div className="field">
        <label htmlFor={`min-${k}`}>Minimum (guests or hours)</label>
        <input id={`min-${k}`} name="min_quantity" type="number" min={1} defaultValue={service?.min_quantity ?? 2} />
        <FieldError state={state} name="min_quantity" />
      </div>
      <SubmitButton className={service ? "btn btn-quiet" : "btn btn-primary btn-block"} pending="Saving…">
        {onboarding ? "Save and continue" : service ? "Save changes" : "Add"}
      </SubmitButton>
    </form>
  );
}
