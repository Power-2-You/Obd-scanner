-- My Garage Hero IQ: anonymous analytics inserts - server-assigned times.
--
-- NOT applied automatically. Review, then apply with `supabase db push`. Safe to
-- run more than once.
--
-- app_events and diagnostic_contributions accept anonymous inserts into EVERY
-- column, so a caller could pick received_at (the column the retention purge
-- uses, so a far-future value would never be purged) and ts (which the analytics
-- views bucket by day). A now()-based CHECK is not an option (non-immutable
-- checks break dump/restore, and the first migration says so), so these are
-- BEFORE INSERT triggers that overwrite / clamp instead of rejecting - an
-- analytics row is never worth failing an insert over.
--
--   received_at  always now().
--   ts           clamped into [received_at - 30 days, received_at]. The app sends
--                events within seconds, so 30 days is generous for a phone that
--                was offline; anything older or newer is a wrong clock or noise.
--
-- This does NOT throttle volume. See README "Known limits" for that.

create or replace function public.clamp_app_event_times()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.received_at := now();
  if new.ts > new.received_at then
    new.ts := new.received_at;
  elsif new.ts < new.received_at - interval '30 days' then
    new.ts := new.received_at - interval '30 days';
  end if;
  return new;
end $$;

create or replace function public.stamp_contribution_received_at()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.received_at := now();
  return new;
end $$;

drop trigger if exists app_events_clamp_times on public.app_events;
create trigger app_events_clamp_times
  before insert on public.app_events
  for each row execute function public.clamp_app_event_times();

drop trigger if exists diagnostic_contributions_stamp_received_at
  on public.diagnostic_contributions;
create trigger diagnostic_contributions_stamp_received_at
  before insert on public.diagnostic_contributions
  for each row execute function public.stamp_contribution_received_at();
