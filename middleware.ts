import { NextResponse, type NextRequest } from "next/server";
import { updateSession } from "@/lib/supabase/middleware";

/**
 * 1. Passes the hostname through so the app can pick the vertical
 *    (getyourtopchef.com → chefs, getyourtopentertainer.com → entertainers…).
 * 2. `?site=<slug>` sets a cookie to preview another vertical locally
 *    (ignored on live sites, which have SITE_VERTICAL set).
 * 3. Keeps the Supabase session fresh.
 */
export async function middleware(request: NextRequest) {
  // An auth email whose link fell back to the bare Site URL
  // (https://getyourtopchef.com?token_hash=…): finish it at /auth/confirm.
  const sp = request.nextUrl.searchParams;
  if (sp.get("token_hash") && sp.get("type") && request.nextUrl.pathname !== "/auth/confirm") {
    // Built from SITE_URL: behind Hostinger's proxy the request's own URL is the internal 0.0.0.0:3000.
    const base = (process.env.SITE_URL || request.nextUrl.origin).replace(/\/+$/, "");
    return NextResponse.redirect(`${base}/auth/confirm${request.nextUrl.search}`, 307);
  }

  const headers = new Headers(request.headers);
  const host = (request.headers.get("x-forwarded-host") || request.headers.get("host") || "").split(":")[0];
  headers.set("x-site-host", host.toLowerCase());
  headers.set("x-path", request.nextUrl.pathname + request.nextUrl.search);

  const preview = request.nextUrl.searchParams.get("site");
  if (preview && /^[a-z0-9-]+$/.test(preview)) headers.set("x-site-preview", preview);

  const response = NextResponse.next({ request: { headers } });
  if (preview && /^[a-z0-9-]+$/.test(preview)) {
    response.cookies.set("site_preview", preview, { path: "/", sameSite: "lax", maxAge: 60 * 60 * 24 * 30 });
  }
  return updateSession(request, response);
}

export const config = {
  matcher: ["/((?!_next/static|_next/image|favicon.ico|.*\\.(?:svg|png|jpg|jpeg|webp|ico)$).*)"],
};
