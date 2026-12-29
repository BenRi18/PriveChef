import "server-only";
import { cache } from "react";
import { redirect } from "next/navigation";
import { headers } from "next/headers";
import { createClient } from "@/lib/supabase/server";
import type { Customer, Freelancer, Profile } from "@/lib/types";
import { CUSTOMER_COLUMNS, FREELANCER_COLUMNS } from "@/lib/db/columns";
import { ensureOnThisSite } from "@/features/verticals/guards";

/** The signed-in user's profile, or null. Cached per request. */
export const getSession = cache(async (): Promise<{ profile: Profile } | null> => {
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return null;
  const { data: profile } = await supabase.from("profiles").select("*").eq("id", user.id).single();
  return profile ? { profile: profile as Profile } : null;
});

/** Sends signed-out visitors to the right sign-in, remembering where they were. */
async function toLogin(side: "customer" | "freelancer" | null): Promise<never> {
  const path = (await headers()).get("x-path") ?? "";
  const next = path.startsWith("/") && !path.startsWith("//") ? `?next=${encodeURIComponent(path)}` : "";
  redirect(side ? `/login/${side}${next}` : `/login${next}`);
}

/** Where each role lands after signing in. */
export function homeFor(profile: Profile) {
  if (profile.role === "admin") return "/account-status";
  if (profile.role === "freelancer") return "/freelancer";
  return "/customer";
}

// The gates below run once in each portal layout, so every page beneath can
// assume the right kind of account (same pattern as Brighttemp's requirePractice).

export const requireCustomer = cache(async () => {
  const s = await getSession();
  if (!s) return toLogin("customer");
  if (s.profile.role !== "customer") redirect(homeFor(s.profile));
  if (s.profile.status === "suspended" || s.profile.status === "rejected") redirect("/account-status");
  const supabase = await createClient();
  const { data } = await supabase.from("customers").select(CUSTOMER_COLUMNS).eq("profile_id", s.profile.id).single();
  return { profile: s.profile, customer: data as unknown as Customer };
});

/** Freelancers can sign in while pending — they need the portal to finish onboarding. */
export const requireFreelancer = cache(async () => {
  const s = await getSession();
  if (!s) return toLogin("freelancer");
  if (s.profile.role !== "freelancer") redirect(homeFor(s.profile));
  if (s.profile.status === "suspended" || s.profile.status === "rejected") redirect("/account-status");
  const supabase = await createClient();
  const { data } = await supabase.from("freelancers").select(FREELANCER_COLUMNS).eq("profile_id", s.profile.id).single();
  const freelancer = data as unknown as Freelancer;
  // A chef's account lives on the chef site; on another site, go there instead.
  await ensureOnThisSite({ verticalId: freelancer.vertical_id }, "/freelancer");
  return { profile: s.profile, freelancer };
});
