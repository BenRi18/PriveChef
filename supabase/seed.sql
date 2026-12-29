-- Seed: countries, the Get Your Top sites, required documents, starting fees.
-- Safe to re-run. Demo accounts for local testing live in local-test/demo.sql.

-- ---------------------------------------------------------------- countries (ISO 3166-1)
insert into public.countries (code, name, currency) values
  ('AD','Andorra','EUR'),('AE','United Arab Emirates','AED'),('AL','Albania','ALL'),('AR','Argentina','ARS'),
  ('AT','Austria','EUR'),('AU','Australia','AUD'),('BA','Bosnia and Herzegovina','BAM'),('BB','Barbados','BBD'),
  ('BE','Belgium','EUR'),('BG','Bulgaria','BGN'),('BH','Bahrain','BHD'),('BR','Brazil','BRL'),('BS','Bahamas','BSD'),
  ('CA','Canada','CAD'),('CH','Switzerland','CHF'),('CL','Chile','CLP'),('CN','China','CNY'),('CO','Colombia','COP'),
  ('CR','Costa Rica','CRC'),('CV','Cape Verde','CVE'),('CY','Cyprus','EUR'),('CZ','Czech Republic','CZK'),
  ('DE','Germany','EUR'),('DK','Denmark','DKK'),('DO','Dominican Republic','DOP'),('EE','Estonia','EUR'),
  ('EG','Egypt','EGP'),('ES','Spain','EUR'),('FI','Finland','EUR'),('FJ','Fiji','FJD'),('FR','France','EUR'),
  ('GB','United Kingdom','GBP'),('GE','Georgia','GEL'),('GI','Gibraltar','GIP'),('GR','Greece','EUR'),
  ('HK','Hong Kong','HKD'),('HR','Croatia','EUR'),('HU','Hungary','HUF'),('ID','Indonesia','IDR'),
  ('IE','Ireland','EUR'),('IL','Israel','ILS'),('IN','India','INR'),('IS','Iceland','ISK'),('IT','Italy','EUR'),
  ('JM','Jamaica','JMD'),('JO','Jordan','JOD'),('JP','Japan','JPY'),('KE','Kenya','KES'),('KR','South Korea','KRW'),
  ('KW','Kuwait','KWD'),('LB','Lebanon','LBP'),('LK','Sri Lanka','LKR'),('LT','Lithuania','EUR'),('LU','Luxembourg','EUR'),
  ('LV','Latvia','EUR'),('MA','Morocco','MAD'),('MC','Monaco','EUR'),('ME','Montenegro','EUR'),('MK','North Macedonia','MKD'),
  ('MT','Malta','EUR'),('MU','Mauritius','MUR'),('MV','Maldives','MVR'),('MX','Mexico','MXN'),('MY','Malaysia','MYR'),
  ('NG','Nigeria','NGN'),('NL','Netherlands','EUR'),('NO','Norway','NOK'),('NZ','New Zealand','NZD'),('OM','Oman','OMR'),
  ('PA','Panama','PAB'),('PE','Peru','PEN'),('PH','Philippines','PHP'),('PL','Poland','PLN'),('PT','Portugal','EUR'),
  ('QA','Qatar','QAR'),('RO','Romania','RON'),('RS','Serbia','RSD'),('SA','Saudi Arabia','SAR'),('SC','Seychelles','SCR'),
  ('SE','Sweden','SEK'),('SG','Singapore','SGD'),('SI','Slovenia','EUR'),('SK','Slovakia','EUR'),('SM','San Marino','EUR'),
  ('TH','Thailand','THB'),('TN','Tunisia','TND'),('TR','Turkey','TRY'),('TW','Taiwan','TWD'),('TZ','Tanzania','TZS'),
  ('UA','Ukraine','UAH'),('US','United States','USD'),('UY','Uruguay','UYU'),('VN','Vietnam','VND'),
  ('ZA','South Africa','ZAR')
on conflict (code) do nothing;

-- ---------------------------------------------------------------- sites
insert into public.verticals (slug, site_name, domain, noun, noun_plural, price_unit, tagline, sort_order) values
  ('chefs',         'Get Your Top Chef',         'getyourtopchef.com', 'chef',         'chefs',         'per person',  'Top private chefs, wherever you''re staying', 1),
  ('entertainers',  'Get Your Top Entertainer',  null,                 'entertainer',  'entertainers',  'per event',   'Top entertainers for parties, weddings and villas', 2),
  ('photographers', 'Get Your Top Photographer', null,                 'photographer', 'photographers', 'per session', 'Top photographers for holidays, weddings and families', 3)
on conflict (slug) do nothing;

-- ---------------------------------------------------------------- required documents
-- Every skill
insert into public.document_types (vertical_id, code, name, help_text, has_expiry, required, sort_order)
select null, 'photo_id', 'Photo ID', 'Passport or national ID card. Never shown to customers.', true, true, 1
where not exists (select 1 from public.document_types where vertical_id is null and code = 'photo_id');

-- Per skill
insert into public.document_types (vertical_id, code, name, help_text, has_expiry, required, sort_order)
select v.id, d.code, d.name, d.help, d.has_expiry, d.required, d.sort
from public.verticals v
join (values
  ('chefs',         'food_hygiene', 'Food hygiene certificate',          'Level 2 or the equivalent in your country.',        true,  true,  2),
  ('chefs',         'insurance',    'Public liability insurance',        'Optional — shows customers you''re covered.',       true,  false, 3),
  ('entertainers',  'insurance',    'Public liability insurance',        'Most venues ask for it.',                           true,  true,  2),
  ('entertainers',  'pat_test',     'Equipment safety (PAT) certificate', 'For anyone bringing sound or lighting kit.',       true,  false, 3),
  ('photographers', 'insurance',    'Public liability insurance',        'Needed for weddings and events.',                   true,  true,  2),
  ('photographers', 'portfolio',    'Portfolio',                         'A link or PDF with ten recent images.',             false, true,  3)
) as d(slug, code, name, help, has_expiry, required, sort) on d.slug = v.slug
where not exists (select 1 from public.document_types x where x.vertical_id = v.id and x.code = d.code);

-- ---------------------------------------------------------------- fee rates
-- Percentages of the service price, so they work in every currency:
-- 12% commission from the freelancer, 5% booking fee from the customer.
-- Change later with admin_set_fee_rates(); history is kept.
insert into public.fee_rates (vertical_id, commission_bps, customer_fee_bps)
select v.id, 1200, 500 from public.verticals v
where not exists (select 1 from public.fee_rates f where f.vertical_id = v.id and f.valid_to is null);
