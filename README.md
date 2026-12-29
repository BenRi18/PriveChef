# Get Your Top — web app

Next.js 15 + Supabase app for the Get Your Top sites (Get Your Top Chef,
Get Your Top Entertainer, Get Your Top Photographer).
Same structure as Brighttemp Booking Hub.

```
app/(public)       home, browse, profile/[id], pricing, faqs, terms, privacy
app/(auth)         login (choose customer or freelancer), sign up, password reset
app/(customer)     /customer — dashboard, request a booking, bookings, pay, payments, settings
app/(freelancer)   /freelancer — dashboard, onboarding, bookings, services, payouts, documents, settings
app/api/cron       payments (every 15 min), documents (daily)
features/*         queries.ts (reads) · actions.ts (writes) · schema.ts (zod) · components/
supabase/          database: migrations 0001–0012, seed, tests
tools/             getyourtop-admin.html — the admin page (not served by the site)
```

## How a booking works

1. **Customer requests** a date and place. Free; nothing is charged.
2. **Freelancer accepts** within 72h and fixes the price, adding travel if the
   job is outside their city. (Or declines.)
3. **Customer pays** within 48h, or saves their card if the booking is more than
   30 days away (charged automatically 30 days before). Only now do they get the
   freelancer's WhatsApp and the freelancer gets the address and contact details.
4. **On the day** the customer shows a 4-digit arrival code; the freelancer
   enters it to check in.
5. **Release:** the freelancer is paid 48h after the start time, unless the
   customer reports a problem. A no-show with no code is refunded automatically.

Cancellation refunds, strikes, fees and timings come from the database
(see the database README in `supabase/`) and are shown to people
before they act.

## Payments

`PAYMENTS_PROVIDER` controls it:

| Value | What happens |
|---|---|
| *(empty)* | **Off.** Requests and acceptances work; the Pay button explains payments aren't on yet. Freelancers can't set up payouts, so nobody appears in search until payments are live. |
| `test` | **Simulated.** Every step works end to end with no provider and no real money. A banner says so on every page. |
| `stripe` | **Stripe Connect.** Real checkout, saved cards, freelancer payout accounts, refunds and transfers. With `sk_test_` keys it's Stripe's test mode (banner shown, test cards only). |

### How Stripe is wired

Stripe Connect with *separate charges and transfers*: the customer pays
your Stripe account, the money waits in your Stripe balance, and when
the database releases it the freelancer's share is transferred to their
Stripe Express account. The platform's fee is what isn't transferred.

| Step | Where |
|---|---|
| Pay now / save card | `features/payments/stripe.ts` → Stripe Checkout |
| Payment results | `app/api/stripe/webhook/route.ts` → `record_payment` / `record_card_saved` |
| Freelancer payout account | `/freelancer/payouts` → `/freelancer/payouts/connect` (Stripe onboarding) |
| Charge saved cards 30 days before, send refunds and payouts | `features/payments/stripe-worker.ts`, run by `/api/cron/payments` every 15 minutes |

Every Stripe call has an idempotency key from our own row id, and every
webhook is signature-checked and de-duplicated, so retries can't double-charge
or double-pay. Tests: `npm run test:stripe` (fake Stripe server, no keys needed).

**Who can be paid:** freelancers based in the UK, EU/EEA, Switzerland, the US
and Canada. Others see "payouts aren't available in your country yet" and
stay hidden from search.

**Retrying a failed refund or payout** (shown in red on the admin page's
Money tab): fix the cause, then in the SQL editor run
`select mark_payout('<payout id>', 'queued');` (or `mark_refund`). The next
cron run sends it again.

## Run it locally (WSL)

```bash
npm install
cp .env.example .env.local     # fill in your Supabase URL and keys
npm run dev                    # http://localhost:3000
```

## Deploy on Hostinger (Node.js web app)

1. **Database first:** run `supabase/all-in-one.sql` in the Supabase SQL editor
   (skip if done), then make yourself admin (see below).
2. **Supabase → Authentication → URL configuration:** set Site URL to your
   domain and add `https://YOUR-DOMAIN/**` to the redirect URLs (one line per site).
3. **hPanel → Websites → Add website → Node.js app**, connected to this GitHub repo:
   - Framework: Other / custom · Node 20+
   - Build command: `npm run build`
   - Start command / startup file: `server.js`
4. **Environment variables** (hPanel, not a committed file) — see `.env.example`:
   `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY`,
   `SUPABASE_SERVICE_ROLE_KEY`, `SITE_URL`, `SITE_VERTICAL`, `CRON_SECRET`,
   and `PAYMENTS_PROVIDER` if you want test mode.
   The two `NEXT_PUBLIC_` values are built into the app, so **rebuild after changing them**.
5. **Scheduled jobs** — either Supabase pg_cron (no secret needed):
   ```sql
   select cron.schedule('payments',    '*/15 * * * *', 'select public.run_payment_jobs()');
   select cron.schedule('expire-docs', '0 3 * * *',    'select public.expire_documents()');
   ```
   or call `/api/cron/payments` every 15 minutes and `/api/cron/documents` daily with
   `Authorization: Bearer <CRON_SECRET>`. With Stripe or test mode, use the route:
   it's what actually charges saved cards and sends refunds and payouts.

`server.js` passes Hostinger's port to Next. Without that, every redirect after a
form (sign-in, booking, paying) fails — the Brighttemp bug.

**Make yourself admin** (sign up once on the site first):
```sql
update profiles set role = 'admin', status = 'approved' where email = 'you@example.com';
delete from customers where profile_id = (select id from profiles where email = 'you@example.com');
```
Then manage everything from `tools/getyourtop-admin.html`. Signing in to the site as an
admin shows a note pointing there.

## One app per site

Each site is its own Hostinger app with its own domain, built from this same
repo and sharing one Supabase database, one admin page and one Stripe account.
A fix or feature ships to every site; each site only ever shows its own
freelancers and bookings.

| | Chef site | Entertainer site |
|---|---|---|
| Hostinger app | getyourtopchef.com | the entertainer domain |
| `SITE_VERTICAL` | `chefs` | `entertainers` |
| `SITE_URL` | `https://getyourtopchef.com` | `https://` + its domain |
| Other variables | same Supabase, Stripe and `CRON_SECRET` values | same |
| Cron job and Stripe webhooks | **here only** | none (the chef app handles every booking) |

- **Links between them**: "Also from us" in the header strip and footer, shown
  for every other site that has a domain set (admin page → Sites and fees).
- **Accounts**: freelancers belong to one site; signing in on the other sends
  them to theirs. A customer's email works on both sites (it's one login system)
  but each site only shows the bookings made on it.
- **Supabase → Authentication → URL configuration**: Site URL is the chef
  domain; add `https://DOMAIN/**` to Redirect URLs **for every site**, so
  confirmation and reset emails return to the site they came from.
- **Pushing to GitHub** rebuilds both apps; deploy both after any change.

## Trying the whole flow in test mode

1. Set `PAYMENTS_PROVIDER=test` and rebuild.
2. Sign up as a freelancer → onboarding → connect payout account (test).
3. In the admin page: approve the account and the documents. The freelancer now
   appears in search.
4. Sign up as a customer (another email) → request a booking.
5. Freelancer accepts → customer pays (test) → arrival code appears.
6. Freelancer checks in with the code on the day → after the release time, the
   payments cron pays them.

## Rules worth knowing

- **Never `select("*")` on `bookings`, `freelancers` or `customers`.** The database
  hides the arrival code, address and payment-provider ids, and refuses `*`.
  Use the lists in `lib/db/columns.ts`.
- Every status or money change goes through a database function that checks the
  caller. The service-role key is only used server-side for payments and cron.
- Never commit `.env` files (`.gitignore` blocks them). If the service-role key
  leaks, regenerate it in Supabase.
- The terms and privacy pages are placeholders — add reviewed text before launch.
