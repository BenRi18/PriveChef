"use client";
import { createBrowserClient } from "@supabase/ssr";

/** Browser client — used only for direct-to-storage uploads. */
export function createClient() {
  return createBrowserClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL!,
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!,
  );
}
