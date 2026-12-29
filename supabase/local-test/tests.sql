-- RLS, function and payment tests. Each block switches to a real database
-- role and user id. Time is simulated by moving booking dates as superuser.
\set ON_ERROR_STOP 1
create or replace function pg_temp.as_user(uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(uid, ''), false);
  if uid is null then execute 'set role anon'; else execute 'set role authenticated'; end if;
end $$;
create or replace function pg_temp.as_server() returns void language plpgsql as $$
begin perform set_config('request.jwt.claim.sub', '', false); execute 'set role service_role'; end $$;
create or replace function pg_temp.expect_error(sql text, label text) returns void language plpgsql as $$
begin
  begin execute sql;
  exception when others then raise notice 'ok   · % (blocked: %)', label, sqlerrm; return; end;
  raise exception 'FAIL · % should have been blocked', label;
end $$;
create or replace function pg_temp.check(cond boolean, label text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FAIL · %', label; end if; raise notice 'ok   · %', label; end $$;
grant execute on function pg_temp.as_user(text), pg_temp.as_server(), pg_temp.expect_error(text, text), pg_temp.check(boolean, text)
  to anon, authenticated, service_role;

\set admin   '''00000000-0000-4000-8000-000000000001'''
\set sarah   '''00000000-0000-4000-8000-000000000101'''
\set marco   '''00000000-0000-4000-8000-000000000201'''
\set lucia   '''00000000-0000-4000-8000-000000000202'''
\set eleanor '''00000000-0000-4000-8000-000000000203'''
\set tomas   '''00000000-0000-4000-8000-000000000204'''

\echo
\echo ===== Seed and sign-up
reset role;
select pg_temp.check((select string_agg(site_name, ', ' order by sort_order) from verticals) = 'Get Your Top Chef, Get Your Top Entertainer, Get Your Top Photographer', 'sites seeded with Get Your Top names');
select pg_temp.check(not exists (select 1 from verticals where site_name ilike '%isla%'), 'no islachef branding left');
select pg_temp.check((select count(*) from fee_rates where valid_to is null) = 3, 'every site has current fee rates');
select pg_temp.check((select currency from countries where code = 'GB') = 'GBP', 'countries carry their currency');
select pg_temp.check((select role from profiles where id = :sarah) = 'customer' and (select status from profiles where id = :sarah) = 'approved', 'customer approved on sign-up');
select pg_temp.check((select country_code from profiles where id = :sarah) = 'GB', 'sign-up stores ISO country code');
select pg_temp.check((select status from profiles where id = :tomas) = 'pending', 'freelancer starts pending');
insert into auth.users (email, raw_user_meta_data) values ('sneaky@demo.test', '{"role":"admin","country_code":"zz"}');
select pg_temp.check((select role from profiles where email = 'sneaky@demo.test') = 'customer', 'admin role cannot be self-assigned');
select pg_temp.check((select country_code from profiles where email = 'sneaky@demo.test') is null, 'unknown country code is dropped');

\echo
\echo ===== Visitors and search
select pg_temp.as_user(null);
select pg_temp.check((select count(*) from search_freelancers('chefs')) = 3, 'search shows 3 verified chefs, not the pending one');
select pg_temp.check((select count(*) from search_freelancers('chefs', 'gb', 'London') where match_group = 'local') = 1, 'London: Eleanor is local');
select pg_temp.check((select count(*) from search_freelancers('chefs', 'GB', 'London') where match_group = 'travels') = 2, 'London: Marco and Lucía will travel there');
select pg_temp.check((select count(*) from search_freelancers('chefs', 'FR')) = 2, 'France: only the international chefs');
select pg_temp.check((select display_name from get_public_freelancer(:marco)) = 'Marco C.', 'public name is first name + initial');
select pg_temp.expect_error('select whatsapp from freelancers', 'visitors cannot read the freelancers table');
select pg_temp.expect_error('select email from profiles', 'visitors cannot read profiles');
select pg_temp.expect_error('select expire_documents()', 'visitors cannot run the expiry job (was open in 0005)');
select pg_temp.expect_error($$select record_payment('00000000-0000-4000-8000-000000000000', 'stripe', 'x', 1, 'EUR', 'succeeded')$$, 'visitors cannot record payments');
select pg_temp.expect_error('select * from charges_due', 'visitors cannot see the charge queue');
select pg_temp.check((select count(*) from fee_rates) = 3, 'fee rates are public');

\echo
\echo ===== Payouts must be set up
reset role;
update freelancers set payouts_enabled = false where profile_id = :eleanor;
select pg_temp.as_user(null);
select pg_temp.check((select count(*) from search_freelancers('chefs', 'GB', 'London') where match_group = 'local') = 0, 'freelancer without a payout account is hidden');
reset role;
update freelancers set payouts_enabled = true where profile_id = :eleanor;
select pg_temp.as_user(:eleanor);
select pg_temp.expect_error($$update freelancers set payouts_enabled = true where profile_id = auth.uid()$$, 'freelancer cannot switch on payouts themselves');
select pg_temp.expect_error($$select payout_account_id from freelancers where profile_id = auth.uid()$$, 'provider account id is hidden from the app');

\echo
\echo ===== Onboarding and verification (pending freelancer)
select pg_temp.as_user(:tomas);
select pg_temp.expect_error($$update profiles set status = 'approved' where id = auth.uid()$$, 'freelancer cannot self-approve');
select pg_temp.expect_error($$update freelancers set jobs_completed = 99 where profile_id = auth.uid()$$, 'cannot inflate jobs completed');
update freelancers set headline = 'Volcanic grill', base_country = 'ES' where profile_id = auth.uid();
insert into services (freelancer_id, title, price_cents, currency, min_quantity) values (auth.uid(), 'Volcanic BBQ', 4000, 'EUR', 2);
select replace_verification_document((select id from document_types where code = 'photo_id'), auth.uid() || '/id.pdf', current_date + 400);
select replace_verification_document((select id from document_types where code = 'photo_id'), auth.uid() || '/id-v2.pdf', current_date + 500);
select pg_temp.check((select count(*) from verification_documents where status <> 'archived') = 1, 're-upload archives the old version');
select pg_temp.expect_error($$select replace_verification_document((select id from document_types where code='photo_id'), 'someone-else/x.pdf', current_date + 10)$$, 'cannot point a document at another user''s folder');
select replace_verification_document((select dt.id from document_types dt join verticals v on v.id = dt.vertical_id where v.slug='chefs' and dt.code='food_hygiene'), auth.uid() || '/hygiene.pdf', current_date + 200);
select pg_temp.as_user(:admin);
select admin_set_account_status(:tomas, 'approved');
select admin_review_document(id, true) from verification_documents where freelancer_id = :tomas and status = 'pending';
select pg_temp.check(not freelancer_is_visible(:tomas), 'approved and verified, but no payout account yet: still hidden');

\echo
\echo ===== A. Pay now, travel paid early, arrival code, release
select pg_temp.as_user(:sarah);
update profiles set city = 'Brighton' where id = auth.uid();
select pg_temp.check((select city from profiles where id = auth.uid()) = 'Brighton', 'customer can edit own details');
select pg_temp.expect_error($$select request_booking('00000000-0000-4000-8000-000000000203', null, current_date + 5, '19:00', 4, 'FR', 'Paris', null, null, null)$$, 'national-only freelancer cannot be booked abroad');
select pg_temp.expect_error($$select request_booking('00000000-0000-4000-8000-000000000201', null, current_date, '19:00', 4, 'GB', 'London', null, null, null)$$, 'same-day requests rejected');
select request_booking(:marco, (select id from services where title = 'Atlantic tasting menu'), current_date + 10, '19:00', 4,
                       'GB', 'London', '1 Test Road', 'One vegetarian', 'Anniversary') as bk_a \gset
select pg_temp.check((select status from bookings where id = :'bk_a') = 'requested' and (select total_cents from bookings where id = :'bk_a') = 0, 'request is free: nothing to pay yet');
select pg_temp.check((select respond_by from bookings where id = :'bk_a') > now(), 'freelancer has a reply deadline');
select pg_temp.expect_error(format('select confirm_all_went_well(%L)', :'bk_a'), 'cannot confirm a request');

select pg_temp.as_user(:marco);
select pg_temp.check((select customer_name from bookings where id = :'bk_a') = 'Sarah M.', 'freelancer sees "Sarah M." on the request');
select pg_temp.check((select count(*) from profiles where id = :sarah) = 0, 'freelancer cannot see customer contact details before payment');
select pg_temp.check(booking_address(:'bk_a') is null, 'address hidden from freelancer before payment');
select pg_temp.expect_error(format('select address from bookings where id = %L', :'bk_a'), 'address column cannot be read directly');
select respond_to_booking(:'bk_a', true, 25000);
select pg_temp.check((select subtotal_cents  from bookings where id = :'bk_a') = 34000, 'subtotal = 85.00 × 4');
select pg_temp.check((select customer_fee_cents from bookings where id = :'bk_a') = 1700, 'customer fee = 5% of subtotal');
select pg_temp.check((select commission_cents from bookings where id = :'bk_a') = 4080, 'commission = 12% of subtotal');
select pg_temp.check((select total_cents from bookings where id = :'bk_a') = 60700, 'customer pays subtotal + travel + fee');
select pg_temp.check((select freelancer_cents from bookings where id = :'bk_a') = 54920, 'freelancer gets subtotal − commission + travel');
select pg_temp.check((select charge_on from bookings where id = :'bk_a') is null, 'booking within 30 days: pay now');
select pg_temp.check((select status from bookings where id = :'bk_a') = 'accepted', 'accepted, awaiting payment');

select pg_temp.as_user(:sarah);
select pg_temp.check((select count(*) from freelancers where profile_id = :marco) = 0, 'no WhatsApp before payment');
select pg_temp.expect_error(format($$select record_payment(%L, 'stripe', 'pi_fake', 60700, 'EUR', 'succeeded')$$, :'bk_a'), 'customer cannot mark own booking paid');
select pg_temp.expect_error($$insert into payments (booking_id, provider, provider_payment_id, amount_cents, currency, status) select id, 'x', 'y', 1, 'EUR', 'succeeded' from bookings limit 1$$, 'customer cannot write payment rows');
select pg_temp.check(my_arrival_code(:'bk_a') is null, 'no arrival code before payment');

select pg_temp.as_server();
select pg_temp.check(record_payment(:'bk_a', 'stripe', 'pi_a', 60700, 'EUR', 'pending') = 'accepted', 'pending payment does not confirm');
select pg_temp.expect_error(format($$select record_payment(%L, 'stripe', 'pi_bad', 60700, 'GBP', 'succeeded')$$, :'bk_a'), 'wrong currency rejected');
select pg_temp.check(record_payment(:'bk_a', 'stripe', 'pi_a', 60700, 'EUR', 'succeeded') = 'confirmed', 'payment confirms the booking');
select pg_temp.check((select count(*) from payments where booking_id = :'bk_a') = 1, 'webhook retries update the same payment row');
reset role;
select arrival_code as code_before from bookings where id = :'bk_a' \gset
select pg_temp.as_server();
select pg_temp.check(record_payment(:'bk_a', 'stripe', 'pi_a', 60700, 'EUR', 'succeeded') = 'confirmed', 'repeated Stripe event: still confirmed');
select pg_temp.check(record_payment(:'bk_a', 'stripe', 'pi_a', 60700, 'EUR', 'failed') = 'confirmed', 'late failed event after success is ignored');
reset role;
select pg_temp.check((select arrival_code from bookings where id = :'bk_a') = :'code_before', 'repeat does not change the arrival code');
select pg_temp.check((select status from payments where provider_payment_id = 'pi_a') = 'succeeded' and (select charge_retry_by from bookings where id = :'bk_a') is null, 'payment stays succeeded, no retry window opened');
select pg_temp.as_server();

select pg_temp.as_user(:sarah);
select my_arrival_code(:'bk_a') as code_a \gset
select pg_temp.check(:'code_a' ~ '^[0-9]{4}$', 'customer gets a 4-digit arrival code');
select pg_temp.check((select whatsapp from freelancers where profile_id = :marco) is not null, 'WhatsApp visible once paid');
select pg_temp.check((select count(*) from payments where booking_id = :'bk_a') = 1, 'customer sees own payment');

select pg_temp.as_user(:marco);
select pg_temp.expect_error(format('select arrival_code from bookings where id = %L', :'bk_a'), 'freelancer cannot read the arrival code');
select pg_temp.expect_error(format('select my_arrival_code(%L)', :'bk_a'), 'freelancer cannot fetch the arrival code');
select pg_temp.check(booking_address(:'bk_a') = '1 Test Road', 'freelancer sees the address once paid');
select pg_temp.check((select full_name from profiles where id = :sarah) = 'Sarah Mitchell', 'freelancer sees customer contact once paid');
select pg_temp.expect_error(format('select check_in(%L, %L)', :'bk_a', :'code_a'), 'check-in only on the day');
select pg_temp.expect_error(format($$select submit_travel_proof(%L, 'someone/else.pdf')$$, :'bk_a'), 'travel proof must be in own folder');
select submit_travel_proof(:'bk_a', :marco || '/flights.pdf');

select pg_temp.as_user(:admin);
select admin_review_travel(:'bk_a', true);
select pg_temp.check((select amount_cents from payouts where booking_id = :'bk_a' and kind = 'travel') = 25000, 'travel paid out early after admin approval');

reset role;
update bookings set event_date = current_date, start_time = '00:00' where id = :'bk_a';
select pg_temp.as_user(:marco);
select pg_temp.check(not check_in(:'bk_a', case when :'code_a' = '0000' then '1111' else '0000' end), 'wrong code is refused');
select pg_temp.check((select arrival_attempts from bookings where id = :'bk_a') = 1, 'wrong tries are counted');
select pg_temp.check(check_in(:'bk_a', :'code_a'), 'right code checks the freelancer in');

select pg_temp.as_server();
select run_payment_jobs();
select pg_temp.check((select released_at from bookings where id = :'bk_a') is null, 'not released before the 48-hour window');
reset role;
update bookings set release_after = now() - interval '1 minute' where id = :'bk_a';
select pg_temp.as_server();
select pg_temp.check((run_payment_jobs()->>'released')::int = 1, 'released after the window');
reset role;
select pg_temp.check((select status from bookings where id = :'bk_a') = 'completed', 'booking completed on release');
select pg_temp.check((select amount_cents from payouts where booking_id = :'bk_a' and kind = 'job') = 29920, 'job payout = 549.20 − 250.00 travel already paid');
select pg_temp.check((select sum(amount_cents) from payouts where booking_id = :'bk_a') + 1700 + 4080 = 60700, 'payouts + platform fees = exactly what the customer paid');
select pg_temp.check((select jobs_completed from freelancers where profile_id = :marco) = 1, 'jobs completed counts the release');
select pg_temp.as_server();
select mark_payout(id, 'done', 'tr_123') from payouts where booking_id = :'bk_a';
reset role;
select pg_temp.check((select count(*) from payouts where booking_id = :'bk_a' and status = 'done') = 2, 'server marks payouts done');
select pg_temp.as_user(:lucia);
select pg_temp.check((select count(*) from payouts) = 0, 'freelancers only see their own payouts');

\echo
\echo ===== B. No-show is refunded automatically, with a strike
select pg_temp.as_user(:sarah);
select request_booking(:lucia, (select id from services where title = 'Paella night'), current_date + 5, '20:00', 2, 'ES', 'lanzarote', null, null, null) as bk_b \gset
select pg_temp.check(not (select needs_travel from bookings where id = :'bk_b'), 'booking in the freelancer''s own city needs no travel');
select pg_temp.as_user(:lucia);
select respond_to_booking(:'bk_b', true, 99999);
select pg_temp.check((select travel_cost_cents from bookings where id = :'bk_b') = 0, 'travel ignored when no travel is needed');
select pg_temp.check((select total_cents from bookings where id = :'bk_b') = 9450, 'total = 90.00 + 4.50 fee');
select pg_temp.as_server();
select record_payment(:'bk_b', 'stripe', 'pi_b', 9450, 'EUR', 'succeeded');
select pg_temp.as_user(:sarah);
select pg_temp.expect_error(format($$select report_problem(%L, 'no_show', 'Nobody came')$$, :'bk_b'), 'cannot report a no-show before the start time');
reset role;
update bookings set event_date = current_date, start_time = '00:00' where id = :'bk_b';
select pg_temp.as_user(:sarah);
select pg_temp.check(report_problem(:'bk_b', 'no_show', 'Nobody came') = 'refunded', 'no-show without a code is refunded straight away');
reset role;
select pg_temp.check((select amount_cents from refunds where booking_id = :'bk_b') = 9450, 'full amount refunded, booking fee included');
select pg_temp.check((select status from bookings where id = :'bk_b') = 'cancelled', 'booking cancelled');
select pg_temp.as_server();
select record_payment(:'bk_b', 'stripe', 'pi_b', 9450, 'EUR', 'succeeded');
reset role;
select pg_temp.check((select count(*) from refunds where booking_id = :'bk_b') = 1, 'repeated payment event after cancelling does not refund twice');
select pg_temp.as_server();
select record_payment(:'bk_b', 'stripe', 'pi_b_late', 9450, 'EUR', 'succeeded');
reset role;
select pg_temp.check((select count(*) from refunds where booking_id = :'bk_b' and reason = 'paid_after_booking_ended') = 1, 'a genuinely new payment after cancelling is refunded');
select pg_temp.as_server();
select pg_temp.check((select count(*) from stripe_events) = 0, 'server can read processed Stripe events');
insert into stripe_events (id, type) values ('evt_test', 'test');
select pg_temp.as_user(:sarah);
select pg_temp.expect_error('select * from stripe_events', 'customers cannot read Stripe events');
reset role;
select pg_temp.check((select count(*) from strikes where freelancer_id = :lucia) = 1, 'freelancer gets a strike');
select pg_temp.check((select status from profiles where id = :lucia) = 'approved', 'one strike does not suspend');

\echo
\echo ===== C. Freelancer cancels: full refund, second strike suspends
select pg_temp.as_user(:sarah);
select request_booking(:lucia, (select id from services where title = 'Paella night'), current_date + 12, '20:00', 2, 'ES', 'Lanzarote', null, null, null) as bk_c \gset
select pg_temp.as_user(:lucia);
select respond_to_booking(:'bk_c', true);
select pg_temp.as_server();
select record_payment(:'bk_c', 'stripe', 'pi_c', 9450, 'EUR', 'succeeded');
select pg_temp.as_user(:lucia);
select pg_temp.check(cancel_booking(:'bk_c', 'Double booked') = 9450, 'freelancer cancelling refunds the customer in full');
reset role;
select pg_temp.check((select status from profiles where id = :lucia) = 'suspended', 'second strike in a year suspends the account');
select pg_temp.as_user(null);
select pg_temp.check(not exists (select 1 from search_freelancers('chefs') where id = :lucia), 'suspended freelancer disappears from search');

\echo
\echo ===== D. Customer cancellation tiers (GBP)
select pg_temp.as_user(:sarah);
select request_booking(:eleanor, (select id from services where title = 'Seasonal dinner party'), current_date + 20, '19:00', 4, 'GB', 'London', null, null, null) as bk_d1 \gset
select request_booking(:eleanor, (select id from services where title = 'Seasonal dinner party'), current_date + 3,  '12:00', 4, 'GB', 'London', null, null, null) as bk_d2 \gset
select request_booking(:eleanor, (select id from services where title = 'Seasonal dinner party'), current_date + 1,  '12:00', 4, 'GB', 'London', null, null, null) as bk_d3 \gset
select pg_temp.as_user(:eleanor);
select respond_to_booking(:'bk_d1', true); select respond_to_booking(:'bk_d2', true); select respond_to_booking(:'bk_d3', true);
select pg_temp.check((select currency from bookings where id = :'bk_d1') = 'GBP' and (select total_cents from bookings where id = :'bk_d1') = 33600, 'GBP booking: 320.00 + 16.00 fee');
select pg_temp.as_server();
select record_payment(:'bk_d1', 'stripe', 'pi_d1', 33600, 'GBP', 'succeeded');
select record_payment(:'bk_d2', 'stripe', 'pi_d2', 33600, 'GBP', 'succeeded');
select record_payment(:'bk_d3', 'stripe', 'pi_d3', 33600, 'GBP', 'succeeded');
select pg_temp.as_user(:sarah);
select pg_temp.check(cancel_booking(:'bk_d1', 'Plans changed') = 33600, '20 days out: everything refunded, fee included');
select pg_temp.check(cancel_booking(:'bk_d2', 'Plans changed') = 16000, '3 days out: half the service refunded, fee kept');
select pg_temp.check(cancel_booking(:'bk_d3', 'Plans changed') = 0, 'under 48 hours: no refund');
reset role;
select pg_temp.check(not exists (select 1 from payouts where booking_id = :'bk_d1'), 'full-refund tier: nothing to the freelancer');
select pg_temp.check((select amount_cents from payouts where booking_id = :'bk_d2' and kind = 'cancellation') = 14080, '3 days out: freelancer gets 160.00 − 12%');
select pg_temp.check((select amount_cents from payouts where booking_id = :'bk_d3' and kind = 'cancellation') = 28160, 'under 48 hours: freelancer gets their full share');
select pg_temp.check((select count(*) from strikes where freelancer_id = :eleanor) = 0, 'customer cancellations give no strike');

\echo
\echo ===== E. Far-off booking: card saved, charged 30 days before
select pg_temp.as_user(:sarah);
select request_booking(:eleanor, (select id from services where title = 'Seasonal dinner party'), current_date + 120, '19:00', 4, 'GB', 'London', null, null, null) as bk_e \gset
select request_booking(:eleanor, (select id from services where title = 'Seasonal dinner party'), current_date + 150, '19:00', 4, 'GB', 'London', null, null, null) as bk_e2 \gset
select pg_temp.as_user(:eleanor);
select respond_to_booking(:'bk_e', true); select respond_to_booking(:'bk_e2', true);
select pg_temp.check((select charge_on from bookings where id = :'bk_e') = current_date + 90, 'charge date set 30 days before the event');
select pg_temp.as_server();
select pg_temp.check(record_card_saved(:'bk_e', 'cus_sarah') = 'confirmed', 'saving the card confirms the booking');
select record_card_saved(:'bk_e2', 'cus_sarah');
select pg_temp.check((select count(*) from charges_due) = 0, 'nothing to charge before the charge date');
reset role;
update bookings set charge_on = current_date where id in (:'bk_e', :'bk_e2');
select pg_temp.as_server();
select pg_temp.check((select amount_cents from charges_due where booking_id = :'bk_e') = 33600, 'charge appears on its date with the full amount');
select pg_temp.check((select provider_customer_id from charges_due where booking_id = :'bk_e') = 'cus_sarah', 'worker gets the saved customer to charge');
select record_payment(:'bk_e2', 'stripe', 'pi_e2', 33600, 'GBP', 'succeeded');
select pg_temp.check((select charge_on from bookings where id = :'bk_e2') is null, 'successful charge clears the schedule');
select record_payment(:'bk_e', 'stripe', 'pi_e', 33600, 'GBP', 'failed', 'card_declined');
select pg_temp.check((select charge_retry_by from bookings where id = :'bk_e') > now(), 'failed charge gives the customer 72 hours');
select pg_temp.check(not exists (select 1 from charges_due where booking_id = :'bk_e'), 'not retried automatically while waiting');
reset role;
update bookings set charge_retry_by = now() - interval '1 minute' where id = :'bk_e';
select pg_temp.as_server();
select pg_temp.check((run_payment_jobs()->>'cancelled_payment_failed')::int = 1, 'unfixed payment cancels the booking');
select pg_temp.check(record_payment(:'bk_e', 'stripe', 'pi_e_late', 33600, 'GBP', 'succeeded') = 'cancelled', 'money arriving after cancellation…');
reset role;
select pg_temp.check((select amount_cents from refunds where booking_id = :'bk_e') = 33600, '…is refunded automatically');

\echo
\echo ===== F. Problem reported: admin gives a partial refund
select pg_temp.as_user(:sarah);
select request_booking(:marco, (select id from services where title = 'Atlantic tasting menu'), current_date + 8, '19:00', 2, 'PT', 'Lisbon', null, null, null) as bk_f \gset
select pg_temp.as_user(:marco);
select respond_to_booking(:'bk_f', true);
select pg_temp.as_server();
select record_payment(:'bk_f', 'stripe', 'pi_f', 17850, 'EUR', 'succeeded');
reset role;
update bookings set event_date = current_date, start_time = '00:00' where id = :'bk_f';
select pg_temp.as_user(:sarah);
select my_arrival_code(:'bk_f') as code_f \gset
select pg_temp.as_user(:marco);
select check_in(:'bk_f', :'code_f');
select pg_temp.as_user(:sarah);
select pg_temp.check(report_problem(:'bk_f', 'quality', 'Two courses missing') = 'under_review', 'complaint freezes the release');
select pg_temp.expect_error(format($$select report_problem(%L, 'other', 'again')$$, :'bk_f'), 'one open problem at a time');
reset role;
update bookings set release_after = now() - interval '1 minute' where id = :'bk_f';
select pg_temp.as_server();
select run_payment_jobs();
reset role;
select pg_temp.check((select released_at from bookings where id = :'bk_f') is null, 'open dispute blocks the release');
select pg_temp.as_user(:marco);
select pg_temp.check((select count(*) from disputes where booking_id = :'bk_f') = 1, 'freelancer can see the complaint');
select pg_temp.expect_error($$update disputes set status = 'resolved'$$, 'freelancer cannot close a dispute');
select pg_temp.as_user(:admin);
select admin_resolve_dispute((select id from disputes where booking_id = :'bk_f'), 'partial_refund', 5000, 'Two courses were not served.');
reset role;
select pg_temp.check((select amount_cents from refunds where booking_id = :'bk_f') = 5000, 'partial refund queued');
select pg_temp.check((select amount_cents from payouts where booking_id = :'bk_f' and kind = 'job') = 14960 - 5000, 'refund comes out of the freelancer''s share');
select pg_temp.check((select status from bookings where id = :'bk_f') = 'completed', 'booking completed after the decision');

\echo
\echo ===== G. No code and no word from the customer: admin checks first
select pg_temp.as_user(:sarah);
select request_booking(:marco, (select id from services where title = 'Atlantic tasting menu'), current_date + 6, '19:00', 2, 'PT', 'Lisbon', null, null, null) as bk_g \gset
select pg_temp.as_user(:marco);
select respond_to_booking(:'bk_g', true);
select pg_temp.as_server();
select record_payment(:'bk_g', 'stripe', 'pi_g', 17850, 'EUR', 'succeeded');
reset role;
update bookings set event_date = current_date - 3, release_after = now() - interval '1 minute' where id = :'bk_g';
select pg_temp.as_server();
select pg_temp.check((run_payment_jobs()->>'sent_for_review')::int = 1, 'no code and no report goes to an admin');
select pg_temp.as_user(:admin);
select admin_resolve_dispute((select id from disputes where booking_id = :'bk_g'), 'release', null, 'Customer confirmed by phone.');
reset role;
select pg_temp.check((select amount_cents from payouts where booking_id = :'bk_g' and kind = 'job') = 14960, 'admin release pays the freelancer');

\echo
\echo ===== H. Customer confirms early; expiries
select pg_temp.as_user(:sarah);
select request_booking(:marco, (select id from services where title = 'Atlantic tasting menu'), current_date + 4, '19:00', 2, 'PT', 'Lisbon', null, null, null) as bk_h \gset
select request_booking(:marco, (select id from services where title = 'Atlantic tasting menu'), current_date + 9, '19:00', 2, 'PT', 'Lisbon', null, null, null) as bk_x1 \gset
select request_booking(:marco, (select id from services where title = 'Atlantic tasting menu'), current_date + 9, '19:00', 2, 'PT', 'Lisbon', null, null, null) as bk_x2 \gset
select pg_temp.as_user(:marco);
select respond_to_booking(:'bk_h', true); select respond_to_booking(:'bk_x2', true);
select pg_temp.as_server();
select record_payment(:'bk_h', 'stripe', 'pi_h', 17850, 'EUR', 'succeeded');
reset role;
update bookings set event_date = current_date, start_time = '00:00' where id = :'bk_h';
select pg_temp.as_user(:sarah);
select my_arrival_code(:'bk_h') as code_h \gset
select pg_temp.as_user(:marco);
select check_in(:'bk_h', :'code_h');
select pg_temp.as_user(:sarah);
select confirm_all_went_well(:'bk_h');
reset role;
update bookings set respond_by = now() - interval '1 minute' where id = :'bk_x1';
update bookings set pay_by     = now() - interval '1 minute' where id = :'bk_x2';
select pg_temp.as_server();
select run_payment_jobs() as jobs \gset
select pg_temp.check((:'jobs'::jsonb->>'released')::int = 1, '"All went well" releases at the next run');
select pg_temp.check((:'jobs'::jsonb->>'requests_expired')::int = 1, 'unanswered request expires');
select pg_temp.check((:'jobs'::jsonb->>'unpaid_expired')::int = 1, 'unpaid acceptance expires');
select pg_temp.as_user(:marco);
select pg_temp.expect_error(format('select respond_to_booking(%L, true)', :'bk_x1'), 'cannot accept an expired request');

\echo
\echo ===== Fee rates and admin powers
select pg_temp.as_user(:admin);
select admin_set_fee_rates((select id from verticals where slug = 'chefs'), 1000, 400);
select pg_temp.check((select count(*) from fee_rates where vertical_id = (select id from verticals where slug='chefs')) = 2, 'fee change keeps history');
select pg_temp.check((select commission_bps from bookings where id = :'bk_a') = 1200, 'existing bookings keep their rates');
select pg_temp.expect_error($$select admin_set_account_status(auth.uid(), 'suspended')$$, 'admin cannot change own status');
select pg_temp.check((select count(*) from payouts) > 0 and (select count(*) from refunds) > 0, 'admin sees all money records');
select pg_temp.as_user(:sarah);
select pg_temp.expect_error($$select admin_set_fee_rates((select id from verticals where slug='chefs'), 0, 0)$$, 'customers cannot change fees');
select pg_temp.expect_error($$select run_payment_jobs()$$, 'customers cannot run the payment job');
select pg_temp.expect_error($$select queue_refund((select id from bookings limit 1), 100, 'x')$$, 'internal helpers are not callable');
select pg_temp.check((select count(*) from payouts) = 0, 'customers cannot see freelancer payouts');

\echo
\echo ===== Admin page functions
select pg_temp.as_user(:admin);
select admin_overview() as ov \gset
select pg_temp.check((:'ov'::jsonb->>'pending_freelancers')::int >= 0 and :'ov'::jsonb ? 'held', 'overview returns counts and money held');
select pg_temp.check((:'ov'::jsonb->'earned_30d'->>'EUR')::int > 0, 'overview shows earnings from completed jobs');
select admin_update_site((select id from verticals where slug = 'entertainers'), '{"site_name":"Get Your Top Entertainer","domain":"GetYourTopEntertainer.com","release_hours":24}');
select pg_temp.check((select domain from verticals where slug = 'entertainers') = 'getyourtopentertainer.com' and (select release_hours from verticals where slug = 'entertainers') = 24, 'admin edits site settings');
select pg_temp.expect_error($$select admin_update_site((select id from verticals where slug = 'chefs'), '{"charge_window_days":3}')$$, 'settings that break the refund tiers are refused');
select pg_temp.expect_error($$select admin_update_site((select id from verticals where slug = 'chefs'), '{"id":"x"}')$$, 'unknown settings are refused');
select pg_temp.as_user(:sarah);
select pg_temp.expect_error('select admin_overview()', 'customers cannot see the admin overview');
select pg_temp.expect_error($$select admin_update_site((select id from verticals where slug = 'chefs'), '{"active":false}')$$, 'customers cannot edit sites');

\echo
\echo ===== Expiry hides a freelancer
reset role;
update verification_documents set expires_on = current_date - 1
 where freelancer_id = :marco and status = 'approved' and document_type_id = (select id from document_types where code = 'photo_id');
select pg_temp.check(expire_documents() = 1, 'expiry job marks one document expired');
select pg_temp.as_user(null);
select pg_temp.check(not exists (select 1 from search_freelancers('chefs') where id = :marco), 'expired document removes freelancer from search');

reset role;
\echo ALL TESTS PASSED
