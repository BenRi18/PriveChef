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
