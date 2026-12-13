import Link from "next/link";
import { requireFreelancer } from "@/features/auth/session";
import { enableTestPayouts } from "@/features/payments/actions";
import { paymentsProvider } from "@/lib/env";
import { createClient } from "@/lib/supabase/server";
import { PAYOUT_COLUMNS } from "@/lib/db/columns";
import { PageHeading } from "@/components/layout/portal-shell";
import { StatusBadge } from "@/components/ui/status-badge";
import { EmptyState } from "@/components/ui/empty-state";
import { dateShort, money } from "@/lib/format";
import type { Payout } from "@/lib/types";

const KIND = { job: "Booking", travel: "Travel (paid early)", cancellation: "Late cancellation" };

export default async function Payouts({ searchParams }: { searchParams: Promise<{ done?: string }> }) {
  const [{ profile, freelancer: f }, sp] = await Promise.all([requireFreelancer(), searchParams]);
  const supabase = await createClient();
  const { data } = await supabase.from("payouts").select(PAYOUT_COLUMNS).eq("freelancer_id", profile.id).neq("status", "cancelled").order("created_at", { ascending: false });
  const payouts = (data ?? []) as Payout[];
  const { data: refs } = payouts.length
    ? await supabase.from("bookings").select("id,reference,event_date").in("id", payouts.map((p) => p.booking_id))
    : { data: [] as { id: string; reference: string; event_date: string }[] };
  const byId = new Map((refs ?? []).map((r) => [r.id, r]));
  const totals = new Map<string, number>();
  payouts.filter((p) => p.status === "done").forEach((p) => totals.set(p.currency, (totals.get(p.currency) ?? 0) + p.amount_cents));
  const provider = paymentsProvider();

  return (
    <>
      <PageHeading title="Payouts" lede="Where your earnings go, and what's been paid." />
      {sp.done === "connected" ? <p className="form-msg ok">Payout account connected.</p> : null}

      <div className="card" style={{ marginBottom: 20 }}>
        <div className="row-between">
          <div>
            <h3>Payout account</h3>
            <p className="small muted">{f.payouts_enabled ? "Verified. Payments for your bookings are sent here." : "You need one before customers can book you. Our payment provider checks your identity and bank details."}</p>
          </div>
          {f.payouts_enabled ? <span className="badge badge-ok">Verified</span>
            : provider === "test" ? (
              <form action={enableTestPayouts}><button className="btn btn-primary" type="submit">Connect payout account (test)</button></form>
            ) : <span className="badge badge-warn">Opening soon</span>}
        </div>
        {!f.payouts_enabled && provider === "off" ? (
          <p className="note" style={{ marginTop: 12 }}>Payout accounts open when payments go live. Finish the rest of your profile meanwhile — we&apos;ll email you.</p>
        ) : null}
      </div>

      {totals.size ? (
        <div className="stat-row">
          {[...totals].map(([cur, amt]) => <div className="stat" key={cur}><div className="v">{money(amt, cur)}</div><div className="k">Paid to you</div></div>)}
        </div>
      ) : null}

      {payouts.length ? (
        <div className="table-wrap">
          <table className="table">
            <thead><tr><th>Booking</th><th>For</th><th>Created</th><th className="num">Amount</th><th>Status</th></tr></thead>
            <tbody>
              {payouts.map((p) => (
                <tr key={p.id}>
                  <td><Link href={`/freelancer/bookings/${p.booking_id}`}>{byId.get(p.booking_id)?.reference ?? "Booking"}</Link><div className="small muted">{dateShort(byId.get(p.booking_id)?.event_date)}</div></td>
                  <td>{KIND[p.kind]}</td>
                  <td>{dateShort(p.created_at)}</td>
                  <td className="num">{money(p.amount_cents, p.currency)}</td>
                  <td><StatusBadge status={p.status} /></td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      ) : <EmptyState title="No payouts yet" body="Each booking is paid out shortly after it's done. Travel can be paid early once the customer has paid." />}
    </>
  );
}
