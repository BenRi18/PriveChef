-- 0008 · Payment enums
-- Kept in its own file: Postgres can add enum values inside a transaction but
-- can't use them until it commits, so nothing here relies on the new values.
--
-- Booking lifecycle from here on:
--   requested  → customer asked, nothing charged
--   accepted   → freelancer said yes and set the final price; customer must pay
--   confirmed  → paid in full (or card saved for a far-off date); contact details shared
--   completed  → job done and money released to the freelancer
--   declined / cancelled / expired → ended without the job happening

alter type public.booking_status add value if not exists 'accepted' after 'requested';
alter type public.booking_status add value if not exists 'expired';

create type public.payment_status  as enum ('pending', 'succeeded', 'failed');
create type public.money_status    as enum ('queued', 'processing', 'done', 'failed', 'cancelled');
create type public.payout_kind     as enum ('job', 'travel', 'cancellation');
create type public.dispute_reason  as enum ('no_show', 'quality', 'safety', 'other');
create type public.dispute_status  as enum ('open', 'resolved');
create type public.dispute_outcome as enum ('release', 'full_refund', 'partial_refund');
create type public.travel_release  as enum ('none', 'requested', 'approved', 'rejected');
