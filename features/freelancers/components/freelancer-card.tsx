import Link from "next/link";
import { avatarUrl, initials, money, travelLabel } from "@/lib/format";
import type { FreelancerCard as Card } from "@/lib/types";

/**
 * One freelancer, set like a dish on a printed menu:
 *   (photo)  Marco R. ·········································· from €65 per person
 *            Basque grill and long Sunday lunches
 *            Lisbon, Portugal   Travels internationally   14 bookings
 * Used inside <ul className="menu-list">.
 */
export function FreelancerCard({ f, priceUnit, countryName }: { f: Card; priceUnit: string; countryName: string }) {
  const photo = avatarUrl(f.photo_path);
  const where = [f.base_city, countryName].filter(Boolean).join(", ");
  return (
    <li>
      <Link className="menu-row" href={`/profile/${f.id}`}>
        <span className="menu-avatar" style={photo ? { backgroundImage: `url(${photo})` } : undefined} aria-hidden="true">
          {!photo ? initials(f.display_name) : null}
        </span>
        <span className="menu-main">
          <span className="menu-line">
            <span className="menu-name">{f.display_name}</span>
            <span className="menu-dots" aria-hidden="true" />
            <span className="menu-price">
              {f.from_price_cents ? <>from {money(f.from_price_cents, f.currency ?? "EUR")} <small>{priceUnit}</small></> : <small>prices on request</small>}
            </span>
          </span>
          {f.headline ? <span className="menu-desc">{f.headline}</span> : null}
          <span className="menu-meta">
            {where ? <span>{where}</span> : null}
            {f.travel_scope !== "local" ? <span className="menu-travel">{travelLabel(f.travel_scope)}</span> : null}
            <span>{f.jobs_completed > 0 ? `${f.jobs_completed} booking${f.jobs_completed === 1 ? "" : "s"}` : "New here"}</span>
          </span>
        </span>
      </Link>
    </li>
  );
}
