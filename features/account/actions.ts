"use server";
import { revalidatePath } from "next/cache";
import { z } from "zod";
import { createClient } from "@/lib/supabase/server";
import { getSession } from "@/features/auth/session";
import { fieldErrors } from "@/features/auth/schema";
import type { ActionState } from "@/lib/types";

const accountSchema = z.object({
  first_name: z.string().trim().min(1, "Required").max(60),
  last_name: z.string().trim().min(1, "Required").max(60),
  phone: z.string().trim().max(30).optional().default(""),
  country_code: z.string().trim().toUpperCase().regex(/^([A-Z]{2})?$/, "Choose a country").optional().default(""),
  city: z.string().trim().max(80).optional().default(""),
});

/** Name and contact details — shared by customers and freelancers. */
export async function updateAccount(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const s = await getSession();
  if (!s) return { error: "Please sign in again." };
  const parsed = accountSchema.safeParse(Object.fromEntries(formData));
  if (!parsed.success) return { fieldErrors: fieldErrors(parsed.error) };
  const supabase = await createClient();
  const { error } = await supabase.from("profiles").update({
    ...parsed.data, phone: parsed.data.phone || null, country_code: parsed.data.country_code || null, city: parsed.data.city || null,
  }).eq("id", s.profile.id);
  if (error) return { error: error.message };
  if (s.profile.role === "customer") {
    await supabase.from("customers").update({
      marketing_opt_in: formData.get("marketing_opt_in") === "on",
    }).eq("profile_id", s.profile.id);
  }
  revalidatePath("/", "layout");
  return { message: "Details saved." };
}
