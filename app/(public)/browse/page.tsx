import type { Metadata } from "next";
import { getVertical } from "@/features/verticals/queries";
import { searchFreelancers } from "@/features/freelancers/queries";
import { FreelancerCard } from "@/features/freelancers/components/freelancer-card";
import { countryNames, getCountries } from "@/features/countries/queries";
import { CountrySelect } from "@/components/ui/country-select";
import { EmptyState } from "@/components/ui/empty-state";
import { capitalise } from "@/lib/format";

type SP = Promise<{ country?: string; city?: string }>;

export async function generateMetadata({ searchParams }: { searchParams: SP }): Promise<Metadata> {
  const [v, sp, names] = await Promise.all([getVertical(), searchParams, countryNames()]);
  const where = sp.city || names.get((sp.country ?? "").toUpperCase());
  return { title: where ? `Private ${v.noun_plural} in ${where}` : `Browse ${v.noun_plural}` };
}

export default async function Browse({ searchParams }: { searchParams: SP }) {
  const [v, sp, countries, names] = await Promise.all([getVertical(), searchParams, getCountries(), countryNames()]);
  const country = /^[A-Za-z]{2}$/.test(sp.country ?? "") ? sp.country!.toUpperCase() : undefined;
  const city = sp.city?.trim() || undefined;
  const results = await searchFreelancers(v.slug, { country, city });
  const local = results.filter((r) => r.match_group !== "travels");
  const travels = results.filter((r) => r.match_group === "travels");
  const countryLabel = country ? names.get(country) ?? country : undefined;
  const place = city ? `${city}${countryLabel ? `, ${countryLabel}` : ""}` : countryLabel;
  const card = (f: (typeof results)[number]) => (
    <FreelancerCard key={f.id} f={f} priceUnit={v.price_unit} countryName={names.get(f.base_country ?? "") ?? ""} />
  );

  return (
    <>
      <div className="search-bar">
        <div className="wrap">
          <form method="get">
            <div className="field"><label htmlFor="country">Country</label><CountrySelect countries={countries} name="country" id="country" allowAny defaultValue={country} /></div>
            <div className="field"><label htmlFor="city">City or region</label><input id="city" name="city" defaultValue={city} placeholder="Any" /></div>
            <button className="btn btn-primary" type="submit">Search</button>
          </form>
        </div>
      </div>

      <div className="wrap" style={{ padding: "32px 24px 64px" }}>
        <h1 style={{ fontSize: 32 }}>{place ? `Private ${v.noun_plural} in ${place}` : `All ${v.noun_plural}`}</h1>
        <p className="muted" style={{ marginBottom: 26 }}>
          {results.length} {results.length === 1 ? v.noun : v.noun_plural}
          {country ? ` · ${local.length} based there, ${travels.length} willing to travel` : ""}
        </p>

        {results.length === 0 ? (
          <EmptyState
            title={`No ${v.noun_plural} here yet`}
            body={`We're growing place by place. Try a wider search, or clear the city to see ${v.noun_plural} who'll travel to ${countryLabel ?? "you"}.`}
            href="/browse"
            cta={`See all ${v.noun_plural}`}
          />
        ) : (
          <>
            {local.length > 0 ? (
              <section style={{ marginBottom: 40 }}>
                {country ? <h2 style={{ fontSize: 22, marginBottom: 4 }}>Based in {place}</h2> : null}
                {country ? <p className="muted small" style={{ marginBottom: 16 }}>No travel costs.</p> : null}
                <ul className="menu-list browse-list">{local.map(card)}</ul>
              </section>
            ) : null}
            {travels.length > 0 ? (
              <section>
                <h2 style={{ fontSize: 22, marginBottom: 4 }}>{capitalise(v.noun_plural)} who&apos;ll travel to {place}</h2>
                <p className="muted small" style={{ marginBottom: 16 }}>Based elsewhere. They&apos;ll add any travel cost to their price before you pay.</p>
                <ul className="menu-list browse-list">{travels.map(card)}</ul>
              </section>
            ) : null}
          </>
        )}
      </div>
    </>
  );
}
