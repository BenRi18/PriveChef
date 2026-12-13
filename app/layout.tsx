import type { Metadata } from "next";
import "./globals.css";
import { getVertical } from "@/features/verticals/queries";
import { paymentsProvider } from "@/lib/env";

export async function generateMetadata(): Promise<Metadata> {
  try {
    const v = await getVertical();
    return {
      title: { default: `${v.site_name} — ${v.tagline ?? `Hire a ${v.noun}`}`, template: `%s · ${v.site_name}` },
      description: v.tagline ?? undefined,
    };
  } catch {
    return { title: "Privé" };
  }
}

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <head>
        <link rel="preconnect" href="https://fonts.googleapis.com" />
        <link rel="preconnect" href="https://fonts.gstatic.com" crossOrigin="" />
        {/* eslint-disable-next-line @next/next/no-page-custom-font */}
        <link
          rel="stylesheet"
          href="https://fonts.googleapis.com/css2?family=Fraunces:opsz,wght@9..144,400;9..144,500;9..144,600&family=Inter:wght@400;500;600&display=swap"
        />
      </head>
      <body>
        {paymentsProvider() === "test" ? (
          <div className="test-banner" role="note">Test mode — payments are simulated. No real money moves.</div>
        ) : null}
        {children}
      </body>
    </html>
  );
}
