import Link from "next/link";
import { requireFreelancer } from "@/features/auth/session";
import { getVertical } from "@/features/verticals/queries";
import { listBookings } from "@/features/bookings/queries";
import { listMyServices } from "@/features/services/queries";
import { myDocumentSlots, verificationProgress } from "@/features/verification/queries";
import { countryNames } from "@/features/countries/queries";
import { BookingRow } from "@/features/bookings/components/booking-row";
import { PageHeading } from "@/components/layout/portal-shell";
import { EmptyState } from "@/components/ui/empty-state";
import { createClient } from "@/lib/supabase/server";

export default async function FreelancerDashboard() {
  const [{ profile, freelancer: f }, v] = await Promise.all([requireFreelancer(), getVertical()]);
  const supabase = await createClient();
  const [{ data: visible }, requests, upcoming, services, slots, names] = await Promise.all([
    supabase.rpc("freelancer_is_visible", { p_freelancer: profile.id }),
    listBookings({ as: "freelancer", userId: profile.id, verticalId: f.vertical_id, scope: "requests" }),
    listBookings({ as: "freelancer", userId: profile.id, verticalId: f.vertical_id, scope: "upcoming", limit: 10 }),
    listMyServices(profile.id),
    myDocumentSlots(profile.id, f.vertical_id),
    countryNames(),
  ]);
  const confirmed = upcoming.filter((b) => b.status === "confirmed");
  const waitingPay = upcoming.filter((b) => b.status === "accepted");
  const docs = verificationProgress(slots);
  const word = v.slug === "chefs" ? "menu" : "service";

  const checklist = [
    { done: !!f.headline && f.bio.length >= 40, label: "Write your profile", href: "/freelancer/onboarding?step=1" },
    { done: !!f.base_country && !!f.base_city, label: "Set where you work and how far you travel", href: "/freelancer/onboarding?step=2" },
    { done: services.length > 0, label: `Add at least one ${word} with a price`, href: "/freelancer/onboarding?step=3" },
    { done: docs.uploaded === docs.required, label: `Upload your documents (${docs.uploaded}/${docs.required})`, href: "/freelancer/verification" },
    { done: f.payouts_enabled, label: "Set up your payout account", href: "/freelancer/payouts" },
    { done: profile.status === "approved" && docs.approved === docs.required, label: "Approval by our team", href: null },
  ];

  return (
    <>
      <PageHeading
        title={`Hello, ${profile.first_name || "there"}`}
        lede={visible ? "You're live. New requests appear here first." : "Finish these steps to appear in search."}
        action={<Link href={`/profile/${profile.id}`} className="btn btn-quiet">View my public profile</Link>}
      />

      {!visible ? (
        <div className="card" style={{ marginBottom: 24 }}>
          <div className="progress">{checklist.map((c, i) => <span key={i} className={c.done ? "done" : ""} />)}</div>
          <h2 style={{ fontSize: 21, marginBottom: 12 }}>Get ready to take bookings</h2>
          <ol style={{ listStyle: "none", display: "grid", gap: 10 }}>
            {checklist.map((c) => (
              <li key={c.label} className="row-between" style={{ borderTop: "1px solid var(--sand-deep)", paddingTop: 10 }}>
                <span>{c.done ? "✓ " : "○ "}{c.label}</span>
                {c.done ? <span className="badge badge-ok">Done</span> : c.href ? <Link href={c.href} className="btn btn-primary btn-sm">Start</Link> : <span className="badge badge-warn">Waiting</span>}
              </li>
            ))}
          </ol>
          {docs.needsAction.some((s) => s.state === "rejected" || s.state === "expired") ? (
            <p className="note note-warn" style={{ marginTop: 14 }}><strong>A document needs attention.</strong> <Link href="/freelancer/verification">See what to fix</Link></p>
          ) : null}
        </div>
      ) : null}

      <div className="stat-row">
        <div className="stat"><div className="v">{requests.length}</div><div className="k">Requests to answer</div></div>
        <div className="stat"><div className="v">{waitingPay.length}</div><div className="k">Waiting for the customer to pay</div></div>
        <div className="stat"><div className="v">{confirmed.length}</div><div className="k">Confirmed, coming up</div></div>
        <div className="stat"><div className="v">{f.jobs_completed}</div><div className="k">Completed</div></div>
      </div>

      <div className="card-head"><h2 style={{ fontSize: 22 }}>Waiting for your reply</h2></div>
      {requests.length ? (
        <div className="list" style={{ marginBottom: 28 }}>
          {requests.map((b) => <BookingRow key={b.id} b={b} who={b.customer_name ?? "Customer"} place={names.get(b.country_code) ?? b.country_code} href={`/freelancer/bookings/${b.id}`} />)}
        </div>
      ) : <div style={{ marginBottom: 28 }}><EmptyState title="No new requests" body={`Requests appear here. You have ${v.respond_hours} hours to reply to each one.`} /></div>}

      <div className="card-head"><h2 style={{ fontSize: 22 }}>Coming up</h2><Link href="/freelancer/bookings?view=upcoming" className="small">All bookings</Link></div>
      {confirmed.length ? (
        <div className="list">{confirmed.map((b) => <BookingRow key={b.id} b={b} who={b.customer_name ?? "Customer"} place={names.get(b.country_code) ?? b.country_code} href={`/freelancer/bookings/${b.id}`} />)}</div>
      ) : <p className="muted">No confirmed bookings yet.</p>}
    </>
  );
}
