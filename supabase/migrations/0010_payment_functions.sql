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
