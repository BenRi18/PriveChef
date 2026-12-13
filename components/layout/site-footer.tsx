import Link from "next/link";
import { getVertical } from "@/features/verticals/queries";

export async function SiteFooter() {
  const v = await getVertical();
  return (
    <footer className="site-footer">
      <div className="wrap">
        <p>© {new Date().getFullYear()} {v.site_name} · Private {v.noun_plural}, worldwide</p>
        <p>
          <Link href="/faqs">FAQs</Link>
          <Link href="/pricing">Pricing</Link>
          <Link href="/login/freelancer?tab=signup">Join as a {v.noun}</Link>
          <Link href="/terms">Terms</Link>
          <Link href="/privacy">Privacy</Link>
        </p>
      </div>
    </footer>
  );
}
