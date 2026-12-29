import Link from "next/link";
import { getFeeRate, getVertical } from "@/features/verticals/queries";
import { searchFreelancers } from "@/features/freelancers/queries";
import { FreelancerCard } from "@/features/freelancers/components/freelancer-card";
import { countryNames, getCountries } from "@/features/countries/queries";
import { CountrySelect } from "@/components/ui/country-select";
import { aNoun, capitalise, money } from "@/lib/format";

export default async function Home() {
  const v = await getVertical();
  const [featured, rate, countries, names] = await Promise.all([
    searchFreelancers(v.slug, { limit: 5 }), getFeeRate(v.id), getCountries(), countryNames(),
  ]);
  const isChef = v.slug === "chefs";
  const example = 30000;
  const feePct = rate ? rate.customer_fee_bps / 100 : 0;
  const fee = rate ? Math.round((example * rate.customer_fee_bps) / 10000) : 0;
  const stamp = `every ${v.noun} ID-checked \u2022 money held until it's done \u2022 `;

  return (
    <>
      {/* ------------------------------------------------ the poster */}
      <header className="poster">
        <div className="wrap poster-inner">
          <h1 className="poster-title">{v.tagline ?? `Hire ${aNoun(v)}, wherever you are`}</h1>

          <form className="madlib" action="/browse" method="get">
            <span className="madlib-words">Find me {aNoun(v)} in</span>
            <label className="visually-hidden" htmlFor="country">Country</label>
            <span className="madlib-blank"><CountrySelect countries={countries} name="country" id="country" allowAny /></span>
            <span className="madlib-words">near</span>
            <label className="visually-hidden" htmlFor="city">Town or city</label>
            <span className="madlib-blank"><input id="city" name="city" placeholder="any town or city" /></span>
            <button className="btn btn-butter" type="submit">Search</button>
          </form>
          <p className="poster-note">Free to ask. You only pay once they&apos;ve confirmed the price.</p>

          <svg className="stamp" viewBox="0 0 200 200" aria-hidden="true">
            <defs><path id="stamp-ring" d="M100,100 m-78,0 a78,78 0 1,1 156,0 a78,78 0 1,1 -156,0" /></defs>
            <circle cx="100" cy="100" r="96" />
            <text><textPath href="#stamp-ring" textLength="486" lengthAdjust="spacing">{stamp}</textPath></text>
            <path className="stamp-star" d="M100 66l9.4 20.4 22.3 2.5-16.6 15.1 4.6 21.9L100 114.8l-19.7 11.1 4.6-21.9-16.6-15.1 22.3-2.5z" />
          </svg>
        </div>
      </header>

      {/* ------------------------------------------------ the menu */}
      <section className="menu-section">
        <div className="wrap">
          <div className="menu-card">
            <div className="menu-card-head">
              <h2>{featured.length ? (isChef ? "On the menu this week" : `${capitalise(v.noun_plural)} taking bookings`) : `Our first ${v.noun_plural} are joining now`}</h2>
              <p>{featured.length
                ? `A few of the ${v.noun_plural} taking bookings. Prices are where they start; yours is confirmed before you pay.`
                : "Verified profiles appear here as soon as they're approved."}</p>
            </div>
            {featured.length ? (
              <ul className="menu-list">
                {featured.map((f) => <FreelancerCard key={f.id} f={f} priceUnit={v.price_unit} countryName={names.get(f.base_country ?? "") ?? ""} />)}
              </ul>
            ) : null}
            <div className="menu-card-foot">
              {featured.length
                ? <Link href="/browse" className="btn btn-primary">See every {v.noun}</Link>
                : <Link className="btn btn-primary" href="/login/freelancer?tab=signup">Apply as {aNoun(v)}</Link>}
            </div>
          </div>
        </div>
      </section>

      {/* ------------------------------------------------ how it works */}
      <section className="how" id="how">
        <div className="wrap how-grid">
          <div className="how-intro">
            <h2>How booking works</h2>
            <p>Asking is free. Nothing is charged until your {v.noun} has confirmed the price and you&apos;ve said yes.</p>
          </div>
          <ol className="how-list">
            <li><span className="how-n">1</span><div><h3>Ask</h3><p>Send your date, place and what you have in mind.</p></div></li>
            <li><span className="how-n">2</span><div><h3>Get a price</h3><p>They confirm the full price, travel included, within {v.respond_hours} hours.</p></div></li>
            <li><span className="how-n">3</span><div><h3>Pay safely</h3><p>We hold the payment. Bookings more than {v.charge_window_days} days away just save your card.</p></div></li>
            <li><span className="how-n">4</span><div><h3>{isChef ? "Sit down and eat" : "Enjoy it"}</h3><p>Give them your arrival code when they get there. They&apos;re paid once it&apos;s gone well.</p></div></li>
          </ol>
        </div>
      </section>

      {/* ------------------------------------------------ the bill */}
      <section className="protect">
        <div className="wrap protect-grid">
          <div>
            <h2>The money waits until it&apos;s gone well</h2>
            <p>
              Your payment is held, not handed over. It&apos;s released {v.release_hours} hours after your booking.
              If your {v.noun} doesn&apos;t turn up, you get all of it back.
            </p>
            <Link href="/pricing" className="btn btn-ghost">How pricing works</Link>
          </div>
          <div className="receipt" aria-label="Example bill">
            <p className="receipt-title">Example bill</p>
            <div className="receipt-line"><span>{capitalise(v.noun)}&apos;s price</span><span>{money(example, "EUR")}</span></div>
            <div className="receipt-line"><span>Booking fee{rate ? ` (${feePct}%)` : ""}</span><span>{money(fee, "EUR")}</span></div>
            <div className="receipt-line receipt-total"><span>You pay</span><span>{money(example + fee, "EUR")}</span></div>
            <p className="receipt-foot">Held until {v.release_hours} hours after your booking.<br />Full refund if they don&apos;t turn up.</p>
          </div>
        </div>
      </section>

      {/* ------------------------------------------------ join */}
      <section className="join">
        <div className="wrap join-inner">
          <h2>Are you {aNoun(v)}?</h2>
          <div>
            <p>Set your own prices, choose how far you&apos;ll travel, and get paid safely for every booking. Joining is free.</p>
            <Link href="/login/freelancer?tab=signup" className="btn btn-primary">Apply as {aNoun(v)}</Link>
          </div>
        </div>
      </section>
    </>
  );
}
