import Link from "next/link";
import { getSisterSites, getVertical, siteHref } from "@/features/verticals/queries";
import { getSession, homeFor } from "@/features/auth/session";
import { BrandMark } from "./brand";
import { aNoun } from "@/lib/format";

export async function SiteHeader() {
  const [v, session, sisters] = await Promise.all([getVertical(), getSession(), getSisterSites()]);
  return (
    <>
    {sisters.length ? (
      <div className="sister-strip">
        <div className="wrap">
          Also from us:{" "}
          {sisters.map((s, i) => (
            <span key={s.id}>{i ? ", " : ""}<a href={siteHref(s, "/") ?? "#"}>{s.site_name}</a></span>
          ))}
        </div>
      </div>
    ) : null}
    <nav className="site-nav" aria-label="Main">
      <div className="wrap site-nav-inner">
        <Link className="logo" href="/"><BrandMark name={v.site_name} /></Link>
        <div className="site-links">
          <Link href="/browse" className="hide-sm">Browse {v.noun_plural}</Link>
          <Link href="/#how" className="hide-sm">How it works</Link>
          <Link href="/pricing" className="hide-sm">Pricing</Link>
          {session ? (
            <Link href={homeFor(session.profile)} className="btn btn-butter btn-sm">My account</Link>
          ) : (
            <>
              <Link href="/login">Sign in</Link>
              <Link href="/browse" className="btn btn-butter btn-sm">Book {aNoun(v)}</Link>
            </>
          )}
        </div>
      </div>
    </nav>
    </>
  );
}
