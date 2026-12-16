-- My Garage Hero IQ: leads - keep less after an unsubscribe, and a cooldown.
--
-- NOT applied automatically. Review, then apply with `supabase db push`. Run it
-- BEFORE deploying the delete-account and capture-lead versions that use it.
-- Safe to run more than once.
--
-- 1. ip_hash becomes nullable. When an address unsubscribes because its account
--    was deleted, delete-account keeps only what is needed to remember "this
--    address unsubscribed" (email, klaviyo_status, unsubscribed_at) and sets
--    first_name and ip_hash to null. The existing CHECK on ip_hash still holds
--    (a check passes when the value is null) and rate limiting simply never
--    counts a null.
-- 2. last_klaviyo_attempt_at: when capture-lead last asked Klaviyo to subscribe
--    this address. A second sign-up for the same address inside 24 hours is
--    answered normally but does not reach Klaviyo again (stops one address being
--    used to make Klaviyo send confirmation emails over and over). It is cleared
--    when Klaviyo failed, so a real person can retry straight away.

alter table public.leads alter column ip_hash drop not null;

alter table public.leads
  add column if not exists last_klaviyo_attempt_at timestamptz;
