-- RLS and function tests. Each block switches to a real database role and user id.
\set ON_ERROR_STOP 1
create or replace function pg_temp.as_user(uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(uid, ''), false);
  if uid is null then execute 'set role anon'; else execute 'set role authenticated'; end if;
end $$;
create or replace function pg_temp.expect_error(sql text, label text) returns void language plpgsql as $$
begin
  begin execute sql;
  exception when others then raise notice 'ok   · % (blocked: %)', label, sqlerrm; return; end;
  raise exception 'FAIL · % should have been blocked', label;
end $$;
create or replace function pg_temp.check(cond boolean, label text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FAIL · %', label; end if; raise notice 'ok   · %', label; end $$;

\set admin   '''00000000-0000-4000-8000-000000000001'''
\set sarah   '''00000000-0000-4000-8000-000000000101'''
\set marco   '''00000000-0000-4000-8000-000000000201'''
\set lucia   '''00000000-0000-4000-8000-000000000202'''
\set eleanor '''00000000-0000-4000-8000-000000000203'''
\set tomas   '''00000000-0000-4000-8000-000000000204'''

-- ---------------------------------------------------- seed + sign-up
reset role;
select pg_temp.check((select string_agg(site_name, ', ' order by sort_order) from verticals) = 'Privé Chef, Privé Stage, Privé Lens', 'sites seeded with Privé names');
select pg_temp.check(not exists (select 1 from verticals where site_name ilike '%isla%'), 'no islachef branding left');
select pg_temp.check((select currency from countries where code = 'GB') = 'GBP', 'countries carry their currency');
select pg_temp.check((select role from profiles where id = :sarah) = 'customer' and (select status from profiles where id = :sarah) = 'approved', 'customer approved on sign-up');
select pg_temp.check((select country_code from profiles where id = :sarah) = 'GB', 'sign-up stores ISO country code');
select pg_temp.check((select status from profiles where id = :tomas) = 'pending', 'freelancer starts pending');
select pg_temp.check((select whatsapp from freelancers where profile_id = :marco) = '+351 900 000 201', 'sign-up phone becomes freelancer WhatsApp');
insert into auth.users (email, raw_user_meta_data) values ('sneaky@demo.test', '{"role":"admin","country_code":"zz"}');
select pg_temp.check((select role from profiles where email = 'sneaky@demo.test') = 'customer', 'admin role cannot be self-assigned');
select pg_temp.check((select country_code from profiles where email = 'sneaky@demo.test') is null, 'unknown country code is dropped, not stored');

-- ---------------------------------------------------- anonymous visitor
select pg_temp.as_user(null);
select pg_temp.check((select count(*) from search_freelancers('chefs')) = 3, 'search shows 3 verified chefs, not the pending one');
select pg_temp.check((select count(*) from search_freelancers('chefs', 'gb', 'London') where match_group = 'local') = 1, 'London: Eleanor is local (lower-case code accepted)');
select pg_temp.check((select count(*) from search_freelancers('chefs', 'GB', 'London') where match_group = 'travels') = 2, 'London: Marco and Lucía will travel there');
select pg_temp.check((select count(*) from search_freelancers('chefs', 'GB', 'Manchester') where match_group = 'travels') = 3, 'Manchester: Eleanor travels nationally, others internationally');
select pg_temp.check((select count(*) from search_freelancers('chefs', 'FR')) = 2, 'France: only the international chefs');
select pg_temp.check((select count(*) from search_freelancers('entertainers')) = 0, 'other sites are separate');
select pg_temp.check((select display_name from get_public_freelancer(:marco)) = 'Marco C.', 'public name is first name + initial');
select pg_temp.check((select count(*) from get_public_freelancer(:tomas)) = 0, 'visitors cannot preview an unapproved freelancer');
select pg_temp.check((select from_price_cents from search_freelancers('chefs', 'GB', 'London') where display_name = 'Eleanor W.') = 8000, 'search shows from-price');
select pg_temp.expect_error('select whatsapp from freelancers', 'visitors cannot read the freelancers table');
select pg_temp.expect_error('select email from profiles', 'visitors cannot read profiles');
select pg_temp.check((select count(*) from services) = 3, 'visitors see services of visible freelancers only');
select pg_temp.check((select count(*) from countries) > 90, 'country list is public');

-- ---------------------------------------------------- pending freelancer onboarding
select pg_temp.as_user(:tomas);
select pg_temp.check((select count(*) from get_public_freelancer(:tomas)) = 1, 'pending freelancer can preview own profile');
select pg_temp.expect_error($$update profiles set status = 'approved' where id = auth.uid()$$, 'freelancer cannot self-approve');
select pg_temp.expect_error($$update profiles set role = 'admin' where id = auth.uid()$$, 'cannot change own role');
select pg_temp.expect_error($$update freelancers set jobs_completed = 99 where profile_id = auth.uid()$$, 'cannot inflate jobs completed');
select pg_temp.expect_error($$update freelancers set vertical_id = (select id from verticals where slug='entertainers') where profile_id = auth.uid()$$, 'cannot switch skill directly');
update freelancers set headline = 'Volcanic grill', travel_scope = 'national', base_country = 'ES' where profile_id = auth.uid();
select pg_temp.expect_error($$update freelancers set base_country = 'XX' where profile_id = auth.uid()$$, 'invalid country rejected');
insert into services (freelancer_id, title, price_cents, currency, min_quantity) values (auth.uid(), 'Volcanic BBQ', 4000, 'EUR', 2);
update services set price_cents = 4200 where freelancer_id = auth.uid();
select pg_temp.expect_error($$insert into services (freelancer_id, title, price_cents, currency) values ('00000000-0000-4000-8000-000000000201', 'Hijack', 100, 'EUR')$$, 'cannot add a service to someone else');
select pg_temp.check((select count(*) from services where freelancer_id = '00000000-0000-4000-8000-000000000201'::uuid and title = 'Hijack') = 0, 'no hijacked service exists');
select replace_verification_document((select id from document_types where code = 'photo_id'), auth.uid() || '/id.pdf', current_date + 400);
select replace_verification_document((select id from document_types where code = 'photo_id'), auth.uid() || '/id-v2.pdf', current_date + 500);
select pg_temp.check((select count(*) from verification_documents where status <> 'archived') = 1, 're-upload archives the old version');
select pg_temp.expect_error($$select replace_verification_document((select id from document_types where code='photo_id'), 'someone-else/x.pdf', current_date + 10)$$, 'cannot point a document at another user''s folder');
select pg_temp.expect_error($$select replace_verification_document((select dt.id from document_types dt join verticals v on v.id = dt.vertical_id where v.slug='chefs' and dt.code='food_hygiene'), auth.uid() || '/x.pdf', null)$$, 'expiry date required where needed');
select pg_temp.expect_error($$select replace_verification_document((select dt.id from document_types dt join verticals v on v.id = dt.vertical_id where v.slug='photographers' and dt.code='portfolio'), auth.uid() || '/x.pdf', null)$$, 'cannot upload another skill''s document');
select replace_verification_document((select dt.id from document_types dt join verticals v on v.id = dt.vertical_id where v.slug='chefs' and dt.code='food_hygiene'), auth.uid() || '/hygiene.pdf', current_date + 200);
select pg_temp.expect_error($$update verification_documents set status = 'approved'$$, 'cannot approve own documents');

-- ---------------------------------------------------- customer requests a booking
select pg_temp.as_user(:sarah);
select pg_temp.check((select count(*) from profiles) = 1, 'customer sees only own profile');
update profiles set phone = '+44 7700 900123', city = 'Brighton', country_code = 'GB' where id = auth.uid();
select pg_temp.check((select city from profiles where id = auth.uid()) = 'Brighton' and (select updated_at > created_at from profiles where id = auth.uid()), 'customer can edit own details');
select pg_temp.expect_error($$update profiles set email = 'x@y.z' where id = auth.uid()$$, 'sign-in email cannot be changed from the app');
select pg_temp.expect_error($$select request_booking('00000000-0000-4000-8000-000000000204', null, current_date + 3, '19:00', 4, 'ES', 'Lanzarote', null, null, null)$$, 'cannot book an unverified freelancer');
select pg_temp.expect_error($$select request_booking('00000000-0000-4000-8000-000000000201', (select id from services where title='Atlantic tasting menu'), current_date + 5, '19:00', 1, 'GB', 'London', null, null, null)$$, 'minimum guests enforced');
select pg_temp.expect_error($$select request_booking('00000000-0000-4000-8000-000000000203', null, current_date + 5, '19:00', 4, 'FR', 'Paris', null, null, null)$$, 'national-only freelancer cannot be booked abroad');
select pg_temp.expect_error($$select request_booking('00000000-0000-4000-8000-000000000201', null, current_date + 5, '19:00', 4, 'Narnia', 'X', null, null, null)$$, 'invalid country rejected');
select pg_temp.expect_error($$select request_booking('00000000-0000-4000-8000-000000000201', null, current_date - 1, '19:00', 4, 'GB', 'London', null, null, null)$$, 'past dates rejected');
select request_booking(:marco, (select id from services where title = 'Atlantic tasting menu'), current_date + 5, '19:00', 4,
                       'GB', 'London', '1 Test Road', 'One vegetarian', 'Anniversary');
select pg_temp.check((select booking_fee_cents from bookings) = 1500 and (select booking_fee_currency from bookings) = 'EUR', 'booking stores the fee charged');
select pg_temp.check((select unit_price_cents from bookings) = 8500 and (select currency from bookings) = 'EUR', 'booking stores the price and currency');
select pg_temp.check((select freelancer_name from bookings) = 'Marco C.' and (select service_title from bookings) = 'Atlantic tasting menu', 'booking stores names');
select pg_temp.check((select needs_travel from bookings), 'booking abroad flagged as travel');
select pg_temp.check((select reference from bookings) = 'BK-1001', 'readable reference');
select pg_temp.check((select count(*) from freelancers) = 0, 'no access to freelancer contact before confirmation');
select pg_temp.check((select count(*) from profiles where id = :marco) = 0, 'no access to freelancer profile before confirmation');
select pg_temp.expect_error($$update bookings set status = 'confirmed'$$, 'customer cannot confirm own booking');
select pg_temp.expect_error($$insert into bookings (vertical_id, customer_id, freelancer_id, event_date, country_code, city, currency) select vertical_id, customer_id, freelancer_id, event_date, country_code, city, currency from bookings$$, 'cannot insert bookings directly');

-- ---------------------------------------------------- other freelancers cannot see it
select pg_temp.as_user(:lucia);
select pg_temp.check((select count(*) from bookings) = 0, 'other freelancers cannot see the booking');
select pg_temp.expect_error($$select respond_to_booking((select id from bookings limit 1), true, 0)$$, 'other freelancer cannot accept');

-- ---------------------------------------------------- freelancer accepts with a travel quote
select pg_temp.as_user(:marco);
select pg_temp.check((select full_name from profiles where id = :sarah) = 'Sarah Mitchell', 'freelancer sees the customer on a shared booking');
select respond_to_booking((select id from bookings limit 1), true, 25000);
select pg_temp.check((select status from bookings limit 1) = 'confirmed' and (select travel_cost_cents from bookings limit 1) = 25000, 'confirmed with travel quote');
select pg_temp.expect_error($$select respond_to_booking((select id from bookings limit 1), false, 0)$$, 'cannot answer twice');
select pg_temp.expect_error($$select complete_booking((select id from bookings limit 1))$$, 'cannot complete before the event');
update services set price_cents = 9500 where title = 'Atlantic tasting menu';

-- ---------------------------------------------------- customer after confirmation
select pg_temp.as_user(:sarah);
select pg_temp.check((select whatsapp from freelancers where profile_id = :marco) is not null, 'WhatsApp visible once confirmed');
select pg_temp.check((select unit_price_cents from bookings limit 1) = 8500, 'price change does not touch an existing booking');

-- ---------------------------------------------------- admin
select pg_temp.as_user(:admin);
select pg_temp.check(is_admin(), 'admin recognised');
select pg_temp.check((select count(*) from profiles) >= 7, 'admin sees every profile');
select admin_set_account_status(:tomas, 'approved');
select pg_temp.check(not freelancer_is_visible(:tomas), 'approved but documents pending: still hidden');
select admin_review_document(id, true) from verification_documents where freelancer_id = :tomas and status = 'pending';
select pg_temp.check(freelancer_is_visible(:tomas), 'approved + documents approved: visible');
select pg_temp.expect_error($$select admin_review_document((select id from verification_documents where status='approved' limit 1), false, '')$$, 'rejection needs a reason');
select admin_set_booking_fee((select id from verticals where slug = 'chefs'), 1800);
select pg_temp.check((select count(*) from booking_fees where vertical_id = (select id from verticals where slug='chefs')) = 2, 'fee change keeps history');
select pg_temp.check((select booking_fee_cents from bookings limit 1) = 1500, 'existing booking keeps its fee');
select pg_temp.expect_error($$select admin_set_account_status(auth.uid(), 'suspended')$$, 'admin cannot change own status');

select pg_temp.as_user(:sarah);
select pg_temp.expect_error($$select admin_set_account_status('00000000-0000-4000-8000-000000000204', 'suspended')$$, 'customers cannot call admin functions');
select pg_temp.expect_error($$select admin_set_booking_fee((select id from verticals where slug='chefs'), 0)$$, 'customers cannot change fees');
select pg_temp.expect_error($$select expire_documents()$$, 'only the server can run the expiry job');

-- ---------------------------------------------------- completion and cancellation
reset role;
update bookings set event_date = current_date - 1;
select pg_temp.as_user(:marco);
select complete_booking((select id from bookings limit 1));
select pg_temp.check((select jobs_completed from freelancers where profile_id = :marco) = 1, 'completion counts towards jobs completed');
select pg_temp.as_user(:sarah);
select pg_temp.expect_error($$select cancel_booking((select id from bookings limit 1), 'changed mind')$$, 'completed bookings cannot be cancelled');
select request_booking(:lucia, null, current_date + 9, null, 2, 'ES', 'Lanzarote', null, null, null);
select pg_temp.check(not (select needs_travel from bookings where freelancer_id = :lucia), 'booking in the freelancer''s own city needs no travel');
select cancel_booking((select id from bookings where freelancer_id = :lucia), 'Plans changed');
select pg_temp.check((select status from bookings where freelancer_id = :lucia) = 'cancelled', 'customer can cancel a request');

-- ---------------------------------------------------- expiry hides a freelancer
reset role;
update verification_documents set expires_on = current_date - 1
 where freelancer_id = :lucia and status = 'approved' and document_type_id = (select id from document_types where code = 'photo_id');
select pg_temp.check(expire_documents() = 1, 'expiry job marks one document expired');
select pg_temp.as_user(null);
select pg_temp.check(not exists (select 1 from search_freelancers('chefs') where id = :lucia), 'expired document removes freelancer from search');

reset role;
\echo ALL TESTS PASSED
