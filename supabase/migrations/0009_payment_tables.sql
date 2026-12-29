-- 0009 · Payment tables
--
-- Money never sits in the platform's bank account. A licensed provider (Stripe
-- Connect, Mangopay, Adyen…) takes the customer's payment, holds it, and
-- pays the freelancer when told to. These tables record what was agreed and
-- what the provider did; a server worker carries out the queued refunds and
-- payouts and writes the results back.
--
-- Money model (all in the booking's currency, in cents):
--   service subtotal  = freelancer's price (× guests/hours where it's per unit)
--   travel            = quoted by the freelancer when accepting
--   customer fee      = customer_fee_bps of the subtotal   → platform
--   commission        = commission_bps of the subtotal     → platform
--   customer pays     = subtotal + travel + customer fee
--   freelancer gets   = subtotal − commission + travel
-- Percentages work in every currency, which a flat €15 fee did not.

-- ---------------------------------------------------------------- fee rates
-- Replaces the flat booking fee. Versioned like Brighttemp: a change closes
-- the old row and opens a new one; each booking stores the rates it used.
create table public.fee_rates (
  id                uuid primary key default gen_random_uuid(),
  vertical_id       uuid not null references public.verticals(id),
  commission_bps    int  not null check (commission_bps between 0 and 5000),    -- 1200 = 12%
  customer_fee_bps  int  not null check (customer_fee_bps between 0 and 5000),  -- 500 = 5%
  valid_from        timestamptz not null default now(),
  valid_to          timestamptz,
  created_by        uuid references public.profiles(id)
);
create unique index fee_rates_one_current on public.fee_rates (vertical_id) where valid_to is null;

insert into public.fee_rates (vertical_id, commission_bps, customer_fee_bps)
select id, 1200, 500 from public.verticals v
where not exists (select 1 from public.fee_rates f where f.vertical_id = v.id and f.valid_to is null);

-- ---------------------------------------------------------------- policy per site
-- The timings and cancellation tiers. Copied onto each booking when it's
-- accepted, so changing a policy never changes a booking already agreed.
alter table public.verticals
  add column respond_hours           int not null default 72  check (respond_hours between 1 and 336),  -- freelancer must reply within
  add column pay_hours               int not null default 48  check (pay_hours between 1 and 336),      -- customer must pay within, after acceptance
  add column charge_window_days      int not null default 30  check (charge_window_days between 1 and 80),
      -- bookings further out than this save the card and charge it this many days before;
      -- kept under the provider's ~90-day holding limit
  add column release_hours           int not null default 48  check (release_hours between 0 and 336),   -- after the event, unless a problem is reported
  add column full_refund_days        int not null default 7   check (full_refund_days >= 0),
  add column partial_refund_pct      int not null default 50  check (partial_refund_pct between 0 and 100),
  add column no_refund_hours         int not null default 48  check (no_refund_hours >= 0),
  add column strikes_to_suspend      int not null default 2   check (strikes_to_suspend >= 1),
  add constraint verticals_refund_tiers check (no_refund_hours <= full_refund_days * 24),
  -- the card must be charged before the full-refund window closes
  add constraint verticals_charge_before_tiers check (charge_window_days > full_refund_days);

-- ---------------------------------------------------------------- accounts at the provider
-- Written only by the server (webhooks), never by users.
alter table public.freelancers
  add column payout_provider    text,
  add column payout_account_id  text unique,
  add column payouts_enabled    boolean not null default false;   -- provider has verified them for payouts

alter table public.customers
  add column provider_customer_id text unique;

-- ---------------------------------------------------------------- bookings
-- The old flat-fee columns go; the new money and safeguard columns arrive.
alter table public.bookings
  drop column booking_fee_id,
  drop column booking_fee_cents,
  drop column booking_fee_currency;
drop function if exists public.current_booking_fee(uuid);
drop function if exists public.admin_set_booking_fee(uuid, int, text);
drop table public.booking_fees;

alter table public.bookings
  -- deadlines
  add column respond_by              timestamptz,
  add column accepted_at             timestamptz,
  add column pay_by                  timestamptz,
  add column confirmed_at            timestamptz,
  -- money, fixed when the freelancer accepts
  add column subtotal_cents          int not null default 0 check (subtotal_cents >= 0),
  add column fee_rate_id             uuid references public.fee_rates(id),
  add column commission_bps          int not null default 0,
  add column customer_fee_bps        int not null default 0,
  add column customer_fee_cents      int not null default 0 check (customer_fee_cents >= 0),
  add column commission_cents        int not null default 0 check (commission_cents >= 0),
  add column total_cents             int not null default 0 check (total_cents >= 0),       -- what the customer pays
  add column freelancer_cents        int not null default 0 check (freelancer_cents >= 0),  -- what the freelancer gets
  -- how it's collected
  add column card_saved_at           timestamptz,       -- far-off booking: card stored, charged later
  add column charge_on               date,              -- when to charge a saved card
  add column charge_retry_by         timestamptz,       -- set when a scheduled charge fails
  -- policy copied from the site at acceptance
  add column release_hours           int not null default 48,
  add column full_refund_days        int not null default 7,
  add column partial_refund_pct      int not null default 50,
  add column no_refund_hours         int not null default 48,
  -- proof of arrival
  add column arrival_code            char(4),           -- shown only to the customer
  add column arrival_attempts        int not null default 0,
  add column arrived_at              timestamptz,
  add column customer_confirmed_at   timestamptz,       -- customer tapped "all went well"
  -- release
  add column release_after           timestamptz,
  add column released_at             timestamptz,
  -- travel paid early
  add column travel_release          public.travel_release not null default 'none',
  add column travel_proof_path       text,
  add column cancelled_by_role       public.user_role;

create index bookings_respond_by_idx on public.bookings (respond_by) where respond_by is not null;
create index bookings_release_idx    on public.bookings (release_after) where released_at is null;
create index bookings_charge_on_idx  on public.bookings (charge_on) where charge_on is not null;

-- ---------------------------------------------------------------- payments (money in)
create table public.payments (
  id                   uuid primary key default gen_random_uuid(),
  booking_id           uuid not null references public.bookings(id),
  provider             text not null,                       -- 'stripe', 'mangopay'…
  provider_payment_id  text not null,
  amount_cents         int  not null check (amount_cents > 0),
  currency             char(3) not null,
  status               public.payment_status not null default 'pending',
  failure_reason       text,
  created_at           timestamptz not null default now(),
  succeeded_at         timestamptz,
  unique (provider, provider_payment_id)
);
create index payments_booking_idx on public.payments (booking_id);

-- ---------------------------------------------------------------- refunds (money back to the customer)
create table public.refunds (
  id                  uuid primary key default gen_random_uuid(),
  booking_id          uuid not null references public.bookings(id),
  payment_id          uuid references public.payments(id),
  amount_cents        int  not null check (amount_cents > 0),
  currency            char(3) not null,
  reason              text not null,                 -- 'no_show', 'customer_cancelled', 'dispute'…
  status              public.money_status not null default 'queued',
  provider_refund_id  text,
  failure_reason      text,
  created_at          timestamptz not null default now(),
  processed_at        timestamptz
);
create index refunds_booking_idx on public.refunds (booking_id);
create index refunds_queue_idx   on public.refunds (created_at) where status = 'queued';

-- ---------------------------------------------------------------- payouts (money to the freelancer)
create table public.payouts (
  id                    uuid primary key default gen_random_uuid(),
  booking_id            uuid not null references public.bookings(id),
  freelancer_id         uuid not null references public.freelancers(profile_id),
  kind                  public.payout_kind not null,
  amount_cents          int  not null check (amount_cents > 0),
  currency              char(3) not null,
  status                public.money_status not null default 'queued',
  provider_transfer_id  text,
  failure_reason        text,
  created_at            timestamptz not null default now(),
  processed_at          timestamptz
);
-- never pay the same thing twice
create unique index payouts_one_per_kind on public.payouts (booking_id, kind) where status <> 'cancelled';
create index payouts_queue_idx on public.payouts (created_at) where status = 'queued';
create index payouts_freelancer_idx on public.payouts (freelancer_id, created_at desc);

-- ---------------------------------------------------------------- disputes
-- A reported problem freezes the release until an admin decides.
create table public.disputes (
  id             uuid primary key default gen_random_uuid(),
  booking_id     uuid not null references public.bookings(id),
  raised_by      uuid references public.profiles(id),     -- null = opened by the system
  reason         public.dispute_reason not null,
  details        text not null default '',
  status         public.dispute_status not null default 'open',
  outcome        public.dispute_outcome,
  refund_cents   int check (refund_cents >= 0),
  resolution_note text,                                   -- shown to both sides
  resolved_by    uuid references public.profiles(id),
  resolved_at    timestamptz,
  created_at     timestamptz not null default now()
);
create unique index disputes_one_open on public.disputes (booking_id) where status = 'open';

-- ---------------------------------------------------------------- strikes
-- No-shows and late cancellations by freelancers. Enough strikes in a year
-- suspends the account automatically.
create table public.strikes (
  id             uuid primary key default gen_random_uuid(),
  freelancer_id  uuid not null references public.freelancers(profile_id),
  booking_id     uuid references public.bookings(id),
  reason         text not null,
  created_by     uuid references public.profiles(id),     -- null = automatic
  created_at     timestamptz not null default now()
);
create index strikes_freelancer_idx on public.strikes (freelancer_id, created_at desc);
