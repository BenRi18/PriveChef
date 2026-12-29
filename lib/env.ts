/** Runtime config. Server-only values are read on each call, never baked in at build time. */
export function supabaseUrl() {
  const v = process.env.NEXT_PUBLIC_SUPABASE_URL;
  if (!v) throw new Error("NEXT_PUBLIC_SUPABASE_URL is not set");
  return v;
}
export function supabaseAnonKey() {
  const v = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!v) throw new Error("NEXT_PUBLIC_SUPABASE_ANON_KEY is not set");
  return v;
}
export function siteUrl() {
  return (process.env.SITE_URL || "http://localhost:3000").replace(/\/$/, "");
}
/** Set on each live deployment: the one site this app serves (chefs, entertainers…). */
export function lockedVertical() {
  const v = process.env.SITE_VERTICAL?.trim();
  return v ? v : null;
}

export function defaultVertical() {
  return process.env.DEFAULT_VERTICAL || "chefs";
}
/**
 * Which payment provider is live.
 *   unset    → payments off (bookings can be requested and accepted, not paid)
 *   "test"   → simulated payments, no provider at all, never real money
 *   "stripe" → Stripe Connect. Use sk_test_ keys until you're ready to go live.
 */
export function paymentsProvider(): "off" | "test" | "stripe" {
  const v = process.env.PAYMENTS_PROVIDER;
  return v === "test" || v === "stripe" ? v : "off";
}

/** True when Stripe is on but with test keys: the site shows a test-mode banner. */
export function stripeTestMode() {
  return paymentsProvider() === "stripe" && (process.env.STRIPE_SECRET_KEY ?? "").startsWith("sk_test_");
}
