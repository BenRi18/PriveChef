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
export function defaultVertical() {
  return process.env.DEFAULT_VERTICAL || "chefs";
}
/**
 * Which payment provider is live. Unset = payments off (bookings can be
 * requested and accepted, but not paid). "test" = simulated payments for
 * trying the full flow — never real money.
 */
export function paymentsProvider(): "off" | "test" {
  return process.env.PAYMENTS_PROVIDER === "test" ? "test" : "off";
}
