import Link from "next/link";
import { requireFreelancer } from "@/features/auth/session";
import { listBookings } from "@/features/bookings/queries";
import { countryNames } from "@/features/countries/queries";
import { BookingRow } from "@/features/bookings/components/booking-row";
import { PageHeading } from "@/components/layout/portal-shell";
import { EmptyState } from "@/components/ui/empty-state";

const VIEWS = { requests: "Requests", upcoming: "Upcoming", past: "Past" } as const;

export default async function FreelancerBookings({ searchParams }: { searchParams: Promise<{ view?: string }> }) {
  const [{ profile, freelancer }, sp, names] = await Promise.all([requireFreelancer(), searchParams, countryNames()]);
  const view = (sp.view && sp.view in VIEWS ? sp.view : "requests") as keyof typeof VIEWS;
  const rows = await listBookings({ as: "freelancer", userId: profile.id, verticalId: freelancer.vertical_id, scope: view });
  return (
    <>
      <PageHeading title="Bookings" lede="Reply quickly — fast replies win more bookings." />
      <div className="tabs" style={{ maxWidth: 420 }}>
        {Object.entries(VIEWS).map(([k, label]) => (
          <Link key={k} href={`/freelancer/bookings?view=${k}`} aria-current={view === k ? "page" : undefined}>{label}</Link>
        ))}
      </div>
      {rows.length ? (
        <div className="list">{rows.map((b) => <BookingRow key={b.id} b={b} who={b.customer_name ?? "Customer"} place={names.get(b.country_code) ?? b.country_code} href={`/freelancer/bookings/${b.id}`} />)}</div>
      ) : <EmptyState title={view === "requests" ? "No requests waiting" : "Nothing here yet"} body="New requests appear here and on your dashboard." />}
    </>
  );
}
