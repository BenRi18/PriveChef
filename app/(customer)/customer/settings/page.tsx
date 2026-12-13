import { requireCustomer } from "@/features/auth/session";
import { AccountForm } from "@/features/account/components/account-form";
import { PageHeading } from "@/components/layout/portal-shell";
import { getCountries } from "@/features/countries/queries";

export default async function CustomerSettings() {
  const [{ profile, customer }, countries] = await Promise.all([requireCustomer(), getCountries()]);
  return (
    <>
      <PageHeading title="Settings" lede="Your details. Your country and city pre-fill new booking requests." />
      <div className="card" style={{ maxWidth: 620 }}><AccountForm profile={profile} marketing={customer?.marketing_opt_in ?? false} countries={countries} /></div>
    </>
  );
}
