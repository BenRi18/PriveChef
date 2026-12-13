import Link from "next/link";
import { getVertical } from "@/features/verticals/queries";
import { getSession, homeFor } from "@/features/auth/session";
import { BrandMark } from "./brand";

export async function SiteHeader() {
  const [v, session] = await Promise.all([getVertical(), getSession()]);
  return (
    <nav className="site-nav" aria-label="Main">
      <div className="wrap site-nav-inner">
        <Link className="logo" href="/"><BrandMark name={v.site_name} /></Link>
        <div className="site-links">
          <Link href="/browse" className="hide-sm">Browse {v.noun_plural}</Link>
          <Link href="/#how" className="hide-sm">How it works</Link>
          <Link href="/pricing" className="hide-sm">Pricing</Link>
          {session ? (
            <Link href={homeFor(session.profile)} className="btn btn-primary btn-sm">My account</Link>
          ) : (
            <>
              <Link href="/login">Sign in</Link>
              <Link href="/browse" className="btn btn-primary btn-sm">Book a {v.noun}</Link>
            </>
          )}
        </div>
      </div>
    </nav>
  );
}
