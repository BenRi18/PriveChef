import "server-only";
import { createClient } from "@/lib/supabase/server";
import type { Service } from "@/lib/types";

export async function listMyServices(freelancerId: string): Promise<Service[]> {
  const supabase = await createClient();
  const { data } = await supabase.from("services").select("*").eq("freelancer_id", freelancerId).order("created_at");
  return (data ?? []) as Service[];
}
