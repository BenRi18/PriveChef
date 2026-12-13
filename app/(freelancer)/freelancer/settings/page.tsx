import Link from "next/link";
import { requireFreelancer } from "@/features/auth/session";
import { getVertical } from "@/features/verticals/queries";
import { ProfileForm } from "@/features/freelancers/components/profile-form";
import { LocationForm } from "@/features/freelancers/components/location-form";
import { AccountForm } from "@/features/account/components/account-form";
import { PageHeading } from "@/components/layout/portal-shell";
import { getCountries } from "@/features/countries/queries";

export default async function FreelancerSettings() {
  const [{ profile, freelancer: f }, v, countries] = await Promise.all([requireFreelancer(), getVertical(), getCountries()]);
  return (
    <>
      <PageHeading title="Profile & settings" lede="What customers see, where you work, and your account details." action={<Link href={`/profile/${profile.id}`} className="btn btn-quiet">Preview profile</Link>} />
      <div className="stack" style={{ maxWidth: 680 }}>
        <section className="card"><h2 style={{ fontSize: 21, marginBottom: 14 }}>Public profile</h2><ProfileForm f={f} noun={v.noun} /></section>
        <section className="card"><h2 style={{ fontSize: 21, marginBottom: 14 }}>Location & travel</h2><LocationForm f={f} phone={profile.phone} countries={countries} /></section>
        <section className="card"><h2 style={{ fontSize: 21, marginBottom: 14 }}>Account</h2><AccountForm profile={profile} countries={countries} /></section>
      </div>
    </>
  );
}
