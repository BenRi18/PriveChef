import Link from "next/link";
import { avatarUrl, initials, money, travelLabel } from "@/lib/format";
import type { FreelancerCard as Card } from "@/lib/types";

export function FreelancerCard({ f, priceUnit, countryName }: { f: Card; priceUnit: string; countryName: string }) {
  const photo = avatarUrl(f.photo_path);
  return (
    <Link className="f-card" href={`/profile/${f.id}`}>
      <div className="f-photo" style={photo ? { backgroundImage: `url(${photo})` } : undefined}>
        {!photo ? <span className="f-initials">{initials(f.display_name)}</span> : null}
        {f.travel_scope !== "local" ? <span className="badge badge-gold">{travelLabel(f.travel_scope)}</span> : null}
      </div>
      <div className="f-body">
        <div className="f-name">
          <h3>{f.display_name}</h3>
          {f.jobs_completed > 0
            ? <span className="small muted">{f.jobs_completed} booking{f.jobs_completed === 1 ? "" : "s"}</span>
            : <span className="badge badge-ocean">New</span>}
        </div>
        {f.headline ? <p className="f-headline">{f.headline}</p> : null}
        <p className="f-meta">{[f.base_city, countryName].filter(Boolean).join(", ")}</p>
        <div className="f-foot">
          <span>{f.from_price_cents ? <>From <strong>{money(f.from_price_cents, f.currency ?? "EUR")}</strong> {priceUnit}</> : "Prices on request"}</span>
          <span style={{ color: "var(--ocean)", fontWeight: 600 }}>View profile</span>
        </div>
      </div>
    </Link>
  );
}
