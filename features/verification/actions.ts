"use server";
import { revalidatePath } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { requireFreelancer } from "@/features/auth/session";
import type { ActionState } from "@/lib/types";

const MAX_DOC = 8 * 1024 * 1024;
const ALLOWED = ["application/pdf", "image/jpeg", "image/png", "image/webp", "image/heic"];

export async function uploadDocument(typeId: string, _prev: ActionState, formData: FormData): Promise<ActionState> {
  const { profile } = await requireFreelancer();
  const file = formData.get("file") as File | null;
  const expires = String(formData.get("expires_on") ?? "") || null;
  const link = String(formData.get("link") ?? "").trim();

  const supabase = await createClient();
  let path: string;

  if (file && file.size > 0) {
    if (!ALLOWED.includes(file.type)) return { error: "Upload a PDF or a photo (JPG, PNG)." };
    if (file.size > MAX_DOC) return { error: "Files must be under 8 MB." };
    const ext = (file.name.split(".").pop() || "pdf").toLowerCase().replace(/[^a-z0-9]/g, "");
    path = `${profile.id}/${typeId}-${Date.now()}.${ext}`;
    const { error } = await supabase.storage.from("verification").upload(path, file, { contentType: file.type });
    if (error) return { error: "Upload failed. Please try again." };
  } else if (link) {
    // Portfolio-style documents can be a link instead of a file.
    if (!/^https?:\/\//i.test(link)) return { error: "Links must start with https://" };
    const blob = new Blob([link], { type: "text/plain" });
    path = `${profile.id}/${typeId}-${Date.now()}.url.txt`;
    const { error } = await supabase.storage.from("verification").upload(path, blob, { contentType: "text/plain" });
    if (error) return { error: "Couldn't save that link. Please try again." };
  } else {
    return { error: "Choose a file to upload." };
  }

  const { error } = await supabase.rpc("replace_verification_document", {
    p_type: typeId, p_path: path, p_expires: expires,
  });
  if (error) return { error: error.message };

  revalidatePath("/freelancer", "layout");
  return { message: "Uploaded — we'll review it within two working days." };
}
