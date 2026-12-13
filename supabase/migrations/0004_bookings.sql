-- 0004 · Booking fees and bookings
--
-- The platform charges one flat fee per confirmed booking, set per skill.
-- Fees are versioned like Brighttemp: changing a fee closes the old row and
-- opens a new one, and each booking stores the fee it was charged.
-- The freelancer's own price and travel are paid to them directly.

create table public.booking_fees (
  id            uuid primary key default gen_random_uuid(),
  vertical_id   uuid not null references public.verticals(id),
  amount_cents  int  not null check (amount_cents >= 0),
  currency      char(3) not null check (currency ~ '^[A-Z]{3}$'),
  valid_from    timestamptz not null default now(),
  valid_to      timestamptz,
  created_by    uuid references public.profiles(id)
);
create unique index booking_fees_one_current on public.booking_fees (vertical_id) where valid_to is null;

create sequence public.booking_ref_seq start 1001;

create table public.bookings (
  id                 uuid primary key default gen_random_uuid(),
  reference          text not null unique default ('BK-' || nextval('public.booking_ref_seq')),
  vertical_id        uuid not null references public.verticals(id),
  customer_id        uuid not null references public.customers(profile_id),
  freelancer_id      uuid not null references public.freelancers(profile_id),
  service_id         uuid references public.services(id) on delete set null,

  event_date         date not null,
  start_time         time,
  quantity           int  not null default 1 check (quantity >= 1),   -- guests / hours
  country_code       char(2) not null references public.countries(code),
  city               text not null,
  address            text,                      -- revealed to the freelancer once confirmed
  requirements       text,                      -- allergies, set-list requests…
  notes              text,
  status             public.booking_status not null default 'requested',

  -- Snapshots taken when the request is made, so later edits never change it.
  freelancer_name    text,                      -- public name, e.g. "Marco C."
  service_title      text,
  unit_price_cents   int  not null default 0,
  price_unit         text not null default 'per person',
  currency           char(3) not null,
  needs_travel       boolean not null default false,
  travel_cost_cents  int  not null default 0 check (travel_cost_cents >= 0),  -- quoted on accept
  booking_fee_id     uuid references public.booking_fees(id),
  booking_fee_cents  int  not null default 0,
  booking_fee_currency char(3),

  created_at         timestamptz not null default now(),
  responded_at       timestamptz,
  cancelled_at       timestamptz,
  cancelled_by       uuid references public.profiles(id),
  cancel_reason      text,
  completed_at       timestamptz
);
create index bookings_customer_idx   on public.bookings (customer_id, event_date desc);
create index bookings_freelancer_idx on public.bookings (freelancer_id, event_date desc);
create index bookings_status_idx     on public.bookings (status);
