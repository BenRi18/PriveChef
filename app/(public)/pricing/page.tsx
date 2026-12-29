import Link from "next/link";
import type { Metadata } from "next";
import { getFeeRate, getVertical } from "@/features/verticals/queries";
import { capitalise, money, aNoun } from "@/lib/format";

export const metadata: Metadata = { title: "Pricing" };

export default async function Pricing() {
  const v = await getVertical();
  const r = await getFeeRate(v.id);
  const feePct = (r?.customer_fee_bps ?? 0) / 100, comPct = (r?.commission_bps ?? 0) / 100;
  const ex = 30000, fee = Math.round(ex * feePct / 100), com = Math.round(ex * comPct / 100);

  return (
    <div className="wrap" style={{ padding: "56px 24px 40px", maxWidth: 900 }}>
      <h1>Simple, protected pricing</h1>
      <p className="lede" style={{ marginTop: 12 }}>You see the full price before you pay, and your money is held until the booking has happened.</p>

      <div className="grid-2" style={{ gap: 20, marginTop: 28 }}>
        <div className="card-lg">
          <h2 style={{ fontSize: 22 }}>For customers</h2>
          <p className="serif" style={{ fontSize: 40, margin: "10px 0 2px" }}>{feePct}%</p>
          <p className="muted small">booking fee on the {v.noun}&apos;s price</p>
          <ul style={{ margin: "18px 0 0 18px", display: "grid", gap: 8 }}>
            <li>Free to ask — nothing is charged until the {v.noun} confirms the price</li>
            <li>Payment held until {v.release_hours} hours after your booking</li>
            <li>Full refund if your {v.noun} doesn&apos;t turn up</li>
            <li>Cancel {v.full_refund_days}+ days before for a full refund; {v.partial_refund_pct}% of the {v.noun}&apos;s price back up to {v.no_refund_hours} hours before</li>
            <li>Bookings more than {v.charge_window_days} days away: your card is saved and charged {v.charge_window_days} days before</li>
          </ul>
          <Link href="/browse" className="btn btn-primary" style={{ marginTop: 22 }}>Find {aNoun(v)}</Link>
        </div>
        <div className="card-lg">
          <h2 style={{ fontSize: 22 }}>For {v.noun_plural}</h2>
          <p className="serif" style={{ fontSize: 40, margin: "10px 0 2px" }}>{comPct}%</p>
          <p className="muted small">commission on your price — travel is never charged</p>
          <ul style={{ margin: "18px 0 0 18px", display: "grid", gap: 8 }}>
            <li>Free to join; set your own prices</li>
            <li>Every booking is paid up front, so no chasing money</li>
            <li>Paid {v.release_hours} hours after each job</li>
            <li>Flying in? Get your travel paid early once the customer has paid</li>
            <li>Paid for late cancellations too</li>
          </ul>
          <Link href="/login/freelancer?tab=signup" className="btn btn-ghost" style={{ marginTop: 22 }}>Apply as {aNoun(v)}</Link>
        </div>
      </div>

      <div className="card" style={{ marginTop: 20 }}>
        <h3 style={{ marginBottom: 10 }}>Example: a {money(ex, "EUR")} booking</h3>
        <div className="lines">
          <div className="line"><span>{capitalise(v.noun)}&apos;s price</span><span>{money(ex, "EUR")}</span></div>
          <div className="line"><span>Booking fee ({feePct}%)</span><span>{money(fee, "EUR")}</span></div>
          <div className="line total"><span>Customer pays</span><span>{money(ex + fee, "EUR")}</span></div>
          <div className="line"><span>Commission ({comPct}%)</span><span>− {money(com, "EUR")}</span></div>
          <div className="line total"><span>{capitalise(v.noun)} receives</span><span>{money(ex - com, "EUR")}</span></div>
        </div>
      </div>
    </div>
  );
}
