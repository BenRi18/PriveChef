-- Privé — complete database setup. Generated from migrations/ and seed.sql.
-- Run once on a fresh Supabase project (SQL editor).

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

-- ================================================================ seed.sql
-- Seed: countries, the Privé sites, required documents, starting fees.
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
  ('chefs',         'Privé Chef',  null, 'chef',         'chefs',         'per person',  'A private chef, wherever you''re staying', 1),
  ('entertainers',  'Privé Stage', null, 'entertainer',  'entertainers',  'per event',   'Live entertainment for parties, weddings and villas', 2),
  ('photographers', 'Privé Lens',  null, 'photographer', 'photographers', 'per session', 'Holiday, wedding and family photographers', 3)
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

-- ---------------------------------------------------------------- starting fees
-- Flat fee per confirmed booking. Change later in the admin portal or with
-- admin_set_booking_fee(); history is kept.
insert into public.booking_fees (vertical_id, amount_cents, currency)
select v.id, f.amount, 'EUR'
from public.verticals v
join (values ('chefs', 1500), ('entertainers', 2000), ('photographers', 2000)) as f(slug, amount) on f.slug = v.slug
where not exists (select 1 from public.booking_fees b where b.vertical_id = v.id and b.valid_to is null);
