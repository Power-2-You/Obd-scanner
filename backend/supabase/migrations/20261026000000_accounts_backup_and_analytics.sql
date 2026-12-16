-- My Garage Hero IQ: accounts, cloud backup, and consent-gated analytics.
--
-- NOT applied automatically. Review, then apply to YOUR Supabase project with
-- `supabase db push` (see ../README.md).
--
-- Principles
--   * Account data (vehicles, reports) is private to its owner via RLS.
--   * Analytics events and fault contributions are ANONYMOUS: they carry no
--     user id, are insert-only for the app, and cannot be read back by any
--     client. Only the project owner (service role / SQL editor) can read them.
--   * VINs are never stored anywhere in this schema.

-- ---------------------------------------------------------------- backup ----

create table if not exists public.vehicles (
  user_id    uuid        not null default auth.uid()
                         references auth.users (id) on delete cascade,
  id         text        not null check (length(id) between 8 and 64),
  make       text        not null default '' check (length(make) <= 64),
  model      text        not null default '' check (length(model) <= 64),
  year       int         check (year is null or year between 1950 and 2100),
  engine     text        not null default '' check (length(engine) <= 128),
  nickname   text        not null default '' check (length(nickname) <= 64),
  created_at timestamptz not null,
  updated_at timestamptz not null,
  primary key (user_id, id)
);

create table if not exists public.reports (
  user_id      uuid        not null default auth.uid()
                           references auth.users (id) on delete cascade,
  id           text        not null check (length(id) between 8 and 64),
  created_at   timestamptz not null,
  is_simulated boolean     not null default false,
  code_count   int         not null default 0 check (code_count between 0 and 500),
  mil_on       boolean,
  data         jsonb       not null check (pg_column_size(data) < 262144),
  primary key (user_id, id)
);

create index if not exists reports_user_created_idx
  on public.reports (user_id, created_at desc);

alter table public.vehicles enable row level security;
alter table public.reports  enable row level security;

-- One policy per command so each is explicit and auditable.
do $$
declare t text;
begin
  foreach t in array array['vehicles', 'reports'] loop
    execute format('drop policy if exists "%1$s_select_own" on public.%1$s', t);
    execute format('drop policy if exists "%1$s_insert_own" on public.%1$s', t);
    execute format('drop policy if exists "%1$s_update_own" on public.%1$s', t);
    execute format('drop policy if exists "%1$s_delete_own" on public.%1$s', t);
    execute format('create policy "%1$s_select_own" on public.%1$s for select to authenticated using ((select auth.uid()) = user_id)', t);
    execute format('create policy "%1$s_insert_own" on public.%1$s for insert to authenticated with check ((select auth.uid()) = user_id)', t);
    execute format('create policy "%1$s_update_own" on public.%1$s for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id)', t);
    execute format('create policy "%1$s_delete_own" on public.%1$s for delete to authenticated using ((select auth.uid()) = user_id)', t);
  end loop;
end $$;

revoke all on public.vehicles, public.reports from anon;

-- ------------------------------------------------------ anonymous analytics --

create table if not exists public.app_events (
  id          bigint generated always as identity primary key,
  received_at timestamptz not null default now(),
  ts          timestamptz not null,
  install_id  uuid        not null,   -- random per install; rotates on opt-out
  session_id  uuid        not null,
  name        text        not null check (length(name) between 1 and 64),
  props       jsonb       not null default '{}'::jsonb
                          check (pg_column_size(props) < 4096),
  app_version text        not null check (length(app_version) <= 20),
  platform    text        not null check (platform in ('iOS', 'android', 'macOS', 'windows', 'linux', 'fuchsia'))
  -- Deliberately NO user_id column: events can never be tied to an account.
  -- No now()-based CHECK on ts: non-immutable checks break dump/restore, and
  -- phones that were offline legitimately send older events.
);

create index if not exists app_events_name_ts_idx on public.app_events (name, ts);

create table if not exists public.diagnostic_contributions (
  id              bigint generated always as identity primary key,
  received_at     timestamptz not null default now(),
  make            text check (make  is null or length(make)  <= 64),
  model           text check (model is null or length(model) <= 64),
  year            int  check (year  is null or year between 1950 and 2100),
  engine          text check (engine is null or length(engine) <= 128),
  -- Fault codes must look like fault codes (stops free-text smuggling).
  stored_codes    text[] not null default '{}'
                  check (cardinality(stored_codes) <= 50
                         and array_to_string(stored_codes, ',') ~ '^([PCBU][0-9A-F]{4})?(,[PCBU][0-9A-F]{4})*$'),
  pending_codes   text[] not null default '{}'
                  check (cardinality(pending_codes) <= 50
                         and array_to_string(pending_codes, ',') ~ '^([PCBU][0-9A-F]{4})?(,[PCBU][0-9A-F]{4})*$'),
  mil_on          boolean,
  scanner_profile text check (scanner_profile is null or length(scanner_profile) <= 64),
  protocol        text check (protocol is null or length(protocol) <= 64),
  app_version     text check (app_version is null or length(app_version) <= 20)
  -- No user id, install id, VIN or device identifiers, by design.
);

alter table public.app_events                enable row level security;
alter table public.diagnostic_contributions  enable row level security;

drop policy if exists "events_insert_any" on public.app_events;
create policy "events_insert_any" on public.app_events
  for insert to anon, authenticated with check (true);

drop policy if exists "contrib_insert_any" on public.diagnostic_contributions;
create policy "contrib_insert_any" on public.diagnostic_contributions
  for insert to anon, authenticated with check (true);

-- Insert-only for clients: no select/update/delete policies exist, and the
-- grants below make that explicit.
revoke all on public.app_events, public.diagnostic_contributions from anon, authenticated;
grant insert on public.app_events, public.diagnostic_contributions to anon, authenticated;

-- --------------------------------------------- owner-only analytics views ----
-- A separate schema that PostgREST does not expose, so only the service role,
-- the SQL editor and BI tools you connect directly can read it.

create schema if not exists analytics;
revoke all on schema analytics from anon, authenticated;

-- Real-hardware events only: the demo scanner reports kind = 'simulated'.
create or replace view analytics.real_events as
  select * from public.app_events
  where coalesce(props ->> 'kind', '') <> 'simulated'
    and coalesce(props ->> 'simulated', 'false') <> 'true';

create or replace view analytics.daily_active_installs as
  select date_trunc('day', ts)::date as day,
         count(distinct install_id)  as installs,
         count(distinct session_id)  as sessions
  from public.app_events
  group by 1 order by 1 desc;

-- The key view for the IQ: which scanners connect, which do not, and why.
create or replace view analytics.scanner_compatibility as
  select props ->> 'profile'  as profile,
         props ->> 'banner'   as elm_banner,
         props ->> 'protocol' as protocol,
         count(*) filter (where name = 'connect.success') as successes,
         count(*) filter (where name = 'connect.failed')  as failures,
         count(distinct install_id)                       as installs,
         mode() within group (order by props ->> 'reason')
           filter (where name = 'connect.failed')         as top_failure
  from analytics.real_events
  where name in ('connect.success', 'connect.failed')
  group by 1, 2, 3
  order by successes desc;

create or replace view analytics.activation_funnel as
  select
    count(distinct install_id) filter (where name = 'app.open')            as opened,
    count(distinct install_id) filter (where name = 'onboarding.complete') as onboarded,
    count(distinct install_id) filter (where name = 'connect.success'
                                       and coalesce(props ->> 'kind','') <> 'simulated') as connected_real,
    count(distinct install_id) filter (where name = 'dtc.scan'
                                       and coalesce(props ->> 'simulated','false') <> 'true') as scanned_real,
    count(distinct install_id) filter (where name = 'ai.answer')           as asked_ai,
    count(distinct install_id) filter (where name = 'report.saved')        as saved_report,
    count(distinct install_id) filter (where name = 'account.sign_up')     as created_account
  from public.app_events;

create or replace view analytics.top_fault_codes as
  select make, model, code, count(*) as occurrences
  from public.diagnostic_contributions,
       lateral unnest(stored_codes || pending_codes) as code
  group by 1, 2, 3
  order by occurrences desc;

create or replace view analytics.feature_usage as
  select name, count(*) as events, count(distinct install_id) as installs
  from public.app_events
  where name like 'screen.view' or name like 'ai.%' or name like 'report.%'
  group by 1 order by events desc;

-- Housekeeping: raw events are only useful for a while.
create or replace function analytics.purge_old_events(keep interval default interval '400 days')
returns bigint language plpgsql security definer set search_path = '' as $$
declare n bigint;
begin
  delete from public.app_events where received_at < now() - keep;
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function analytics.purge_old_events(interval) from public, anon, authenticated;
