import "server-only";
import { createClient } from "@/lib/supabase/server";
import type { FreelancerCard, PublicFreelancer, Service } from "@/lib/types";

export async function searchFreelancers(vertical: string, opts: { country?: string; city?: string; limit?: number } = {}) {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("search_freelancers", {
    p_vertical: vertical,
    p_country: opts.country || null,
    p_city: opts.city || null,
    p_limit: opts.limit ?? 60,
  });
  if (error) throw new Error(error.message);
  return (data ?? []) as FreelancerCard[];
}

export async function getPublicFreelancer(id: string) {
  const supabase = await createClient();
  const { data } = await supabase.rpc("get_public_freelancer", { p_id: id });
  return ((data ?? []) as PublicFreelancer[])[0] ?? null;
}

export async function getPublicServices(freelancerId: string) {
  const supabase = await createClient();
  const { data } = await supabase
    .from("services").select("*").eq("freelancer_id", freelancerId).eq("active", true).order("price_cents");
  return (data ?? []) as Service[];
}
