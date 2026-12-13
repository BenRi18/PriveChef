-- LOCAL / STAGING DEMO DATA. Creates accounts through the same sign-up
-- trigger real users go through, then approves and verifies three chefs.
insert into auth.users (id, email, raw_user_meta_data) values
 ('00000000-0000-4000-8000-000000000001','admin@demo.test','{"role":"customer","first_name":"Site","last_name":"Admin"}'),
 ('00000000-0000-4000-8000-000000000101','sarah@demo.test','{"role":"customer","first_name":"Sarah","last_name":"Mitchell","country_code":"GB","city":"London"}'),
 ('00000000-0000-4000-8000-000000000201','marco@demo.test','{"role":"freelancer","vertical":"chefs","first_name":"Marco","last_name":"Costa","country_code":"PT","city":"Lisbon","phone":"+351 900 000 201"}'),
 ('00000000-0000-4000-8000-000000000202','lucia@demo.test','{"role":"freelancer","vertical":"chefs","first_name":"Lucía","last_name":"Perdomo","country_code":"ES","city":"Lanzarote","phone":"+34 600 000 202"}'),
 ('00000000-0000-4000-8000-000000000203','eleanor@demo.test','{"role":"freelancer","vertical":"chefs","first_name":"Eleanor","last_name":"Walsh","country_code":"GB","city":"London","phone":"+44 7700 000203"}'),
 ('00000000-0000-4000-8000-000000000204','tomas@demo.test','{"role":"freelancer","vertical":"chefs","first_name":"Tomás","last_name":"Reyes","country_code":"ES","city":"Lanzarote"}')
on conflict do nothing;

update public.profiles set role = 'admin', status = 'approved' where id = '00000000-0000-4000-8000-000000000001';
delete from public.customers where profile_id = '00000000-0000-4000-8000-000000000001';
update public.profiles set status = 'approved' where id in (
 '00000000-0000-4000-8000-000000000201','00000000-0000-4000-8000-000000000202','00000000-0000-4000-8000-000000000203');

update public.freelancers set payouts_enabled = true, payout_provider = 'stripe', payout_account_id = 'acct_' || left(profile_id::text, 8) || right(profile_id::text, 3)
 where profile_id in ('00000000-0000-4000-8000-000000000201','00000000-0000-4000-8000-000000000202','00000000-0000-4000-8000-000000000203');

update public.freelancers set headline = 'Modern Canarian tasting menus', travel_scope = 'international',
  bio = 'Fifteen years across kitchens in Tenerife, San Sebastián and Lisbon.', languages = '{English,Spanish,Portuguese}',
  years_experience = 15, onboarding_step = 5 where profile_id = '00000000-0000-4000-8000-000000000201';
update public.freelancers set headline = 'Seafood and paella nights', travel_scope = 'international',
  bio = 'Born in Arrecife, cooking fish from the harbour.', languages = '{English,Spanish}',
  years_experience = 9, onboarding_step = 5 where profile_id = '00000000-0000-4000-8000-000000000202';
update public.freelancers set headline = 'Modern British dinner parties', travel_scope = 'national',
  bio = 'Ex head chef cooking seasonal British food at home.', languages = '{English}',
  years_experience = 12, onboarding_step = 5 where profile_id = '00000000-0000-4000-8000-000000000203';

insert into public.services (freelancer_id, title, description, price_cents, currency, price_unit, min_quantity) values
 ('00000000-0000-4000-8000-000000000201','Atlantic tasting menu','Gambas al ajillo · salt-baked catch · slow goat · bienmesabe', 8500,'EUR','per person',2),
 ('00000000-0000-4000-8000-000000000202','Paella night','Seafood paella, salads, papas arrugadas, mojo', 4500,'EUR','per person',2),
 ('00000000-0000-4000-8000-000000000203','Seasonal dinner party','Four courses built around what is good this week', 8000,'GBP','per person',4);

insert into public.verification_documents (freelancer_id, document_type_id, file_path, expires_on, status, reviewed_at)
select f.profile_id, dt.id, f.profile_id || '/' || dt.code || '.pdf',
       case when dt.has_expiry then current_date + 365 end, 'approved', now()
from public.freelancers f
join public.document_types dt on dt.required and (dt.vertical_id is null or dt.vertical_id = f.vertical_id)
where f.profile_id in ('00000000-0000-4000-8000-000000000201','00000000-0000-4000-8000-000000000202','00000000-0000-4000-8000-000000000203');
