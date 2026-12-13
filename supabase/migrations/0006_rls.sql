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
