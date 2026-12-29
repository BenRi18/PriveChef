import { redirect } from "next/navigation";
import { requireFreelancer } from "@/features/auth/session";
import { dashboardLink, getPayoutAccountId } from "@/features/payments/stripe";
import { paymentsProvider } from "@/lib/env";
import { stripeErrorMessage } from "@/lib/stripe";

/** Opens the freelancer's Stripe Express dashboard (bank details, payout history). */
export async function GET() {
  if (paymentsProvider() !== "stripe") redirect("/freelancer/payouts");
  const { profile } = await requireFreelancer();
  const account = await getPayoutAccountId(profile.id);
  if (!account) redirect("/freelancer/payouts");
  let url: string;
  try {
    url = await dashboardLink(account);
  } catch (e) {
    console.error("[stripe] dashboard", profile.id, stripeErrorMessage(e));
    redirect("/freelancer/payouts?error=stripe");
  }
  redirect(url);
}
