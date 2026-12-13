import Link from "next/link";
import { requireCustomer } from "@/features/auth/session";
import { createClient } from "@/lib/supabase/server";
import { PAYMENT_COLUMNS, REFUND_COLUMNS } from "@/lib/db/columns";
import { PageHeading } from "@/components/layout/portal-shell";
import { StatusBadge } from "@/components/ui/status-badge";
import { EmptyState } from "@/components/ui/empty-state";
import { dateShort, money } from "@/lib/format";
import type { Payment, Refund } from "@/lib/types";

export default async function Payments() {
  await requireCustomer();
  const supabase = await createClient();
  const [{ data: p }, { data: r }] = await Promise.all([
    supabase.from("payments").select(PAYMENT_COLUMNS).neq("status", "pending").order("created_at", { ascending: false }),
    supabase.from("refunds").select(REFUND_COLUMNS).order("created_at", { ascending: false }),
  ]);
  const rows = [
    ...((p ?? []) as Payment[]).map((x) => ({ id: x.id, booking: x.booking_id, kind: "Payment", amount: x.amount_cents, currency: x.currency, status: x.status as string, at: x.created_at })),
    ...((r ?? []) as Refund[]).map((x) => ({ id: x.id, booking: x.booking_id, kind: "Refund", amount: x.amount_cents, currency: x.currency, status: x.status as string, at: x.created_at })),
  ].sort((a, b) => b.at.localeCompare(a.at));
  const { data: refs } = rows.length
    ? await supabase.from("bookings").select("id,reference,freelancer_name").in("id", [...new Set(rows.map((x) => x.booking))])
    : { data: [] as { id: string; reference: string; freelancer_name: string | null }[] };
  const byId = new Map((refs ?? []).map((x) => [x.id, x]));

  return (
    <>
      <PageHeading title="Payments" lede="What you've paid and any refunds. Payments are held safely until your booking has happened." />
      {rows.length ? (
        <div className="table-wrap">
          <table className="table">
            <thead><tr><th>Date</th><th>Booking</th><th></th><th className="num">Amount</th><th>Status</th></tr></thead>
            <tbody>
              {rows.map((x) => (
                <tr key={x.id}>
                  <td>{dateShort(x.at)}</td>
                  <td><Link href={`/customer/bookings/${x.booking}`}>{byId.get(x.booking)?.reference ?? "Booking"}</Link><div className="small muted">{byId.get(x.booking)?.freelancer_name}</div></td>
                  <td>{x.kind}</td>
                  <td className="num">{x.kind === "Refund" ? "+ " : ""}{money(x.amount, x.currency)}</td>
                  <td><StatusBadge status={x.status} /></td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      ) : <EmptyState title="No payments yet" body="You only pay once a freelancer has confirmed the price of your booking." />}
    </>
  );
}
