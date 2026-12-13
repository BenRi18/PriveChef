import { NextResponse, type NextRequest } from "next/server";
import { updateSession } from "@/lib/supabase/middleware";

/**
 * 1. Passes the hostname through so the app can pick the vertical
 *    (privechef.com → chefs, privestage.com → entertainers…).
 * 2. `?site=<slug>` sets a cookie to preview another vertical on localhost.
 * 3. Keeps the Supabase session fresh.
 */
export async function middleware(request: NextRequest) {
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
