-- My Garage Hero IQ: customer profile, registered products, consent log and
-- email leads.
--
-- NOT applied automatically. Review, then apply to YOUR Supabase project with
-- `supabase db push` (see ../README.md). Run it after
-- 20261026000000_accounts_backup_and_analytics.sql.
--
-- Principles
--   * Everything here is opt-in. The app works fully without any of it.
--   * The profile (customers, owned_products) is private to its owner via RLS
--     and is only uploaded when the person has switched on account backup.
--   * consent_log is APPEND-ONLY for clients: they can add records and read
--     their own, never change or delete one. Grants and withdrawals are both
--     records, so what was agreed, when, and under which wording version can
--     always be shown.
--   * leads (people WITHOUT an account who ticked the email box) has RLS on and
--     NO client policies at all: only the service role, through the
--     capture-lead edge function, can touch it.
--   * Owner-only analytics views expose COUNTS, never emails or names.
--   * Deliberately NOT collected: rego, VIN, date of birth, precise location
--     (postcode only), phone number unless text messages were agreed to.

-- -------------------------------------------------------------- customers ----

create table if not exists public.customers (
  user_id    uuid        primary key default auth.uid()
                         references auth.users (id) on delete cascade,
  first_name text        check (first_name is null or length(first_name) between 1 and 60),
  last_name  text        check (last_name  is null or length(last_name)  between 1 and 60),
  -- E.164, e.g. +61412345678
  phone      text        check (phone is null or phone ~ '^\+[1-9][0-9]{7,14}$'),
  -- Mirrors the account email for signed-in customers.
  email      text        check (email is null
                                or (length(email) between 3 and 254
                                    and email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]{2,}$')),
  state      text        check (state is null or state in ('NSW','VIC','QLD','WA','SA','TAS','ACT','NT')),
  postcode   text        check (postcode is null or postcode ~ '^[0-9]{4}$'),
  -- { "<question_id>": { "values": ["option", ...], "answered_at": "<iso>" } }
  answers    jsonb       not null default '{}'::jsonb
                         check (jsonb_typeof(answers) = 'object'
                                and pg_column_size(answers) < 8192),
  updated_at timestamptz not null default now()
);

-- ----------------------------------------------------------- owned products --

create table if not exists public.owned_products (
  user_id        uuid        not null default auth.uid()
                             references auth.users (id) on delete cascade,
  id             text        not null check (length(id) between 8 and 64),
  -- Shop catalogue handle when picked from the shop; null for free text.
  product_handle text        check (product_handle is null
                                    or product_handle ~ '^[a-z0-9][a-z0-9_-]{0,99}$'),
  product_name   text        not null check (length(product_name) between 1 and 120),
  serial_number  text        check (serial_number is null or length(serial_number) between 1 and 64),
  purchase_date  date        check (purchase_date is null
                                    or purchase_date between date '2000-01-01' and date '2100-01-01'),
  purchased_from text        not null default 'other'
                             check (purchased_from in ('mygaragehero.com', 'another_retailer',
                                                       'marketplace', 'gift', 'other')),
  order_number   text        check (order_number is null or length(order_number) between 1 and 40),
  registered_at  timestamptz not null,
  updated_at     timestamptz not null default now(),
  primary key (user_id, id)
);

-- Phones can be days ahead of the server's clock; never let a future time win
-- every later "newer wins" comparison.
create or replace function public.clamp_customer_updated_at()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.updated_at > now() then new.updated_at := now(); end if;
  return new;
end $$;

create or replace function public.clamp_owned_product_times()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.updated_at    > now() then new.updated_at    := now(); end if;
  if new.registered_at > now() then new.registered_at := now(); end if;
  return new;
end $$;

drop trigger if exists customers_clamp_timestamps on public.customers;
create trigger customers_clamp_timestamps
  before insert or update on public.customers
  for each row execute function public.clamp_customer_updated_at();

drop trigger if exists owned_products_clamp_timestamps on public.owned_products;
create trigger owned_products_clamp_timestamps
  before insert or update on public.owned_products
  for each row execute function public.clamp_owned_product_times();

-- A sane ceiling per customer. Updating an existing product is always allowed.
create or replace function public.limit_owned_products()
returns trigger language plpgsql set search_path = '' as $$
begin
  if (select count(*) from public.owned_products where user_id = new.user_id) >= 50
     and not exists (select 1 from public.owned_products
                     where user_id = new.user_id and id = new.id) then
    raise exception 'too many registered products' using errcode = '54000';
  end if;
  return new;
end $$;

drop trigger if exists owned_products_limit on public.owned_products;
create trigger owned_products_limit
  before insert on public.owned_products
  for each row execute function public.limit_owned_products();

-- ------------------------------------------------------------ consent log ----

create table if not exists public.consent_log (
  id           bigint      generated always as identity primary key,
  user_id      uuid        not null default auth.uid()
                           references auth.users (id) on delete cascade,
  kind         text        not null
                           check (kind in ('marketing_email', 'marketing_sms', 'personalised_offers')),
  granted      boolean     not null,
  -- Version of the exact wording the person saw (see
  -- lib/core/privacy/communication_consent.dart in the app).
  text_version int         not null check (text_version between 1 and 10000),
  -- Where the choice was made: app, shop, lead ...
  channel      text        not null default 'app' check (channel ~ '^[a-z][a-z0-9_:-]{0,31}$'),
  -- When the person chose (set by the phone, so offline choices keep their time).
  at           timestamptz not null default now(),
  -- When the server received it.
  recorded_at  timestamptz not null default now()
);

-- Lets the app retry a send safely, and still allows a grant and a withdrawal
-- recorded in the same instant.
create unique index if not exists consent_log_user_kind_at_uidx
  on public.consent_log (user_id, kind, at, granted);
create index if not exists consent_log_user_at_idx
  on public.consent_log (user_id, at desc);

create or replace function public.limit_consent_log()
returns trigger language plpgsql set search_path = '' as $$
begin
  if (select count(*) from public.consent_log where user_id = new.user_id) >= 1000 then
    raise exception 'consent log is full' using errcode = '54000';
  end if;
  return new;
end $$;

drop trigger if exists consent_log_limit on public.consent_log;
create trigger consent_log_limit
  before insert on public.consent_log
  for each row execute function public.limit_consent_log();

-- ------------------------------------------------------------------ leads ----

create table if not exists public.leads (
  id                  bigint      generated always as identity primary key,
  -- Always stored lower-case so one address is one row.
  email               text        not null
                                  check (length(email) between 3 and 254
                                         and email = lower(email)
                                         and email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]{2,}$'),
  first_name          text        check (first_name is null or length(first_name) between 1 and 60),
  source              text        not null check (source ~ '^[a-z][a-z0-9_-]{0,31}$'),
  consent_text_version int        not null check (consent_text_version between 1 and 10000),
  consent_at          timestamptz not null default now(),
  -- SHA-256 of ip + IP_HASH_SALT. The address itself is never stored.
  ip_hash             text        not null check (ip_hash ~ '^[0-9a-f]{64}$'),
  klaviyo_status      text        not null default 'pending'
                                  check (klaviyo_status in ('pending', 'subscribed', 'unsubscribed', 'failed')),
  created_at          timestamptz not null default now(),
  -- Last time this address was submitted (rate limiting counts on this).
  last_seen_at        timestamptz not null default now(),
  unsubscribed_at     timestamptz
);

create unique index if not exists leads_email_lower_uidx on public.leads (lower(email));
create index if not exists leads_ip_seen_idx on public.leads (ip_hash, last_seen_at desc);

-- -------------------------------------------------------------------- RLS ----

alter table public.customers      enable row level security;
alter table public.owned_products enable row level security;
alter table public.consent_log    enable row level security;
alter table public.leads          enable row level security;

-- One policy per command so each is explicit and auditable.
do $$
declare t text;
begin
  foreach t in array array['customers', 'owned_products'] loop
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

-- Consent records: read your own, add your own, nothing else. There is no
-- update or delete policy, and the grants below make that explicit.
drop policy if exists "consent_log_select_own" on public.consent_log;
drop policy if exists "consent_log_insert_own" on public.consent_log;
create policy "consent_log_select_own" on public.consent_log
  for select to authenticated using ((select auth.uid()) = user_id);
create policy "consent_log_insert_own" on public.consent_log
  for insert to authenticated with check ((select auth.uid()) = user_id);

-- leads: RLS on, no policies, no grants. Only the service role (edge function)
-- can read or write.

revoke all on public.customers, public.owned_products from anon;
revoke all on public.consent_log from anon, authenticated;
grant select, insert on public.consent_log to authenticated;
revoke all on public.leads from anon, authenticated;

-- ------------------------------------------------- owner-only analytics -----
-- Counts only. These views never expose an email, a name or a phone number.
-- The analytics schema is not exposed by the API (see the first migration), so
-- only the service role, the SQL editor and BI tools you connect directly can
-- read them.

create schema if not exists analytics;
revoke all on schema analytics from anon, authenticated;

-- How far customers get: account -> profile -> name/location/product/answers ->
-- agreed to marketing. The latest record per person and kind decides who is
-- "granted"; a tie goes to the withdrawal.
create or replace view analytics.customer_funnel as
with latest as (
  select distinct on (user_id, kind) user_id, kind, granted
  from public.consent_log
  order by user_id, kind, at desc, granted asc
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

-- Which products people register, and where they bought them.
create or replace view analytics.product_registrations_by_product as
select
  coalesce(product_handle, 'unlisted')                                  as product,
  count(*)                                                              as registrations,
  count(distinct user_id)                                               as customers,
  count(*) filter (where purchased_from = 'mygaragehero.com')           as from_mygaragehero,
  count(*) filter (where purchased_from = 'another_retailer')           as from_another_retailer,
  count(*) filter (where purchased_from = 'marketplace')                as from_marketplace,
  count(*) filter (where purchased_from = 'gift')                       as gifts,
  count(*) filter (where purchased_from = 'other')                      as other,
  min(registered_at)::date                                              as first_registered,
  max(registered_at)::date                                              as last_registered
from public.owned_products
group by 1
order by registrations desc;

-- How the answered questions split, per option.
create or replace view analytics.answer_distribution as
select
  q.key       as question_id,
  v.value     as option_id,
  count(*)    as customers
from public.customers c
cross join lateral jsonb_each(c.answers) as q
cross join lateral jsonb_array_elements_text(
  case when jsonb_typeof(q.value -> 'values') = 'array'
       then q.value -> 'values' else '[]'::jsonb end
) as v(value)
group by 1, 2
order by 1, 3 desc;

-- Share of accounts that have agreed to each kind of contact right now.
create or replace view analytics.marketing_consent_rate as
with latest as (
  select distinct on (user_id, kind) user_id, kind, granted
  from public.consent_log
  order by user_id, kind, at desc, granted asc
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

-- Where guest email sign-ups come from (no addresses).
create or replace view analytics.lead_sources as
select
  source,
  count(*)                                              as leads,
  count(*) filter (where klaviyo_status = 'subscribed')   as subscribed,
  count(*) filter (where klaviyo_status = 'unsubscribed') as unsubscribed,
  count(*) filter (where klaviyo_status in ('pending', 'failed')) as not_confirmed,
  min(created_at)::date                                 as first_seen,
  max(created_at)::date                                 as last_seen
from public.leads
group by 1
order by leads desc;

revoke all on all tables in schema analytics from anon, authenticated;
