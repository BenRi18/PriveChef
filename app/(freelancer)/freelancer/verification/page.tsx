import { requireFreelancer } from "@/features/auth/session";
import { myDocumentSlots, verificationProgress } from "@/features/verification/queries";
import { DocumentUpload } from "@/features/verification/components/document-upload";
import { PageHeading } from "@/components/layout/portal-shell";
import { StatusBadge } from "@/components/ui/status-badge";
import { dateShort } from "@/lib/format";

export default async function Verification() {
  const { profile, freelancer: f } = await requireFreelancer();
  const slots = await myDocumentSlots(profile.id, f.vertical_id);
  const p = verificationProgress(slots);
  const soon = new Date(Date.now() + 30 * 864e5).toISOString().slice(0, 10);

  return (
    <>
      <PageHeading title="Verification" lede="Each document is tracked to its expiry date. If a required one lapses, your profile is hidden until you upload a new one." />
      <div className="stat-row">
        <div className="stat"><div className="v">{p.approved}/{p.required}</div><div className="k">Required documents approved</div></div>
        <div className="stat"><div className="v">{p.needsAction.length}</div><div className="k">Need your attention</div></div>
      </div>
      <div className="stack" style={{ maxWidth: 760 }}>
        {slots.map((s) => {
          const expiring = s.doc?.status === "approved" && s.doc.expires_on && s.doc.expires_on <= soon;
          return (
            <div className="card" key={s.type.id}>
              <div className="row-between">
                <div>
                  <h3>{s.type.name}{!s.type.required ? <span className="small muted" style={{ fontWeight: 400 }}> · optional</span> : null}</h3>
                  <p className="small muted">{s.type.help_text}</p>
                </div>
                <StatusBadge status={s.state} />
              </div>
              {s.doc ? (
                <p className="small" style={{ marginTop: 8 }}>
                  Uploaded {dateShort(s.doc.uploaded_at)}{s.doc.expires_on ? ` · expires ${dateShort(s.doc.expires_on)}` : ""}
                </p>
              ) : null}
              {s.state === "rejected" && s.doc?.rejection_reason ? <p className="form-msg error" style={{ marginTop: 10 }}>Not accepted: {s.doc.rejection_reason}</p> : null}
              {expiring ? <p className="note note-warn" style={{ marginTop: 10 }}><strong>Expires soon.</strong> Upload the renewed version to stay visible.</p> : null}
              {s.state !== "pending" ? (
                <DocumentUpload typeId={s.type.id} hasExpiry={s.type.has_expiry} allowLink={!s.type.has_expiry} replacing={!!s.doc} />
              ) : <p className="small muted" style={{ marginTop: 8 }}>With our team for review.</p>}
            </div>
          );
        })}
      </div>
    </>
  );
}
