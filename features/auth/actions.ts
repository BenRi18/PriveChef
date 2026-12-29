"use server";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { siteUrl } from "@/lib/env";
import { getVertical } from "@/features/verticals/queries";
import type { ActionState, Profile } from "@/lib/types";
import { emailSchema, fieldErrors, newPasswordSchema, safeNext, signInSchema, signUpSchema } from "./schema";
import { homeFor } from "./session";

type Side = "customer" | "freelancer";

/**
 * Sign in from the customer or freelancer side. If someone uses the wrong
 * side we tell them which one their account belongs to rather than
 * silently dropping them in the wrong portal.
 */
export async function signIn(side: Side, _prev: ActionState, formData: FormData): Promise<ActionState> {
  const parsed = signInSchema.safeParse(Object.fromEntries(formData));
  if (!parsed.success) return { fieldErrors: fieldErrors(parsed.error) };

  const supabase = await createClient();
  const { data, error } = await supabase.auth.signInWithPassword(parsed.data);
  if (error || !data.user) return { error: "That email and password don't match an account." };

  const { data: profile } = await supabase.from("profiles").select("*").eq("id", data.user.id).single<Profile>();
  if (!profile) {
    await supabase.auth.signOut();
    return { error: "We couldn't load your account. Please try again." };
  }

  // Admins can sign in from either side.
  if (profile.role !== "admin" && profile.role !== side) {
    await supabase.auth.signOut();
    const other = profile.role === "freelancer" ? "freelancer" : "customer";
    return { error: `This email is registered as a ${other} account. Use the ${other} sign-in instead.` };
  }

  redirect(safeNext(formData.get("next"), homeFor(profile)));
}

async function signUp(side: Side, formData: FormData): Promise<ActionState> {
  const parsed = signUpSchema.safeParse(Object.fromEntries(formData));
  if (!parsed.success) return { fieldErrors: fieldErrors(parsed.error) };
  const { email, password, first_name, last_name, country_code, city } = parsed.data;

  const vertical = await getVertical();
  const fallback = side === "customer" ? "/customer" : "/freelancer/onboarding";
  const next = safeNext(formData.get("next"), fallback);

  const supabase = await createClient();
  const { data, error } = await supabase.auth.signUp({
    email,
    password,
    options: {
      // The email's link comes back to the site they signed up on (templates use {{ .RedirectTo }}).
      emailRedirectTo: `${siteUrl()}/auth/confirm`,
      data: {
        role: side,
        vertical: vertical.slug,
        first_name,
        last_name,
        country_code,
        city,
        phone: String(formData.get("phone") ?? "") || null,
      },
    },
  });

  // Where to go after confirming (e.g. back to a booking they'd started), if the
  // email is opened in this browser. Opened elsewhere, they land on their home page.
  if (next !== fallback) (await cookies()).set("after_confirm", next, { path: "/", httpOnly: true, sameSite: "lax", maxAge: 60 * 60 * 24 });

  if (error) {
    if (/registered|exists/i.test(error.message)) return { error: "An account with this email already exists. Sign in instead." };
    return { error: error.message };
  }
  // Supabase returns a user with no identities when the email is already taken.
  if (data.user && data.user.identities?.length === 0) {
    return { error: "An account with this email already exists. Sign in instead." };
  }
  if (data.session) redirect(next); // email confirmation turned off
  return { message: `Check ${email} for a confirmation link to finish creating your account.` };
}

export async function signUpCustomer(_prev: ActionState, formData: FormData) {
  return signUp("customer", formData);
}

export async function signUpFreelancer(_prev: ActionState, formData: FormData) {
  return signUp("freelancer", formData);
}

/** Google is offered on the customer side only — freelancer sign-up needs the role set up front. */
export async function signInWithGoogle(formData: FormData) {
  const next = safeNext(formData.get("next"), "/customer");
  const supabase = await createClient();
  const { data, error } = await supabase.auth.signInWithOAuth({
    provider: "google",
    options: { redirectTo: `${siteUrl()}/auth/callback?next=${encodeURIComponent(next)}` },
  });
  if (error || !data.url) redirect("/login/customer?error=google");
  redirect(data.url);
}

export async function signOut() {
  const supabase = await createClient();
  await supabase.auth.signOut();
  redirect("/");
}

export async function requestPasswordReset(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const parsed = emailSchema.safeParse(Object.fromEntries(formData));
  if (!parsed.success) return { fieldErrors: fieldErrors(parsed.error) };
  const supabase = await createClient();
  await supabase.auth.resetPasswordForEmail(parsed.data.email, {
    redirectTo: `${siteUrl()}/auth/confirm`,
  });
  // Same message either way, so the form can't be used to discover accounts.
  return { message: "If that email has an account, a reset link is on its way." };
}

export async function updatePassword(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const parsed = newPasswordSchema.safeParse(Object.fromEntries(formData));
  if (!parsed.success) return { fieldErrors: fieldErrors(parsed.error) };
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return { error: "Your reset link has expired. Request a new one." };
  const { error } = await supabase.auth.updateUser({ password: parsed.data.password });
  if (error) return { error: error.message };
  const { data: profile } = await supabase.from("profiles").select("*").eq("id", user.id).single<Profile>();
  redirect(profile ? homeFor(profile) : "/");
}
