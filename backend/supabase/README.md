# Supabase backend (accounts, backup, customer profile, analytics)

Optional. The app runs fully offline without it. **Nothing here has been
applied to any Supabase project yet** – review the SQL first.

## What it creates

| Object | Who can touch it |
|---|---|
| `public.vehicles`, `public.reports` | Signed-in owner only (RLS per command). Cascade-deleted with the account. |
| `public.app_events` | App can **insert** anonymously. No client can read it. No user id column. |
| `public.diagnostic_contributions` | Same: insert-only, anonymous, fault codes validated by regex. |
| `public.customers`, `public.owned_products` | Signed-in owner only (RLS per command). Uploaded **only** when the customer has switched on account backup. Cascade-deleted with the account. |
| `public.consent_log` | Owner can **read and append** their own marketing-consent records. No update, no delete (not even for the owner). Written whether or not backup is on, so a withdrawal always reaches the server. |
| `public.leads` | People **without** an account who ticked the email box. RLS on with **no client policies and no grants**: only the service role, through `capture-lead`, can touch it. After an account is deleted only `email`, `klaviyo_status` and `unsubscribed_at` are kept (name and `ip_hash` are nulled). |
| `public.klaviyo_push_state` | Which consent grant Klaviyo was last successfully told about, per user and channel (ids and times only, no personal data). RLS on, no policies, no grants: service role only. Written by `sync-customer`. |
| `analytics.*` views | Project owner only (schema is not exposed by the API). Counts only – never an email, name or phone number. |
| `delete-account` edge function | Signed-in user deletes their own account (App Store requirement). First withdraws their marketing consent at Klaviyo and refuses to delete if that cannot be confirmed (see "delete-account contract"). |
| `sync-customer` edge function | Signed-in user. Tells Klaviyo what the customer has agreed to (see below). |
| `capture-lead` edge function | **Public.** Email sign-up for guests, with a honeypot, a per-IP rate limit and a 24 hour per-address cooldown. |

VINs are not stored anywhere. Also deliberately **not** collected: rego, date of
birth, precise location (postcode only), and a phone number unless text
messages were agreed to.

## Set up (use a dedicated project for this app)

```bash
brew install supabase/tap/supabase
supabase login
supabase link --project-ref <your-ref>
supabase db push                              # applies migrations/ - ALWAYS before deploying functions
supabase functions deploy delete-account
supabase functions deploy sync-customer       # JWT required (the default)
supabase functions deploy capture-lead --no-verify-jwt   # public on purpose
```

`capture-lead` must be reachable without a sign-in, so it is deployed with
JWT verification off. The same thing as config (`supabase/config.toml`):

```toml
[functions.capture-lead]
verify_jwt = false
```

Every other function keeps JWT verification on.

**Apply the migrations before you deploy the functions.** The functions read and
write columns and tables the later migrations add (`klaviyo_push_state`,
`leads.last_klaviyo_attempt_at`, a nullable `leads.ip_hash`); deployed first,
`sync-customer` reports a failure on every call (it refuses to send a grant when
it cannot read its marker) and `capture-lead` cannot save.

Dashboard → **Authentication**:

* Providers → Email: on. **Confirm email: on.** Minimum password length: 8.
* URL configuration → add your site/redirect URL for password-reset emails.
* Add a custom SMTP sender before launch (the built-in mailer is rate-limited).

Dashboard → **Settings → API**: copy the project URL and the **publishable**
key (never the service-role key) into the app build:

```bash
--dart-define=SUPABASE_URL=... --dart-define=SUPABASE_PUBLISHABLE_KEY=...
```

## Customer information and marketing consent

How the pieces fit (all opt-in, nothing is pre-ticked, and the app works fully
without any of it):

| Who | What leaves the phone |
|---|---|
| Guest | **Nothing**, except an email sign-up the person ticks a box for → `capture-lead`. |
| Signed in, backup **off** | Marketing-consent records → `consent_log`, and a small request to `sync-customer` (the first name travels in that request and is **not stored** here). |
| Signed in, backup **on** | Also the profile (`customers`) and registered products (`owned_products`), merged both ways. |

`sync-customer` reads the caller's own `consent_log` and then, for Klaviyo:

* imports the profile (`POST /api/profile-import/`) – email, first name,
  consent flags, and the time and wording version of each consent;
* **email**: latest record granted → subscribe to the list (once, see below);
  withdrawn → unsubscribe (`profile-subscription-bulk-delete-jobs`);
* **SMS**: the same, but only for the number **Supabase Auth has verified with
  a code** (`auth.users.phone` with `phone_confirmed_at` set). A number in the
  request body or in `customers.phone` is never sent to Klaviyo, because it
  could be anyone's. With no verified number, text consent is recorded but
  nothing is sent for SMS. Verifying a number needs an SMS provider configured
  under Auth → Providers → Phone, and an app step that sends and checks the
  code (`updateUser(phone)` then `verifyOTP(type: phoneChange)`);
* **personalised offers**: state, postcode, owned product names and answers are
  sent **only** when that consent is granted *and* the app is in `full` mode
  (backup on). Withdrawing it, or switching backup off, clears those properties.

It returns only `{ "ok": true }` (or `502 { "ok": false }` so the app retries),
never logs personal data, and the Klaviyo API revision is pinned in
`functions/_shared/klaviyo.ts`.

**Which record is "the latest".** The phone's clock is never trusted. A
withdrawal counts from when the server *received* it (`recorded_at`); a grant
counts from the *earlier* of when the person chose (`at`) and when the server
received it; a tie goes to the withdrawal, then to the higher `id`. A database
trigger also forces `recorded_at` to the server's `now()` and clamps `at` into
`[recorded_at - 7 days, recorded_at]` (migration `20261026020000`), and the owner
analytics views use the same ordering. So a fast phone cannot make an old grant
beat a later withdrawal, and a late-arriving offline grant cannot overturn a
withdrawal recorded before it. The error that remains (a genuinely newer grant
from a slow clock losing to an older withdrawal) is on the side of not emailing.

**A grant is sent once, not on every run.** The app calls `sync-customer` after
every profile or product edit. Klaviyo's subscribe endpoint is treated as fresh
consent (**assumption – confirm on a test list in your Klaviyo account**: it will
re-subscribe a profile that had unsubscribed, at once on a single opt-in list,
after a confirmation email on a double opt-in list). Nothing in this backend can
see an unsubscribe made with the link in an email footer (there is no webhook
yet, see "Follow-up" below), so re-sending the grant on every edit would quietly
undo it. Therefore:

* a **subscribe** (email or SMS) is sent only when the deciding grant is newer
  than the last grant Klaviyo was *successfully* told about for that user and
  channel (`klaviyo_push_state.last_pushed_consent_id`, written only after
  Klaviyo answered 2xx). A failed push writes nothing, so the next run retries;
  if the marker cannot be read or saved the run reports a failure (502) rather
  than guess;
* a **withdrawal** is re-sent on every run (repeating it is harmless, the
  opposite mistake is not), and updates the matching `leads` row with the
  withdrawal's own time;
* an **email grant older than the same address's `leads.unsubscribed_at`** (the
  person unsubscribed as a guest, or an earlier withdrawal was applied) is not
  sent; only a grant newer than that unsubscribe is;
* SMS: consent belongs to a number. If the number changes, the new number is not
  subscribed until there is a *new* grant record.

`capture-lead` (guests) validates the email, requires `consent: true` and a
`consent_text_version`, silently ignores a filled honeypot, rate-limits per
hashed client address (5 per 10 minutes; the address is stored only as
`sha256(ip + IP_HASH_SALT)`), stores the lead, and subscribes the address with
`custom_source = "Garage Hero IQ app"`. A new sign-up gets an unsubscribe
token back; the app uses it to take the address off the list (for example on
"Stop all sharing") without an account. Because anyone can submit any address
and receive a token, the token only **removes the address from the app's list**
(Klaviyo "Remove profiles from list"); it never changes the profile's email
consent, so it cannot stop mail a stranger agreed to elsewhere (for example at
the web store). The person can always unsubscribe completely with the link in
any email footer.

**Per-address cooldown.** One address can make `capture-lead` call Klaviyo at
most once per 24 hours (`leads.last_klaviyo_attempt_at`, claimed atomically in
the same statement that records the sign-up). A request inside the cooldown gets
exactly the response a first sign-up gets (`{ ok, status: "subscribed", token }`)
and changes nothing except "last seen", so it reveals nothing about the address.
A failed Klaviyo call clears the cooldown so a real person can retry at once.
Side effect to be aware of: someone who subscribes, unsubscribes and tries again
within 24 hours sees success but is not re-subscribed until the day is up.
`klaviyo_status` is unchanged and still only means "Klaviyo accepted the
request" – whether the person *confirmed* depends on the list's opt-in mode,
which this code cannot see (see "Launch blockers").

### delete-account contract

```
POST /functions/v1/delete-account
Authorization: Bearer <signed-in user's access token>
```

Any request body is ignored.

| Status | Body | Meaning |
|---|---|---|
| 200 | `{"deleted":true}` | The account and everything under it is gone. |
| 401 | `Unauthorized` (text) | Missing or invalid token. (405 `Method not allowed` for non-POST.) |
| 502 | `{"error":"marketing_withdrawal_failed"}` | Klaviyo did not confirm an unsubscribe (timeout, 429, 5xx...). **Nothing was deleted.** Retry straight away; show "couldn't finish, please try again". |
| 500 | `Could not delete account` (text) | A database or auth error. Nothing is half-done that a retry cannot finish. |

The user id always comes from the token. The only phone number used is the one
Supabase Auth verified for this account; a number from the body or
`customers.phone` is never used, so nobody can opt a stranger out of texts.

What it does, in order, stopping at the first failure that matters:

1. Reads the account's `consent_log` (database error → 500).
2. Withdraws at Klaviyo – email if the account ever agreed to email, the
   verified phone if it ever agreed to texts – and **checks every answer**
   (`_shared/klaviyo.ts` reports `ok: true` for 2xx only; timeouts and non-2xx
   are `ok: false`). Any failure → 502, nothing deleted, so the person is never
   left subscribed with no `consent_log` left to retry from. With no Klaviyo
   secrets set it skips this (nobody can have been subscribed by this backend).
   Text consent with no verified phone is not withdrawn by number (none was
   ever subscribed by number); the profile
   erasure in step 4 still removes the profile.
3. If email was withdrawn: the guest sign-up row for the address keeps only
   `email`, `klaviyo_status = 'unsubscribed'` and `unsubscribed_at` (to remember
   the unsubscribe); `first_name` and `ip_hash` are nulled. Failure is logged
   (error code only) and does not block.
4. **Best effort**: asks Klaviyo to erase the profile for the email
   (`POST /api/data-privacy-deletion-jobs/`, Klaviyo's "Request profile
   deletion"), when the account ever made a consent choice (that is when
   `sync-customer` creates a profile). It is asynchronous and erases everything
   Klaviyo holds for that email, **including data from other sources such as a
   Shopify integration**. Needs the `data-privacy:write` scope on the private
   key. A failure is logged without personal data and does not block deletion;
   Klaviyo still has the unsubscribe from step 2.
5. Deletes the auth user (cascades to `vehicles`, `reports`, `customers`,
   `owned_products`, `consent_log`, `klaviyo_push_state`).

Logs only ever contain the channel and the HTTP status.

### Secrets

```bash
supabase secrets set \
  KLAVIYO_PRIVATE_KEY=pk_... \
  KLAVIYO_LIST_ID=AbC123 \
  IP_HASH_SALT="$(openssl rand -hex 32)" \
  ALLOWED_ORIGIN=https://mygaragehero.com
```

| Secret | Used by | Notes |
|---|---|---|
| `KLAVIYO_PRIVATE_KEY` | all three | A private key with profile + subscription write scopes. Never put it in the app. |
| `KLAVIYO_LIST_ID` | all three | The list customers are subscribed to. |
| `IP_HASH_SALT` | `capture-lead` | Random, kept secret. Also keys the unsubscribe token. Rotating it invalidates tokens already issued and resets rate-limit history. |
| `ALLOWED_ORIGIN` | `capture-lead` | The only browser origin allowed (web preview / website). Native apps send no `Origin`. Other origins get 403. |

`SUPABASE_URL`, `SUPABASE_ANON_KEY` and `SUPABASE_SERVICE_ROLE_KEY` are
provided to functions by Supabase.

### Klaviyo setup

* **The list should use double opt-in** (List → Settings → Opt-in process →
  Double opt-in), and this must be **confirmed in the Klaviyo account before
  launch** – this code cannot see the list's opt-in mode. `capture-lead` and
  `sync-customer` do not send `consented_at`, because Klaviyo only accepts it
  for historical imports and those skip the confirmation email. The time and
  wording version are kept in `consent_log` / `leads` and written to the profile
  as properties. Until it is confirmed, treat `leads.klaviyo_status =
  'subscribed'` as "Klaviyo accepted the request", not "the person confirmed".
* The private key needs the profile and subscription write scopes **and
  `data-privacy:write`** (for the profile erasure `delete-account` requests).
* SMS needs a Klaviyo SMS sender set up in Australia before SMS consent does
  anything.
* Every email must carry Klaviyo's unsubscribe link (on by default) and every
  SMS must honour STOP.

### Spam Act 2003 and Privacy Act 1988 (Australia)

This is a checklist, not legal advice – have it reviewed before launch.

* **Express consent.** Every marketing channel is its own tick box, unticked,
  with the purpose, the sender (My Garage Hero) and how to withdraw in the
  words themselves. Nothing is bundled with creating an account or buying.
  The exact wording lives in `lib/core/privacy/communication_consent.dart`
  and a test fails if it changes without a new version number.
* **Unsubscribe in every message.** Klaviyo adds the link; the app can also
  withdraw in one tap, and a withdrawal is written to `consent_log` and sent to
  Klaviyo straight away (retried until it works).
* **Consent records retained.** `consent_log` holds who agreed to what, when,
  where (`channel`), and under which wording version; grants and withdrawals are
  both rows and clients cannot edit or delete them. For guests, `leads` holds
  the same. `consent_log` rows cascade away with the account; Klaviyo keeps its
  own consent history on the profile. If your adviser wants proof kept after an
  account is deleted, change the foreign key on `consent_log.user_id` and
  decide what identifier to keep.
* **Update the privacy policy before shipping** to say: what is collected (name,
  email, phone only for texts, state and postcode, answers, registered
  products), why, that Klaviyo is a service provider, how to withdraw, how to
  export or delete it (in the app: Account → Data & privacy), and who to contact.
* **Erasure.** Deleting the account first unsubscribes the email and phone at
  Klaviyo (and refuses to delete if Klaviyo does not confirm), then requests
  Klaviyo's profile deletion for the email (best effort, asynchronous: check
  Klaviyo → Account → Deleted profiles, and retry by hand from there if a request
  was not accepted – the log line is "Klaviyo profile deletion was not
  accepted"), then deletes the rows here. What Klaviyo keeps afterwards (for
  example a suppression record so the address is not mailed again) is Klaviyo's
  decision; see its help-centre page on GDPR/CCPA deletion requests. The guest
  `leads` row for the address keeps only email, status and `unsubscribed_at`.
  Guest leads for people with no account: run the
  `delete from public.leads where email = lower('x')` below.

## Reading your data (owner)

Use the SQL editor or any BI tool with the database connection string:

```sql
select * from analytics.scanner_compatibility;  -- which scanners/IQ firmware work
select * from analytics.activation_funnel;      -- open → onboard → real connect → scan → AI → report
select * from analytics.daily_active_installs;
select * from analytics.top_fault_codes;        -- by make/model
select * from analytics.feature_usage;
select analytics.purge_old_events();            -- retention (default 400 days)

-- Customer information (counts only – no emails, names or phone numbers):
select * from analytics.customer_funnel;                 -- accounts → profiles → name/location/product/3 answers → marketing yes
select * from analytics.product_registrations_by_product; -- what people register and where they bought it
select * from analytics.answer_distribution;             -- per question and option: how many customers
select * from analytics.marketing_consent_rate;          -- yes / withdrawn per kind, % of accounts
select * from analytics.lead_sources;                    -- guest email sign-ups by where they happened

-- Answers to one question, e.g. what worries people on the road:
select option_id, customers from analytics.answer_distribution
where question_id = 'road_worries' order by customers desc;

-- Erase one guest lead (then delete the Klaviyo profile if asked to):
-- delete from public.leads where email = lower('person@example.com');
```

### Scheduling the retention purge

`analytics.purge_old_events()` deletes `app_events` older than 400 days (by
`received_at`). **Nothing runs it until you schedule it.** To do that with
pg_cron (not enabled by this repo):

1. Dashboard → Database → Extensions → enable **pg_cron**.
2. In the SQL editor, as the project owner:

```sql
select cron.schedule(
  'purge-old-events',            -- job name
  '17 3 * * *',                  -- every day 03:17 UTC
  $$select analytics.purge_old_events()$$
);
-- check:   select * from cron.job;
--          select status, return_message, start_time
--            from cron.job_run_details order by start_time desc limit 5;
-- change:  select analytics.purge_old_events(interval '200 days');  -- a one-off run
-- remove:  select cron.unschedule('purge-old-events');
```

The function is `security definer` and executable only by the owner role, which
is the role cron jobs created from the SQL editor run as. `diagnostic_contributions`
has no purge: keep or trim it by hand. Migration `20261026020300` makes
`received_at` server-assigned on both tables (so the purge cannot be dodged) and
clamps `app_events.ts` into `[received_at - 30 days, received_at]`.

`scanner_compatibility` is the fastest way to finish the open hardware
questions in `docs/HARDWARE_INVESTIGATION.md`: once testers opt in, every real
connection attempt reports the matched profile, ELM banner, protocol and
failure reason.

## Known limits

* Anonymous insert endpoints can be spammed. Mitigations: size/shape CHECKs on
  every column, no read access, server-assigned `received_at` and a clamped
  `ts` (so rows cannot be back- or forward-dated), and Supabase's built-in rate
  limits. **Volume is still not throttled.** If abuse appears, front the inserts
  with an edge function that rate-limits per IP. `app_events` is purged by
  schedule only once you set it up (see "Scheduling the retention purge").
* Reports are an insert-only mirror (later edits to a saved report are not
  re-uploaded). Vehicles are last-write-wins on `updated_at`.
* Because contributions are anonymous they cannot be looked up or deleted per
  person; the in-app copy says so when someone withdraws consent.
* `capture-lead` is public. It is rate-limited per hashed IP address (5 per
  10 minutes), has a honeypot and a 24 hour cooldown per email address, but a
  determined attacker with many addresses could still make Klaviyo send
  confirmation emails to strangers (double opt-in stops them being subscribed –
  **if the list really is double opt-in; confirm it**). It also returns the
  unsubscribe token for whatever address is submitted, so anyone can unsubscribe
  an address they have just submitted. If abuse appears, add a CAPTCHA or app
  attestation in front of it (see "Launch blockers").
* Answering "already subscribed" tells a caller that an address is on the list.
  That is needed so the app can say so, and it is rate-limited.
* A guest can only unsubscribe from the app on the phone that signed up (the
  token is kept on that phone). Everyone else uses the link in the email.
* A marketing choice made while signed in is only held against that account. If a
  withdrawal could not be delivered before the person signed out, it is sent the
  next time that same account signs in; until then Klaviyo's own unsubscribe
  link is the way to stop emails.
* An unsubscribe made with the link in a Klaviyo email footer is **not** read
  back (no webhook yet). The app and `consent_log` still show that person as
  having agreed, but `sync-customer` will not re-subscribe them on an edit (it
  only sends a grant newer than the last one delivered), and a brand-new grant
  from the person is of course honoured.
* Text (SMS) numbers are not verified: nothing proves the person owns the number
  they typed. See "Launch blockers that need a product decision".

### Follow-up: the Klaviyo unsubscribe webhook (not built)

To make Klaviyo-side unsubscribes visible here, add a small edge function
(`klaviyo-webhook`, JWT off, authenticated by a shared secret or Klaviyo's
webhook signature) subscribed to Klaviyo's unsubscribe / suppression events. For
each event it should (1) look up the user by email (`auth.users`) and the
channel, (2) insert a **withdrawal** row into `consent_log` with
`channel = 'klaviyo'` using the service role, and (3) set
`leads.klaviyo_status = 'unsubscribed'` and `unsubscribed_at` for the address.
Once that exists, the withdrawal is an ordinary newest record, so `sync-customer`,
the analytics views and the "grant older than an unsubscribe" rule all honour it
with no further change, and the app can read it back to show the right switch.

## Launch blockers that need a product decision

These are deliberately **not** implemented in this backend. Decide each before
text or marketing email goes live:

1. **SMS number verification (OTP / double opt-in) before text marketing is
   enabled.** Today any number typed in is subscribed. Without proof of
   ownership a person can subscribe someone else's phone (Spam Act exposure).
2. **Confirm the Klaviyo list's opt-in mode** (double opt-in expected). Until it
   is confirmed, `leads.klaviyo_status = 'subscribed'` and the app's "you're
   subscribed" mean only that Klaviyo accepted the request.
3. **The Klaviyo unsubscribe webhook** described above, so footer unsubscribes
   are recorded here.
4. **App Attest (iOS) / Cloudflare Turnstile (web) for `capture-lead`.** It is
   public and only protected by an IP limit, a honeypot and the per-address
   cooldown.

## Tests

```bash
cd backend/supabase/functions
deno check sync-customer/index.ts capture-lead/index.ts delete-account/index.ts
deno test --allow-env                # everything: _shared, sync-customer, capture-lead, delete-account
```

(`--allow-net=127.0.0.1` is only a safety net if you run one folder at a time;
the tests replace `fetch`, so nothing touches a network or a real project.)

| Folder | Covers |
|---|---|
| `_shared` | The Klaviyo client: pinned revision, request shapes, `ok: false` for non-2xx and network errors, the profile-deletion request. |
| `sync-customer` | Consent decisions, server-time ordering (fast and slow phone clocks, late offline records, ties), send-a-grant-once, retry after failure, guest-unsubscribe rule, SMS markers. |
| `capture-lead` | Everything that answers before the database is touched, and the 24 hour per-address cooldown. |
| `delete-account` | Auth, the optional `phone` body, every withdrawal checked (502 and nothing deleted on failure), best-effort profile erasure, lead scrub, no personal data in logs. |

The SQL (`migrations/`) has no automated test here. Each file is written to be
safe to run twice; if you change one, apply it to a scratch Supabase project (or
a local `supabase start` database) twice before pushing.

## Testing row-level security locally

`tests/run_rls_tests.sh` applies every migration to a throwaway local Postgres
(the `supabase/postgres` Docker image, or a temporary cluster from a local
PostgreSQL install with `RLS_DB=local`) and runs `tests/rls_test.sql`: about 190
checks that one user can never read or change another's rows, that clients
cannot touch `leads`, `klaviyo_push_state` or the `analytics` views, that
consent times are server-controlled, and that no client role holds TRUNCATE.
It never connects to a real project. Run it after any migration change.
