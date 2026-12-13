import "server-only";
import { cache } from "react";
import { createClient } from "@/lib/supabase/server";
import type { Country } from "@/lib/types";

/** Countries from the database (ISO codes + currency), most-used first. */
export const getCountries = cache(async (): Promise<Country[]> => {
  const supabase = await createClient();
  const { data } = await supabase.from("countries").select("code,name,currency").eq("active", true).order("name");
  return (data ?? []) as Country[];
});

export async function countryName(code: string | null | undefined) {
  if (!code) return "";
  return (await getCountries()).find((c) => c.code === code)?.name ?? code;
}

export async function currencyFor(code: string | null | undefined) {
  return (await getCountries()).find((c) => c.code === code)?.currency ?? "EUR";
}

/** Map of code → name, for rendering many rows. */
export async function countryNames() {
  return new Map((await getCountries()).map((c) => [c.code, c.name]));
}
