import Link from "next/link";
import { getFeeRate, getVertical } from "@/features/verticals/queries";
import { searchFreelancers } from "@/features/freelancers/queries";
import { FreelancerCard } from "@/features/freelancers/components/freelancer-card";
import { countryNames, getCountries } from "@/features/countries/queries";
import { CountrySelect } from "@/components/ui/country-select";
import { capitalise, money } from "@/lib/format";

export default async function Home() {
  const v = await getVertical();
  const [featured, rate, countries, names] = await Promise.all([
    searchFreelancers(v.slug, { limit: 3 }), getFeeRate(v.id), getCountries(), countryNames(),
  ]);
  const isChef = v.slug === "chefs";
  const example = 30000;
  const fee = rate ? Math.round((example * rate.customer_fee_bps) / 10000) : 0;

  return (
    <>
      <header className="hero">
        <div className="wrap hero-grid">
          <div>
            <p className="kicker">Private {v.noun_plural}, worldwide</p>
            <h1>{v.tagline ?? `Hire a ${v.noun}, wherever you are`}</h1>
            <p className="lede">
              {isChef
                ? "From paella nights to tasting menus — verified chefs shop, cook and clean up in your villa, apartment or home. Local chefs, or chefs who'll travel to you."
                : `Verified ${v.noun_plural} for parties, villas and events. Book someone local, or someone who'll travel to you.`}
            </p>
            <div className="row">
              <Link href="/browse" className="btn btn-primary">Browse {v.noun_plural}</Link>
              <Link href="#how" className="btn btn-ghost">How it works</Link>
            </div>
          </div>

          <form className="search-card" action="/browse" method="get">
            <div className="grid-2">
              <div className="field">
                <label htmlFor="country">Country</label>
                <CountrySelect countries={countries} name="country" id="country" allowAny />
              </div>
              <div className="field">
                <label htmlFor="city">City or region</label>
                <input id="city" name="city" placeholder="e.g. Lanzarote, London" />
              </div>
            </div>
            <button className="btn btn-primary btn-block" type="submit">Find {v.noun_plural}</button>
            <p className="small muted" style={{ textAlign: "center", marginTop: 10 }}>
              Free to ask. Includes {v.noun_plural} willing to travel to you.
            </p>
          </form>
        </div>
      </header>

      <div className="trust">
        <div className="wrap">
          <span>Every {v.noun} ID-checked</span>
          <span>Payment held until the job is done</span>
          <span>Book across borders</span>
          <span>Full refund if they don&apos;t turn up</span>
        </div>
      </div>

      <section className="section">
        <div className="wrap">
          <div className="section-head">
            <h2>{featured.length ? `${capitalise(v.noun_plural)} taking bookings` : `Be one of our first ${v.noun_plural}`}</h2>
            <Link href="/browse" className="btn btn-ghost">See all</Link>
          </div>
          {featured.length ? (
            <div className="f-grid">
              {featured.map((f) => <FreelancerCard key={f.id} f={f} priceUnit={v.price_unit} countryName={names.get(f.base_country ?? "") ?? ""} />)}
            </div>
          ) : (
            <div className="empty">
              <h3>We&apos;re welcoming our first {v.noun_plural} now</h3>
              <p>Verified profiles appear here as soon as they&apos;re approved.</p>
              <Link className="btn btn-primary" href="/login/freelancer?tab=signup">Apply as a {v.noun}</Link>
            </div>
          )}
        </div>
      </section>

      <section className="section section-tint" id="how">
        <div className="wrap">
          <div className="section-head"><h2>Booked in four steps</h2></div>
          <ol className="steps" style={{ listStyle: "none", gridTemplateColumns: "repeat(auto-fit, minmax(220px, 1fr))" }}>
            <li className="step"><div className="step-num">1</div><h3>Ask</h3>
              <p>Send your date and location. It&apos;s free, and nothing is charged.</p></li>
            <li className="step"><div className="step-num">2</div><h3>Get a price</h3>
              <p>Your {v.noun} confirms the full price, including any travel, within {v.respond_hours} hours.</p></li>
            <li className="step"><div className="step-num">3</div><h3>Pay safely</h3>
              <p>We hold the payment. Bookings more than {v.charge_window_days} days away just save your card.</p></li>
            <li className="step"><div className="step-num">4</div><h3>Enjoy it</h3>
              <p>Show your arrival code when they get there. They&apos;re paid once it&apos;s done.</p></li>
          </ol>
        </div>
      </section>

      <section className="section premium">
        <div className="wrap hero-grid">
          <div>
            <h2>Your money is protected</h2>
            <p style={{ margin: "14px 0 24px", maxWidth: "46ch" }}>
              We hold your payment and only release it {v.release_hours} hours after your booking, once it&apos;s gone well.
              If your {v.noun} doesn&apos;t turn up, you get everything back.
            </p>
            <Link href="/pricing" className="btn btn-gold">How pricing works</Link>
          </div>
          <div className="card" style={{ background: "var(--volcanic-2)", borderColor: "#3a352b", color: "#f2ede2" }}>
            <div className="lines">
              <div className="line" style={{ borderColor: "#2c2820" }}><span>{capitalise(v.noun)}&apos;s price</span><span>{money(example, "EUR")}</span></div>
              <div className="line" style={{ borderColor: "#2c2820" }}><span>Booking fee {rate ? `(${rate.customer_fee_bps / 100}%)` : ""}</span><span>{money(fee, "EUR")}</span></div>
              <div className="line" style={{ borderColor: "#3a352b", fontWeight: 600 }}><span>You pay</span><span>{money(example + fee, "EUR")}</span></div>
            </div>
          </div>
        </div>
      </section>

      <section className="section">
        <div className="wrap">
          <div className="join-band">
            <div>
              <h2>Are you a {v.noun}?</h2>
              <p>Set your own prices, choose how far you&apos;ll travel, and get paid safely for every booking. Free to join.</p>
            </div>
            <Link href="/login/freelancer?tab=signup" className="btn">Apply as a {v.noun}</Link>
          </div>
        </div>
      </section>
    </>
  );
}
