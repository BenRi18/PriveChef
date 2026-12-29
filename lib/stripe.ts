import "server-only";
import Stripe from "stripe";

let client: Stripe | null = null;

/** Created on first use so builds don't need the key. Server only — the secret key never reaches the browser. */
export function stripe(): Stripe {
  if (!client) {
    const key = process.env.STRIPE_SECRET_KEY;
    if (!key) throw new Error("STRIPE_SECRET_KEY is not set");
    client = new Stripe(key, { appInfo: { name: "Get Your Top" }, maxNetworkRetries: 2 });
  }
  return client;
}

/** The country your Stripe account is registered in (e.g. ES, GB). Decides how freelancer accounts are set up. */
export function platformCountry() {
  return (process.env.STRIPE_PLATFORM_COUNTRY || "ES").toUpperCase();
}

/**
 * Where Stripe can pay freelancers from a European / UK platform: separate
 * charges and transfers work across the US, Canada, UK, EEA and Switzerland.
 * Freelancers elsewhere can't set up payouts yet (and so can't be booked).
 */
export const PAYOUT_COUNTRIES = new Set([
  "US", "CA", "GB", "CH",
  "AT", "BE", "BG", "HR", "CY", "CZ", "DK", "EE", "FI", "FR", "DE", "GR", "HU", "IS", "IE", "IT",
  "LV", "LI", "LT", "LU", "MT", "NL", "NO", "PL", "PT", "RO", "SK", "SI", "ES", "SE",
]);

/**
 * The database stores every amount in hundredths ("cents"). Stripe wants the
 * currency's smallest unit, which for a few currencies (JPY, KRW…) is the
 * whole unit. ISK and HUF are special: Stripe still takes them ×100.
 */
const ZERO_DECIMAL = new Set(["BIF", "CLP", "DJF", "GNF", "JPY", "KMF", "KRW", "MGA", "PYG", "RWF", "UGX", "VND", "VUV", "XAF", "XOF", "XPF"]);

export function toStripeAmount(cents: number, currency: string) {
  return ZERO_DECIMAL.has(currency.toUpperCase()) ? Math.round(cents / 100) : cents;
}
export function fromStripeAmount(amount: number, currency: string) {
  return ZERO_DECIMAL.has(currency.toUpperCase()) ? amount * 100 : amount;
}

/** A short, safe message for the database or the screen. */
export function stripeErrorMessage(e: unknown) {
  if (e instanceof Stripe.errors.StripeError) return `${e.code ?? e.type}: ${e.message}`.slice(0, 500);
  return e instanceof Error ? e.message.slice(0, 500) : String(e).slice(0, 500);
}
