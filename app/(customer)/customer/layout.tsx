import { requireCustomer } from "@/features/auth/session";
import { getVertical } from "@/features/verticals/queries";
import { PortalShell } from "@/components/layout/portal-shell";
import { aNoun } from "@/lib/format";

/** The gate runs once here, so every page below can assume a signed-in customer. */
export default async function CustomerLayout({ children }: { children: React.ReactNode }) {
  const [{ profile }, v] = await Promise.all([requireCustomer(), getVertical()]);
  const nav = [
    { href: "/customer", label: "Dashboard" },
    { href: "/browse", label: `Find ${aNoun(v)}` },
    { href: "/customer/bookings", label: "Bookings" },
    { href: "/customer/payments", label: "Payments" },
    { href: "/customer/settings", label: "Settings" },
  ];
  return <PortalShell nav={nav} root="/customer" name={profile.full_name || profile.email} context="Customer account">{children}</PortalShell>;
}
