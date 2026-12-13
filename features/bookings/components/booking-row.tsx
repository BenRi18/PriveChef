import Link from "next/link";
import { StatusBadge } from "@/components/ui/status-badge";
import { dateLong, money, time } from "@/lib/format";
import type { Booking } from "@/lib/types";

export function BookingRow({ b, href, who, place }: { b: Booking; href: string; who: string; place: string }) {
  return (
    <Link href={href} className="list-item">
      <div>
        <p className="title">{who}{b.service_title ? ` · ${b.service_title}` : ""}</p>
        <p className="sub">
          {dateLong(b.event_date)}{b.start_time ? ` at ${time(b.start_time)}` : ""} · {b.city}, {place} · {b.reference}
          {b.total_cents ? ` · ${money(b.total_cents, b.currency)}` : ""}
        </p>
      </div>
      <StatusBadge status={b.status} />
    </Link>
  );
}
