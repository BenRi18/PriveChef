import Link from "next/link";
import { requireFreelancer } from "@/features/auth/session";
import { enableTestPayouts } from "@/features/payments/actions";
import { paymentsProvider } from "@/lib/env";
import { canReceivePayouts, getPayoutAccountId, syncConnectedAccount } from "@/features/payments/stripe";
import { stripeErrorMessage } from "@/lib/stripe";
import { createClient } from "@/lib/supabase/server";
import { PAYOUT_COLUMNS } from "@/lib/db/columns";
import { PageHeading } from "@/components/layout/portal-shell";
import { StatusBadge } from "@/components/ui/status-badge";
import { EmptyState } from "@/components/ui/empty-state";
import { dateShort, money } from "@/lib/format";
import type { Payout } from "@/lib/types";

const KIND = { job: "Booking", travel: "Travel (paid early)", cancellation: "Late cancellation" };

export default async function Payouts({ searchParams }: { searchParams: Promise<{ done?: string; stripe?: string; error?: string }> }) {
  const [{ profile, freelancer }, sp] = await Promise.all([requireFreelancer(), searchParams]);
  let f = freelancer;
  const provider = paymentsProvider();

  // Stripe: is there an account, and (when they've just come back from Stripe) what does Stripe say now?
  let account: string | null = null;
  let stillDue: string[] = [];
  if (provider === "stripe") {
    account = await getPayoutAccountId(profile.id);
    if (account && (sp.stripe === "return" || !f.payouts_enabled)) {
      try {
        const s = await syncConnectedAccount(account);
        f = { ...f, payouts_enabled: s.enabled };
        stillDue = s.due;
      } catch (e) {
        console.error("[stripe] sync", profile.id, stripeErrorMessage(e));
      }
    }
  }
  const country = f.base_country ?? profile.country_code;
  const supabase = await createClient();
  const { data } = await supabase.from("payouts").select(PAYOUT_COLUMNS).eq("freelancer_id", profile.id).neq("status", "cancelled").order("created_at", { ascending: false });
  const payouts = (data ?? []) as Payout[];
  const { data: refs } = payouts.length
    ? await supabase.from("bookings").select("id,reference,event_date").in("id", payouts.map((p) => p.booking_id))
    : { data: [] as { id: string; reference: string; event_date: string }[] };
  const byId = new Map((refs ?? []).map((r) => [r.id, r]));
  const totals = new Map<string, number>();
  payouts.filter((p) => p.status === "done").forEach((p) => totals.set(p.currency, (totals.get(p.currency) ?? 0) + p.amount_cents));

  return (
    <>
      <PageHeading title="Payouts" lede="Where your earnings go, and what's been paid." />
      {sp.done === "connected" ? <p className="form-msg ok">Payout account connected.</p> : null}

      {sp.error === "stripe" ? <p className="form-msg error">Stripe couldn&apos;t be reached just now. Please try again in a minute.</p> : null}
      <div className="card" style={{ marginBottom: 20 }}>
        <div className="row-between">
          <div>
            <h3>Payout account</h3>
            <p className="small muted">
              {f.payouts_enabled
                ? "Verified. Payments for your bookings are sent here."
                : "You need one before customers can book you. Our payment provider, Stripe, checks your identity and bank details."}
            </p>
          </div>
          {f.payouts_enabled ? (
            provider === "stripe" && account
              ? <a className="btn btn-quiet" href="/freelancer/payouts/dashboard">Bank details &amp; payouts</a>
              : <span className="badge badge-ok">Verified</span>
          ) : provider === "test" ? (
            <form action={enableTestPayouts}><button className="btn btn-primary" type="submit">Connect payout account (test)</button></form>
          ) : provider === "stripe" && canReceivePayouts(country) ? (
            <a className="btn btn-primary" href="/freelancer/payouts/connect">{account ? "Continue setup with Stripe" : "Set up payouts with Stripe"}</a>
          ) : <span className="badge badge-warn">Opening soon</span>}
        </div>
        {!f.payouts_enabled && provider === "off" ? (
          <p className="note" style={{ marginTop: 12 }}>Payout accounts open when payments go live. Finish the rest of your profile meanwhile — we&apos;ll email you.</p>
        ) : null}
        {!f.payouts_enabled && provider === "stripe" && !canReceivePayouts(country) ? (
          <p className="note" style={{ marginTop: 12 }}>Payouts aren&apos;t available in your country yet. They work for freelancers based in the UK, the EU and EEA, Switzerland, the US and Canada. We&apos;ll email you when that changes.</p>
        ) : null}
        {!f.payouts_enabled && provider === "stripe" && account && (sp.stripe === "return" || stillDue.length) ? (
          <p className="note" style={{ marginTop: 12 }}>
            {stillDue.length
              ? "Stripe still needs a few details from you. Continue setup to finish."
              : "Thanks — Stripe is checking your details. This usually takes a few minutes; refresh this page to see the result."}
          </p>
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
