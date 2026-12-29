import Link from "next/link";
import { requireCustomer } from "@/features/auth/session";
import { getVertical } from "@/features/verticals/queries";
import { listBookings } from "@/features/bookings/queries";
import { countryNames } from "@/features/countries/queries";
import { BookingRow } from "@/features/bookings/components/booking-row";
import { PageHeading } from "@/components/layout/portal-shell";
import { EmptyState } from "@/components/ui/empty-state";
import { dateTime, aNoun } from "@/lib/format";

export default async function CustomerDashboard() {
  const [{ profile }, v, names] = await Promise.all([requireCustomer(), getVertical(), countryNames()]);
  const upcoming = await listBookings({ as: "customer", userId: profile.id, verticalId: v.id, scope: "upcoming", limit: 10 });
  const toPay = upcoming.filter((b) => b.status === "accepted");
  const waiting = upcoming.filter((b) => b.status === "requested");
  const row = (b: (typeof upcoming)[number]) => (
    <BookingRow key={b.id} b={b} who={b.freelancer_name ?? v.noun} place={names.get(b.country_code) ?? b.country_code} href={`/customer/bookings/${b.id}`} />
  );

  return (
    <>
      <PageHeading
        title={`Hello, ${profile.first_name || "there"}`}
        lede="Your bookings, and anything waiting on you."
        action={<Link href="/browse" className="btn btn-primary">Book {aNoun(v)}</Link>}
      />
      {toPay.map((b) => (
        <div key={b.id} className="note note-warn" style={{ marginBottom: 12 }}>
          <strong>{b.freelancer_name} has confirmed the price for {b.reference}.</strong> Pay by {dateTime(b.pay_by)} to secure the booking.{" "}
          <Link href={`/customer/bookings/${b.id}`}>Review and pay</Link>
        </div>
      ))}
      <div className="stat-row">
        <div className="stat"><div className="v">{waiting.length}</div><div className="k">Waiting for a reply</div></div>
        <div className="stat"><div className="v">{toPay.length}</div><div className="k">Ready to pay</div></div>
        <div className="stat"><div className="v">{upcoming.filter((b) => b.status === "confirmed").length}</div><div className="k">Confirmed</div></div>
      </div>
      <div className="card-head"><h2 style={{ fontSize: 22 }}>Coming up</h2><Link href="/customer/bookings" className="small">All bookings</Link></div>
      {upcoming.length ? <div className="list">{upcoming.map(row)}</div>
        : <EmptyState title="Nothing booked yet" body={`Find ${aNoun(v)} for your next dinner, party or trip. Requests are free.`} href="/browse" cta={`Browse ${v.noun_plural}`} />}
    </>
  );
}
