# Security review – December 2026

Scope: the `latest-app` branch (commit `ceac18c`): the Flutter iOS app, the AI
proxy (`backend/ai_proxy`), and the Supabase backend (`backend/supabase`:
migrations and three edge functions). Everything was tested against the code
and local runs only. No deployed service, Supabase project or Klaviyo account
was contacted.

## Summary

* **No critical issues.** No secrets anywhere in the git history (gitleaks
  over all commits; the 6 hits are OBD metric names). No known-vulnerable
  dependency (OSV database: 124 Dart packages, 7 npm packages, supabase-js).
* **Fixed in this branch:** 13 issues, each with a test that failed first
  (table below).
* **Still open:** none that need a decision. O1 (AI proxy) goes away with the
  AI mechanic's removal; O2 and O3 were fixed as F12 and F13 after tom's go
  ahead. Some low-risk hardening is listed at the end.

## Fixed in this branch

| # | Severity | Area | Issue | Fix | Test |
|---|---|---|---|---|---|
| F1 | Medium | AI proxy | With `TRUST_PROXY=1` the rate limit used the **first** `X-Forwarded-For` entry, which the client writes. Sending a random value per request gave a fresh bucket each time, so the per-client limit could be skipped (only the daily cap was left). | Use the entry appended by the trusted proxy; `TRUST_PROXY=N` for N proxies in front. | `client key` tests in `test/proxy.test.js` |
| F2 | Medium | AI proxy | A typo in `RATE_BURST`/`RATE_PER_MINUTE`/`DAILY_CAP` (NaN) switched rate limiting off completely. | Invalid or non-positive values fall back to defaults. | `rate limiter configuration` |
| F3 | Low | AI proxy | Shared key compared with `!==`. Startup gave no warning when it was unset. | Constant-time compare; warning logged at startup. | existing 401 test |
| F4 | Medium | Database | Supabase's default grants give `authenticated` **TRUNCATE**, which ignores row-level security and would empty vehicles/reports/customers/products for every user. Not reachable through the REST API today, but reachable from any future SQL function. | New migration `20261216000000_revoke_dangerous_grants.sql` revokes TRUNCATE/REFERENCES/TRIGGER and sequence UPDATE from client roles. | `backend/supabase/tests/run_rls_tests.sh` (190 checks, new) |
| F5 | Medium | Edge functions | `npm:@supabase/supabase-js@2` was unpinned, so every deploy took whatever 2.x was newest. It had already changed behaviour (15 delete-account tests failing on 2.120). | Pinned `@2.120.0` and `jsr:@std/assert@1.0.19`; test double updated. | deno tests (now 84/84) |
| F6 | Low | Edge functions | If "Confirm email" were ever switched off, anyone could sign up with a stranger's address and subscribe it to marketing, or erase its Klaviyo profile on account deletion. | `sync-customer` refuses unconfirmed addresses; `delete-account` still withdraws consent but skips the profile erasure for them. | 2 new deno tests |
| F7 | Medium | App | `AI_PROXY_URL`, `SUPABASE_URL` and `STORE_URL` accepted `http://`. Dart's HTTP client is **not** covered by App Transport Security, so a misconfigured build would send scans, tokens and personal details in clear text. | Release builds use only `https://` (debug builds may use `http://` for a proxy on your computer). | `test/core/app_config_test.dart` |
| F8 | Medium | App | Supabase access and refresh tokens were stored in plain-text UserDefaults, which is included in unencrypted iTunes/Finder backups. | Session now in the Keychain (`first_unlock_this_device`, never in backups) via `flutter_secure_storage`; existing sessions are moved across on update; Keychain errors never take the app offline; a reinstall does not inherit an old session. | `test/account/secure_session_storage_test.dart` (8 tests) |
| F9 | Medium | App | The shareable "Scanner diagnostics" log (always available, also in release builds) named **every** Bluetooth device nearby, e.g. "Jane Smith's iPhone", although it says personal data is removed. | Only devices that look like scanners are named. | `device_discovery_test.dart` |
| F10 | Low | App | Shop feed handles and image URLs were used unchecked (`../cart/1:99`, `%` escapes, `http://` images). | Handles must be plain slugs; links built from path segments; https images only. Also hides `requires_shipping: false` items (gift cards), which guideline 3.1.1 does not allow selling outside in-app purchase. | `test/shop/shop_feed_hardening_test.dart` |
| F11 | Low | App | The proxy could replace the AI safety disclaimer and send unbounded lists. | Disclaimer is always the app's own; lists capped like the proxy. | `test/ai/ai_answer_hardening_test.dart` |
| F12 | Medium | Edge functions | (was O2) Anyone could unsubscribe any email address from all Klaviyo email marketing: `capture-lead` hands an unsubscribe token to whoever submits an address. | A guest unsubscribe now only removes the profile from the app's own list ("Remove profiles from list"); the person's consent and other lists are untouched. The Klaviyo key needs `lists:write` and `profiles:read`. | `capture-lead/cooldown_test.ts`, `_shared/klaviyo_test.ts` (3 new) |
| F13 | Medium | Edge functions | (was O3) Phone numbers were never verified: `sync-customer` and `delete-account` took the SMS number from the request or the user-editable `customers.phone`, so a signed-in user could subscribe or unsubscribe any number. | Only the number Supabase Auth verified with a code is used. Until the app has a "verify your number" step (needs an SMS provider in Supabase), text consent is recorded but nothing is sent to Klaviyo for SMS. | 4 new deno tests in `sync-customer` and `delete-account` |

## Open – needs a decision

**O1. AI proxy has no real client authentication (High once deployed). Resolved by decision: tom chose to remove the AI mechanic (proxy and AI code) and keep only the offline Mechanic guide. Until the code is removed, never deploy `backend/ai_proxy` or build with `AI_PROXY_URL`.**
Anyone who finds the proxy URL can use it as a free Claude endpoint until the
daily cap (default 2,000 requests a day, each up to 16,000 output tokens on
Opus). `APP_SHARED_KEY` can be pulled out of the app binary. Options, best
first: require a signed-in Supabase user (the proxy verifies the JWT, and
limits per user), or Apple App Attest; also consider a lower `max_tokens` and a
spend alert on the Anthropic account. Until then: set `APP_SHARED_KEY`, keep
`DAILY_CAP` low and watch usage.

**O2. Anyone can unsubscribe any email address from Klaviyo marketing (Medium). Fixed as F12.**
`capture-lead` hands back an unsubscribe token to whoever submits an address,
so a stranger can submit `customer@example.com` and then unsubscribe it.
Klaviyo's bulk-unsubscribe call changes the profile's email consent, not just
list membership (verify on a test list), so this can also unsubscribe people
who signed up through the web store. Limited only by the per-IP limit (5 per
10 minutes), and the client address used for that limit comes from
`x-forwarded-for`-style headers that may be spoofable on the edge runtime.
Options: remove the profile from the app's list only ("Remove profiles from
list") instead of unsubscribing, or rely on the email footer's unsubscribe
link for guests.

**O3. Phone numbers are never verified (Medium). Fixed as F13 (server side; the app's code step is still to build).** `sync-customer` and
`delete-account` take the SMS number from the request or the user-editable
`customers.phone`, so a signed-in user can subscribe or unsubscribe any number
at Klaviyo. Each attempt needs a confirmed email account, which limits scale.
Fix: verify the number with a one-time code (Supabase phone OTP) before using
it for SMS consent.

## Lower-risk hardening (not changed)

* **iOS file protection:** personal data in Documents (profile, reports) uses
  the default protection class. Add the entitlement
  `com.apple.developer.default-data-protection = NSFileProtectionComplete`
  (the app has no background modes, so this is safe). Left to the App Store
  work because it touches `ios/`.
* **Sign-out keeps the profile on the phone** (name, phone, postcode), shown to
  the next guest user. Consider clearing it or asking.
* **Sign-up says "An account with that email already exists"** – only
  reachable if "Confirm email" is off; a neutral message avoids revealing
  accounts.
* **No response-size cap** on the shop feed and AI answer (timeouts exist).
* **Anonymous analytics tables** (`app_events`, `diagnostic_contributions`)
  can be flooded by anyone with the publishable key; rows are size-checked and
  insert-only. Rate-limit at the gateway if it becomes a problem. They also
  accept empty/NULL fault-code elements (no free text gets through).
* **Product/consent caps** are counted in a trigger, so two simultaneous
  inserts can exceed them by one.
* **Supply chain:** pin the proxy's Docker base image by digest;
  `@anthropic-ai/sdk` is on 0.133 while 1.x is current (no advisory).

## Checked and fine

* Row-level security: one user can never read or change another user's rows
  (vehicles, reports, customers, products, consent log); consent records are
  append-only with server-set times; `leads`, `klaviyo_push_state` and the
  `analytics` views are closed to clients; no `SECURITY DEFINER` function is
  callable by clients. All proven by the new RLS suite.
* AI proxy input handling: whitelisted, size-limited request rebuilt
  server-side, VINs scrubbed, no content in logs, structured output. It makes
  no outbound request based on user input (no SSRF). Prompt injection can only
  affect the answer shown to the same person who sent it.
* Bluetooth/Wi-Fi: an allowlist blocks every OBD command except read-only ones
  (no code clearing, no writes); reply buffers are capped; parsers check
  lengths. Untrusted device names are only shown as text.
* Info.plist: no ATS exceptions, no URL schemes, no background modes; privacy
  manifest present.
* Edge functions identify the caller from their token, never the body; no
  personal data logged or echoed.

## How to re-run the checks

```bash
cd backend/ai_proxy && npm test                                   # 23 tests
cd backend/supabase/functions && deno test --allow-env --allow-net=localhost,127.0.0.1 .   # 84 tests
backend/supabase/tests/run_rls_tests.sh                           # 190 checks, needs Docker or local Postgres
flutter analyze && flutter test                                   # Flutter 3.47.7: 1,400 tests
```

Not verified here (needs a Mac): `pod install` with `flutter_secure_storage`
and signing in on a real iPhone after updating from a build that stored the
session in UserDefaults.
