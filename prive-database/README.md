# Privé — database (core schema)

Supabase / Postgres database for the Privé sites: **Privé Chef**, **Privé Stage**
(entertainers) and **Privé Lens** (photographers). One database runs every site;
each site is a row in `verticals`.

Same blueprint as Brighttemp Booking Hub:

| Brighttemp       | Privé           |
|------------------|-----------------|
| Practice         | **Customer** — hires |
| Locum            | **Freelancer** — is hired |
| Admin            | Admin |
| Compliance docs  | Verification documents (per skill) |
| Locum rates      | Services (menus, sets, packages) |
| Flat booking fee | Flat booking fee per site, versioned |

## Tables

| Table | What it holds |
|---|---|
| `countries` | ISO country codes with their currency. Search uses codes, so "UK" vs "United Kingdom" never matters. |
| `verticals` | One row per site: name, domain, wording ("chef" / "chefs"), default price unit. |
| `profiles` | Everyone: role, status, name, contact, country. |
| `customers` | Customer-only settings. Approved on sign-up. |
| `freelancers` | Public profile, base country/city, how far they travel, WhatsApp. Starts pending. |
| `services` | What a freelancer sells and its price (in cents). |
| `document_types` | What each skill must upload (Photo ID for all; food hygiene for chefs…). |
| `verification_documents` | Uploaded files, expiry dates, review status. Old versions archived. |
| `booking_fees` | Flat fee per site. Changing it closes the old row, so history is kept. |
| `bookings` | Requests and bookings, with the price, fee and names stored at the time of booking. |

## Rules the database enforces

- A freelancer appears in search only when **approved by an admin** and **every
  required document is approved and in date**. An expired document hides them.
- Search returns freelancers based in the searched place, then ones who'll
  travel there (nationwide in the same country, or international).
- Visitors never see email, phone, WhatsApp or surname — only "Marco C.".
  The customer sees the WhatsApp number once the booking is confirmed.
- Status, role, fees and booking prices can't be edited by users directly;
  they change only through checked functions (`request_booking`,
  `respond_to_booking`, `admin_set_booking_fee`, …).
- Nobody can make themselves admin at sign-up.

## Setting up Supabase

1. New project → **SQL editor** → paste and run `supabase/all-in-one.sql`
   (or run `migrations/0001…0007` in order, then `seed.sql`).
2. **Make yourself admin**: sign up once through the app (or Auth → Add user), then:
   ```sql
   update profiles set role = 'admin', status = 'approved' where email = 'you@example.com';
   delete from customers where profile_id = (select id from profiles where email = 'you@example.com');
   ```
3. **Daily expiry job** (Database → Extensions → enable `pg_cron`):
   ```sql
   select cron.schedule('expire-docs', '0 3 * * *', 'select public.expire_documents()');
   ```
4. Use Resend for auth emails as on Brighttemp — Supabase's built-in sender caps at 2 an hour.

### Sign-up metadata the app sends
`supabase.auth.signUp({ email, password, options: { data: { role, vertical, first_name, last_name, country_code, city, phone } } })`
— `role` is `customer` or `freelancer`; `vertical` is the site slug (`chefs`).

## Tests

`supabase/local-test/run.sh` builds a throwaway database, runs every
migration, runs the seed twice, loads demo accounts and runs 77 checks
(approval gates, worldwide search, travel rules, who can see what, fee
history, expiry). Needs a local Postgres 15+; `stubs.sql` stands in for the
parts of Supabase the migrations need. Never run `local-test/` against the real project.

## Next to add (not built yet)

- `availability` — days a freelancer can work
- `reviews` + ratings on profiles
- `invoices` / `payments` for the booking fee (or Stripe)
- `favourites`
- Price-change approval (Brighttemp-style), if wanted
- More than one skill per freelancer
