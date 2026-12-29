import type { Metadata } from "next";
import "./globals.css";
import { getVertical } from "@/features/verticals/queries";
import { paymentsProvider, stripeTestMode } from "@/lib/env";
import { aNoun } from "@/lib/format";

export async function generateMetadata(): Promise<Metadata> {
  try {
    const v = await getVertical();
    return {
      title: { default: `${v.site_name} — ${v.tagline ?? `Hire ${aNoun(v)}`}`, template: `%s · ${v.site_name}` },
      description: v.tagline ?? undefined,
    };
  } catch {
    return { title: "Get Your Top" };
  }
}

export default async function RootLayout({ children }: { children: React.ReactNode }) {
  // Which site in the family: picks its main colour (see [data-site] in globals.css).
  const site = await getVertical().then((v) => v.slug).catch(() => undefined);
  return (
    <html lang="en" data-site={site}>
      <head>
        <link rel="preconnect" href="https://fonts.googleapis.com" />
        <link rel="preconnect" href="https://fonts.gstatic.com" crossOrigin="" />
        {/* eslint-disable-next-line @next/next/no-page-custom-font */}
        <link
          rel="stylesheet"
          href="https://fonts.googleapis.com/css2?family=Instrument+Serif:ital@0;1&family=Hanken+Grotesk:wght@400;500;600;700&display=swap"
        />
      </head>
      <body>
        {paymentsProvider() === "test" ? (
          <div className="test-banner" role="note">Test mode — payments are simulated. No real money moves.</div>
        ) : stripeTestMode() ? (
          <div className="test-banner" role="note">Stripe test mode — use card 4242 4242 4242 4242. No real money moves.</div>
        ) : null}
        {children}
      </body>
    </html>
  );
}
