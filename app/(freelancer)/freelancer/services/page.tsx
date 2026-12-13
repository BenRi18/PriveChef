import { requireFreelancer } from "@/features/auth/session";
import { getVertical } from "@/features/verticals/queries";
import { listMyServices } from "@/features/services/queries";
import { setServiceActive } from "@/features/services/actions";
import { currencyFor } from "@/features/countries/queries";
import { ServiceForm } from "@/features/services/components/service-form";
import { PageHeading } from "@/components/layout/portal-shell";
import { money } from "@/lib/format";

export default async function Services() {
  const [{ profile, freelancer: f }, v] = await Promise.all([requireFreelancer(), getVertical()]);
  const [services, currency] = await Promise.all([listMyServices(profile.id), currencyFor(f.base_country ?? profile.country_code)]);
  const word = v.slug === "chefs" ? "menu" : "service";

  return (
    <>
      <PageHeading title={v.slug === "chefs" ? "Menus and prices" : "Services and prices"} lede={`Changes show on your profile straight away. Bookings you've already accepted keep the price they were agreed at.`} />
      <div className="profile-layout" style={{ gridTemplateColumns: "1fr 360px", gap: 28 }}>
        <div className="stack">
          {services.length === 0 ? <div className="empty"><h3>No {word}s yet</h3><p>Add your first {word} to start getting requests.</p></div> : null}
          {services.map((s) => (
            <details className="card" key={s.id} style={s.active ? undefined : { opacity: 0.75 }}>
              <summary style={{ cursor: "pointer", listStyle: "none" }}>
                <div className="row-between">
                  <h3 className="serif" style={{ fontSize: 19, fontWeight: 500 }}>{s.title}{s.active ? "" : " (hidden)"}</h3>
                  <p><strong className="serif" style={{ fontSize: 19 }}>{money(s.price_cents, s.currency)}</strong> <span className="small muted">{s.price_unit}{s.min_quantity > 1 ? ` · min ${s.min_quantity}` : ""}</span></p>
                </div>
                {s.description ? <p className="muted small" style={{ marginTop: 6, whiteSpace: "pre-line" }}>{s.description}</p> : null}
                <p className="small" style={{ color: "var(--ocean)", marginTop: 8, fontWeight: 600 }}>Edit</p>
              </summary>
              <div style={{ marginTop: 14, borderTop: "1px solid var(--sand-deep)", paddingTop: 14 }}>
                <ServiceForm service={s} priceUnit={v.price_unit} currency={s.currency} noun={v.noun} />
                <form action={setServiceActive.bind(null, s.id, !s.active)} style={{ marginTop: 10 }}>
                  <button className="link-btn" type="submit">{s.active ? "Hide from my profile" : "Show on my profile"}</button>
                </form>
              </div>
            </details>
          ))}
        </div>
        <div className="card">
          <h3 style={{ marginBottom: 14 }}>Add a {word}</h3>
          <ServiceForm priceUnit={v.price_unit} currency={currency} noun={v.noun} />
        </div>
      </div>
    </>
  );
}
