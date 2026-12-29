import { NextResponse } from "next/server";

export const dynamic = "force-dynamic";
export const runtime = "nodejs";

/**
 * Connection check: GET /api/health
 * Shows whether the server can reach Supabase, and the low-level reason if not.
 * Prints only the project URL (already public) — never the keys.
 */
export async function GET() {
  const raw = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
  const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
  const out: Record<string, unknown> = {
    node: process.version,
    url_set: raw.length > 0,
    url_value: JSON.stringify(raw), // quotes show stray spaces/quotes
    anon_key_set: key.length > 0,
    anon_key_starts: key.slice(0, 6),
    service_key_set: (process.env.SUPABASE_SERVICE_ROLE_KEY ?? "").length > 0,
  };

  let base: URL | null = null;
  try {
    base = new URL(raw.trim());
    out.url_host = base.host;
    out.url_looks_right = /^[a-z0-9]{20}\.supabase\.co$/.test(base.host) && base.protocol === "https:";
  } catch {
    out.url_parse_error = "Not a valid URL — it must start with https://";
  }

  const probe = async (label: string, target: string, headers: Record<string, string> = {}) => {
    const ctrl = new AbortController();
    const t = setTimeout(() => ctrl.abort(), 8000);
    try {
      const r = await fetch(target, { headers, signal: ctrl.signal, cache: "no-store" });
      out[label] = `HTTP ${r.status}`;
    } catch (e) {
      const err = e as Error & { cause?: { code?: string; message?: string } };
      out[label] = `FAILED: ${err.name} ${err.message}` + (err.cause ? ` | cause: ${err.cause.code ?? ""} ${err.cause.message ?? ""}` : "");
    } finally {
      clearTimeout(t);
    }
  };

  // Can this server reach the internet at all?
  await probe("internet_check", "https://www.google.com/generate_204");
  if (base) {
    await probe("supabase_auth_health", `${base.origin}/auth/v1/health`, { apikey: key });
    await probe("supabase_rest", `${base.origin}/rest/v1/verticals?select=slug&limit=1`, { apikey: key, Authorization: `Bearer ${key}` });
  }

  return NextResponse.json(out, { headers: { "Cache-Control": "no-store" } });
}
