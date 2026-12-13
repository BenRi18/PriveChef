import "server-only";
import { cache } from "react";
import { cookies, headers } from "next/headers";
import { createClient } from "@/lib/supabase/server";
import { defaultVertical } from "@/lib/env";
import type { FeeRate, Vertical } from "@/lib/types";

/**
 * Which Privé site is this request for? Matches the hostname against
 * verticals.domain, then a ?site= / cookie preview, then DEFAULT_VERTICAL.
 */
export const getVertical = cache(async (): Promise<Vertical> => {
  const h = await headers();
  const c = await cookies();
  const host = h.get("x-site-host") ?? "";
  const preview = h.get("x-site-preview") ?? c.get("site_preview")?.value ?? null;

  const supabase = await createClient();
  const { data, error } = await supabase.from("verticals").select("*").eq("active", true).order("sort_order");
  if (error) throw new Error(`Couldn't load the site settings: ${error.message}`);
  const all = (data ?? []) as Vertical[];

  const chosen =
    all.find((v) => v.domain && (host === v.domain || host === `www.${v.domain}`)) ??
    (preview ? all.find((v) => v.slug === preview) : undefined) ??
    all.find((v) => v.slug === defaultVertical()) ??
    all[0];
  if (!chosen) throw new Error("No live site found. Run supabase/seed.sql.");
  return chosen;
});

export const getFeeRate = cache(async (verticalId: string): Promise<FeeRate | null> => {
  const supabase = await createClient();
  const { data } = await supabase.from("fee_rates").select("*").eq("vertical_id", verticalId).is("valid_to", null).maybeSingle();
  return (data as FeeRate) ?? null;
});
