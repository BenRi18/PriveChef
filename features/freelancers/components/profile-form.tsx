"use client";
import { useActionState } from "react";
import { saveProfile } from "@/features/freelancers/actions";
import { FieldError, FormMessage, SubmitButton } from "@/components/ui/form-bits";
import type { Freelancer } from "@/lib/types";

export function ProfileForm({ f, onboarding, noun }: { f: Freelancer; onboarding?: boolean; noun: string }) {
  const [state, action] = useActionState(saveProfile, null);
  return (
    <form action={action} noValidate>
      <FormMessage state={state} />
      {onboarding ? <input type="hidden" name="onboarding" value="1" /> : null}
      <div className="field">
        <label htmlFor="headline">Your work, in one line</label>
        <input id="headline" name="headline" defaultValue={f.headline} placeholder={noun === "chef" ? "e.g. Modern Canarian tasting menus" : "e.g. Acoustic duo for weddings"} />
        <FieldError state={state} name="headline" />
      </div>
      <div className="field">
        <label htmlFor="bio">About you</label>
        <textarea id="bio" name="bio" defaultValue={f.bio} rows={6} placeholder="Where you trained, what you love doing, what a booking with you feels like." />
        <FieldError state={state} name="bio" />
      </div>
      <div className="grid-2">
        <div className="field">
          <label htmlFor="languages">Languages</label>
          <input id="languages" name="languages" defaultValue={f.languages.join(", ")} placeholder="English, Spanish" />
          <p className="hint">Separate with commas.</p>
        </div>
        <div className="field">
          <label htmlFor="years_experience">Years of experience</label>
          <input id="years_experience" name="years_experience" type="number" min={0} max={80} defaultValue={f.years_experience ?? ""} />
        </div>
      </div>
      <div className="field">
        <label htmlFor="photo">Profile photo {f.photo_path ? "(replace)" : ""}</label>
        <input id="photo" name="photo" type="file" accept="image/*" />
        <p className="hint">A clear, well-lit photo of you. Profiles with a good photo get far more requests.</p>
        <FieldError state={state} name="photo" />
      </div>
      <SubmitButton pending="Saving…">{onboarding ? "Save and continue" : "Save profile"}</SubmitButton>
    </form>
  );
}
