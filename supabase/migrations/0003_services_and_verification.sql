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
