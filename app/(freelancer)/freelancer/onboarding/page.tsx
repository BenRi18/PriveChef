import Link from "next/link";
import { requireFreelancer } from "@/features/auth/session";
import { getVertical } from "@/features/verticals/queries";
import { myDocumentSlots, verificationProgress } from "@/features/verification/queries";
import { skipToStep } from "@/features/freelancers/actions";
import { ProfileForm } from "@/features/freelancers/components/profile-form";
import { LocationForm } from "@/features/freelancers/components/location-form";
import { ServiceForm } from "@/features/services/components/service-form";
import { currencyFor, getCountries } from "@/features/countries/queries";
import { DocumentUpload } from "@/features/verification/components/document-upload";
import { StatusBadge } from "@/components/ui/status-badge";

const TITLES = ["", "Tell customers who you are", "Where do you work?", "Your first price", "Get verified"];

export default async function Onboarding({ searchParams }: { searchParams: Promise<{ step?: string }> }) {
  const [{ profile, freelancer: f }, v, sp, countries] = await Promise.all([requireFreelancer(), getVertical(), searchParams, getCountries()]);
  const currency = await currencyFor(f.base_country ?? profile.country_code);
  const step = sp.step === "done" ? 5 : Math.min(Math.max(Number(sp.step) || f.onboarding_step || 1, 1), 4);

  if (step === 5) {
    return (
      <div className="card-lg" style={{ maxWidth: 620, textAlign: "center" }}>
        <div style={{ fontSize: 40 }} aria-hidden>✓</div>
        <h1 style={{ fontSize: 28, margin: "8px 0" }}>Application sent</h1>
        <p className="muted" style={{ marginBottom: 22 }}>We&apos;ll review your profile and documents within two working days and email you. Your profile stays hidden until then — and you&apos;ll also need a payout account before customers can book you.</p>
        <div className="row" style={{ justifyContent: "center" }}>
          <Link href="/freelancer" className="btn btn-primary">Go to dashboard</Link>
          <Link href="/freelancer/payouts" className="btn btn-quiet">Set up payouts</Link>
        </div>
      </div>
    );
  }

  const slots = step === 4 ? await myDocumentSlots(profile.id, f.vertical_id) : [];
  const docs = verificationProgress(slots);

  return (
    <div style={{ maxWidth: 640 }}>
      <div className="progress">{[1, 2, 3, 4].map((n) => <span key={n} className={n <= step ? "done" : ""} />)}</div>
      <p className="small" style={{ color: "var(--ocean)", fontWeight: 600 }}>Step {step} of 4</p>
      <h1 style={{ fontSize: 30, margin: "4px 0 6px" }}>{TITLES[step]}</h1>
      <p className="muted" style={{ marginBottom: 22 }}>
        {step === 1 && "This is the first thing customers see on your profile."}
        {step === 2 && "Your base, and how far you'll go for a booking."}
        {step === 3 && "Start with one signature offer. You can add more later."}
        {step === 4 && `Verified ${v.noun_plural} get the badge and appear in search. Documents are never shown to customers.`}
      </p>

      <div className="card-lg">
        {step === 1 && <ProfileForm f={f} onboarding noun={v.noun} />}
        {step === 2 && <LocationForm f={f} phone={profile.phone} onboarding countries={countries} />}
        {step === 3 && <ServiceForm onboarding priceUnit={v.price_unit} currency={currency} noun={v.noun} />}
        {step === 4 && (
          <>
            {slots.map((s) => (
              <div key={s.type.id} style={{ padding: "14px 0", borderTop: "1px solid var(--line)" }}>
                <div className="row-between">
                  <div><strong>{s.type.name}</strong>{!s.type.required ? <span className="small muted"> · optional</span> : null}<p className="small muted">{s.type.help_text}</p></div>
                  <StatusBadge status={s.state} />
                </div>
                {s.state === "rejected" && s.doc?.rejection_reason ? <p className="form-msg error" style={{ marginTop: 8 }}>{s.doc.rejection_reason}</p> : null}
                {s.state !== "approved" && s.state !== "pending" ? (
                  <DocumentUpload typeId={s.type.id} hasExpiry={s.type.has_expiry} allowLink={!s.type.has_expiry} replacing={!!s.doc} />
                ) : null}
              </div>
            ))}
            <form action={skipToStep.bind(null, 5)} style={{ marginTop: 18 }}>
              <button className="btn btn-primary btn-block" type="submit" disabled={docs.uploaded < docs.required}>
                {docs.uploaded < docs.required ? `Upload ${docs.required - docs.uploaded} more required document${docs.required - docs.uploaded > 1 ? "s" : ""}` : "Submit for review"}
              </button>
            </form>
          </>
        )}
      </div>

      <div className="row-between" style={{ marginTop: 14 }}>
        {step > 1 ? <Link href={`/freelancer/onboarding?step=${step - 1}`} className="small">← Back</Link> : <span />}
        {step === 3 ? <form action={skipToStep.bind(null, 4)}><button className="link-btn" type="submit">Skip for now</button></form> : null}
      </div>
    </div>
  );
}
