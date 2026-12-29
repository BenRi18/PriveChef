import { type NextRequest } from "next/server";
import { cookies } from "next/headers";
import type { EmailOtpType } from "@supabase/supabase-js";
import { createClient } from "@/lib/supabase/server";
import { safeNext } from "@/features/auth/schema";
import { homeFor } from "@/features/auth/session";
import type { Profile } from "@/lib/types";

/**
 * Lands every link in Supabase's auth emails (sign-up, password reset,
 * email change, magic link, invite).
 *
 * Uses token_hash rather than the PKCE `code` that /auth/callback exchanges:
 * a code only works in the browser that started the sign-up, so someone who
 * registers on a laptop and opens the email on their phone would fail. The
 * hash works from any device. /auth/callback stays for Google sign-in.
 *
 * Redirects are relative on purpose: behind Hostinger's proxy request.url is
 * the internal 0.0.0.0:3000 address.
 */
const TYPES: EmailOtpType[] = ["signup", "email", "recovery", "email_change", "magiclink", "invite"];

function go(location: string) {
  return new Response(null, { status: 303, headers: { Location: location, "Cache-Control": "no-store" } });
}

export async function GET(request: NextRequest) {
  const sp = request.nextUrl.searchParams;
  const token_hash = sp.get("token_hash");
  const type = sp.get("type") as EmailOtpType | null;

  if (!token_hash || !type || !TYPES.includes(type)) return go("/login?error=link");

  const supabase = await createClient();
  const { data, error } = await supabase.auth.verifyOtp({ token_hash, type });
  if (error || !data.user) return go("/login?error=link");

  if (type === "recovery") return go("/reset-password");

  const explicit = sp.get("next") ?? (await cookies()).get("after_confirm")?.value;
  if (explicit) {
    (await cookies()).delete("after_confirm");
    return go(safeNext(explicit, "/"));
  }

  const { data: profile } = await supabase.from("profiles").select("*").eq("id", data.user.id).single<Profile>();
  if (!profile) return go("/");
  // New freelancers go straight to setting up their profile.
  if (profile.role === "freelancer" && (type === "signup" || type === "email")) return go("/freelancer/onboarding");
  return go(homeFor(profile));
}
