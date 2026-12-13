# Privé — web app

Next.js 15 + Supabase app for the Privé sites (Privé Chef, Privé Stage, Privé
Lens). One codebase serves every site: the domain decides which one.
Same structure as Brighttemp Booking Hub.

```
app/(public)       home, browse, profile/[id], pricing, faqs, terms, privacy
app/(auth)         login (choose customer or freelancer), sign up, password reset
app/(customer)     /customer — dashboard, request a booking, bookings, pay, payments, settings
app/(freelancer)   /freelancer — dashboard, onboarding, bookings, services, payouts, documents, settings
app/api/cron       payments (every 15 min), documents (daily)
features/*         queries.ts (reads) · actions.ts (writes) · schema.ts (zod) · components/
supabase/          database: migrations 0001–0012, seed, tests
tools/             prive-admin.html — the admin page (not served by the site)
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

There's no payment provider connected yet. `PAYMENTS_PROVIDER` controls it:

| Value | What happens |
|---|---|
| *(empty)* | **Off.** Requests and acceptances work; the Pay button explains payments aren't on yet. Freelancers can't set up payouts, so nobody appears in search until payments are live. |
| `test` | **Simulated.** Every step works end to end with no real money: a test checkout, a "connect payout account (test)" button for freelancers, and the payments cron "sends" refunds and payouts. A banner says so on every page. Use it to try the whole flow — not on a site real customers use. |

Connecting Stripe Connect or Mangopay replaces three things: `startPayment()`
in `features/payments/actions.ts` (redirect to the provider's checkout), the
freelancer payout setup on `/freelancer/payouts` (provider onboarding), and a
webhook route that calls `record_payment` / `record_card_saved`. The database
side is already done.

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
   domain and add `https://YOUR-DOMAIN/auth/callback` to the redirect URLs.
3. **hPanel → Websites → Add website → Node.js app**, connected to this GitHub repo:
   - Framework: Other / custom · Node 20+
   - Build command: `npm run build`
   - Start command / startup file: `server.js`
4. **Environment variables** (hPanel, not a committed file) — see `.env.example`:
   `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY`,
   `SUPABASE_SERVICE_ROLE_KEY`, `SITE_URL`, `DEFAULT_VERTICAL`, `CRON_SECRET`,
   and `PAYMENTS_PROVIDER` if you want test mode.
   The two `NEXT_PUBLIC_` values are built into the app, so **rebuild after changing them**.
5. **Scheduled jobs** — either Supabase pg_cron (no secret needed):
   ```sql
   select cron.schedule('payments',    '*/15 * * * *', 'select public.run_payment_jobs()');
   select cron.schedule('expire-docs', '0 3 * * *',    'select public.expire_documents()');
   ```
   or call `/api/cron/payments` every 15 minutes and `/api/cron/documents` daily with
   `Authorization: Bearer <CRON_SECRET>`. In test mode use the route, because it also
   simulates sending refunds and payouts.

`server.js` passes Hostinger's port to Next. Without that, every redirect after a
form (sign-in, booking, paying) fails — the Brighttemp bug.

**Make yourself admin** (sign up once on the site first):
```sql
update profiles set role = 'admin', status = 'approved' where email = 'you@example.com';
delete from customers where profile_id = (select id from profiles where email = 'you@example.com');
```
Then manage everything from `tools/prive-admin.html`. Signing in to the site as an
admin shows a note pointing there.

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
