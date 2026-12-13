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
