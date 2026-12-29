# Get Your Top — database

Supabase / Postgres database for the Get Your Top sites: **Get Your Top Chef**,
**Get Your Top Entertainer** and **Get Your Top Photographer**. One database runs every site;
each site is a row in `verticals`.

Same blueprint as Brighttemp Booking Hub:

| Brighttemp       | Get Your Top    |
|------------------|-----------------|
| Practice         | **Customer** — hires |
| Locum            | **Freelancer** — is hired |
| Admin            | Admin |
| Compliance docs  | Verification documents (per skill) |
| Locum rates      | Services (menus, sets, packages) |
| Flat booking fee | Percentage fees per site, versioned |

## How money works

The platform never holds money itself. A licensed payment provider (Stripe Connect,
Mangopay or Adyen) takes the customer's payment, holds it, and pays the
freelancer when the database says the job is done. The database records what
was agreed and what happened; a small server worker talks to the provider.

```
requested ──► accepted ──► confirmed ──► completed
 (free)      price fixed   paid / card   money released
             pay within    saved;        48h after the event
             48 hours      code + contact unless a problem
                           details shared is reported
```

**Price** (fixed when the freelancer accepts):

| | |
|---|---|
| Customer pays | service + travel + 5% booking fee |
| Freelancer gets | service − 12% commission + travel |
| The platform keeps | booking fee + commission |

Percentages are per site and versioned (`fee_rates`); each booking keeps the
rates it was agreed at. Change them with `admin_set_fee_rates()`.

**When the customer pays**
- Event within 30 days → pays in full when the freelancer accepts.
- Further out → card saved at acceptance, charged automatically 30 days before.
  Providers only hold money for about 90 days, which rules out a deposit taken months ahead.
- Scheduled charge fails → 72 hours to fix the card, then the booking is cancelled
  and the freelancer's date freed.

**On the day.** The customer's booking page shows a 4-digit **arrival code**. The freelancer
enters it on arrival (`check_in`, 5 tries). The freelancer can't read the code,
and nobody sees the address or contact details until the booking is paid.

**Release.** Paid out `release_hours` (48) after the start time if the code was
entered or the customer tapped "all went well" — and no problem is open.
No code and no word from the customer → an admin checks first.

**Problems**
- No-show with no code entered → full refund straight away, strike to the freelancer.
- Anything else → release frozen; admin resolves with release, full refund,
  or partial refund (taken from the freelancer's share; the platform keeps its fees).

**Cancellations** (copied onto each booking when accepted)

| Who / when | Customer gets back | Freelancer gets |
|---|---|---|
| Customer, 7+ days before | everything, fee included | nothing |
| Customer, 48h–7 days | 50% of the service + unbooked travel; fee kept | 50% of the service − commission |
| Customer, under 48h | nothing | full share |
| Freelancer, any time | everything | nothing + a strike |

Two strikes in a year suspends the freelancer automatically (`strikes_to_suspend`).

**Travel.** A freelancer who must fly can upload proof of booking once the
customer has paid in full. After admin approval the travel amount is paid out
early; the rest stays held until the job is done.

**Payout account.** Freelancers don't appear in search until the provider has
verified them for payouts (`payouts_enabled`, set only by the server).

All timings and tiers are columns on `verticals`, so each site can differ.

## Tables

| Table | What it holds |
|---|---|
| `countries` | ISO country codes with their currency. |
| `verticals` | One row per site: name, domain, wording, payment timings and cancellation tiers. |
| `profiles`, `customers`, `freelancers` | Accounts. Freelancers start pending and need approval, documents and a payout account. |
| `services` | What a freelancer sells and its price (in cents). |
| `document_types`, `verification_documents` | What each skill must upload, and the uploads. |
| `fee_rates` | Commission and booking-fee percentages per site, with history. |
| `bookings` | The request, agreed price breakdown, deadlines, arrival code, release time. |
| `payments` | Money in, as reported by the provider. |
| `refunds` | Money back to customers, queued for the worker. |
| `payouts` | Money to freelancers (job, early travel, cancellation share), queued for the worker. |
| `disputes` | Reported problems and how they were resolved. |
| `strikes` | No-shows and freelancer cancellations. |

## The server worker (to build next in the app)

The database can't call the provider, so a server process (Next.js route
handlers with the **service role key**) does four things:

1. **Webhooks** from the provider → `record_payment(...)` for each payment
   event, or `record_card_saved(...)` when a card is stored for later.
2. **Every 15 minutes** → `select run_payment_jobs();` (expires unanswered and
   unpaid bookings, cancels failed charges, releases finished jobs).
   On Supabase: `select cron.schedule('payments', '*/15 * * * *', 'select public.run_payment_jobs()');`
3. **Charge saved cards** listed in the `charges_due` view.
4. **Process the queues**: rows in `refunds` and `payouts` with status `queued`
   → do it at the provider → `mark_refund(...)` / `mark_payout(...)`.

None of these functions can be called from the browser.

With Stripe Connect this maps to: one PaymentIntent per booking on the
platform account ("separate charges and transfers"), a SetupIntent for
far-off bookings, Refunds for `refunds`, Transfers for `payouts`, and Express
accounts for freelancers (`payout_account_id`).

## Admin page

`getyourtop-admin.html` is a single page you open in your browser — no build step.

- **Sign in:** enter your Supabase project URL and anon public key once (they're
  remembered in that browser), then your admin email and password. Accounts that
  aren't admins in the database are turned away.
- **What it does:** approve or reject freelancers; check and reject documents
  with a reason; resolve problems (pay in full, partial or full refund, optional
  strike); pay travel early; browse every booking with its full money trail;
  cancel a booking; suspend or reinstate people; set fees and each site's rules.
- **What it can't do:** move money. It only makes decisions; the payment worker
  sends refunds and payouts. It uses the anon key plus your login, never the
  service role key, so it can do nothing a signed-in admin couldn't.
- **Sample data:** "Explore with sample data" runs the same screens on made-up
  bookings in memory, so you can try it before the database is live.
- Travel proofs and documents are read from the private `verification` bucket.
  Put travel-proof uploads there too, at `<freelancer id>/…`.

## Setting up Supabase

1. New project → **SQL editor** → paste and run `supabase/all-in-one.sql`.
   - **Ran the first version (before payments)?** Run `migrations/0008` to `0012` in order.
   - **Already ran the payments upgrade?** Run only `migrations/0012_admin.sql`.
   Your data is kept either way.
2. **Make yourself admin**: sign up once, then:
   ```sql
   update profiles set role = 'admin', status = 'approved' where email = 'you@example.com';
   delete from customers where profile_id = (select id from profiles where email = 'you@example.com');
   ```
3. **Scheduled jobs** (Database → Extensions → enable `pg_cron`):
   ```sql
   select cron.schedule('expire-docs', '0 3 * * *',    'select public.expire_documents()');
   select cron.schedule('payments',    '*/15 * * * *', 'select public.run_payment_jobs()');
   ```
4. Use Resend for auth emails as on Brighttemp — Supabase's built-in sender caps at 2 an hour.

**Note for future migrations:** `bookings`, `freelancers` and `customers` use
column-level read grants (0011) to hide the arrival code, address and provider
ids. A migration that adds a column to these tables must also grant `select`
on that column to `authenticated`, or the app won't see it.

## Tests

`supabase/local-test/run.sh` builds a throwaway database, runs every
migration, the seed (twice), demo accounts and **136 checks**: search and
verification, plus every money path — pay now, saved card, failed card,
travel paid early, arrival code, release, no-show refund, partial-refund
dispute, admin review, all three cancellation tiers, strikes and suspension,
the admin page functions, and that nothing server-only is reachable from the browser. Needs Postgres 15+.
`stubs.sql` stands in for the parts of Supabase the migrations use, including
Supabase's default grants. Never run `local-test/` against the real project.

## Known limits / next

- Event times are treated as UTC; add a time zone per booking before launch.
- No reviews, availability calendar or favourites yet.
- Tax reporting of freelancer earnings (EU platform rules): the `payouts` table
  has the totals; confirm what's needed with an accountant.
- If a freelancer no-shows after travel was paid early, it goes to an admin
  instead of an automatic refund, since that money has to be recovered.
