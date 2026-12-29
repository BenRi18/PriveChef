-- Get Your Top — complete database setup. Generated from migrations/ and seed.sql.
-- Run once on a fresh Supabase project (SQL editor). Safe to run as a single transaction.

-- ================================================================ 0001_foundation.sql
-- 0001 · Foundation: enums, countries, skills (verticals)
--
-- One database serves every niche site. Each site is a row in `verticals`
-- (chefs, entertainers, photographers…); the app maps the request's domain
-- to a vertical, so launching a new skill = one row + one domain.
-- Countries are ISO 3166-1 alpha-2 codes so worldwide search never depends
-- on spelling ("UK" vs "United Kingdom").

create extension if not exists pgcrypto;

create type public.user_role       as enum ('customer', 'freelancer', 'admin');
create type public.account_status  as enum ('pending', 'approved', 'rejected', 'suspended');
create type public.travel_scope    as enum ('local', 'national', 'international');
create type public.booking_status  as enum ('requested', 'confirmed', 'declined', 'cancelled', 'completed');
create type public.document_status as enum ('pending', 'approved', 'rejected', 'expired', 'archived');

-- ---------------------------------------------------------------- countries
create table public.countries (
  code       char(2) primary key check (code ~ '^[A-Z]{2}$'),
  name       text    not null unique,
  currency   char(3) not null check (currency ~ '^[A-Z]{3}$'),
  active     boolean not null default true    -- false hides it from pickers
);

-- ---------------------------------------------------------------- verticals
create table public.verticals (
  id            uuid primary key default gen_random_uuid(),
  slug          text not null unique check (slug ~ '^[a-z0-9-]+$'),   -- "chefs"
  site_name     text not null,                 -- brand shown on that site
  domain        text unique,                   -- null until the domain is live
  noun          text not null,                 -- "chef"
  noun_plural   text not null,                 -- "chefs"
  price_unit    text not null default 'per person',   -- default for new services
  tagline       text,
  active        boolean not null default true,
  sort_order    int not null default 0,
  created_at    timestamptz not null default now()
);

comment on table public.verticals is
  'One row per niche site. Branding and wording come from here, so adding a skill is a row plus a domain.';

-- ================================================================ 0002_accounts.sql
-- 0002 · Accounts
-- Same shape as Brighttemp: a profile for every user, plus one table per
-- account type. Customer ≈ practice (hires), freelancer ≈ locum (is hired).

create table public.profiles (
  id            uuid primary key references auth.users(id) on delete cascade,
  role          public.user_role not null,
  status        public.account_status not null default 'pending',
  first_name    text not null default '',
  last_name     text not null default '',
  full_name     text generated always as (btrim(first_name || ' ' || last_name)) stored,
  email         text not null,
  phone         text,
  country_code  char(2) references public.countries(code),
  city          text,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index profiles_role_status_idx on public.profiles (role, status);

-- Customers are approved on sign-up (no login wall before booking).
create table public.customers (
  profile_id        uuid primary key references public.profiles(id) on delete cascade,
  marketing_opt_in  boolean not null default false
);

-- Freelancers start pending and only appear in search once approved and
-- verified. One skill per freelancer for now.
create table public.freelancers (
  profile_id        uuid primary key references public.profiles(id) on delete cascade,
  vertical_id       uuid not null references public.verticals(id),
  headline          text not null default '',        -- "Modern Canarian tasting menus"
  bio               text not null default '',
  photo_path        text,                            -- avatars bucket: <user id>/<file>
  base_country      char(2) references public.countries(code),
  base_city         text,
  travel_scope      public.travel_scope not null default 'local',
  languages         text[] not null default '{}',
  years_experience  int check (years_experience between 0 and 80),
  whatsapp          text,                            -- shown to a customer only once confirmed
  onboarding_step   int not null default 1 check (onboarding_step between 1 and 5),
  jobs_completed    int not null default 0
);
create index freelancers_search_idx on public.freelancers (vertical_id, base_country, base_city);

create or replace function public.touch_updated_at() returns trigger
language plpgsql as $$ begin new.updated_at := now(); return new; end $$;
create trigger profiles_touch before update on public.profiles
  for each row execute function public.touch_updated_at();

-- ================================================================ 0003_services_and_verification.sql
-- 0003 · What freelancers sell, and how they're verified
-- Money is stored in minor units (cents/pence) to avoid rounding errors.

create table public.services (
  id             uuid primary key default gen_random_uuid(),
  freelancer_id  uuid not null references public.freelancers(profile_id) on delete cascade,
  title          text not null check (length(title) between 2 and 120),  -- "Atlantic tasting menu"
  description    text not null default '',
  price_cents    int  not null check (price_cents > 0),
  currency       char(3) not null check (currency ~ '^[A-Z]{3}$'),
  price_unit     text not null default 'per person',   -- per person / per event / per hour
  min_quantity   int  not null default 1 check (min_quantity >= 1),   -- e.g. minimum guests
  active         boolean not null default true,
  created_at     timestamptz not null default now()
);
create index services_freelancer_idx on public.services (freelancer_id) where active;

-- What each skill must provide (chefs: ID + food hygiene; entertainers: ID + insurance…).
create table public.document_types (
  id           uuid primary key default gen_random_uuid(),
  vertical_id  uuid references public.verticals(id),   -- null = required for every skill
  code         text not null check (code ~ '^[a-z0-9_]+$'),
  name         text not null,
  help_text    text,
  has_expiry   boolean not null default true,
  required     boolean not null default true,
  sort_order   int not null default 0
);
-- NULL vertical_id would slip past a plain unique constraint, so two indexes.
create unique index document_types_global_code on public.document_types (code) where vertical_id is null;
create unique index document_types_vertical_code on public.document_types (vertical_id, code) where vertical_id is not null;

create table public.verification_documents (
  id                uuid primary key default gen_random_uuid(),
  freelancer_id     uuid not null references public.freelancers(profile_id) on delete cascade,
  document_type_id  uuid not null references public.document_types(id),
  file_path         text not null,               -- verification bucket (private)
  expires_on        date,
  status            public.document_status not null default 'pending',
  rejection_reason  text,
  uploaded_at       timestamptz not null default now(),
  reviewed_at       timestamptz,
  reviewed_by       uuid references public.profiles(id)
);
-- One live document per type; replaced versions are archived, never deleted.
create unique index verification_one_live_per_type
  on public.verification_documents (freelancer_id, document_type_id)
  where status <> 'archived';

-- ================================================================ 0004_bookings.sql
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

-- ================================================================ 0005_functions.sql
-- 0005 · Functions
-- Rule carried over from Brighttemp: anything that changes a status, a price
-- snapshot or money runs through a SECURITY DEFINER function that checks who
-- is calling. Clients can't write those columns directly (see 0006 grants).

-- ---------------------------------------------------------------- who is calling
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and role = 'admin' and status = 'approved');
$$;

create or replace function public.my_role() returns public.user_role
language sql stable security definer set search_path = public as $$
  select role from profiles where id = auth.uid();
$$;

create or replace function public.assert_admin() returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Admins only' using errcode = '42501'; end if;
end $$;

-- Turns "gb", "GB " or an unknown value into a valid code or null.
create or replace function public.clean_country(p text) returns char(2)
language sql stable security definer set search_path = public as $$
  select code from countries where code = upper(btrim(coalesce(p, '')));
$$;

-- "Marco Costa" → "Marco C." — the only name customers see before a booking is confirmed.
create or replace function public.public_name(p_first text, p_last text) returns text
language sql immutable as $$
  select btrim(coalesce(p_first, '') || ' ' || left(coalesce(p_last, ''), 1)
               || case when coalesce(p_last, '') <> '' then '.' else '' end);
$$;

-- ---------------------------------------------------------------- sign-up
-- Runs when Supabase Auth creates a user. The role comes from sign-up
-- metadata; admin can never be self-assigned.
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  meta    jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  v_role  user_role := case meta->>'role' when 'freelancer' then 'freelancer'::user_role else 'customer'::user_role end;
  v_cc    char(2) := clean_country(meta->>'country_code');
  v_vert  uuid;
begin
  insert into profiles (id, role, status, first_name, last_name, email, phone, country_code, city)
  values (
    new.id, v_role,
    case when v_role = 'customer' then 'approved'::account_status else 'pending'::account_status end,
    coalesce(meta->>'first_name', ''), coalesce(meta->>'last_name', ''),
    coalesce(new.email, ''), nullif(meta->>'phone', ''), v_cc, nullif(btrim(meta->>'city'), '')
  );

  if v_role = 'customer' then
    insert into customers (profile_id) values (new.id);
  else
    select id into v_vert from verticals where slug = meta->>'vertical' and active;
    if v_vert is null then
      select id into v_vert from verticals where active order by sort_order, created_at limit 1;
    end if;
    if v_vert is null then raise exception 'No active vertical to register the freelancer against'; end if;
    insert into freelancers (profile_id, vertical_id, base_country, base_city, whatsapp)
    values (new.id, v_vert, v_cc, nullif(btrim(meta->>'city'), ''), nullif(meta->>'phone', ''));
  end if;
  return new;
end $$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------- visibility
-- In search only when the account is approved AND every required document
-- for their skill is approved and in date.
create or replace function public.freelancer_is_visible(p_freelancer uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1
    from freelancers f
    join profiles p on p.id = f.profile_id
    where f.profile_id = p_freelancer
      and p.status = 'approved'
      and not exists (
        select 1 from document_types dt
        where dt.required
          and (dt.vertical_id is null or dt.vertical_id = f.vertical_id)
          and not exists (
            select 1 from verification_documents d
            where d.freelancer_id = f.profile_id
              and d.document_type_id = dt.id
              and d.status = 'approved'
              and (d.expires_on is null or d.expires_on >= current_date)
          )
      )
  );
$$;

-- Worldwide search. Returns public-safe columns only (no email, phone,
-- WhatsApp or full surname). match_group:
--   'local'   based in the searched country (and city, if given)
--   'travels' based elsewhere but willing to travel there
--   'all'     no country given
create or replace function public.search_freelancers(
  p_vertical text,
  p_country  text default null,
  p_city     text default null,
  p_limit    int  default 60
) returns table (
  id uuid, display_name text, headline text, photo_path text,
  base_country char(2), base_city text, travel_scope travel_scope, languages text[],
  jobs_completed int, from_price_cents int, currency char(3), match_group text
)
language sql stable security definer set search_path = public as $$
  with params as (
    select (select id from verticals where slug = p_vertical and active) as vid,
           clean_country(p_country) as cc,
           nullif(btrim(p_city), '') as city
  ),
  grouped as (
    select f.*, p.first_name, p.last_name,
      case
        when (select cc from params) is null then 'all'
        when f.base_country = (select cc from params)
             and ((select city from params) is null or f.base_city ilike (select city from params)) then 'local'
        when f.travel_scope = 'international' then 'travels'
        when f.travel_scope = 'national' and f.base_country = (select cc from params) then 'travels'
      end as grp
    from freelancers f
    join profiles p on p.id = f.profile_id
    where f.vertical_id = (select vid from params)
      and freelancer_is_visible(f.profile_id)
  )
  select g.profile_id, public_name(g.first_name, g.last_name), g.headline, g.photo_path,
         g.base_country, g.base_city, g.travel_scope, g.languages, g.jobs_completed,
         (select min(s.price_cents) from services s where s.freelancer_id = g.profile_id and s.active)::int,
         (select s.currency from services s where s.freelancer_id = g.profile_id and s.active
           order by s.price_cents limit 1),
         g.grp
  from grouped g
  where g.grp is not null
  order by case g.grp when 'travels' then 1 else 0 end, g.jobs_completed desc, g.headline
  limit greatest(1, least(p_limit, 200));
$$;

create or replace function public.get_public_freelancer(p_id uuid)
returns table (
  id uuid, display_name text, headline text, bio text, photo_path text,
  base_country char(2), base_city text, travel_scope travel_scope, languages text[],
  years_experience int, jobs_completed int, vertical_slug text, is_visible boolean
)
language sql stable security definer set search_path = public as $$
  select f.profile_id, public_name(p.first_name, p.last_name), f.headline, f.bio, f.photo_path,
         f.base_country, f.base_city, f.travel_scope, f.languages, f.years_experience,
         f.jobs_completed, v.slug, freelancer_is_visible(f.profile_id)
  from freelancers f
  join profiles p on p.id = f.profile_id
  join verticals v on v.id = f.vertical_id
  where f.profile_id = p_id
    -- hidden profiles can only be previewed by their owner and admins
    and (freelancer_is_visible(f.profile_id) or f.profile_id = auth.uid() or is_admin());
$$;

create or replace function public.current_booking_fee(p_vertical uuid)
returns public.booking_fees
language sql stable security definer set search_path = public as $$
  select * from booking_fees where vertical_id = p_vertical and valid_to is null;
$$;

-- ---------------------------------------------------------------- bookings
create or replace function public.request_booking(
  p_freelancer   uuid,
  p_service      uuid,
  p_date         date,
  p_time         time,
  p_quantity     int,
  p_country      text,
  p_city         text,
  p_address      text,
  p_requirements text,
  p_notes        text
) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  me   profiles;
  f    freelancers;
  fp   profiles;
  s    services;
  fee  booking_fees;
  cc   char(2) := clean_country(p_country);
  qty  int := greatest(coalesce(p_quantity, 1), 1);
  new_id uuid;
begin
  select * into me from profiles where id = auth.uid();
  if me.id is null or me.role <> 'customer' or me.status <> 'approved' then
    raise exception 'Only signed-in customers can request bookings' using errcode = '42501';
  end if;

  select * into f from freelancers where profile_id = p_freelancer;
  if f.profile_id is null or not freelancer_is_visible(p_freelancer) then
    raise exception 'This freelancer is not taking bookings right now';
  end if;
  select * into fp from profiles where id = p_freelancer;

  if p_date is null or p_date < current_date then raise exception 'Choose a date in the future'; end if;
  if cc is null then raise exception 'Choose a valid country'; end if;
  if coalesce(btrim(p_city), '') = '' then raise exception 'Enter the city or town'; end if;

  -- a local-only freelancer can't be booked outside their own country
  if f.travel_scope = 'local' and cc <> f.base_country then
    raise exception 'This freelancer only takes bookings in their own area';
  end if;
  if f.travel_scope = 'national' and cc <> f.base_country then
    raise exception 'This freelancer only travels within their own country';
  end if;

  if p_service is not null then
    select * into s from services where id = p_service and freelancer_id = p_freelancer and active;
    if s.id is null then raise exception 'That service is no longer available'; end if;
    if qty < s.min_quantity then raise exception 'This service needs a minimum of %', s.min_quantity; end if;
  end if;

  fee := current_booking_fee(f.vertical_id);

  insert into bookings (
    vertical_id, customer_id, freelancer_id, service_id, event_date, start_time, quantity,
    country_code, city, address, requirements, notes,
    freelancer_name, service_title, unit_price_cents, price_unit, currency, needs_travel,
    booking_fee_id, booking_fee_cents, booking_fee_currency
  ) values (
    f.vertical_id, me.id, p_freelancer, s.id, p_date, p_time, qty,
    cc, btrim(p_city), nullif(btrim(p_address), ''), nullif(btrim(p_requirements), ''), nullif(btrim(p_notes), ''),
    public_name(fp.first_name, fp.last_name), s.title, coalesce(s.price_cents, 0),
    coalesce(s.price_unit, 'per person'),
    coalesce(s.currency, (select currency from countries where code = f.base_country), fee.currency, 'EUR'),
    not (cc = f.base_country and coalesce(f.base_city, '') ilike btrim(p_city)),
    fee.id, coalesce(fee.amount_cents, 0), fee.currency
  ) returning id into new_id;

  return new_id;
end $$;

create or replace function public.respond_to_booking(
  p_booking uuid, p_accept boolean, p_travel_cents int default 0
) returns void
language plpgsql security definer set search_path = public as $$
declare b bookings;
begin
  select * into b from bookings where id = p_booking for update;
  if b.id is null or b.freelancer_id <> auth.uid() then raise exception 'Booking not found' using errcode = '42501'; end if;
  if b.status <> 'requested' then raise exception 'This request has already been answered'; end if;
  if coalesce(p_travel_cents, 0) < 0 then raise exception 'Travel cost cannot be negative'; end if;

  update bookings set
    status            = case when p_accept then 'confirmed'::booking_status else 'declined'::booking_status end,
    responded_at      = now(),
    travel_cost_cents = case when p_accept and b.needs_travel then coalesce(p_travel_cents, 0) else 0 end
  where id = b.id;
end $$;

create or replace function public.cancel_booking(p_booking uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare b bookings;
begin
  select * into b from bookings where id = p_booking for update;
  if b.id is null or (auth.uid() not in (b.customer_id, b.freelancer_id) and not is_admin()) then
    raise exception 'Booking not found' using errcode = '42501';
  end if;
  if b.status not in ('requested', 'confirmed') then raise exception 'This booking can no longer be cancelled'; end if;
  update bookings set status = 'cancelled', cancelled_at = now(), cancelled_by = auth.uid(),
                      cancel_reason = nullif(btrim(p_reason), '')
  where id = b.id;
end $$;

create or replace function public.complete_booking(p_booking uuid) returns void
language plpgsql security definer set search_path = public as $$
declare b bookings;
begin
  select * into b from bookings where id = p_booking for update;
  if b.id is null or (b.freelancer_id <> auth.uid() and not is_admin()) then
    raise exception 'Booking not found' using errcode = '42501';
  end if;
  if b.status <> 'confirmed' then raise exception 'Only confirmed bookings can be completed'; end if;
  if b.event_date > current_date then raise exception 'You can mark this complete after the event date'; end if;
  update bookings set status = 'completed', completed_at = now() where id = b.id;
  update freelancers set jobs_completed = jobs_completed + 1 where profile_id = b.freelancer_id;
end $$;

-- ---------------------------------------------------------------- verification
-- Brighttemp lesson: archiving the old file and adding the new one happen in
-- one privileged step, otherwise renewals silently fail on RLS.
create or replace function public.replace_verification_document(
  p_type uuid, p_path text, p_expires date
) returns uuid
language plpgsql security definer set search_path = public as $$
declare dt document_types; f freelancers; new_id uuid;
begin
  select * into f from freelancers where profile_id = auth.uid();
  if f.profile_id is null then raise exception 'Freelancer account required' using errcode = '42501'; end if;

  select * into dt from document_types where id = p_type and (vertical_id is null or vertical_id = f.vertical_id);
  if dt.id is null then raise exception 'Unknown document type'; end if;
  if dt.has_expiry and p_expires is null then raise exception '% needs an expiry date', dt.name; end if;
  if p_expires is not null and p_expires < current_date then raise exception 'That document has already expired'; end if;
  if p_path is null or split_part(p_path, '/', 1) <> auth.uid()::text then
    raise exception 'File must be uploaded to your own folder';
  end if;

  update verification_documents set status = 'archived'
   where freelancer_id = f.profile_id and document_type_id = dt.id and status <> 'archived';
  insert into verification_documents (freelancer_id, document_type_id, file_path, expires_on)
  values (f.profile_id, dt.id, p_path, case when dt.has_expiry then p_expires end)
  returning id into new_id;
  return new_id;
end $$;

create or replace function public.admin_review_document(
  p_document uuid, p_approve boolean, p_reason text default null
) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform assert_admin();
  if not p_approve and coalesce(btrim(p_reason), '') = '' then
    raise exception 'Give a reason so the freelancer knows what to fix';
  end if;
  update verification_documents set
    status = case when p_approve then 'approved'::document_status else 'rejected'::document_status end,
    rejection_reason = case when p_approve then null else btrim(p_reason) end,
    reviewed_at = now(), reviewed_by = auth.uid()
  where id = p_document and status = 'pending';
  if not found then raise exception 'Document is not awaiting review'; end if;
end $$;

-- Daily job: Supabase pg_cron or a cron route with the service key.
create or replace function public.expire_documents() returns int
language sql security definer set search_path = public as $$
  with x as (
    update verification_documents set status = 'expired'
     where status = 'approved' and expires_on is not null and expires_on < current_date
    returning 1
  ) select count(*)::int from x;
$$;

-- ---------------------------------------------------------------- admin
create or replace function public.admin_set_account_status(p_profile uuid, p_status account_status) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform assert_admin();
  if p_profile = auth.uid() then raise exception 'You cannot change your own status'; end if;
  update profiles set status = p_status where id = p_profile and role <> 'admin';
  if not found then raise exception 'Account not found'; end if;
end $$;

create or replace function public.admin_set_booking_fee(p_vertical uuid, p_amount_cents int, p_currency text default null)
returns void
language plpgsql security definer set search_path = public as $$
declare cur booking_fees; cur_code char(3);
begin
  perform assert_admin();
  if p_amount_cents < 0 then raise exception 'Fee cannot be negative'; end if;
  select * into cur from booking_fees where vertical_id = p_vertical and valid_to is null for update;
  cur_code := upper(coalesce(nullif(btrim(p_currency), ''), cur.currency, 'EUR'));
  if cur.id is not null and cur.amount_cents = p_amount_cents and cur.currency = cur_code then return; end if;
  update booking_fees set valid_to = now() where id = cur.id;
  insert into booking_fees (vertical_id, amount_cents, currency, created_by)
  values (p_vertical, p_amount_cents, cur_code, auth.uid());
end $$;

create or replace function public.set_onboarding_step(p_step int) returns void
language plpgsql security definer set search_path = public as $$
begin
  update freelancers set onboarding_step = greatest(onboarding_step, least(greatest(p_step, 1), 5))
   where profile_id = auth.uid();
end $$;

-- ---------------------------------------------------------------- execute grants
revoke execute on all functions in schema public from public;
grant execute on function
  public.is_admin(), public.my_role(), public.clean_country(text), public.public_name(text, text),
  public.freelancer_is_visible(uuid), public.search_freelancers(text, text, text, int),
  public.get_public_freelancer(uuid), public.current_booking_fee(uuid)
  to anon, authenticated;
grant execute on function
  public.request_booking(uuid, uuid, date, time, int, text, text, text, text, text),
  public.respond_to_booking(uuid, boolean, int),
  public.cancel_booking(uuid, text),
  public.complete_booking(uuid),
  public.replace_verification_document(uuid, text, date),
  public.admin_review_document(uuid, boolean, text),
  public.admin_set_account_status(uuid, account_status),
  public.admin_set_booking_fee(uuid, int, text),
  public.set_onboarding_step(int)
  to authenticated;
grant execute on function public.expire_documents() to service_role;

-- ================================================================ 0006_rls.sql
-- 0006 · Row level security and column grants
-- Two layers, as on Brighttemp:
--   1. RLS decides which ROWS someone can see or change.
--   2. Column grants decide which COLUMNS they can write. Status, roles,
--      price snapshots and fees aren't writable by clients at all; they only
--      change through the functions in 0005.

alter table public.countries              enable row level security;
alter table public.verticals              enable row level security;
alter table public.profiles               enable row level security;
alter table public.customers              enable row level security;
alter table public.freelancers            enable row level security;
alter table public.services               enable row level security;
alter table public.document_types         enable row level security;
alter table public.verification_documents enable row level security;
alter table public.booking_fees           enable row level security;
alter table public.bookings               enable row level security;

-- Start from nothing, then grant back exactly what's needed.
revoke all on all tables in schema public from anon, authenticated;
grant usage on all sequences in schema public to authenticated;

-- ---------------------------------------------------------------- reference data (public)
grant select on public.countries, public.verticals, public.document_types, public.booking_fees to anon, authenticated;
create policy countries_read      on public.countries      for select using (active or public.is_admin());
create policy verticals_read      on public.verticals      for select using (active or public.is_admin());
create policy document_types_read on public.document_types for select using (true);
create policy booking_fees_read   on public.booking_fees   for select using (true);

-- ---------------------------------------------------------------- profiles
grant select on public.profiles to authenticated;
grant update (first_name, last_name, phone, country_code, city) on public.profiles to authenticated;
create policy profiles_read_own on public.profiles for select
  using (id = auth.uid() or public.is_admin());
create policy profiles_update_own on public.profiles for update
  using (id = auth.uid()) with check (id = auth.uid());
-- The two sides of a booking can see each other's name and contact details:
-- the freelancer from the request onwards, the customer once it's confirmed.
create policy profiles_booking_counterparty on public.profiles for select using (
  exists (
    select 1 from public.bookings b
    where (b.freelancer_id = auth.uid() and b.customer_id = profiles.id)
       or (b.customer_id = auth.uid() and b.freelancer_id = profiles.id
           and b.status in ('confirmed', 'completed'))
  )
);

-- ---------------------------------------------------------------- customers
grant select on public.customers to authenticated;
grant update (marketing_opt_in) on public.customers to authenticated;
create policy customers_read_own on public.customers for select
  using (profile_id = auth.uid() or public.is_admin());
create policy customers_update_own on public.customers for update
  using (profile_id = auth.uid()) with check (profile_id = auth.uid());

-- ---------------------------------------------------------------- freelancers
-- Visitors read freelancers through search_freelancers() / get_public_freelancer(),
-- never the table itself, so WhatsApp numbers stay private.
grant select on public.freelancers to authenticated;
grant update (headline, bio, photo_path, base_country, base_city, travel_scope,
              languages, years_experience, whatsapp) on public.freelancers to authenticated;
create policy freelancers_read_own on public.freelancers for select
  using (profile_id = auth.uid() or public.is_admin());
create policy freelancers_update_own on public.freelancers for update
  using (profile_id = auth.uid()) with check (profile_id = auth.uid());
-- The customer sees the WhatsApp number once their booking is confirmed.
create policy freelancers_confirmed_customer on public.freelancers for select using (
  exists (select 1 from public.bookings b
          where b.freelancer_id = freelancers.profile_id and b.customer_id = auth.uid()
            and b.status in ('confirmed', 'completed'))
);

-- ---------------------------------------------------------------- services
-- Freelancers manage their own services directly for now; every booking
-- snapshots the price, so a change never alters an existing booking.
grant select on public.services to anon, authenticated;
grant insert (freelancer_id, title, description, price_cents, currency, price_unit, min_quantity)
  on public.services to authenticated;
grant update (title, description, price_cents, currency, price_unit, min_quantity, active)
  on public.services to authenticated;
create policy services_read on public.services for select
  using ((active and public.freelancer_is_visible(freelancer_id))
         or freelancer_id = auth.uid() or public.is_admin());
create policy services_insert_own on public.services for insert
  with check (freelancer_id = auth.uid() and public.my_role() = 'freelancer');
create policy services_update_own on public.services for update
  using (freelancer_id = auth.uid()) with check (freelancer_id = auth.uid());

-- ---------------------------------------------------------------- verification
grant select on public.verification_documents to authenticated;
create policy verification_read on public.verification_documents for select
  using (freelancer_id = auth.uid() or public.is_admin());
-- writes: replace_verification_document() / admin_review_document()

-- ---------------------------------------------------------------- bookings
grant select on public.bookings to authenticated;
create policy bookings_read_parties on public.bookings for select
  using (customer_id = auth.uid() or freelancer_id = auth.uid() or public.is_admin());
-- writes: request_booking() / respond_to_booking() / cancel_booking() / complete_booking()

-- ================================================================ 0007_storage.sql
-- 0007 · Storage buckets
--   avatars       public profile photos, at <user id>/<file>
--   verification  private ID and certificates, at <user id>/<file>; readable
--                 only by the owner and admins (the app uses signed URLs)

insert into storage.buckets (id, name, public) values
  ('avatars', 'avatars', true),
  ('verification', 'verification', false)
on conflict (id) do nothing;

create policy avatars_public_read on storage.objects for select
  using (bucket_id = 'avatars');
create policy avatars_owner_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy avatars_owner_update on storage.objects for update to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy avatars_owner_delete on storage.objects for delete to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

create policy verification_owner_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'verification' and (storage.foldername(name))[1] = auth.uid()::text);
create policy verification_owner_or_admin_read on storage.objects for select to authenticated
  using (bucket_id = 'verification'
         and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));

-- ================================================================ 0008_payment_enums.sql
-- 0008 · Payment enums
-- Kept in its own file: Postgres can add enum values inside a transaction but
-- can't use them until it commits, so nothing here relies on the new values.
--
-- Booking lifecycle from here on:
--   requested  → customer asked, nothing charged
--   accepted   → freelancer said yes and set the final price; customer must pay
--   confirmed  → paid in full (or card saved for a far-off date); contact details shared
--   completed  → job done and money released to the freelancer
--   declined / cancelled / expired → ended without the job happening

alter type public.booking_status add value if not exists 'accepted' after 'requested';
alter type public.booking_status add value if not exists 'expired';

create type public.payment_status  as enum ('pending', 'succeeded', 'failed');
create type public.money_status    as enum ('queued', 'processing', 'done', 'failed', 'cancelled');
create type public.payout_kind     as enum ('job', 'travel', 'cancellation');
create type public.dispute_reason  as enum ('no_show', 'quality', 'safety', 'other');
create type public.dispute_status  as enum ('open', 'resolved');
create type public.dispute_outcome as enum ('release', 'full_refund', 'partial_refund');
create type public.travel_release  as enum ('none', 'requested', 'approved', 'rejected');

-- ================================================================ 0009_payment_tables.sql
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

-- ================================================================ 0010_payment_functions.sql
-- 0010 · Payment functions
--
-- Who calls what:
--   customer    request_booking, my_arrival_code, booking_address, confirm_all_went_well,
--               report_problem, cancel_booking
--   freelancer  respond_to_booking, check_in, submit_travel_proof, cancel_booking, booking_address
--   admin       admin_resolve_dispute, admin_review_travel, admin_set_fee_rates
--   server      record_payment, record_card_saved, run_payment_jobs, mark_refund, mark_payout
--               (service role only — never reachable from the browser)
--
-- Times: event_date + start_time are treated as UTC until bookings get a
-- time zone column. The arrival-code window is a day either side to absorb it.

alter table public.bookings add column if not exists customer_name text;   -- "Sarah M." for the freelancer before payment

-- ---------------------------------------------------------------- helpers (internal)
create or replace function public.booking_start(b public.bookings) returns timestamptz
language sql immutable as $$
  select (b.event_date + coalesce(b.start_time, time '12:00'))::timestamp at time zone 'UTC';
$$;

create or replace function public.is_per_unit(p_unit text) returns boolean
language sql immutable as $$ select coalesce(p_unit, '') ~* '(person|guest|hour)'; $$;

create or replace function public.booking_collected(p_booking uuid) returns int
language sql stable security definer set search_path = public as $$
  select coalesce(sum(amount_cents), 0)::int from payments where booking_id = p_booking and status = 'succeeded';
$$;

create or replace function public.booking_refunded(p_booking uuid) returns int
language sql stable security definer set search_path = public as $$
  select coalesce(sum(amount_cents), 0)::int from refunds
  where booking_id = p_booking and status in ('queued', 'processing', 'done');
$$;

create or replace function public.booking_travel_paid(p_booking uuid) returns int
language sql stable security definer set search_path = public as $$
  select coalesce(sum(amount_cents), 0)::int from payouts
  where booking_id = p_booking and kind = 'travel' and status in ('queued', 'processing', 'done');
$$;

-- Queue money back to the customer (capped at what's still refundable).
create or replace function public.queue_refund(p_booking uuid, p_amount int, p_reason text) returns int
language plpgsql security definer set search_path = public as $$
declare b bookings; amt int; pay uuid;
begin
  select * into b from bookings where id = p_booking;
  amt := least(coalesce(p_amount, 0), booking_collected(p_booking) - booking_refunded(p_booking));
  if amt <= 0 then return 0; end if;
  select id into pay from payments where booking_id = p_booking and status = 'succeeded'
   order by amount_cents desc, succeeded_at limit 1;
  insert into refunds (booking_id, payment_id, amount_cents, currency, reason)
  values (p_booking, pay, amt, b.currency, p_reason);
  return amt;
end $$;

create or replace function public.queue_payout(p_booking uuid, p_kind payout_kind, p_amount int) returns int
language plpgsql security definer set search_path = public as $$
declare b bookings;
begin
  if coalesce(p_amount, 0) <= 0 then return 0; end if;
  select * into b from bookings where id = p_booking;
  insert into payouts (booking_id, freelancer_id, kind, amount_cents, currency)
  values (p_booking, b.freelancer_id, p_kind, p_amount, b.currency);
  return p_amount;
end $$;

create or replace function public.cancel_queued_payouts(p_booking uuid) returns void
language sql security definer set search_path = public as $$
  update payouts set status = 'cancelled' where booking_id = p_booking and status = 'queued';
$$;

-- Record a strike; suspend the account once the site's limit is reached within a year.
create or replace function public.add_strike(p_freelancer uuid, p_booking uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare lim int; n int;
begin
  insert into strikes (freelancer_id, booking_id, reason, created_by)
  values (p_freelancer, p_booking, p_reason, auth.uid());
  select v.strikes_to_suspend into lim from freelancers f join verticals v on v.id = f.vertical_id where f.profile_id = p_freelancer;
  select count(*) into n from strikes where freelancer_id = p_freelancer and created_at > now() - interval '365 days';
  if n >= coalesce(lim, 2) then
    update profiles set status = 'suspended' where id = p_freelancer and status = 'approved';
  end if;
end $$;

-- Paid (or card saved): confirm, create the arrival code, set the release time.
create or replace function public.confirm_paid_booking(p_booking uuid) returns void
language plpgsql security definer set search_path = public as $$
declare b bookings;
begin
  select * into b from bookings where id = p_booking for update;
  if b.status <> 'accepted' then return; end if;
  update bookings set
    status        = 'confirmed',
    confirmed_at  = now(),
    -- 4 random digits from a v4 UUID (core Postgres; no extension needed)
    arrival_code  = lpad(((('x' || lpad(substr(replace(gen_random_uuid()::text, '-', ''), 1, 7), 8, '0'))::bit(32)::int) % 10000)::text, 4, '0'),
    release_after = booking_start(b) + make_interval(hours => b.release_hours)
  where id = b.id;
end $$;

-- ---------------------------------------------------------------- visibility: payouts must be set up
-- Replaces 0005: a freelancer also needs a verified payout account before
-- they can be found or booked.
create or replace function public.freelancer_is_visible(p_freelancer uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1
    from freelancers f
    join profiles p on p.id = f.profile_id
    where f.profile_id = p_freelancer
      and p.status = 'approved'
      and f.payouts_enabled
      and not exists (
        select 1 from document_types dt
        where dt.required
          and (dt.vertical_id is null or dt.vertical_id = f.vertical_id)
          and not exists (
            select 1 from verification_documents d
            where d.freelancer_id = f.profile_id and d.document_type_id = dt.id
              and d.status = 'approved' and (d.expires_on is null or d.expires_on >= current_date)
          )
      )
  );
$$;

-- ---------------------------------------------------------------- 1. customer requests (nothing charged)
create or replace function public.request_booking(
  p_freelancer uuid, p_service uuid, p_date date, p_time time, p_quantity int,
  p_country text, p_city text, p_address text, p_requirements text, p_notes text
) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  me profiles; f freelancers; fp profiles; s services; v verticals;
  cc char(2) := clean_country(p_country);
  qty int := greatest(coalesce(p_quantity, 1), 1);
  new_id uuid;
begin
  select * into me from profiles where id = auth.uid();
  if me.id is null or me.role <> 'customer' or me.status <> 'approved' then
    raise exception 'Only signed-in customers can request bookings' using errcode = '42501';
  end if;
  select * into f from freelancers where profile_id = p_freelancer;
  if f.profile_id is null or not freelancer_is_visible(p_freelancer) then
    raise exception 'This freelancer is not taking bookings right now';
  end if;
  select * into fp from profiles where id = p_freelancer;
  select * into v from verticals where id = f.vertical_id;

  if p_date is null or p_date <= current_date then raise exception 'Choose a date from tomorrow onwards'; end if;
  if cc is null then raise exception 'Choose a valid country'; end if;
  if coalesce(btrim(p_city), '') = '' then raise exception 'Enter the city or town'; end if;
  if f.travel_scope in ('local', 'national') and cc <> f.base_country then
    raise exception 'This freelancer only takes bookings in their own country';
  end if;

  if p_service is not null then
    select * into s from services where id = p_service and freelancer_id = p_freelancer and active;
    if s.id is null then raise exception 'That service is no longer available'; end if;
    if qty < s.min_quantity then raise exception 'This service needs a minimum of %', s.min_quantity; end if;
  end if;

  insert into bookings (
    vertical_id, customer_id, freelancer_id, service_id, event_date, start_time, quantity,
    country_code, city, address, requirements, notes,
    freelancer_name, customer_name, service_title, unit_price_cents, price_unit, currency, needs_travel, respond_by
  ) values (
    f.vertical_id, me.id, p_freelancer, s.id, p_date, p_time, qty,
    cc, btrim(p_city), nullif(btrim(p_address), ''), nullif(btrim(p_requirements), ''), nullif(btrim(p_notes), ''),
    public_name(fp.first_name, fp.last_name), public_name(me.first_name, me.last_name),
    s.title, coalesce(s.price_cents, 0), coalesce(s.price_unit, v.price_unit),
    coalesce(s.currency, (select currency from countries where code = f.base_country), 'EUR'),
    not (cc = f.base_country and coalesce(f.base_city, '') ilike btrim(p_city)),
    least(now() + make_interval(hours => v.respond_hours),
          ((p_date + coalesce(p_time, time '12:00'))::timestamp at time zone 'UTC'))
  ) returning id into new_id;
  return new_id;
end $$;

-- ---------------------------------------------------------------- 2. freelancer accepts and fixes the price
drop function if exists public.respond_to_booking(uuid, boolean, int);
drop function if exists public.complete_booking(uuid);   -- completion now happens on release

create or replace function public.respond_to_booking(
  p_booking uuid, p_accept boolean, p_travel_cents int default 0, p_subtotal_cents int default null
) returns void
language plpgsql security definer set search_path = public as $$
declare b bookings; v verticals; r fee_rates; sub int; trav int; fee int; com int;
begin
  select * into b from bookings where id = p_booking for update;
  if b.id is null or b.freelancer_id <> auth.uid() then raise exception 'Booking not found' using errcode = '42501'; end if;
  if b.status <> 'requested' then raise exception 'This request has already been answered'; end if;
  if b.respond_by is not null and now() > b.respond_by then raise exception 'This request has expired'; end if;

  if not p_accept then
    update bookings set status = 'declined', responded_at = now() where id = b.id;
    return;
  end if;

  if coalesce(p_travel_cents, 0) < 0 then raise exception 'Travel cost cannot be negative'; end if;
  if b.unit_price_cents > 0 then
    sub := case when is_per_unit(b.price_unit) then b.unit_price_cents * b.quantity else b.unit_price_cents end;
  elsif coalesce(p_subtotal_cents, 0) > 0 then
    sub := p_subtotal_cents;        -- "not sure yet" requests: the freelancer sets the price
  else
    raise exception 'Set a price for this booking';
  end if;
  trav := case when b.needs_travel then coalesce(p_travel_cents, 0) else 0 end;

  select * into v from verticals where id = b.vertical_id;
  select * into r from fee_rates where vertical_id = b.vertical_id and valid_to is null;
  fee := round(sub * coalesce(r.customer_fee_bps, 0) / 10000.0);
  com := round(sub * coalesce(r.commission_bps, 0) / 10000.0);

  update bookings set
    status             = 'accepted',
    responded_at       = now(),
    accepted_at        = now(),
    pay_by             = least(now() + make_interval(hours => v.pay_hours), booking_start(b)),
    subtotal_cents     = sub,
    travel_cost_cents  = trav,
    fee_rate_id        = r.id,
    commission_bps     = coalesce(r.commission_bps, 0),
    customer_fee_bps   = coalesce(r.customer_fee_bps, 0),
    customer_fee_cents = fee,
    commission_cents   = com,
    total_cents        = sub + trav + fee,
    freelancer_cents   = sub - com + trav,
    -- far-off bookings: save the card now, charge it closer to the date
    charge_on          = case when b.event_date - v.charge_window_days > current_date
                              then b.event_date - v.charge_window_days end,
    release_hours      = v.release_hours,
    full_refund_days   = v.full_refund_days,
    partial_refund_pct = v.partial_refund_pct,
    no_refund_hours    = v.no_refund_hours
  where id = b.id;
end $$;

-- ---------------------------------------------------------------- 3. server records what the provider did
-- Called from the payment provider's webhook handler with the service key.
create or replace function public.record_payment(
  p_booking uuid, p_provider text, p_provider_payment_id text,
  p_amount_cents int, p_currency text, p_status payment_status, p_failure text default null
) returns text
language plpgsql security definer set search_path = public as $$
declare b bookings; paid int;
begin
  select * into b from bookings where id = p_booking for update;
  if b.id is null then raise exception 'Booking not found'; end if;
  if upper(p_currency) <> b.currency then raise exception 'Currency % does not match booking (%)', p_currency, b.currency; end if;

  insert into payments (booking_id, provider, provider_payment_id, amount_cents, currency, status, failure_reason, succeeded_at)
  values (b.id, p_provider, p_provider_payment_id, p_amount_cents, upper(p_currency), p_status, p_failure,
          case when p_status = 'succeeded' then now() end)
  on conflict (provider, provider_payment_id) do update
    set status = excluded.status, failure_reason = excluded.failure_reason,
        succeeded_at = coalesce(payments.succeeded_at, excluded.succeeded_at);

  if p_status = 'failed' then
    -- a scheduled charge on a saved card failed: give the customer 72 hours to fix it
    if b.status = 'confirmed' and b.card_saved_at is not null and b.charge_retry_by is null then
      update bookings set charge_retry_by = now() + interval '72 hours' where id = b.id;
    end if;
    return b.status::text;
  end if;
  if p_status <> 'succeeded' then return b.status::text; end if;

  -- money arrived for a booking that has already ended: send it straight back
  if b.status in ('cancelled', 'expired', 'declined') then
    perform queue_refund(b.id, p_amount_cents, 'paid_after_booking_ended');
    return b.status::text;
  end if;

  paid := booking_collected(b.id);
  if paid >= b.total_cents then
    update bookings set charge_retry_by = null, charge_on = null where id = b.id;
    perform confirm_paid_booking(b.id);
  end if;
  select status into b.status from bookings where id = b.id;
  return b.status::text;
end $$;

-- Far-off booking: the provider has stored the customer's card.
create or replace function public.record_card_saved(p_booking uuid, p_provider_customer_id text) returns text
language plpgsql security definer set search_path = public as $$
declare b bookings;
begin
  select * into b from bookings where id = p_booking for update;
  if b.id is null then raise exception 'Booking not found'; end if;
  if b.status <> 'accepted' then raise exception 'Booking is not awaiting payment'; end if;
  if b.charge_on is null then raise exception 'This booking must be paid now, not saved for later'; end if;
  update customers set provider_customer_id = coalesce(p_provider_customer_id, provider_customer_id)
   where profile_id = b.customer_id;
  update bookings set card_saved_at = now() where id = b.id;
  perform confirm_paid_booking(b.id);
  return 'confirmed';
end $$;

create or replace function public.mark_refund(p_refund uuid, p_status money_status, p_provider_id text default null, p_failure text default null)
returns void language sql security definer set search_path = public as $$
  update refunds set status = p_status, provider_refund_id = coalesce(p_provider_id, provider_refund_id),
                     failure_reason = p_failure,
                     processed_at = case when p_status in ('done', 'failed') then now() else processed_at end
  where id = p_refund;
$$;

create or replace function public.mark_payout(p_payout uuid, p_status money_status, p_provider_id text default null, p_failure text default null)
returns void language sql security definer set search_path = public as $$
  update payouts set status = p_status, provider_transfer_id = coalesce(p_provider_id, provider_transfer_id),
                     failure_reason = p_failure,
                     processed_at = case when p_status in ('done', 'failed') then now() else processed_at end
  where id = p_payout;
$$;

-- What the worker needs to do next. Service role only.
create or replace view public.charges_due as
  select b.id as booking_id, b.customer_id, c.provider_customer_id,
         b.total_cents - booking_collected(b.id) as amount_cents, b.currency, b.charge_on
  from bookings b join customers c on c.profile_id = b.customer_id
  where b.status = 'confirmed' and b.card_saved_at is not null
    and b.charge_on is not null and b.charge_on <= current_date
    and b.charge_retry_by is null
    and booking_collected(b.id) < b.total_cents
    and not exists (select 1 from payments p where p.booking_id = b.id and p.status = 'pending');

-- ---------------------------------------------------------------- 4. scheduled job (every 15 minutes)
create or replace function public.run_payment_jobs() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  n_req int; n_pay int; n_fail int := 0; n_rel int := 0; n_rev int := 0;
  b bookings;
begin
  -- requests nobody answered
  update bookings set status = 'expired' where status = 'requested' and respond_by < now();
  get diagnostics n_req = row_count;

  -- accepted but never paid (or card never saved)
  update bookings set status = 'expired' where status = 'accepted' and pay_by < now();
  get diagnostics n_pay = row_count;

  -- saved card failed and the customer didn't fix it in time: cancel, freeing the freelancer
  for b in select * from bookings where status = 'confirmed' and charge_retry_by < now()
                                    and booking_collected(id) < total_cents loop
    update bookings set status = 'cancelled', cancelled_at = now(), cancelled_by_role = 'customer',
                        cancel_reason = 'Payment failed' where id = b.id;
    perform queue_refund(b.id, booking_collected(b.id), 'payment_failed');
    perform cancel_queued_payouts(b.id);
    n_fail := n_fail + 1;
  end loop;

  -- release money for finished jobs
  for b in select * from bookings
            where status = 'confirmed' and released_at is null and release_after <= now()
              and booking_collected(id) >= total_cents
              and not exists (select 1 from disputes d where d.booking_id = bookings.id and d.status = 'open') loop
    if b.arrived_at is not null or b.customer_confirmed_at is not null then
      update bookings set status = 'completed', completed_at = now(), released_at = now() where id = b.id;
      update freelancers set jobs_completed = jobs_completed + 1 where profile_id = b.freelancer_id;
      perform queue_payout(b.id, 'job', b.freelancer_cents - booking_travel_paid(b.id));
      n_rel := n_rel + 1;
    elsif not exists (select 1 from disputes d where d.booking_id = b.id) then
      -- no arrival code and no word from the customer: an admin checks before anyone is paid
      insert into disputes (booking_id, reason, details)
      values (b.id, 'other', 'No arrival code was entered and the customer did not report anything.');
      n_rev := n_rev + 1;
    end if;
  end loop;

  return jsonb_build_object('requests_expired', n_req, 'unpaid_expired', n_pay,
                            'cancelled_payment_failed', n_fail, 'released', n_rel, 'sent_for_review', n_rev);
end $$;

-- ---------------------------------------------------------------- 5. on the day
-- Customer only: the code they show the freelancer on arrival.
create or replace function public.my_arrival_code(p_booking uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare b bookings;
begin
  select * into b from bookings where id = p_booking;
  if b.id is null or b.customer_id <> auth.uid() then raise exception 'Booking not found' using errcode = '42501'; end if;
  if b.status <> 'confirmed' then return null; end if;
  return b.arrival_code;
end $$;

-- The address: customer always, freelancer once paid, admins.
create or replace function public.booking_address(p_booking uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare b bookings;
begin
  select * into b from bookings where id = p_booking;
  if b.id is null then return null; end if;
  if b.customer_id = auth.uid() or is_admin()
     or (b.freelancer_id = auth.uid() and b.status in ('confirmed', 'completed')) then
    return b.address;
  end if;
  return null;
end $$;

-- Freelancer enters the customer's code on arrival. Five tries, then locked.
create or replace function public.check_in(p_booking uuid, p_code text) returns boolean
language plpgsql security definer set search_path = public as $$
declare b bookings;
begin
  select * into b from bookings where id = p_booking for update;
  if b.id is null or b.freelancer_id <> auth.uid() then raise exception 'Booking not found' using errcode = '42501'; end if;
  if b.status <> 'confirmed' then raise exception 'This booking is not confirmed'; end if;
  if b.arrived_at is not null then return true; end if;
  if current_date not between b.event_date - 1 and b.event_date + 1 then
    raise exception 'You can check in on the day of the booking';
  end if;
  if b.arrival_attempts >= 5 then raise exception 'Too many wrong codes. Contact support to check in.'; end if;

  if btrim(coalesce(p_code, '')) = b.arrival_code then
    update bookings set arrived_at = now() where id = b.id;
    return true;
  end if;
  update bookings set arrival_attempts = arrival_attempts + 1 where id = b.id;
  return false;
end $$;

-- Customer is happy: release at the next job run instead of waiting.
create or replace function public.confirm_all_went_well(p_booking uuid) returns void
language plpgsql security definer set search_path = public as $$
declare b bookings;
begin
  select * into b from bookings where id = p_booking for update;
  if b.id is null or b.customer_id <> auth.uid() then raise exception 'Booking not found' using errcode = '42501'; end if;
  if b.status <> 'confirmed' then raise exception 'This booking is not active'; end if;
  if now() < booking_start(b) then raise exception 'You can confirm once the booking has started'; end if;
  update bookings set customer_confirmed_at = now(), release_after = least(release_after, now()) where id = b.id;
end $$;

-- Customer reports a problem before the money is released.
-- No-show with no arrival code: refunded automatically, strike to the freelancer.
-- Anything else: the release is frozen and an admin decides.
create or replace function public.report_problem(p_booking uuid, p_reason dispute_reason, p_details text) returns text
language plpgsql security definer set search_path = public as $$
declare b bookings;
begin
  select * into b from bookings where id = p_booking for update;
  if b.id is null or b.customer_id <> auth.uid() then raise exception 'Booking not found' using errcode = '42501'; end if;
  if b.status <> 'confirmed' or b.released_at is not null then raise exception 'This booking can no longer be reported'; end if;
  if now() < booking_start(b) then raise exception 'You can report a problem once the booking has started'; end if;
  if exists (select 1 from disputes where booking_id = b.id and status = 'open') then
    raise exception 'A problem is already being looked at for this booking';
  end if;

  if p_reason = 'no_show' and b.arrived_at is null and booking_travel_paid(b.id) = 0 then
    update bookings set status = 'cancelled', cancelled_at = now(), cancelled_by_role = 'freelancer',
                        cancel_reason = 'Freelancer did not arrive' where id = b.id;
    perform cancel_queued_payouts(b.id);
    perform queue_refund(b.id, booking_collected(b.id), 'no_show');
    insert into disputes (booking_id, raised_by, reason, details, status, outcome, refund_cents, resolved_at)
    values (b.id, auth.uid(), 'no_show', coalesce(p_details, ''), 'resolved', 'full_refund', booking_collected(b.id), now());
    perform add_strike(b.freelancer_id, b.id, 'No-show');
    return 'refunded';
  end if;

  insert into disputes (booking_id, raised_by, reason, details)
  values (b.id, auth.uid(), p_reason, coalesce(p_details, ''));
  return 'under_review';
end $$;

-- ---------------------------------------------------------------- 6. cancellations
drop function if exists public.cancel_booking(uuid, text);
create or replace function public.cancel_booking(p_booking uuid, p_reason text) returns int
language plpgsql security definer set search_path = public as $$
declare
  b bookings; who user_role; hrs numeric; collected int; travel_paid int;
  keep_service int := 0; keep_travel int := 0; refund int := 0; comp int := 0;
begin
  select * into b from bookings where id = p_booking for update;
  if b.id is null then raise exception 'Booking not found' using errcode = '42501'; end if;
  who := case when is_admin() then 'admin'::user_role
              when auth.uid() = b.customer_id then 'customer'::user_role
              when auth.uid() = b.freelancer_id then 'freelancer'::user_role end;
  if who is null then raise exception 'Booking not found' using errcode = '42501'; end if;
  if b.status not in ('requested', 'accepted', 'confirmed') then raise exception 'This booking can no longer be cancelled'; end if;
  if b.status = 'confirmed' and now() >= booking_start(b) and who <> 'admin' then
    raise exception 'The booking has started. Report a problem instead.';
  end if;

  update bookings set status = 'cancelled', cancelled_at = now(), cancelled_by = auth.uid(),
                      cancelled_by_role = who, cancel_reason = nullif(btrim(p_reason), '')
   where id = b.id;
  if b.status <> 'confirmed' then return 0; end if;   -- nothing was charged

  collected   := booking_collected(b.id) - booking_refunded(b.id);
  travel_paid := booking_travel_paid(b.id);
  perform cancel_queued_payouts(b.id);

  if who <> 'customer' then
    -- freelancer or admin cancels: the customer gets everything back
    refund := queue_refund(b.id, collected, case who when 'freelancer' then 'freelancer_cancelled' else 'admin_cancelled' end);
    if who = 'freelancer' then perform add_strike(b.freelancer_id, b.id, 'Cancelled a confirmed booking'); end if;
    return refund;
  end if;

  -- customer cancels: refund depends on notice given
  hrs := extract(epoch from booking_start(b) - now()) / 3600;
  if hrs >= b.full_refund_days * 24 then
    keep_service := 0;
    keep_travel  := travel_paid;                              -- tickets already bought stay paid
    refund := collected - keep_travel;                        -- booking fee refunded too
  else
    keep_service := case when hrs >= b.no_refund_hours
                         then round(b.subtotal_cents * (100 - b.partial_refund_pct) / 100.0)
                         else b.subtotal_cents end;
    keep_travel  := case when hrs >= b.no_refund_hours then travel_paid else b.travel_cost_cents end;
    refund := collected - b.customer_fee_cents - keep_service - keep_travel;   -- booking fee kept
  end if;

  refund := queue_refund(b.id, greatest(refund, 0), 'customer_cancelled');
  -- freelancer is compensated for the part the customer keeps paying for
  comp := keep_service - round(keep_service * b.commission_bps / 10000.0) + (keep_travel - travel_paid);
  perform queue_payout(b.id, 'cancellation', least(comp, collected - refund - travel_paid));
  return refund;
end $$;

-- ---------------------------------------------------------------- 7. travel paid early
create or replace function public.submit_travel_proof(p_booking uuid, p_path text) returns void
language plpgsql security definer set search_path = public as $$
declare b bookings;
begin
  select * into b from bookings where id = p_booking for update;
  if b.id is null or b.freelancer_id <> auth.uid() then raise exception 'Booking not found' using errcode = '42501'; end if;
  if b.status <> 'confirmed' then raise exception 'This booking is not confirmed'; end if;
  if b.travel_cost_cents <= 0 then raise exception 'This booking has no travel cost'; end if;
  if booking_collected(b.id) < b.total_cents then raise exception 'Travel is paid early once the customer has paid in full'; end if;
  if b.travel_release not in ('none', 'rejected') then raise exception 'Travel proof has already been sent'; end if;
  if p_path is null or split_part(p_path, '/', 1) <> auth.uid()::text then raise exception 'File must be uploaded to your own folder'; end if;
  update bookings set travel_release = 'requested', travel_proof_path = p_path where id = b.id;
end $$;

-- ---------------------------------------------------------------- 8. admin
create or replace function public.admin_review_travel(p_booking uuid, p_approve boolean) returns void
language plpgsql security definer set search_path = public as $$
declare b bookings;
begin
  perform assert_admin();
  select * into b from bookings where id = p_booking for update;
  if b.travel_release <> 'requested' then raise exception 'No travel proof is waiting for review'; end if;
  if p_approve and b.status <> 'confirmed' then raise exception 'Booking is no longer confirmed'; end if;
  update bookings set travel_release = case when p_approve then 'approved'::travel_release else 'rejected'::travel_release end
   where id = b.id;
  if p_approve then perform queue_payout(b.id, 'travel', b.travel_cost_cents); end if;
end $$;

create or replace function public.admin_resolve_dispute(
  p_dispute uuid, p_outcome dispute_outcome, p_refund_cents int default null,
  p_note text default null, p_strike boolean default false
) returns void
language plpgsql security definer set search_path = public as $$
declare d disputes; b bookings; refund int := 0; refundable int;
begin
  perform assert_admin();
  select * into d from disputes where id = p_dispute for update;
  if d.id is null or d.status <> 'open' then raise exception 'Dispute is not open'; end if;
  select * into b from bookings where id = d.booking_id for update;
  refundable := booking_collected(b.id) - booking_refunded(b.id);

  if p_outcome = 'full_refund' then
    perform cancel_queued_payouts(b.id);
    refund := queue_refund(b.id, refundable, 'dispute');
    update bookings set status = 'cancelled', cancelled_at = now(), cancelled_by = auth.uid(),
                        cancelled_by_role = 'admin', cancel_reason = 'Resolved with a full refund' where id = b.id;
  else
    if p_outcome = 'partial_refund' then
      if coalesce(p_refund_cents, 0) <= 0 then raise exception 'Enter the amount to refund'; end if;
      refund := queue_refund(b.id, least(p_refund_cents, refundable), 'dispute');
    end if;
    -- the refund comes out of the freelancer's share; the platform keeps its fees
    update bookings set status = 'completed', completed_at = now(), released_at = now() where id = b.id;
    update freelancers set jobs_completed = jobs_completed + 1 where profile_id = b.freelancer_id;
    perform queue_payout(b.id, 'job', b.freelancer_cents - booking_travel_paid(b.id) - refund);
  end if;

  update disputes set status = 'resolved', outcome = p_outcome, refund_cents = refund,
                      resolution_note = nullif(btrim(p_note), ''), resolved_by = auth.uid(), resolved_at = now()
   where id = d.id;
  if p_strike then perform add_strike(b.freelancer_id, b.id, 'Dispute: ' || d.reason::text); end if;
end $$;

create or replace function public.admin_set_fee_rates(p_vertical uuid, p_commission_bps int, p_customer_fee_bps int) returns void
language plpgsql security definer set search_path = public as $$
declare cur fee_rates;
begin
  perform assert_admin();
  select * into cur from fee_rates where vertical_id = p_vertical and valid_to is null for update;
  if cur.id is not null and cur.commission_bps = p_commission_bps and cur.customer_fee_bps = p_customer_fee_bps then return; end if;
  update fee_rates set valid_to = now() where id = cur.id;
  insert into fee_rates (vertical_id, commission_bps, customer_fee_bps, created_by)
  values (p_vertical, p_commission_bps, p_customer_fee_bps, auth.uid());
end $$;

-- ---------------------------------------------------------------- execute grants
-- Supabase grants every new function to the API roles by default. Take that
-- away from all of them, then give back only what each role should call.
revoke execute on all functions in schema public from public, anon, authenticated;

grant execute on function
  public.is_admin(), public.my_role(), public.clean_country(text), public.public_name(text, text),
  public.freelancer_is_visible(uuid), public.search_freelancers(text, text, text, int),
  public.get_public_freelancer(uuid), public.is_per_unit(text)
  to anon, authenticated;

grant execute on function
  public.request_booking(uuid, uuid, date, time, int, text, text, text, text, text),
  public.respond_to_booking(uuid, boolean, int, int),
  public.cancel_booking(uuid, text),
  public.my_arrival_code(uuid),
  public.booking_address(uuid),
  public.check_in(uuid, text),
  public.confirm_all_went_well(uuid),
  public.report_problem(uuid, dispute_reason, text),
  public.submit_travel_proof(uuid, text),
  public.replace_verification_document(uuid, text, date),
  public.set_onboarding_step(int),
  public.admin_review_document(uuid, boolean, text),
  public.admin_set_account_status(uuid, account_status),
  public.admin_review_travel(uuid, boolean),
  public.admin_resolve_dispute(uuid, dispute_outcome, int, text, boolean),
  public.admin_set_fee_rates(uuid, int, int)
  to authenticated;

grant execute on function
  public.record_payment(uuid, text, text, int, text, payment_status, text),
  public.record_card_saved(uuid, text),
  public.mark_refund(uuid, money_status, text, text),
  public.mark_payout(uuid, money_status, text, text),
  public.run_payment_jobs(),
  public.expire_documents(),
  public.booking_collected(uuid)      -- used by the charges_due view
  to service_role;

-- ================================================================ 0011_payment_rls.sql
-- 0011 · Access rules for payments
-- Same two layers as 0006: RLS for rows, column grants for columns.
-- Supabase grants new tables to the API roles by default, so every new table
-- starts with those grants removed.

revoke all on public.fee_rates, public.payments, public.refunds, public.payouts,
              public.disputes, public.strikes, public.charges_due
  from anon, authenticated;

alter table public.fee_rates enable row level security;
alter table public.payments  enable row level security;
alter table public.refunds   enable row level security;
alter table public.payouts   enable row level security;
alter table public.disputes  enable row level security;
alter table public.strikes   enable row level security;

-- ---------------------------------------------------------------- fee rates (public, like prices)
grant select on public.fee_rates to anon, authenticated;
create policy fee_rates_read on public.fee_rates for select using (true);

-- ---------------------------------------------------------------- money records (read only; written by functions)
grant select on public.payments, public.refunds, public.payouts, public.disputes, public.strikes to authenticated;

create policy payments_read on public.payments for select using (
  public.is_admin() or exists (select 1 from public.bookings b where b.id = payments.booking_id and b.customer_id = auth.uid()));
create policy refunds_read on public.refunds for select using (
  public.is_admin() or exists (select 1 from public.bookings b where b.id = refunds.booking_id and b.customer_id = auth.uid()));
create policy payouts_read on public.payouts for select using (
  public.is_admin() or freelancer_id = auth.uid());
create policy disputes_read on public.disputes for select using (
  public.is_admin() or exists (select 1 from public.bookings b where b.id = disputes.booking_id
                                and auth.uid() in (b.customer_id, b.freelancer_id)));
create policy strikes_read on public.strikes for select using (
  public.is_admin() or freelancer_id = auth.uid());

-- ---------------------------------------------------------------- hidden columns
-- Column grants apply to everyone with the role, so these are hidden from
-- admins too; the app reads them through my_arrival_code() / booking_address().
do $$
declare cols text;
begin
  -- bookings: everything except the arrival code and the address
  select string_agg(quote_ident(column_name), ', ' order by ordinal_position) into cols
  from information_schema.columns
  where table_schema = 'public' and table_name = 'bookings' and column_name not in ('arrival_code', 'address');
  execute 'revoke select on public.bookings from authenticated';
  execute format('grant select (%s) on public.bookings to authenticated', cols);

  -- freelancers: hide the provider account id
  select string_agg(quote_ident(column_name), ', ' order by ordinal_position) into cols
  from information_schema.columns
  where table_schema = 'public' and table_name = 'freelancers' and column_name not in ('payout_account_id', 'payout_provider');
  execute 'revoke select on public.freelancers from authenticated';
  execute format('grant select (%s) on public.freelancers to authenticated', cols);

  -- customers: hide the provider customer id
  select string_agg(quote_ident(column_name), ', ' order by ordinal_position) into cols
  from information_schema.columns
  where table_schema = 'public' and table_name = 'customers' and column_name <> 'provider_customer_id';
  execute 'revoke select on public.customers from authenticated';
  execute format('grant select (%s) on public.customers to authenticated', cols);
end $$;

-- ---------------------------------------------------------------- contact details only after payment
-- Replaces the 0006 rule, which showed the customer's profile to the
-- freelancer from the request onwards. Before payment the freelancer sees
-- only bookings.customer_name ("Sarah M."), so nobody can arrange the job
-- off the platform.
drop policy if exists profiles_booking_counterparty on public.profiles;
create policy profiles_booking_counterparty on public.profiles for select using (
  exists (
    select 1 from public.bookings b
    where b.status in ('confirmed', 'completed')
      and ((b.freelancer_id = auth.uid() and b.customer_id = profiles.id)
        or (b.customer_id = auth.uid() and b.freelancer_id = profiles.id))
  )
);

-- ---------------------------------------------------------------- server worker
grant select on public.charges_due to service_role;
grant select, insert, update on public.payments, public.refunds, public.payouts to service_role;

-- ================================================================ 0012_admin.sql
-- 0012 · Admin page support
-- Two functions for the admin page: a one-call overview, and editing a
-- site's name, domain and payment settings. Both check is_admin().

create or replace function public.admin_overview() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform assert_admin();
  return jsonb_build_object(
    'pending_freelancers', (select count(*) from profiles where role = 'freelancer' and status = 'pending'),
    'pending_documents',   (select count(*) from verification_documents where status = 'pending'),
    'open_disputes',       (select count(*) from disputes where status = 'open'),
    'travel_requests',     (select count(*) from bookings where travel_release = 'requested'),
    'requests_waiting',    (select count(*) from bookings where status = 'requested'),
    'awaiting_payment',    (select count(*) from bookings where status = 'accepted'),
    'confirmed',           (select count(*) from bookings where status = 'confirmed'),
    'refunds_queued',      (select count(*) from refunds where status in ('queued', 'processing')),
    'refunds_failed',      (select count(*) from refunds where status = 'failed'),
    'payouts_queued',      (select count(*) from payouts where status in ('queued', 'processing')),
    'payouts_failed',      (select count(*) from payouts where status = 'failed'),
    'expiring_documents',  (select count(*) from verification_documents
                             where status = 'approved' and expires_on between current_date and current_date + 30),
    -- customer money for confirmed bookings not yet paid out or refunded, per currency
    'held', (select coalesce(jsonb_object_agg(currency, amt), '{}'::jsonb) from (
               select b.currency,
                      sum(booking_collected(b.id) - booking_refunded(b.id)
                          - (select coalesce(sum(p.amount_cents), 0) from payouts p
                              where p.booking_id = b.id and p.status <> 'cancelled'))::bigint as amt
               from bookings b where b.status = 'confirmed' group by b.currency) x where amt > 0),
    -- booking fees + commission on jobs completed in the last 30 days, per currency
    'earned_30d', (select coalesce(jsonb_object_agg(currency, amt), '{}'::jsonb) from (
               select currency, sum(customer_fee_cents + commission_cents)::bigint as amt
               from bookings where status = 'completed' and completed_at > now() - interval '30 days'
               group by currency) x)
  );
end $$;

-- p_settings: any of site_name, domain, tagline, active, respond_hours, pay_hours,
-- charge_window_days, release_hours, full_refund_days, partial_refund_pct,
-- no_refund_hours, strikes_to_suspend. Missing keys are left as they are.
-- Existing bookings keep the settings they were accepted under.
create or replace function public.admin_update_site(p_vertical uuid, p_settings jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare s jsonb := coalesce(p_settings, '{}'::jsonb);
begin
  perform assert_admin();
  if exists (select 1 from jsonb_object_keys(s) k where k not in (
      'site_name', 'domain', 'tagline', 'active', 'respond_hours', 'pay_hours', 'charge_window_days',
      'release_hours', 'full_refund_days', 'partial_refund_pct', 'no_refund_hours', 'strikes_to_suspend')) then
    raise exception 'Unknown setting';
  end if;
  if s ? 'site_name' and coalesce(btrim(s->>'site_name'), '') = '' then raise exception 'Site name cannot be empty'; end if;

  update verticals set
    site_name          = case when s ? 'site_name' then btrim(s->>'site_name') else site_name end,
    domain             = case when s ? 'domain' then nullif(lower(btrim(s->>'domain')), '') else domain end,
    tagline            = case when s ? 'tagline' then nullif(btrim(s->>'tagline'), '') else tagline end,
    active             = coalesce((s->>'active')::boolean, active),
    respond_hours      = coalesce((s->>'respond_hours')::int, respond_hours),
    pay_hours          = coalesce((s->>'pay_hours')::int, pay_hours),
    charge_window_days = coalesce((s->>'charge_window_days')::int, charge_window_days),
    release_hours      = coalesce((s->>'release_hours')::int, release_hours),
    full_refund_days   = coalesce((s->>'full_refund_days')::int, full_refund_days),
    partial_refund_pct = coalesce((s->>'partial_refund_pct')::int, partial_refund_pct),
    no_refund_hours    = coalesce((s->>'no_refund_hours')::int, no_refund_hours),
    strikes_to_suspend = coalesce((s->>'strikes_to_suspend')::int, strikes_to_suspend)
  where id = p_vertical;
  if not found then raise exception 'Site not found'; end if;
end $$;

revoke execute on function public.admin_overview(), public.admin_update_site(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.admin_overview(), public.admin_update_site(uuid, jsonb) to authenticated;

-- ================================================================ 0013_stripe.sql
-- =====================================================================
-- 0013  Stripe
-- Stripe can deliver the same webhook more than once, and in any order.
--  1. record_payment ignores a payment it has already recorded as
--     succeeded, so a repeat can't confirm twice or queue a second refund.
--  2. stripe_events remembers which webhook events have been handled.
-- =====================================================================

create table if not exists public.stripe_events (
  id          text primary key,           -- evt_…
  type        text not null,
  received_at timestamptz not null default now()
);
alter table public.stripe_events enable row level security;   -- no policies: server only
revoke all on public.stripe_events from public, anon, authenticated;
grant select, insert on public.stripe_events to service_role;

create or replace function public.record_payment(
  p_booking uuid, p_provider text, p_provider_payment_id text,
  p_amount_cents int, p_currency text, p_status payment_status, p_failure text default null
) returns text
language plpgsql security definer set search_path = public as $$
declare b bookings; paid int; prev payment_status;
begin
  select * into b from bookings where id = p_booking for update;
  if b.id is null then raise exception 'Booking not found'; end if;
  if upper(p_currency) <> b.currency then raise exception 'Currency % does not match booking (%)', p_currency, b.currency; end if;

  -- already recorded as paid: a repeat (or a late 'failed') changes nothing
  select status into prev from payments where provider = p_provider and provider_payment_id = p_provider_payment_id;
  if prev = 'succeeded' then return b.status::text; end if;

  insert into payments (booking_id, provider, provider_payment_id, amount_cents, currency, status, failure_reason, succeeded_at)
  values (b.id, p_provider, p_provider_payment_id, p_amount_cents, upper(p_currency), p_status, p_failure,
          case when p_status = 'succeeded' then now() end)
  on conflict (provider, provider_payment_id) do update
    set status = excluded.status, failure_reason = excluded.failure_reason,
        amount_cents = excluded.amount_cents,
        succeeded_at = coalesce(payments.succeeded_at, excluded.succeeded_at);

  if p_status = 'failed' then
    -- a scheduled charge on a saved card failed: give the customer 72 hours to fix it
    if b.status = 'confirmed' and b.card_saved_at is not null and b.charge_retry_by is null then
      update bookings set charge_retry_by = now() + interval '72 hours' where id = b.id;
    end if;
    return b.status::text;
  end if;
  if p_status <> 'succeeded' then return b.status::text; end if;

  -- money arrived for a booking that has already ended: send it straight back
  if b.status in ('cancelled', 'expired', 'declined') then
    perform queue_refund(b.id, p_amount_cents, 'paid_after_booking_ended');
    return b.status::text;
  end if;

  paid := booking_collected(b.id);
  if paid >= b.total_cents then
    update bookings set charge_retry_by = null, charge_on = null where id = b.id;
    perform confirm_paid_booking(b.id);
  end if;
  select status into b.status from bookings where id = b.id;
  return b.status::text;
end $$;

revoke execute on function public.record_payment(uuid, text, text, int, text, payment_status, text) from public, anon, authenticated;
grant  execute on function public.record_payment(uuid, text, text, int, text, payment_status, text) to service_role;

-- ================================================================ 0014_rebrand.sql
-- =====================================================================
-- 0014  Rebrand: Privé → Get Your Top
-- Renames the three sites, sets the chef site's domain and new taglines.
-- The entertainer and photographer domains stay empty until bought:
-- set them in the admin page (Sites and fees) when they're live.
-- =====================================================================

update public.verticals set site_name = 'Get Your Top Chef',
       domain = coalesce(domain, 'getyourtopchef.com'),
       tagline = 'Top private chefs, wherever you''re staying'
 where slug = 'chefs';
update public.verticals set site_name = 'Get Your Top Entertainer',
       tagline = 'Top entertainers for parties, weddings and villas'
 where slug = 'entertainers';
update public.verticals set site_name = 'Get Your Top Photographer',
       tagline = 'Top photographers for holidays, weddings and families'
 where slug = 'photographers';

-- ================================================================ seed.sql
-- Seed: countries, the Get Your Top sites, required documents, starting fees.
-- Safe to re-run. Demo accounts for local testing live in local-test/demo.sql.

-- ---------------------------------------------------------------- countries (ISO 3166-1)
insert into public.countries (code, name, currency) values
  ('AD','Andorra','EUR'),('AE','United Arab Emirates','AED'),('AL','Albania','ALL'),('AR','Argentina','ARS'),
  ('AT','Austria','EUR'),('AU','Australia','AUD'),('BA','Bosnia and Herzegovina','BAM'),('BB','Barbados','BBD'),
  ('BE','Belgium','EUR'),('BG','Bulgaria','BGN'),('BH','Bahrain','BHD'),('BR','Brazil','BRL'),('BS','Bahamas','BSD'),
  ('CA','Canada','CAD'),('CH','Switzerland','CHF'),('CL','Chile','CLP'),('CN','China','CNY'),('CO','Colombia','COP'),
  ('CR','Costa Rica','CRC'),('CV','Cape Verde','CVE'),('CY','Cyprus','EUR'),('CZ','Czech Republic','CZK'),
  ('DE','Germany','EUR'),('DK','Denmark','DKK'),('DO','Dominican Republic','DOP'),('EE','Estonia','EUR'),
  ('EG','Egypt','EGP'),('ES','Spain','EUR'),('FI','Finland','EUR'),('FJ','Fiji','FJD'),('FR','France','EUR'),
  ('GB','United Kingdom','GBP'),('GE','Georgia','GEL'),('GI','Gibraltar','GIP'),('GR','Greece','EUR'),
  ('HK','Hong Kong','HKD'),('HR','Croatia','EUR'),('HU','Hungary','HUF'),('ID','Indonesia','IDR'),
  ('IE','Ireland','EUR'),('IL','Israel','ILS'),('IN','India','INR'),('IS','Iceland','ISK'),('IT','Italy','EUR'),
  ('JM','Jamaica','JMD'),('JO','Jordan','JOD'),('JP','Japan','JPY'),('KE','Kenya','KES'),('KR','South Korea','KRW'),
  ('KW','Kuwait','KWD'),('LB','Lebanon','LBP'),('LK','Sri Lanka','LKR'),('LT','Lithuania','EUR'),('LU','Luxembourg','EUR'),
  ('LV','Latvia','EUR'),('MA','Morocco','MAD'),('MC','Monaco','EUR'),('ME','Montenegro','EUR'),('MK','North Macedonia','MKD'),
  ('MT','Malta','EUR'),('MU','Mauritius','MUR'),('MV','Maldives','MVR'),('MX','Mexico','MXN'),('MY','Malaysia','MYR'),
  ('NG','Nigeria','NGN'),('NL','Netherlands','EUR'),('NO','Norway','NOK'),('NZ','New Zealand','NZD'),('OM','Oman','OMR'),
  ('PA','Panama','PAB'),('PE','Peru','PEN'),('PH','Philippines','PHP'),('PL','Poland','PLN'),('PT','Portugal','EUR'),
  ('QA','Qatar','QAR'),('RO','Romania','RON'),('RS','Serbia','RSD'),('SA','Saudi Arabia','SAR'),('SC','Seychelles','SCR'),
  ('SE','Sweden','SEK'),('SG','Singapore','SGD'),('SI','Slovenia','EUR'),('SK','Slovakia','EUR'),('SM','San Marino','EUR'),
  ('TH','Thailand','THB'),('TN','Tunisia','TND'),('TR','Turkey','TRY'),('TW','Taiwan','TWD'),('TZ','Tanzania','TZS'),
  ('UA','Ukraine','UAH'),('US','United States','USD'),('UY','Uruguay','UYU'),('VN','Vietnam','VND'),
  ('ZA','South Africa','ZAR')
on conflict (code) do nothing;

-- ---------------------------------------------------------------- sites
insert into public.verticals (slug, site_name, domain, noun, noun_plural, price_unit, tagline, sort_order) values
  ('chefs',         'Get Your Top Chef',         'getyourtopchef.com', 'chef',         'chefs',         'per person',  'Top private chefs, wherever you''re staying', 1),
  ('entertainers',  'Get Your Top Entertainer',  null,                 'entertainer',  'entertainers',  'per event',   'Top entertainers for parties, weddings and villas', 2),
  ('photographers', 'Get Your Top Photographer', null,                 'photographer', 'photographers', 'per session', 'Top photographers for holidays, weddings and families', 3)
on conflict (slug) do nothing;

-- ---------------------------------------------------------------- required documents
-- Every skill
insert into public.document_types (vertical_id, code, name, help_text, has_expiry, required, sort_order)
select null, 'photo_id', 'Photo ID', 'Passport or national ID card. Never shown to customers.', true, true, 1
where not exists (select 1 from public.document_types where vertical_id is null and code = 'photo_id');

-- Per skill
insert into public.document_types (vertical_id, code, name, help_text, has_expiry, required, sort_order)
select v.id, d.code, d.name, d.help, d.has_expiry, d.required, d.sort
from public.verticals v
join (values
  ('chefs',         'food_hygiene', 'Food hygiene certificate',          'Level 2 or the equivalent in your country.',        true,  true,  2),
  ('chefs',         'insurance',    'Public liability insurance',        'Optional — shows customers you''re covered.',       true,  false, 3),
  ('entertainers',  'insurance',    'Public liability insurance',        'Most venues ask for it.',                           true,  true,  2),
  ('entertainers',  'pat_test',     'Equipment safety (PAT) certificate', 'For anyone bringing sound or lighting kit.',       true,  false, 3),
  ('photographers', 'insurance',    'Public liability insurance',        'Needed for weddings and events.',                   true,  true,  2),
  ('photographers', 'portfolio',    'Portfolio',                         'A link or PDF with ten recent images.',             false, true,  3)
) as d(slug, code, name, help, has_expiry, required, sort) on d.slug = v.slug
where not exists (select 1 from public.document_types x where x.vertical_id = v.id and x.code = d.code);

-- ---------------------------------------------------------------- fee rates
-- Percentages of the service price, so they work in every currency:
-- 12% commission from the freelancer, 5% booking fee from the customer.
-- Change later with admin_set_fee_rates(); history is kept.
insert into public.fee_rates (vertical_id, commission_bps, customer_fee_bps)
select v.id, 1200, 500 from public.verticals v
where not exists (select 1 from public.fee_rates f where f.vertical_id = v.id and f.valid_to is null);
