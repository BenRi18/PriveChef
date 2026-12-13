import { type NextRequest } from "next/server";
import { createClient } from "@/lib/supabase/server";
import { safeNext } from "@/features/auth/schema";

/**
 * Lands email-confirmation, password-reset and Google sign-in links.
 * Redirects are relative on purpose: behind Hostinger's proxy request.url is
 * the internal address (0.0.0.0:3000), which Brighttemp leaked to users.
 */
export async function GET(request: NextRequest) {
  const code = request.nextUrl.searchParams.get("code");
  const next = safeNext(request.nextUrl.searchParams.get("next"), "/");

  if (code) {
    const supabase = await createClient();
    const { error } = await supabase.auth.exchangeCodeForSession(code);
    if (!error) return new Response(null, { status: 303, headers: { Location: next } });
  }
  return new Response(null, { status: 303, headers: { Location: "/login?error=link" } });
}
