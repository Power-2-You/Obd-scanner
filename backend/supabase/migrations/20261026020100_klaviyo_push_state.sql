-- My Garage Hero IQ: remember which consent grants Klaviyo has been told about.
--
-- NOT applied automatically. Review, then apply with `supabase db push`. Run it
-- BEFORE deploying the sync-customer version that reads this table. Safe to run
-- more than once.
--
-- Why: sync-customer used to send "subscribe" on EVERY run while the newest
-- consent record was a grant, and the app runs it after every profile or product
-- edit. Klaviyo treats a subscribe call as fresh consent, so a person who had
-- unsubscribed with the link in an email footer (which we never see - there is
-- no webhook yet) would be re-subscribed by their next edit.
--
-- Now a subscribe is sent only when the deciding grant is NEWER than the last
-- one Klaviyo was successfully told about (consent_log ids only ever grow). A
-- failed push writes nothing here, so the next run retries it. Withdrawals are
-- not tracked: sending one twice is harmless, so they are re-sent every run.
--
-- Service role only: RLS on, no policies, no grants. This holds ids and times,
-- never an email address or phone number.

create table if not exists public.klaviyo_push_state (
  user_id                uuid        not null
                                     references auth.users (id) on delete cascade,
  kind                   text        not null
                                     check (kind in ('marketing_email', 'marketing_sms')),
  -- consent_log.id of the newest grant Klaviyo was successfully told about.
  last_pushed_consent_id bigint      not null,
  last_pushed_at         timestamptz not null default now(),
  primary key (user_id, kind)
);

alter table public.klaviyo_push_state enable row level security;
revoke all on public.klaviyo_push_state from anon, authenticated;

-- Two overlapping runs must never move the marker backwards (that would let a
-- grant that was already delivered be delivered again).
create or replace function public.klaviyo_push_state_monotonic()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.last_pushed_consent_id < old.last_pushed_consent_id then
    new.last_pushed_consent_id := old.last_pushed_consent_id;
  end if;
  return new;
end $$;

drop trigger if exists klaviyo_push_state_monotonic on public.klaviyo_push_state;
create trigger klaviyo_push_state_monotonic
  before update on public.klaviyo_push_state
  for each row execute function public.klaviyo_push_state_monotonic();
