import Link from "next/link";
import { getSisterSites, getVertical, siteHref } from "@/features/verticals/queries";
import { aNoun } from "@/lib/format";
import { BrandMark } from "./brand";

export async function SiteFooter() {
  const [v, sisters] = await Promise.all([getVertical(), getSisterSites()]);
  return (
    <footer className="site-footer">
      <div className="wrap footer-inner">
        <div>
          <Link className="logo" href="/"><BrandMark name={v.site_name} /></Link>
          <p className="footer-note">Top {v.noun_plural}, booked safely, worldwide.</p>
          {sisters.length ? (
            <div className="footer-sisters">
              <p>Also from us</p>
              {sisters.map((s) => (
                <a key={s.id} className="logo" href={siteHref(s, "/") ?? "#"}><BrandMark name={s.site_name} /></a>
              ))}
            </div>
          ) : null}
        </div>
        <nav className="footer-links" aria-label="Footer">
          <Link href="/browse">Browse {v.noun_plural}</Link>
          <Link href="/pricing">Pricing</Link>
          <Link href="/faqs">FAQs</Link>
          <Link href="/login/freelancer?tab=signup">Join as {aNoun(v)}</Link>
          <Link href="/terms">Terms</Link>
          <Link href="/privacy">Privacy</Link>
        </nav>
      </div>
      <div className="wrap footer-base">© {new Date().getFullYear()} {v.site_name}</div>
    </footer>
  );
}
