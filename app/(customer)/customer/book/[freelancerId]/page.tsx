import Link from "next/link";
import { notFound } from "next/navigation";
import { requireCustomer } from "@/features/auth/session";
import { getFeeRate, getVertical } from "@/features/verticals/queries";
import { getPublicFreelancer, getPublicServices } from "@/features/freelancers/queries";
import { countryName, getCountries } from "@/features/countries/queries";
import { BookingForm } from "@/features/bookings/components/booking-form";
import { PageHeading } from "@/components/layout/portal-shell";
import { ensureOnThisSite } from "@/features/verticals/guards";

type Props = { params: Promise<{ freelancerId: string }>; searchParams: Promise<{ service?: string }> };

export default async function BookPage({ params, searchParams }: Props) {
  const [{ freelancerId }, sp, { profile }, v, countries] = await Promise.all([params, searchParams, requireCustomer(), getVertical(), getCountries()]);
  if (!/^[0-9a-f-]{36}$/.test(freelancerId)) notFound();
  const f = await getPublicFreelancer(freelancerId);
  if (!f || !f.is_visible) notFound();
  await ensureOnThisSite({ slug: f.vertical_slug }, `/customer/book/${freelancerId}`);
  const [services, rate, base] = await Promise.all([getPublicServices(freelancerId), getFeeRate(v.id), countryName(f.base_country)]);
  const first = f.display_name.split(" ")[0];

  const travelNote =
    f.travel_scope === "local" ? `${first} works in and around ${f.base_city ?? "their city"}, ${base}.`
      : f.travel_scope === "national" ? `${first} travels anywhere in ${base}. If you're outside ${f.base_city}, they'll add a travel cost to the price.`
      : `${first} travels internationally. If you're outside ${f.base_city}, they'll add a travel cost to the price before you pay.`;

  return (
    <>
      <Link href={`/profile/${freelancerId}`} className="back-link">← Back to {f.display_name}</Link>
      <PageHeading title={`Request a booking with ${f.display_name}`} lede="Free to send. You'll see the full price before anything is charged." />
      <BookingForm
        freelancerId={freelancerId}
        freelancerName={f.display_name}
        services={services}
        defaults={{
          service: services.some((s) => s.id === sp.service) ? sp.service : undefined,
          country: f.travel_scope === "international" ? profile.country_code : f.base_country,
          city: f.travel_scope === "international" ? profile.city : null,
        }}
        feeBps={rate?.customer_fee_bps ?? 0}
        countries={countries}
        quantityLabel={/person|guest/i.test(v.price_unit) ? "Guests" : "Hours / quantity"}
        travelNote={travelNote}
        respondHours={v.respond_hours}
      />
    </>
  );
}
