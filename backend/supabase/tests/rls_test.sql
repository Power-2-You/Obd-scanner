-- Row-level-security and privilege tests for backend/supabase/migrations.
--
-- Run ONLY against a throwaway local Postgres (see run_rls_tests.sh). It seeds
-- fake users into auth.users and writes test rows.
--
-- Every probe runs as anon / authenticated with request.jwt.claim.sub (and
-- request.jwt.claims) set, inside a sub-transaction that is always rolled back,
-- so probes are independent of each other. Results go to rls_test.results; the
-- script ends by raising an exception if any 'must' test failed.
--
-- severity 'must' = a security guarantee the migrations claim (or should hold).
-- severity 'info' = hardening observation; reported but does not fail the run.

\set ON_ERROR_STOP 1
set client_min_messages = warning;

drop schema if exists rls_test cascade;
create schema rls_test;

create table rls_test.results (
  seq      serial primary key,
  name     text not null,
  severity text not null default 'must',
  pass     boolean not null,
  detail   text
);

-- Run p_sql as p_role with auth.uid() = p_uid, then roll everything back.
create function rls_test.run(p_role text, p_uid text, p_sql text,
                             out ok boolean, out n bigint, out err text)
language plpgsql as $$
begin
  ok := false; n := null; err := null;
  begin
    perform set_config('request.jwt.claim.sub', coalesce(p_uid, ''), true);
    perform set_config('request.jwt.claims',
      case when p_uid is null then json_build_object('role', p_role)::text
           else json_build_object('sub', p_uid, 'role', p_role)::text end, true);
    perform set_config('role', p_role, true);
    execute p_sql;
    get diagnostics n = row_count;
    ok := true;
    raise exception using errcode = 'RT000', message = 'rls_test rollback';
  exception when others then
    if sqlstate <> 'RT000' then
      ok := false;
      err := sqlstate || ': ' || sqlerrm;
    end if;
  end;
end $$;

create function rls_test.expect_rows(p_name text, p_role text, p_uid text,
                                     p_sql text, p_n bigint,
                                     p_sev text default 'must')
returns void language plpgsql as $$
declare r record;
begin
  select * into r from rls_test.run(p_role, p_uid, p_sql);
  insert into rls_test.results(name, severity, pass, detail)
  values (p_name, p_sev, r.ok and r.n = p_n,
          format('expected %s row(s); got ok=%s rows=%s err=%s', p_n, r.ok, r.n, r.err));
end $$;

-- p_state: expected SQLSTATE (null = any error).
create function rls_test.expect_error(p_name text, p_role text, p_uid text,
                                      p_sql text, p_state text default null,
                                      p_sev text default 'must')
returns void language plpgsql as $$
declare r record;
begin
  select * into r from rls_test.run(p_role, p_uid, p_sql);
  insert into rls_test.results(name, severity, pass, detail)
  values (p_name, p_sev,
          (not r.ok) and (p_state is null or r.err like p_state || ':%'),
          format('expected error %s; got ok=%s rows=%s err=%s',
                 coalesce(p_state, '(any)'), r.ok, r.n, r.err));
end $$;

create function rls_test.expect_true(p_name text, p_cond boolean, p_detail text default null,
                                     p_sev text default 'must')
returns void language plpgsql as $$
begin
  insert into rls_test.results(name, severity, pass, detail)
  values (p_name, p_sev, coalesce(p_cond, false), p_detail);
end $$;

-- ------------------------------------------------------------------- seed ----
-- A, B: normal users. C: has 50 products (limit test). D: has none.
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'a@example.test'),
  ('00000000-0000-0000-0000-00000000000b', 'b@example.test'),
  ('00000000-0000-0000-0000-00000000000c', 'c@example.test'),
  ('00000000-0000-0000-0000-00000000000d', 'd@example.test');

insert into public.vehicles (user_id, id, make, created_at, updated_at) values
  ('00000000-0000-0000-0000-00000000000a', 'veh-a-0001', 'Toyota', now(), now()),
  ('00000000-0000-0000-0000-00000000000b', 'veh-b-0001', 'Ford',   now(), now());
insert into public.reports (user_id, id, created_at, data) values
  ('00000000-0000-0000-0000-00000000000a', 'rep-a-0001', now(), '{"x":1}'),
  ('00000000-0000-0000-0000-00000000000b', 'rep-b-0001', now(), '{"x":2}');
insert into public.customers (user_id, first_name, email) values
  ('00000000-0000-0000-0000-00000000000a', 'Alice', 'a@example.test'),
  ('00000000-0000-0000-0000-00000000000b', 'Bob',   'b@example.test');
insert into public.owned_products (user_id, id, product_name, registered_at) values
  ('00000000-0000-0000-0000-00000000000a', 'prod-a-0001', 'Scanner', now()),
  ('00000000-0000-0000-0000-00000000000b', 'prod-b-0001', 'Scanner', now());
insert into public.owned_products (user_id, id, product_name, registered_at)
  select '00000000-0000-0000-0000-00000000000c', 'prod-c-' || lpad(i::text, 4, '0'), 'Thing', now()
  from generate_series(1, 50) i;
insert into public.consent_log (user_id, kind, granted, text_version) values
  ('00000000-0000-0000-0000-00000000000a', 'marketing_email', true, 1),
  ('00000000-0000-0000-0000-00000000000b', 'marketing_email', true, 1);
insert into public.leads (email, source, consent_text_version, ip_hash)
  values ('lead@example.test', 'app', 1, repeat('a', 64));
insert into public.klaviyo_push_state (user_id, kind, last_pushed_consent_id)
  values ('00000000-0000-0000-0000-00000000000b', 'marketing_email', 1);
insert into public.app_events (ts, install_id, session_id, name, app_version, platform)
  values (now(), gen_random_uuid(), gen_random_uuid(), 'app.open', '1.0.0', 'iOS');
insert into public.diagnostic_contributions (stored_codes) values ('{P0300}');

-- ------------------------------------------------------------------ tests ----
do $$
declare
  A constant text := '00000000-0000-0000-0000-00000000000a';
  B constant text := '00000000-0000-0000-0000-00000000000b';
  C constant text := '00000000-0000-0000-0000-00000000000c';
  D constant text := '00000000-0000-0000-0000-00000000000d';
  t text;
  r text;
  v text;
  x record;
begin
  -- ---------------- cross-user isolation on owner tables -------------------
  foreach t in array array['vehicles', 'reports', 'customers', 'owned_products', 'consent_log'] loop
    perform rls_test.expect_rows(t || ': A sees only own rows', 'authenticated', A,
      format('select * from public.%I', t), 1);
    perform rls_test.expect_rows(t || ': A cannot select B rows', 'authenticated', A,
      format('select * from public.%I where user_id = %L', t, B), 0);
  end loop;

  foreach t in array array['vehicles', 'reports', 'customers', 'owned_products'] loop
    perform rls_test.expect_rows(t || ': A cannot update B rows', 'authenticated', A,
      format('update public.%I set user_id = user_id where user_id = %L', t, B), 0);
    perform rls_test.expect_rows(t || ': A cannot delete B rows', 'authenticated', A,
      format('delete from public.%I where user_id = %L', t, B), 0);
    perform rls_test.expect_rows(t || ': A can update own row (control)', 'authenticated', A,
      format('update public.%I set user_id = user_id where user_id = %L', t, A), 1);
    perform rls_test.expect_error(t || ': A cannot move own row to B', 'authenticated', A,
      format('update public.%I set user_id = %L where user_id = %L', t, B, A), '42501');
    perform rls_test.expect_rows(t || ': A can delete own row (control)', 'authenticated', A,
      format('delete from public.%I where user_id = %L', t, A), 1);
  end loop;

  perform rls_test.expect_error('vehicles: A cannot insert with user_id = B', 'authenticated', A,
    format($q$insert into public.vehicles (user_id, id, created_at, updated_at) values (%L, 'veh-x-0001', now(), now())$q$, B), '42501');
  perform rls_test.expect_rows('vehicles: A can insert own (default user_id)', 'authenticated', A,
    $q$insert into public.vehicles (id, created_at, updated_at) values ('veh-a-0002', now(), now())$q$, 1);
  perform rls_test.expect_error('reports: A cannot insert with user_id = B', 'authenticated', A,
    format($q$insert into public.reports (user_id, id, created_at, data) values (%L, 'rep-x-0001', now(), '{}')$q$, B), '42501');
  perform rls_test.expect_error('customers: A cannot insert with user_id = B', 'authenticated', A,
    format($q$insert into public.customers (user_id, first_name) values (%L, 'Evil')$q$, B), '42501');
  perform rls_test.expect_rows('customers: D can insert own profile (control)', 'authenticated', D,
    $q$insert into public.customers (first_name) values ('Dee')$q$, 1);
  perform rls_test.expect_error('owned_products: A cannot insert with user_id = B', 'authenticated', A,
    format($q$insert into public.owned_products (user_id, id, product_name, registered_at) values (%L, 'prod-x-0001', 'X', now())$q$, B), '42501');
  perform rls_test.expect_error('consent_log: A cannot insert with user_id = B', 'authenticated', A,
    format($q$insert into public.consent_log (user_id, kind, granted, text_version) values (%L, 'marketing_email', false, 1)$q$, B), '42501');

  -- ---------------- consent_log append-only + server time -----------------
  perform rls_test.expect_rows('consent_log: A can insert own', 'authenticated', A,
    $q$insert into public.consent_log (kind, granted, text_version) values ('marketing_sms', true, 1)$q$, 1);
  perform rls_test.expect_error('consent_log: A cannot update own', 'authenticated', A,
    format($q$update public.consent_log set granted = false where user_id = %L$q$, A), '42501');
  perform rls_test.expect_error('consent_log: A cannot delete own', 'authenticated', A,
    format($q$delete from public.consent_log where user_id = %L$q$, A), '42501');
  perform rls_test.expect_rows('consent_log: recorded_at forced to now(), future at clamped to now()', 'authenticated', A,
    $q$with i as (insert into public.consent_log (kind, granted, text_version, at, recorded_at)
                  values ('marketing_email', true, 1, now() + interval '3 days', now() - interval '1 year')
                  returning at, recorded_at)
       select 1 from i where recorded_at = now() and at = now()$q$, 1);
  perform rls_test.expect_rows('consent_log: old at clamped to now() - 7 days', 'authenticated', A,
    $q$with i as (insert into public.consent_log (kind, granted, text_version, at)
                  values ('marketing_email', false, 1, now() - interval '30 days')
                  returning at, recorded_at)
       select 1 from i where at = now() - interval '7 days' and recorded_at = now()$q$, 1);
  perform rls_test.expect_rows('consent_log: at within window kept', 'authenticated', A,
    $q$with i as (insert into public.consent_log (kind, granted, text_version, at)
                  values ('personalised_offers', true, 1, now() - interval '2 days')
                  returning at)
       select 1 from i where at = now() - interval '2 days'$q$, 1);

  -- ---------------- anon ---------------------------------------------------
  foreach t in array array['vehicles', 'reports', 'customers', 'owned_products', 'consent_log',
                           'leads', 'klaviyo_push_state', 'app_events', 'diagnostic_contributions'] loop
    perform rls_test.expect_error(t || ': anon cannot select', 'anon', null,
      format('select * from public.%I', t), '42501');
  end loop;
  perform rls_test.expect_error('vehicles: anon cannot insert', 'anon', null,
    $q$insert into public.vehicles (user_id, id, created_at, updated_at) values ('00000000-0000-0000-0000-00000000000a', 'veh-n-0001', now(), now())$q$, '42501');
  perform rls_test.expect_error('consent_log: anon cannot insert', 'anon', null,
    $q$insert into public.consent_log (user_id, kind, granted, text_version) values ('00000000-0000-0000-0000-00000000000a', 'marketing_email', true, 1)$q$, '42501');
  perform rls_test.expect_rows('app_events: anon can insert', 'anon', null,
    $q$insert into public.app_events (ts, install_id, session_id, name, app_version, platform)
       values (now(), gen_random_uuid(), gen_random_uuid(), 'app.open', '1.0.0', 'android')$q$, 1);
  perform rls_test.expect_error('app_events: anon insert ... returning denied (no read-back)', 'anon', null,
    $q$insert into public.app_events (ts, install_id, session_id, name, app_version, platform)
       values (now(), gen_random_uuid(), gen_random_uuid(), 'app.open', '1.0.0', 'android') returning *$q$, '42501');
  perform rls_test.expect_error('app_events: anon cannot update', 'anon', null,
    $q$update public.app_events set name = 'x'$q$, '42501');
  perform rls_test.expect_error('app_events: anon cannot delete', 'anon', null,
    $q$delete from public.app_events$q$, '42501');
  perform rls_test.expect_rows('diagnostic_contributions: anon can insert DTCs', 'anon', null,
    $q$insert into public.diagnostic_contributions (make, stored_codes, pending_codes) values ('Ford', '{P0300,C1234}', '{U0100}')$q$, 1);
  perform rls_test.expect_rows('diagnostic_contributions: anon can insert empty code lists', 'anon', null,
    $q$insert into public.diagnostic_contributions (make) values ('Ford')$q$, 1);
  foreach v in array array['{hello}', '{"P0300 call 0400000000"}', '{p0300}', '{P03000}', '{P030G}',
                           '{"P0300\nP0301"}', '{P0300,X1234}'] loop
    perform rls_test.expect_error('diagnostic_contributions: rejects stored_codes ' || v, 'anon', null,
      format('insert into public.diagnostic_contributions (stored_codes) values (%L)', v), '23514');
  end loop;
  perform rls_test.expect_error('diagnostic_contributions: rejects free-text pending_codes', 'anon', null,
    $q$insert into public.diagnostic_contributions (pending_codes) values ('{"email me at x@y.z"}')$q$, '23514');
  perform rls_test.expect_error('diagnostic_contributions: rejects 51 codes', 'anon', null,
    $q$insert into public.diagnostic_contributions (stored_codes)
       select array_agg('P' || lpad(i::text, 4, '0')) from generate_series(1, 51) i$q$, '23514');
  -- array_to_string() skips NULL elements and '' matches the optional group,
  -- so NULL / empty-string elements slip past the regex (no free text though).
  perform rls_test.expect_error('diagnostic_contributions: rejects empty-string element (hardening)', 'anon', null,
    $q$insert into public.diagnostic_contributions (stored_codes) values ('{""}')$q$, '23514', 'info');
  perform rls_test.expect_error('diagnostic_contributions: rejects NULL elements (hardening)', 'anon', null,
    $q$insert into public.diagnostic_contributions (stored_codes) values (array['P0300', null])$q$, '23514', 'info');
  perform rls_test.expect_error('diagnostic_contributions: rejects comma inside one element (hardening)', 'anon', null,
    $q$insert into public.diagnostic_contributions (stored_codes) values (array['P0300,P0301'])$q$, '23514', 'info');

  -- authenticated on the anonymous tables: same insert-only contract.
  perform rls_test.expect_error('app_events: authenticated cannot select', 'authenticated', A,
    'select * from public.app_events', '42501');
  perform rls_test.expect_error('diagnostic_contributions: authenticated cannot select', 'authenticated', A,
    'select * from public.diagnostic_contributions', '42501');

  -- ---------------- service-role-only tables -------------------------------
  foreach r in array array['anon', 'authenticated'] loop
    perform rls_test.expect_error('leads: ' || r || ' cannot select', r, A, 'select * from public.leads', '42501');
    perform rls_test.expect_error('leads: ' || r || ' cannot insert', r, A,
      $q$insert into public.leads (email, source, consent_text_version, ip_hash) values ('x@example.test', 'app', 1, null)$q$, '42501');
    perform rls_test.expect_error('leads: ' || r || ' cannot update', r, A, $q$update public.leads set klaviyo_status = 'subscribed'$q$, '42501');
    perform rls_test.expect_error('leads: ' || r || ' cannot delete', r, A, 'delete from public.leads', '42501');
    perform rls_test.expect_error('klaviyo_push_state: ' || r || ' cannot select', r, B, 'select * from public.klaviyo_push_state', '42501');
    perform rls_test.expect_error('klaviyo_push_state: ' || r || ' cannot insert', r, A,
      format($q$insert into public.klaviyo_push_state (user_id, kind, last_pushed_consent_id) values (%L, 'marketing_email', 999)$q$, A), '42501');
    perform rls_test.expect_error('klaviyo_push_state: ' || r || ' cannot update', r, B,
      'update public.klaviyo_push_state set last_pushed_consent_id = 0', '42501');
    perform rls_test.expect_error('klaviyo_push_state: ' || r || ' cannot delete', r, B,
      'delete from public.klaviyo_push_state', '42501');
  end loop;

  -- ---------------- analytics schema ---------------------------------------
  foreach r in array array['anon', 'authenticated'] loop
    for x in select table_name from information_schema.views where table_schema = 'analytics' order by 1 loop
      perform rls_test.expect_error(format('analytics.%s: %s cannot select', x.table_name, r), r, A,
        format('select * from analytics.%I', x.table_name), '42501');
    end loop;
    perform rls_test.expect_error('analytics.purge_old_events: ' || r || ' cannot call', r, A,
      $q$select analytics.purge_old_events(interval '0 days')$q$, '42501');
  end loop;

  -- ---------------- limits -------------------------------------------------
  perform rls_test.expect_error('owned_products: 51st insert rejected', 'authenticated', C,
    $q$insert into public.owned_products (id, product_name, registered_at) values ('prod-c-0051', 'X', now())$q$, '54000');
  perform rls_test.expect_rows('owned_products: update at 50 still allowed', 'authenticated', C,
    $q$update public.owned_products set product_name = 'Y' where id = 'prod-c-0001'$q$, 1);
  perform rls_test.expect_rows('owned_products: upsert of existing id at 50 allowed', 'authenticated', C,
    $q$insert into public.owned_products (id, product_name, registered_at) values ('prod-c-0001', 'Z', now())
       on conflict (user_id, id) do update set product_name = excluded.product_name$q$, 1);
  perform rls_test.expect_error('owned_products: one 60-row insert statement rejected', 'authenticated', D,
    $q$insert into public.owned_products (id, product_name, registered_at)
       select 'prod-d-' || lpad(i::text, 4, '0'), 'X', now() from generate_series(1, 60) i$q$, '54000');
  perform rls_test.expect_rows('owned_products: future registered_at clamped to now()', 'authenticated', D,
    $q$with i as (insert into public.owned_products (id, product_name, registered_at, updated_at)
                  values ('prod-d-0001', 'X', now() + interval '10 years', now() + interval '10 years')
                  returning registered_at, updated_at)
       select 1 from i where registered_at = now() and updated_at = now()$q$, 1);
  perform rls_test.expect_error('reports: data over 256 KB rejected (incompressible)', 'authenticated', A,
    $q$insert into public.reports (id, created_at, data)
       select 'rep-a-big1', now(), jsonb_agg(md5(i::text)) from generate_series(1, 9000) i$q$, '23514');
  perform rls_test.expect_error('reports: data over 256 KB rejected (compressible)', 'authenticated', A,
    $q$insert into public.reports (id, created_at, data)
       values ('rep-a-big2', now(), jsonb_build_object('s', repeat('x', 300000)))$q$, '23514');
  perform rls_test.expect_rows('reports: 100 KB data accepted (control)', 'authenticated', A,
    $q$insert into public.reports (id, created_at, data)
       values ('rep-a-ok01', now(), jsonb_build_object('s', repeat('x', 100000)))$q$, 1);
  perform rls_test.expect_error('app_events: props over 4 KB rejected', 'anon', null,
    $q$insert into public.app_events (ts, install_id, session_id, name, app_version, platform, props)
       values (now(), gen_random_uuid(), gen_random_uuid(), 'x', '1', 'iOS', jsonb_build_object('s', repeat('x', 5000)))$q$, '23514');

  -- ---------------- TRUNCATE (bypasses RLS) and other table privileges -----
  foreach r in array array['anon', 'authenticated'] loop
    foreach t in array array['vehicles', 'reports', 'customers', 'owned_products', 'consent_log',
                             'app_events', 'diagnostic_contributions', 'leads', 'klaviyo_push_state'] loop
      perform rls_test.expect_error(format('%s: %s cannot TRUNCATE', t, r), r, A,
        format('truncate public.%I cascade', t), '42501');
    end loop;
  end loop;
  for x in
    select c.relname, ro.r, p.priv
    from pg_class c
    cross join (values ('anon'), ('authenticated')) ro(r)
    cross join (values ('REFERENCES'), ('TRIGGER')) p(priv)
    where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
    order by 1, 2, 3
  loop
    perform rls_test.expect_true(format('%s: %s lacks %s privilege', x.relname, x.r, x.priv),
      not has_table_privilege(x.r, format('public.%I', x.relname), x.priv), null, 'info');
  end loop;
  for x in
    select c.relname, ro.r
    from pg_class c cross join (values ('anon'), ('authenticated')) ro(r)
    where c.relnamespace = 'public'::regnamespace and c.relkind = 'S'
    order by 1, 2
  loop
    perform rls_test.expect_true(format('sequence %s: %s lacks UPDATE (setval)', x.relname, x.r),
      not has_sequence_privilege(x.r, format('public.%I', x.relname), 'UPDATE'), null, 'info');
  end loop;

  -- ---------------- functions / RPC ----------------------------------------
  perform rls_test.expect_true('public: no SECURITY DEFINER functions',
    not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and prosecdef),
    (select string_agg(proname, ', ') from pg_proc where pronamespace = 'public'::regnamespace and prosecdef));
  perform rls_test.expect_true('public: every function anon can EXECUTE returns trigger (not RPC-callable)',
    not exists (select 1 from pg_proc
                where pronamespace = 'public'::regnamespace
                  and has_function_privilege('anon', oid, 'EXECUTE')
                  and prorettype <> 'trigger'::regtype),
    (select string_agg(proname, ', ') from pg_proc
     where pronamespace = 'public'::regnamespace and has_function_privilege('anon', oid, 'EXECUTE')));
  perform rls_test.expect_error('public.clamp_consent_log_times: anon cannot call directly', 'anon', null,
    'select public.clamp_consent_log_times()', '0A000');
  perform rls_test.expect_true('analytics: every SECURITY DEFINER function revoked from anon/authenticated/PUBLIC',
    not exists (select 1 from pg_proc
                where pronamespace = 'analytics'::regnamespace and prosecdef
                  and (has_function_privilege('anon', oid, 'EXECUTE')
                       or has_function_privilege('authenticated', oid, 'EXECUTE'))));
  perform rls_test.expect_true('analytics: anon/authenticated have no USAGE on schema',
    not has_schema_privilege('anon', 'analytics', 'USAGE')
    and not has_schema_privilege('authenticated', 'analytics', 'USAGE'));

  -- ---------------- RLS enabled everywhere ---------------------------------
  perform rls_test.expect_true('public: RLS enabled on every table',
    not exists (select 1 from pg_class where relnamespace = 'public'::regnamespace
                and relkind = 'r' and not relrowsecurity),
    (select string_agg(relname, ', ') from pg_class where relnamespace = 'public'::regnamespace
     and relkind = 'r' and not relrowsecurity));
end $$;

-- app_events server time: needs a committed row, so run outside the probe.
begin;
set local role anon;
set local request.jwt.claim.sub = '';
insert into public.app_events (received_at, ts, install_id, session_id, name, app_version, platform)
values (now() + interval '100 years', now() + interval '1 day',
        '11111111-1111-1111-1111-111111111111', gen_random_uuid(), 'clock.test', '1', 'iOS');
insert into public.diagnostic_contributions (received_at, make)
values (now() + interval '100 years', 'ClockTest');
commit;
\o /dev/null
select rls_test.expect_true('app_events: received_at forced and future ts clamped',
  (select received_at <= now() and ts <= received_at from public.app_events
   where install_id = '11111111-1111-1111-1111-111111111111'));
select rls_test.expect_true('diagnostic_contributions: received_at forced',
  (select received_at <= now() from public.diagnostic_contributions where make = 'ClockTest'));
\o

-- ------------------------------------------------------------------ report ---
\pset footer off
select seq, case when pass then 'PASS' when severity = 'must' then 'FAIL' else 'WARN' end as result,
       name, case when pass then '' else detail end as detail
from rls_test.results order by seq;

select count(*) filter (where pass) as passed,
       count(*) filter (where not pass and severity = 'must') as failed,
       count(*) filter (where not pass and severity = 'info') as warnings
from rls_test.results;

do $$
declare n int;
begin
  select count(*) into n from rls_test.results where not pass and severity = 'must';
  if n > 0 then
    raise exception '% RLS test(s) FAILED', n;
  end if;
end $$;
