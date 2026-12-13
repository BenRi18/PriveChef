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
