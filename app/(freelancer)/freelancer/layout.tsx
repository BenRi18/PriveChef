import { requireFreelancer } from "@/features/auth/session";
import { getVertical } from "@/features/verticals/queries";
import { PortalShell } from "@/components/layout/portal-shell";
import { createClient } from "@/lib/supabase/server";

/** Pending freelancers can use the portal — they need it to finish onboarding. */
export default async function FreelancerLayout({ children }: { children: React.ReactNode }) {
  const [{ profile }, v] = await Promise.all([requireFreelancer(), getVertical()]);
  const supabase = await createClient();
  const [{ data: visible }, { count: requests }] = await Promise.all([
    supabase.rpc("freelancer_is_visible", { p_freelancer: profile.id }),
    supabase.from("bookings").select("id", { count: "exact", head: true }).eq("freelancer_id", profile.id).eq("status", "requested"),
  ]);
  const nav = [
    { href: "/freelancer", label: "Dashboard" },
    { href: "/freelancer/bookings", label: "Bookings", count: requests ?? 0 },
    { href: "/freelancer/services", label: v.slug === "chefs" ? "Menus and prices" : "Services and prices" },
    { href: "/freelancer/payouts", label: "Payouts" },
    { href: "/freelancer/verification", label: "Documents" },
    { href: "/freelancer/settings", label: "Profile and settings" },
  ];
  const context = visible ? "Visible in search" : profile.status === "pending" ? "Application in review" : "Hidden from search";
  return <PortalShell nav={nav} root="/freelancer" name={profile.full_name || profile.email} context={context}>{children}</PortalShell>;
}
