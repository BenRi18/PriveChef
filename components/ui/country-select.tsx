import type { Country } from "@/lib/types";

const POPULAR = ["ES", "GB", "PT", "FR", "IT", "IE", "DE", "NL", "US"];

/** Values are ISO codes ("GB"); labels are names. Pass the list from getCountries(). */
export function CountrySelect({
  countries, name = "country_code", defaultValue, required, allowAny, id,
}: { countries: Country[]; name?: string; defaultValue?: string | null; required?: boolean; allowAny?: boolean; id?: string }) {
  const popular = POPULAR.map((c) => countries.find((x) => x.code === c)).filter(Boolean) as Country[];
  return (
    <select id={id ?? name} name={name} defaultValue={defaultValue ?? ""} required={required}>
      <option value="">{allowAny ? "Any country" : "Choose a country"}</option>
      <optgroup label="Popular">
        {popular.map((c) => <option key={`p-${c.code}`} value={c.code}>{c.name}</option>)}
      </optgroup>
      <optgroup label="All countries">
        {countries.map((c) => <option key={c.code} value={c.code}>{c.name}</option>)}
      </optgroup>
    </select>
  );
}
