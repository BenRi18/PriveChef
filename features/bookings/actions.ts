"use server";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { requireCustomer, requireFreelancer } from "@/features/auth/session";
import { fieldErrors } from "@/features/auth/schema";
import { toCents } from "@/lib/format";
import type { ActionState } from "@/lib/types";
import { bookingRequestSchema, REASONS } from "./schema";

/** Customer asks for a booking. Nothing is charged. */
export async function requestBooking(_prev: ActionState, formData: FormData): Promise<ActionState> {
  await requireCustomer();
  const parsed = bookingRequestSchema.safeParse(Object.fromEntries(formData));
  if (!parsed.success) return { fieldErrors: fieldErrors(parsed.error) };
  const d = parsed.data;
  const supabase = await createClient();
  const { data: id, error } = await supabase.rpc("request_booking", {
    p_freelancer: d.freelancer_id, p_service: d.service_id ?? null, p_date: d.event_date, p_time: d.start_time ?? null,
    p_quantity: d.quantity, p_country: d.country_code, p_city: d.city, p_address: d.address,
    p_requirements: d.requirements, p_notes: d.notes,
  });
  if (error) return { error: error.message };
  revalidatePath("/customer", "layout");
  redirect(`/customer/bookings/${id}?sent=1`);
}

/** Freelancer accepts (fixing the price and any travel) or declines. */
export async function respondToBooking(bookingId: string, accept: boolean, _prev: ActionState, formData: FormData): Promise<ActionState> {
  await requireFreelancer();
  const travelRaw = String(formData.get("travel") ?? "").trim();
  const travel = travelRaw ? toCents(travelRaw) : 0;
  if (!Number.isFinite(travel) || travel < 0) return { fieldErrors: { travel: "Enter a travel cost, or leave it blank" } };
  const priceRaw = String(formData.get("price") ?? "").trim();
  const price = priceRaw ? toCents(priceRaw) : null;
  if (price !== null && (!Number.isFinite(price) || price < 100)) return { fieldErrors: { price: "Enter your price for this booking" } };

  const supabase = await createClient();
  const { error } = await supabase.rpc("respond_to_booking", {
    p_booking: bookingId, p_accept: accept, p_travel_cents: travel, p_subtotal_cents: price,
  });
  if (error) return { error: error.message };
  revalidatePath("/freelancer", "layout");
  redirect(`/freelancer/bookings/${bookingId}?done=${accept ? "accepted" : "declined"}`);
}

/** Either side cancels. The database applies the refund rules and returns the refund. */
export async function cancelBooking(bookingId: string, back: string, _prev: ActionState, formData: FormData): Promise<ActionState> {
  const reason = String(formData.get("reason") ?? "").trim();
  if (reason.length < 3) return { fieldErrors: { reason: "Let the other side know why" } };
  const supabase = await createClient();
  const { error } = await supabase.rpc("cancel_booking", { p_booking: bookingId, p_reason: reason });
  if (error) return { error: error.message };
  revalidatePath(back);
  redirect(`${back}?done=cancelled`);
}

/** Freelancer enters the customer's 4-digit code on arrival. */
export async function checkIn(bookingId: string, _prev: ActionState, formData: FormData): Promise<ActionState> {
  await requireFreelancer();
  const code = String(formData.get("code") ?? "").replace(/\D/g, "");
  if (code.length !== 4) return { fieldErrors: { code: "Enter the 4 digits the customer shows you" } };
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("check_in", { p_booking: bookingId, p_code: code });
  if (error) return { error: error.message };
  if (!data) return { error: "That code doesn't match. Check it with the customer and try again." };
  revalidatePath(`/freelancer/bookings/${bookingId}`);
  return { message: "Checked in. Enjoy the booking." };
}

/** Customer is happy: release the payment at the next run instead of waiting. */
export async function confirmAllWentWell(bookingId: string) {
  await requireCustomer();
  const supabase = await createClient();
  const { error } = await supabase.rpc("confirm_all_went_well", { p_booking: bookingId });
  if (error) throw new Error(error.message);
  revalidatePath(`/customer/bookings/${bookingId}`);
}

export async function reportProblem(bookingId: string, _prev: ActionState, formData: FormData): Promise<ActionState> {
  await requireCustomer();
  const reason = String(formData.get("reason") ?? "");
  const details = String(formData.get("details") ?? "").trim();
  if (!(reason in REASONS)) return { fieldErrors: { reason: "Choose what went wrong" } };
  if (reason !== "no_show" && details.length < 10) return { fieldErrors: { details: "Tell us what happened so we can look into it" } };
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("report_problem", { p_booking: bookingId, p_reason: reason, p_details: details });
  if (error) return { error: error.message };
  revalidatePath(`/customer/bookings/${bookingId}`);
  return {
    message: data === "refunded"
      ? "You've been refunded in full. It can take a few days to reach your card."
      : "Thanks. Payment to the freelancer is on hold while we look into it. We'll be in touch.",
  };
}

const MAX_PROOF = 8 * 1024 * 1024;
const PROOF_TYPES = ["application/pdf", "image/jpeg", "image/png", "image/webp", "image/heic"];

/** Freelancer flying in uploads their travel booking to get travel paid early. */
export async function submitTravelProof(bookingId: string, _prev: ActionState, formData: FormData): Promise<ActionState> {
  const { profile } = await requireFreelancer();
  const file = formData.get("file") as File | null;
  if (!file || file.size === 0) return { fieldErrors: { file: "Choose your flight or travel booking" } };
  if (!PROOF_TYPES.includes(file.type)) return { fieldErrors: { file: "Upload a PDF or a photo" } };
  if (file.size > MAX_PROOF) return { fieldErrors: { file: "Files must be under 8 MB" } };
  const ext = (file.name.split(".").pop() || "pdf").toLowerCase().replace(/[^a-z0-9]/g, "");
  const path = `${profile.id}/travel-${bookingId}-${Date.now()}.${ext}`;
  const supabase = await createClient();
  const { error: upErr } = await supabase.storage.from("verification").upload(path, file, { contentType: file.type });
  if (upErr) return { error: "Upload failed. Please try again." };
  const { error } = await supabase.rpc("submit_travel_proof", { p_booking: bookingId, p_path: path });
  if (error) return { error: error.message };
  revalidatePath(`/freelancer/bookings/${bookingId}`);
  return { message: "Sent. Once we've checked it, your travel money is paid out." };
}
