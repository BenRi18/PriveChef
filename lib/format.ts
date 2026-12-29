export function money(cents: number | null | undefined, currency = "EUR") {
  if (cents == null) return "—";
  const whole = cents % 100 === 0;
  return new Intl.NumberFormat("en-GB", {
    style: "currency",
    currency,
    minimumFractionDigits: whole ? 0 : 2,
    maximumFractionDigits: 2,
  }).format(cents / 100);
}

export function toCents(input: string) {
  const n = Number(String(input).replace(/[^0-9.]/g, ""));
  return Number.isFinite(n) ? Math.round(n * 100) : NaN;
}

export function dateLong(iso: string | null | undefined) {
  if (!iso) return "—";
  const d = new Date(iso.length === 10 ? `${iso}T12:00:00` : iso);
  return d.toLocaleDateString("en-GB", { weekday: "short", day: "numeric", month: "short", year: "numeric" });
}

export function dateShort(iso: string | null | undefined) {
  if (!iso) return "—";
  const d = new Date(iso.length === 10 ? `${iso}T12:00:00` : iso);
  return d.toLocaleDateString("en-GB", { day: "numeric", month: "short", year: "numeric" });
}

export function time(t: string | null | undefined) {
  return t ? t.slice(0, 5) : "";
}

export function todayISO() {
  return new Date().toISOString().slice(0, 10);
}

export function pct(bps: number) {
  return `${(bps / 100).toLocaleString("en-GB", { maximumFractionDigits: 2 })}%`;
}

export function dateTime(iso: string | null | undefined) {
  if (!iso) return "—";
  return new Date(iso).toLocaleString("en-GB", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" });
}

/** Start of the booking, as the database computes it (date + time, treated as UTC). */
export function bookingStart(b: { event_date: string; start_time: string | null }) {
  return new Date(`${b.event_date}T${(b.start_time ?? "12:00:00").slice(0, 8).padEnd(8, ":00")}Z`);
}

export function isPerUnit(unit: string) {
  return /person|guest|hour/i.test(unit);
}

export function travelLabel(scope: string) {
  return scope === "international" ? "Travels internationally" : scope === "national" ? "Travels nationwide" : "Local bookings";
}

export function initials(name: string) {
  return name.split(/\s+/).filter(Boolean).slice(0, 2).map((p) => p[0]?.toUpperCase()).join("");
}

export function capitalise(s: string) {
  return s.charAt(0).toUpperCase() + s.slice(1);
}

export function avatarUrl(path: string | null | undefined) {
  if (!path) return null;
  return `${process.env.NEXT_PUBLIC_SUPABASE_URL}/storage/v1/object/public/avatars/${path}`;
}

/** "a chef", "an entertainer", "a photographer". */
export function aNoun(v: { noun: string }) {
  return `${/^[aeiou]/i.test(v.noun) ? "an" : "a"} ${v.noun}`;
}
