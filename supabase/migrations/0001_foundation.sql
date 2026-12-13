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
