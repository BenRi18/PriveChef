import "server-only";
import { createClient } from "@/lib/supabase/server";
import type { DocumentType, VerificationDocument } from "@/lib/types";

export type DocumentSlot = { type: DocumentType; doc: VerificationDocument | null; state: string };

/** Every document type this freelancer's vertical asks for, with the live upload (if any). */
export async function myDocumentSlots(freelancerId: string, verticalId: string): Promise<DocumentSlot[]> {
  const supabase = await createClient();
  const [{ data: types }, { data: docs }] = await Promise.all([
    supabase.from("document_types").select("*")
      .or(`vertical_id.is.null,vertical_id.eq.${verticalId}`).order("sort_order"),
    supabase.from("verification_documents").select("*")
      .eq("freelancer_id", freelancerId).neq("status", "archived"),
  ]);
  const byType = new Map((docs ?? []).map((d) => [d.document_type_id as string, d as VerificationDocument]));
  const today = new Date().toISOString().slice(0, 10);
  return ((types ?? []) as DocumentType[]).map((type) => {
    const doc = byType.get(type.id) ?? null;
    let state: string = doc ? doc.status : "missing";
    if (doc?.status === "approved" && doc.expires_on && doc.expires_on < today) state = "expired";
    return { type, doc, state };
  });
}

export function verificationProgress(slots: DocumentSlot[]) {
  const required = slots.filter((s) => s.type.required);
  return {
    required: required.length,
    approved: required.filter((s) => s.state === "approved").length,
    uploaded: required.filter((s) => s.state !== "missing").length,
    needsAction: required.filter((s) => ["missing", "rejected", "expired"].includes(s.state)),
  };
}
