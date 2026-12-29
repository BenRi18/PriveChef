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
