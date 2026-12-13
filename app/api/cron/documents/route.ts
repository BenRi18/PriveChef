import { createAdminClient } from "@/lib/supabase/admin";

/** Daily: hides freelancers whose required documents have expired. Same auth as /api/cron/payments. */
export async function GET(request: Request) {
  const secret = process.env.CRON_SECRET;
  if (!secret || request.headers.get("authorization") !== `Bearer ${secret}`) {
    return Response.json({ error: "Unauthorised" }, { status: 401 });
  }
  const { data, error } = await createAdminClient().rpc("expire_documents");
  if (error) return Response.json({ error: error.message }, { status: 500 });
  return Response.json({ expired: data });
}
