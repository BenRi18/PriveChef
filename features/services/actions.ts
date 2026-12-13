"use server";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { requireFreelancer } from "@/features/auth/session";
import { fieldErrors } from "@/features/auth/schema";
import { currencyFor } from "@/features/countries/queries";
import type { ActionState } from "@/lib/types";
import { serviceSchema } from "./schema";

/** Prices are in the freelancer's local currency (from their base country). */
export async function createService(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const { profile, freelancer } = await requireFreelancer();
  const parsed = serviceSchema.safeParse(Object.fromEntries(formData));
  if (!parsed.success) return { fieldErrors: fieldErrors(parsed.error) };

  const supabase = await createClient();
  const { error } = await supabase.from("services").insert({
    freelancer_id: profile.id,
    title: parsed.data.title,
    description: parsed.data.description,
    price_cents: parsed.data.price,
    price_unit: parsed.data.price_unit,
    min_quantity: parsed.data.min_quantity,
    currency: await currencyFor(freelancer.base_country ?? profile.country_code),
  });
  if (error) return { error: error.message };

  revalidatePath("/freelancer/services");
  if (formData.get("onboarding")) {
    await supabase.rpc("set_onboarding_step", { p_step: 4 });
    redirect("/freelancer/onboarding?step=4");
  }
  return { message: "Added. It appears on your profile straight away." };
}

/** Edits apply to new requests only — every booking keeps the price it was made at. */
export async function updateService(serviceId: string, _prev: ActionState, formData: FormData): Promise<ActionState> {
  await requireFreelancer();
  const parsed = serviceSchema.safeParse(Object.fromEntries(formData));
  if (!parsed.success) return { fieldErrors: fieldErrors(parsed.error) };
  const supabase = await createClient();
  const { error } = await supabase.from("services").update({
    title: parsed.data.title, description: parsed.data.description, price_cents: parsed.data.price,
    price_unit: parsed.data.price_unit, min_quantity: parsed.data.min_quantity,
  }).eq("id", serviceId);
  if (error) return { error: error.message };
  revalidatePath("/freelancer/services");
  return { message: "Saved. Bookings you've already accepted keep their price." };
}

export async function setServiceActive(serviceId: string, active: boolean) {
  await requireFreelancer();
  const supabase = await createClient();
  await supabase.from("services").update({ active }).eq("id", serviceId);
  revalidatePath("/freelancer/services");
}
