import Link from "next/link";
import { requireCustomer } from "@/features/auth/session";
import { getVertical } from "@/features/verticals/queries";
import { listBookings } from "@/features/bookings/queries";
import { countryNames } from "@/features/countries/queries";
import { BookingRow } from "@/features/bookings/components/booking-row";
import { PageHeading } from "@/components/layout/portal-shell";
import { EmptyState } from "@/components/ui/empty-state";
import { aNoun } from "@/lib/format";

export default async function CustomerBookings({ searchParams }: { searchParams: Promise<{ view?: string }> }) {
  const [{ profile }, v, sp, names] = await Promise.all([requireCustomer(), getVertical(), searchParams, countryNames()]);
  const view = sp.view === "past" ? "past" : "upcoming";
  const rows = await listBookings({ as: "customer", userId: profile.id, verticalId: v.id, scope: view });
  return (
    <>
      <PageHeading title="Bookings" lede="Requests, confirmed bookings and your history." />
      <div className="tabs" style={{ maxWidth: 320 }}>
        <Link href="/customer/bookings" aria-current={view === "upcoming" ? "page" : undefined}>Upcoming</Link>
        <Link href="/customer/bookings?view=past" aria-current={view === "past" ? "page" : undefined}>Past</Link>
      </div>
      {rows.length ? (
        <div className="list">{rows.map((b) => <BookingRow key={b.id} b={b} who={b.freelancer_name ?? v.noun} place={names.get(b.country_code) ?? b.country_code} href={`/customer/bookings/${b.id}`} />)}</div>
      ) : view === "upcoming" ? (
        <EmptyState title="No upcoming bookings" body="When you send a request it shows here straight away." href="/browse" cta={`Find ${aNoun(v)}`} />
      ) : <EmptyState title="No past bookings yet" body="Completed, cancelled and expired bookings appear here." />}
    </>
  );
}
