import Link from "next/link";
import { notFound } from "next/navigation";
import type { Metadata } from "next";
import { getVertical } from "@/features/verticals/queries";
import { getPublicFreelancer, getPublicServices } from "@/features/freelancers/queries";
import { countryName } from "@/features/countries/queries";
import { avatarUrl, initials, money, travelLabel } from "@/lib/format";
import { ensureOnThisSite } from "@/features/verticals/guards";

type Props = { params: Promise<{ id: string }> };
const UUID = /^[0-9a-f-]{36}$/;

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const { id } = await params;
  const f = UUID.test(id) ? await getPublicFreelancer(id) : null;
  return { title: f ? `${f.display_name} — ${f.headline}` : "Profile" };
}

export default async function ProfilePage({ params }: Props) {
  const { id } = await params;
  if (!UUID.test(id)) notFound();
  const [v, f] = await Promise.all([getVertical(), getPublicFreelancer(id)]);
  if (!f) notFound();
  await ensureOnThisSite({ slug: f.vertical_slug }, `/profile/${id}`);
  const [services, country] = await Promise.all([getPublicServices(id), countryName(f.base_country)]);
  const photo = avatarUrl(f.photo_path);
  const first = f.display_name.split(" ")[0];
  const bookHref = `/customer/book/${id}`;
  const from = services.length ? services.reduce((a, s) => (s.price_cents < a.price_cents ? s : a)) : null;

  return (
    <div className="wrap">
      <p className="crumbs"><Link href="/">Home</Link> / <Link href="/browse">{v.noun_plural.charAt(0).toUpperCase() + v.noun_plural.slice(1)}</Link> / {f.display_name}</p>

      {!f.is_visible ? (
        <p className="note note-warn" style={{ marginTop: 16 }}>
          <strong>Preview.</strong> This profile isn&apos;t public yet. It appears in search once the account, documents and payout account are approved.
        </p>
      ) : null}

      <div className="profile-hero">
        <div className="avatar-lg" style={photo ? { backgroundImage: `url(${photo})` } : undefined}>{!photo ? initials(f.display_name) : null}</div>
        <div>
          <h1>{f.display_name}</h1>
          <p className="muted" style={{ fontSize: 16, margin: "2px 0 10px" }}>
            {f.headline}{f.base_city ? ` · based in ${f.base_city}, ${country}` : ""}
          </p>
          <div className="row">
            <span className="badge badge-ocean">✓ Verified</span>
            {f.travel_scope !== "local" ? <span className="badge badge-gold">{travelLabel(f.travel_scope)}</span> : null}
            {f.jobs_completed > 0 ? <span className="badge">{f.jobs_completed} bookings completed</span> : null}
            {f.languages.length ? <span className="badge">{f.languages.join(", ")}</span> : null}
          </div>
        </div>
      </div>

      <div className="profile-layout">
        <div>
          <section className="profile-section">
            <h2>About {first}</h2>
            <p style={{ maxWidth: "64ch", whiteSpace: "pre-line" }}>{f.bio || "No bio yet."}</p>
            {f.years_experience ? <p className="muted small" style={{ marginTop: 10 }}>{f.years_experience} years&apos; experience</p> : null}
          </section>

          <section className="profile-section">
            <h2>{v.slug === "chefs" ? "Menus" : "Services"}</h2>
            {services.length === 0 ? <p className="muted">Prices on request — send a request to discuss.</p> : services.map((s) => (
              <div className="menu" key={s.id}>
                <div className="row-between">
                  <h3 className="serif" style={{ fontSize: 18, fontWeight: 500 }}>{s.title}</h3>
                  <p><strong className="serif" style={{ fontSize: 18 }}>{money(s.price_cents, s.currency)}</strong> <span className="small muted">{s.price_unit}{s.min_quantity > 1 ? ` · min ${s.min_quantity}` : ""}</span></p>
                </div>
                {s.description ? <p className="muted" style={{ marginTop: 6, whiteSpace: "pre-line" }}>{s.description}</p> : null}
                {f.is_visible ? <Link href={`${bookHref}?service=${s.id}`} className="small" style={{ display: "inline-block", marginTop: 10, fontWeight: 600 }}>Request this</Link> : null}
              </div>
            ))}
          </section>
        </div>

        <aside className="card-lg book-card">
          {from ? (
            <p><strong className="serif" style={{ fontSize: 28 }}>{money(from.price_cents, from.currency)}</strong> <span className="muted">from, {from.price_unit}</span></p>
          ) : <p className="serif" style={{ fontSize: 22 }}>Prices on request</p>}
          <p className="small muted" style={{ margin: "4px 0 18px" }}>Free to ask. You only pay once {first} confirms the full price.</p>
          {f.is_visible ? <Link href={bookHref} className="btn btn-primary btn-block">Request a booking</Link>
            : <span className="btn btn-quiet btn-block" aria-disabled="true">Not taking bookings yet</span>}
          <ul className="small muted" style={{ marginTop: 18, paddingLeft: 18, display: "grid", gap: 6 }}>
            <li>Payment held until {v.release_hours} hours after your booking</li>
            <li>Full refund if {first} doesn&apos;t turn up</li>
            <li>Free cancellation up to {v.full_refund_days} days before</li>
            {f.travel_scope !== "local" ? <li>Travels {f.travel_scope === "international" ? "internationally" : `anywhere in ${country}`}; any travel cost is added before you pay</li> : null}
          </ul>
        </aside>
      </div>

      {f.is_visible ? (
        <div className="mobile-cta">
          <span>{from ? <>From <strong>{money(from.price_cents, from.currency)}</strong></> : "Prices on request"}</span>
          <Link href={bookHref} className="btn btn-primary">Request a booking</Link>
        </div>
      ) : null}
    </div>
  );
}
