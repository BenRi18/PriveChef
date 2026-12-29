import "server-only";
import type Stripe from "stripe";
import { createAdminClient } from "@/lib/supabase/admin";
import { siteUrl } from "@/lib/env";
import { PAYOUT_COUNTRIES, platformCountry, stripe, toStripeAmount } from "@/lib/stripe";
import type { Booking, Freelancer, Profile, Vertical } from "@/lib/types";

/*
 * Stripe Connect, "separate charges and transfers":
 *   - the customer pays your Stripe account (Checkout);
 *   - the money waits in your Stripe balance while the booking runs;
 *   - when the database releases it, the worker transfers the freelancer's
 *     share to their Stripe Express account, and Stripe pays their bank.
 * The platform's fee is simply what isn't transferred.
 */

// ---------------------------------------------------------------- customers

/** The customer's Stripe Customer (holds saved cards). Created once, id kept in customers.provider_customer_id. */
export async function ensureStripeCustomer(profile: Profile): Promise<string> {
  const admin = createAdminClient();
  const { data } = await admin.from("customers").select("provider_customer_id").eq("profile_id", profile.id).single();
  const existing = data?.provider_customer_id as string | null | undefined;
  if (existing?.startsWith("cus_")) return existing;

  const c = await stripe().customers.create(
    { email: profile.email, name: [profile.first_name, profile.last_name].filter(Boolean).join(" ") || undefined, metadata: { profile_id: profile.id } },
    { idempotencyKey: `customer:${profile.id}` },
  );
  await admin.from("customers").update({ provider_customer_id: c.id }).eq("profile_id", profile.id);
  return c.id;
}

// ---------------------------------------------------------------- checkout

/**
 * A Stripe Checkout page for this booking.
 *   pay       → take `amountCents` now (booking within 30 days, or a failed saved-card charge)
 *   save_card → booking further out: save the card, charged automatically 30 days before
 */
export async function createCheckoutSession(opts: {
  booking: Booking; profile: Profile; purpose: "pay" | "save_card"; amountCents: number;
}): Promise<string> {
  const { booking: b, profile, purpose, amountCents } = opts;
  const customer = await ensureStripeCustomer(profile);
  const base = siteUrl();
  const metadata = { booking_id: b.id, reference: b.reference, purpose };

  // Checkout links must live at least 30 minutes; don't outlive the deadline to pay by much.
  const now = Math.floor(Date.now() / 1000);
  const payBy = b.pay_by ? Math.floor(new Date(b.pay_by).getTime() / 1000) : now + 23 * 3600;
  const expires_at = Math.max(now + 31 * 60, Math.min(payBy, now + 23 * 3600));

  const common: Stripe.Checkout.SessionCreateParams = {
    customer,
    client_reference_id: b.id,
    metadata,
    expires_at,
    allowed_payment_method_types: ["card"],
    success_url: `${base}/customer/bookings/${b.id}?done=paid`,
    cancel_url: `${base}/customer/bookings/${b.id}`,
  };

  const what = `${b.service_title ?? "Booking"} with ${b.freelancer_name ?? "your freelancer"}`;
  const params: Stripe.Checkout.SessionCreateParams = purpose === "pay"
    ? {
        ...common,
        mode: "payment",
        line_items: [{
          quantity: 1,
          price_data: {
            currency: b.currency.toLowerCase(),
            unit_amount: toStripeAmount(amountCents, b.currency),
            product_data: { name: what, description: `${b.reference} · ${b.event_date}` },
          },
        }],
        payment_intent_data: { metadata, transfer_group: b.id, description: `${b.reference} ${what}` },
      }
    : {
        ...common,
        mode: "setup",
        setup_intent_data: { metadata, description: `${b.reference} ${what}` },
      };

  // Same booking + amount + purpose within a few minutes → the same Checkout page, not a second one.
  const bucket = Math.floor(Date.now() / (10 * 60 * 1000));
  const session = await stripe().checkout.sessions.create(params, {
    idempotencyKey: `checkout:${b.id}:${purpose}:${amountCents}:${bucket}`,
  });
  if (!session.url) throw new Error("Stripe did not return a checkout link");
  return session.url;
}

// ---------------------------------------------------------------- freelancers (Connect Express)

export function canReceivePayouts(country: string | null | undefined) {
  return !!country && PAYOUT_COUNTRIES.has(country.toUpperCase());
}

async function payoutAccountId(profileId: string): Promise<string | null> {
  const admin = createAdminClient();
  const { data } = await admin.from("freelancers").select("payout_provider,payout_account_id").eq("profile_id", profileId).single();
  return data?.payout_provider === "stripe" ? ((data.payout_account_id as string | null) ?? null) : null;
}

export async function getPayoutAccountId(profileId: string) {
  return payoutAccountId(profileId);
}

/** Creates the freelancer's Stripe Express account the first time, and returns its id. */
export async function ensureConnectedAccount(profile: Profile, f: Freelancer, v: Vertical): Promise<string> {
  const existing = await payoutAccountId(profile.id);
  if (existing) return existing;

  const country = (f.base_country ?? profile.country_code ?? "").toUpperCase();
  if (!canReceivePayouts(country)) throw new Error("UNSUPPORTED_COUNTRY");

  // Same country as your Stripe account: a standard account. Another country: Stripe's
  // "recipient" agreement, which is what cross-border transfers need.
  const sameCountry = country === platformCountry();
  const site = siteUrl();
  const acct = await stripe().accounts.create(
    {
      type: "express",
      country,
      email: profile.email,
      business_type: "individual",
      individual: { first_name: profile.first_name || undefined, last_name: profile.last_name || undefined, email: profile.email },
      business_profile: {
        product_description: `${v.noun} services booked through ${v.site_name}`,
        url: site.startsWith("https://") ? site : undefined,
      },
      capabilities: sameCountry
        ? { card_payments: { requested: true }, transfers: { requested: true } }
        : { transfers: { requested: true } },
      tos_acceptance: sameCountry ? undefined : { service_agreement: "recipient" },
      metadata: { profile_id: profile.id },
    },
    { idempotencyKey: `account:${profile.id}` },
  );

  const admin = createAdminClient();
  const { error } = await admin.from("freelancers")
    .update({ payout_provider: "stripe", payout_account_id: acct.id, payouts_enabled: false })
    .eq("profile_id", profile.id);
  if (error) throw new Error(error.message);
  return acct.id;
}

/** A one-time link to Stripe's onboarding (identity + bank details). Links expire quickly, so make one per click. */
export async function onboardingLink(accountId: string) {
  const base = siteUrl();
  const link = await stripe().accountLinks.create({
    account: accountId,
    type: "account_onboarding",
    refresh_url: `${base}/freelancer/payouts/connect`,
    return_url: `${base}/freelancer/payouts?stripe=return`,
  });
  return link.url;
}

export async function dashboardLink(accountId: string) {
  const link = await stripe().accounts.createLoginLink(accountId);
  return link.url;
}

/** Copies Stripe's verdict into freelancers.payouts_enabled (which decides whether they can be booked). */
export async function syncConnectedAccount(accountOrId: string | Stripe.Account) {
  const a = typeof accountOrId === "string" ? await stripe().accounts.retrieve(accountOrId) : accountOrId;
  const enabled = !!a.payouts_enabled && a.capabilities?.transfers === "active";
  const admin = createAdminClient();
  const { error } = await admin.from("freelancers").update({ payouts_enabled: enabled })
    .eq("payout_provider", "stripe").eq("payout_account_id", a.id);
  if (error) throw new Error(error.message);
  return { enabled, due: a.requirements?.currently_due ?? [], disabledReason: a.requirements?.disabled_reason ?? null };
}
