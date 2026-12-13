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
