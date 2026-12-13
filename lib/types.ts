// Row types for the tables in supabase/migrations (0001–0012).
// Swap for `supabase gen types typescript` output once the project is linked.

export type UserRole = "customer" | "freelancer" | "admin";
export type AccountStatus = "pending" | "approved" | "rejected" | "suspended";
export type TravelScope = "local" | "national" | "international";
export type BookingStatus = "requested" | "accepted" | "confirmed" | "completed" | "declined" | "cancelled" | "expired";
export type DocumentStatus = "pending" | "approved" | "rejected" | "expired" | "archived";
export type PaymentStatus = "pending" | "succeeded" | "failed";
export type MoneyStatus = "queued" | "processing" | "done" | "failed" | "cancelled";
export type PayoutKind = "job" | "travel" | "cancellation";
export type DisputeReason = "no_show" | "quality" | "safety" | "other";
export type TravelRelease = "none" | "requested" | "approved" | "rejected";

export interface Country {
  code: string;
  name: string;
  currency: string;
}

export interface Vertical {
  id: string;
  slug: string;
  site_name: string;
  domain: string | null;
  noun: string;
  noun_plural: string;
  price_unit: string;
  tagline: string | null;
  active: boolean;
  sort_order: number;
  respond_hours: number;
  pay_hours: number;
  charge_window_days: number;
  release_hours: number;
  full_refund_days: number;
  partial_refund_pct: number;
  no_refund_hours: number;
  strikes_to_suspend: number;
}

export interface FeeRate {
  id: string;
  vertical_id: string;
  commission_bps: number;
  customer_fee_bps: number;
  valid_from: string;
  valid_to: string | null;
}

export interface Profile {
  id: string;
  role: UserRole;
  status: AccountStatus;
  first_name: string;
  last_name: string;
  full_name: string;
  email: string;
  phone: string | null;
  country_code: string | null;
  city: string | null;
  created_at: string;
}

/** Readable freelancer columns (payout_provider / payout_account_id are hidden by the database). */
export interface Freelancer {
  profile_id: string;
  vertical_id: string;
  headline: string;
  bio: string;
  photo_path: string | null;
  base_country: string | null;
  base_city: string | null;
  travel_scope: TravelScope;
  languages: string[];
  years_experience: number | null;
  whatsapp: string | null;
  onboarding_step: number;
  jobs_completed: number;
  payouts_enabled: boolean;
}

export interface Customer {
  profile_id: string;
  marketing_opt_in: boolean;
}

export interface Service {
  id: string;
  freelancer_id: string;
  title: string;
  description: string;
  price_cents: number;
  currency: string;
  price_unit: string;
  min_quantity: number;
  active: boolean;
}

export interface DocumentType {
  id: string;
  vertical_id: string | null;
  code: string;
  name: string;
  help_text: string | null;
  has_expiry: boolean;
  required: boolean;
  sort_order: number;
}

export interface VerificationDocument {
  id: string;
  freelancer_id: string;
  document_type_id: string;
  file_path: string;
  expires_on: string | null;
  status: DocumentStatus;
  rejection_reason: string | null;
  uploaded_at: string;
}

/** Readable booking columns. arrival_code and address are hidden: use my_arrival_code() / booking_address(). */
export interface Booking {
  id: string;
  reference: string;
  vertical_id: string;
  customer_id: string;
  freelancer_id: string;
  service_id: string | null;
  event_date: string;
  start_time: string | null;
  quantity: number;
  country_code: string;
  city: string;
  requirements: string | null;
  notes: string | null;
  status: BookingStatus;
  freelancer_name: string | null;
  customer_name: string | null;
  service_title: string | null;
  unit_price_cents: number;
  price_unit: string;
  currency: string;
  needs_travel: boolean;
  travel_cost_cents: number;
  created_at: string;
  responded_at: string | null;
  cancelled_at: string | null;
  cancel_reason: string | null;
  cancelled_by_role: UserRole | null;
  completed_at: string | null;
  respond_by: string | null;
  accepted_at: string | null;
  pay_by: string | null;
  confirmed_at: string | null;
  subtotal_cents: number;
  commission_bps: number;
  customer_fee_bps: number;
  customer_fee_cents: number;
  commission_cents: number;
  total_cents: number;
  freelancer_cents: number;
  card_saved_at: string | null;
  charge_on: string | null;
  charge_retry_by: string | null;
  release_hours: number;
  full_refund_days: number;
  partial_refund_pct: number;
  no_refund_hours: number;
  arrival_attempts: number;
  arrived_at: string | null;
  customer_confirmed_at: string | null;
  release_after: string | null;
  released_at: string | null;
  travel_release: TravelRelease;
  travel_proof_path: string | null;
}

export interface Payment {
  id: string;
  booking_id: string;
  provider: string;
  amount_cents: number;
  currency: string;
  status: PaymentStatus;
  created_at: string;
  succeeded_at: string | null;
}

export interface Refund {
  id: string;
  booking_id: string;
  amount_cents: number;
  currency: string;
  reason: string;
  status: MoneyStatus;
  created_at: string;
  processed_at: string | null;
}

export interface Payout {
  id: string;
  booking_id: string;
  freelancer_id: string;
  kind: PayoutKind;
  amount_cents: number;
  currency: string;
  status: MoneyStatus;
  created_at: string;
  processed_at: string | null;
}

export interface Dispute {
  id: string;
  booking_id: string;
  raised_by: string | null;
  reason: DisputeReason;
  details: string;
  status: "open" | "resolved";
  outcome: "release" | "full_refund" | "partial_refund" | null;
  refund_cents: number | null;
  resolution_note: string | null;
  created_at: string;
  resolved_at: string | null;
}

/** Row returned by search_freelancers() — public-safe columns only. */
export interface FreelancerCard {
  id: string;
  display_name: string;
  headline: string;
  photo_path: string | null;
  base_country: string | null;
  base_city: string | null;
  travel_scope: TravelScope;
  languages: string[];
  jobs_completed: number;
  from_price_cents: number | null;
  currency: string | null;
  match_group: "local" | "travels" | "all";
}

/** Row returned by get_public_freelancer(). */
export interface PublicFreelancer {
  id: string;
  display_name: string;
  headline: string;
  bio: string;
  photo_path: string | null;
  base_country: string | null;
  base_city: string | null;
  travel_scope: TravelScope;
  languages: string[];
  years_experience: number | null;
  jobs_completed: number;
  vertical_slug: string;
  is_visible: boolean;
}

/** Standard return shape for every form action (works with useActionState). */
export type ActionState = { error?: string; message?: string; fieldErrors?: Record<string, string> } | null;
