"use server";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { requireFreelancer } from "@/features/auth/session";
import { fieldErrors } from "@/features/auth/schema";
import type { ActionState } from "@/lib/types";
import { locationSchema, parseLanguages, profileSchema } from "./schema";

const MAX_PHOTO = 5 * 1024 * 1024;

async function uploadPhoto(userId: string, file: File) {
  if (!file || file.size === 0) return { path: null as string | null };
  if (!file.type.startsWith("image/")) return { error: "Profile photo must be an image (JPG or PNG)." };
  if (file.size > MAX_PHOTO) return { error: "Profile photo must be under 5 MB." };
  const ext = (file.name.split(".").pop() || "jpg").toLowerCase().replace(/[^a-z0-9]/g, "");
  const path = `${userId}/avatar-${Date.now()}.${ext}`;
  const supabase = await createClient();
  const { error } = await supabase.storage.from("avatars").upload(path, file, { contentType: file.type, upsert: true });
  if (error) return { error: "Photo upload failed. Try a smaller image." };
  return { path };
}

/** Onboarding step 1 and the profile section of settings. */
export async function saveProfile(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const { profile } = await requireFreelancer();
  const parsed = profileSchema.safeParse(Object.fromEntries(formData));
  if (!parsed.success) return { fieldErrors: fieldErrors(parsed.error) };

  const photo = await uploadPhoto(profile.id, formData.get("photo") as File);
  if ("error" in photo && photo.error) return { fieldErrors: { photo: photo.error } };

  const supabase = await createClient();
  const update: Record<string, unknown> = {
    headline: parsed.data.headline,
    bio: parsed.data.bio,
    languages: parseLanguages(parsed.data.languages),
    years_experience: parsed.data.years_experience ?? null,
  };
  if (photo.path) update.photo_path = photo.path;

  const { error } = await supabase.from("freelancers").update(update).eq("profile_id", profile.id);
  if (error) return { error: error.message };

  revalidatePath("/freelancer", "layout");
  if (formData.get("onboarding")) {
    await supabase.rpc("set_onboarding_step", { p_step: 2 });
    redirect("/freelancer/onboarding?step=2");
  }
  return { message: "Profile saved." };
}

/** Onboarding step 2 and the location section of settings. */
export async function saveLocation(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const { profile } = await requireFreelancer();
  const parsed = locationSchema.safeParse(Object.fromEntries(formData));
  if (!parsed.success) return { fieldErrors: fieldErrors(parsed.error) };

  const supabase = await createClient();
  const { error } = await supabase.from("freelancers").update({
    base_country: parsed.data.base_country,
    base_city: parsed.data.base_city,
    travel_scope: parsed.data.travel_scope,
    whatsapp: parsed.data.whatsapp || null,
  }).eq("profile_id", profile.id);
  if (error) return { error: error.message };

  revalidatePath("/freelancer", "layout");
  if (formData.get("onboarding")) {
    await supabase.rpc("set_onboarding_step", { p_step: 3 });
    redirect("/freelancer/onboarding?step=3");
  }
  return { message: "Location and travel saved." };
}

export async function skipToStep(step: number) {
  await requireFreelancer();
  const supabase = await createClient();
  await supabase.rpc("set_onboarding_step", { p_step: step });
  redirect(step >= 5 ? "/freelancer/onboarding?step=done" : `/freelancer/onboarding?step=${step}`);
}
