import "server-only";
import { cache } from "react";
import { cookies, headers } from "next/headers";
import { createClient } from "@/lib/supabase/server";
import { defaultVertical, lockedVertical } from "@/lib/env";
import type { FeeRate, Vertical } from "@/lib/types";

/**
 * Which Get Your Top site is this request for?
 *   SITE_VERTICAL set → always that site (each live site is its own Hostinger
 *   app, so getyourtopchef.com can never show another site's pages)
 *   otherwise         → hostname vs verticals.domain, then ?site= / cookie
 *                       preview (local testing), then DEFAULT_VERTICAL.
 */
export const getVertical = cache(async (): Promise<Vertical> => {
  const h = await headers();
  const c = await cookies();
  const host = h.get("x-site-host") ?? "";
  const preview = h.get("x-site-preview") ?? c.get("site_preview")?.value ?? null;

  const supabase = await createClient();
  const { data, error } = await supabase.from("verticals").select("*").eq("active", true).order("sort_order");
  if (error) throw new Error(`Couldn't load the site settings: ${error.message}${error.details ? ` (${error.details})` : ""}`);
  const all = (data ?? []) as Vertical[];

  const locked = lockedVertical();
  const chosen = locked ? all.find((v) => v.slug === locked) : (
    all.find((v) => v.domain && (host === v.domain || host === `www.${v.domain}`)) ??
    (preview ? all.find((v) => v.slug === preview) : undefined) ??
    all.find((v) => v.slug === defaultVertical()) ??
    all[0]);
  if (!chosen) throw new Error(locked ? `SITE_VERTICAL "${locked}" isn't a live site` : "No live site found. Run supabase/seed.sql.");
  return chosen;
});

export const getFeeRate = cache(async (verticalId: string): Promise<FeeRate | null> => {
  const supabase = await createClient();
  const { data } = await supabase.from("fee_rates").select("*").eq("vertical_id", verticalId).is("valid_to", null).maybeSingle();
  return (data as FeeRate) ?? null;
});

/** The other live sites in the family that have a domain: the "also from us" links. */
export const getSisterSites = cache(async (): Promise<Vertical[]> => {
  const v = await getVertical();
  const supabase = await createClient();
  const { data } = await supabase.from("verticals").select("*").eq("active", true).not("domain", "is", null).order("sort_order");
  return ((data ?? []) as Vertical[]).filter((x) => x.id !== v.id);
});

/** https://getyourtopentertainer.com — where another site in the family lives. */
export function siteHref(v: Pick<Vertical, "domain">, path = "") {
  return v.domain ? `https://${v.domain}${path}` : null;
}

/** Finds a site by id or slug (for sending someone to the site their booking or profile belongs to). */
export async function findVertical(by: { id?: string; slug?: string }): Promise<Vertical | null> {
  const supabase = await createClient();
  const q = supabase.from("verticals").select("*");
  const { data } = await (by.id ? q.eq("id", by.id) : q.eq("slug", by.slug ?? "")).maybeSingle();
  return (data as Vertical) ?? null;
}
