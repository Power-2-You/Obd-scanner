-- My Garage Hero IQ: consent_log times that a phone cannot bend.
--
-- NOT applied automatically. Review, then apply with `supabase db push`. Run it
-- after 20261026010000_customer_profile.sql. Safe to run more than once.
--
-- Problem: consent_log.at is set by the phone, and "which record is the latest"
-- decides whether someone is emailed. A phone clock that is days fast could make
-- an old GRANT look newer than a later WITHDRAWAL. recorded_at (when the server
-- received the row) was a plain column the client could also set.
--
-- Fix:
--   * recorded_at is ALWAYS the server's clock; whatever the client sends is
--     ignored.
--   * `at` (when the person says they chose) is kept as evidence, but clamped
--     into [recorded_at - 7 days, recorded_at]: never in the future, and an
--     offline choice keeps its time for up to a week.
--   * Wherever the database has to pick the latest record it now uses the
--     server's view of time (see decided_at below), with the withdrawal winning
--     a tie. The edge function sync-customer applies the same rule.
--
--   decided_at(withdrawal) = recorded_at
--   decided_at(grant)      = least(at, recorded_at)
--
--   A withdrawal counts from the moment the server received it; a grant counts
--   from the EARLIER of "when the person chose" and "when the server heard".
--   So a late-arriving or clock-skewed grant can never overturn a withdrawal
--   that was recorded before it, and the error that remains (a genuinely newer
--   grant from a slow clock losing to an older withdrawal) is on the side of
--   not emailing.

create or replace function public.clamp_consent_log_times()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.recorded_at := now();
  if new.at > new.recorded_at then
    new.at := new.recorded_at;
  elsif new.at < new.recorded_at - interval '7 days' then
    new.at := new.recorded_at - interval '7 days';
  end if;
  return new;
end $$;

drop trigger if exists consent_log_clamp_times on public.consent_log;
create trigger consent_log_clamp_times
  before insert on public.consent_log
  for each row execute function public.clamp_consent_log_times();

-- Owner-only counts: same views as before, but "latest per person and kind" now
-- uses the server-side ordering above (the id breaks any remaining tie).
create or replace view analytics.customer_funnel as
with latest as (
  select distinct on (user_id, kind) user_id, kind, granted
  from public.consent_log
  order by user_id, kind,
           (case when granted then least("at", recorded_at) else recorded_at end) desc,
           granted asc,
           id desc
)
select
  (select count(*) from auth.users)                                   as accounts,
  count(*)                                                            as profiles,
  count(*) filter (where c.first_name is not null)                    as with_name,
  count(*) filter (where c.state is not null and c.postcode is not null) as with_location,
  count(*) filter (where exists (select 1 from public.owned_products p
                                 where p.user_id = c.user_id))        as with_product,
  count(*) filter (where (select count(*) from jsonb_object_keys(c.answers)) >= 3)
                                                                      as with_three_answers,
  (select count(*) from latest where kind = 'marketing_email'    and granted) as marketing_email_granted,
  (select count(*) from latest where kind = 'marketing_sms'      and granted) as marketing_sms_granted,
  (select count(*) from latest where kind = 'personalised_offers' and granted) as personalised_offers_granted
from public.customers c;

create or replace view analytics.marketing_consent_rate as
with latest as (
  select distinct on (user_id, kind) user_id, kind, granted
  from public.consent_log
  order by user_id, kind,
           (case when granted then least("at", recorded_at) else recorded_at end) desc,
           granted asc,
           id desc
)
select
  kind,
  count(*)                                        as decided,
  count(*) filter (where granted)                 as granted,
  count(*) filter (where not granted)             as withdrawn,
  round(100.0 * count(*) filter (where granted)
        / nullif((select count(*) from auth.users), 0), 1) as pct_of_accounts
from latest
group by kind
order by kind;

revoke all on all tables in schema analytics from anon, authenticated;
