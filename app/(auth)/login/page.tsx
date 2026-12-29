import Link from "next/link";
import type { Metadata } from "next";
import { getVertical } from "@/features/verticals/queries";
import { aNoun } from "@/lib/format";

export const metadata: Metadata = { title: "Sign in" };

export default async function ChooseSide({ searchParams }: { searchParams: Promise<{ error?: string; next?: string }> }) {
  const [v, sp] = await Promise.all([getVertical(), searchParams]);
  const next = sp.next && sp.next.startsWith("/") && !sp.next.startsWith("//") ? `?next=${encodeURIComponent(sp.next)}` : "";
  return (
    <div className="card-lg">
      <h1 style={{ fontSize: 28, marginBottom: 6 }}>Welcome to {v.site_name}</h1>
      <p className="muted" style={{ marginBottom: 24 }}>Are you booking {aNoun(v)}, or are you one?</p>
      {sp.error === "link" ? (
        <p className="form-msg error">That link has expired or was already used. Sign in, or request a new one.</p>
      ) : null}
      <div className="role-cards">
        <Link href={`/login/customer${next}`} className="role-card">
          <div className="role-icon" aria-hidden>🗓️</div>
          <div>
            <h3>I want to hire {aNoun(v)}</h3>
            <p>Book for your villa, home or event, and manage your bookings.</p>
          </div>
        </Link>
        <Link href={`/login/freelancer${next}`} className="role-card">
          <div className="role-icon gold" aria-hidden>⭐</div>
          <div>
            <h3>I&apos;m {aNoun(v)}</h3>
            <p>Get bookings, set your prices and choose how far you travel.</p>
          </div>
        </Link>
      </div>
    </div>
  );
}
