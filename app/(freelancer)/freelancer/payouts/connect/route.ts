import { redirect } from "next/navigation";
import { requireFreelancer } from "@/features/auth/session";
import { getVertical } from "@/features/verticals/queries";
import { ensureConnectedAccount, onboardingLink } from "@/features/payments/stripe";
import { paymentsProvider } from "@/lib/env";
import { stripeErrorMessage } from "@/lib/stripe";

/**
 * "Set up payouts" button, and Stripe's refresh_url when an onboarding link
 * has expired: creates the Express account if needed, then sends the
 * freelancer to Stripe for a fresh onboarding link.
 */
export async function GET() {
  if (paymentsProvider() !== "stripe") redirect("/freelancer/payouts");
  const [{ profile, freelancer }, vertical] = await Promise.all([requireFreelancer(), getVertical()]);

  let url: string;
  try {
    const account = await ensureConnectedAccount(profile, freelancer, vertical);
    url = await onboardingLink(account);
  } catch (e) {
    const msg = e instanceof Error && e.message === "UNSUPPORTED_COUNTRY" ? "country" : "stripe";
    if (msg === "stripe") console.error("[stripe] onboarding", profile.id, stripeErrorMessage(e));
    redirect(`/freelancer/payouts?error=${msg}`);
  }
  redirect(url);
}
