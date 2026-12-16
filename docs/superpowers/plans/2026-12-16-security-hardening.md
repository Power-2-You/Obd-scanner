# Security Hardening Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the code-level findings of the December 2026 security review of the app, AI proxy and Supabase backend, each with a test that fails before and passes after.

**Architecture:** Small, independent fixes in the component that owns each finding. No behaviour change for a normal user. Findings that need a product or account decision (Klaviyo unsubscribe scope, phone verification, App Attest, iOS data-protection entitlement) are documented in `docs/SECURITY_REVIEW_2026-12.md`, not changed in code.

**Tech Stack:** Node 22 (`node --test`), Deno 2 (`deno test`), Postgres 15 (supabase/postgres image, `backend/supabase/tests/run_rls_tests.sh`), Flutter 3.50 / Dart 3.14 (`flutter test`).

**Spec:** `docs/SECURITY_REVIEW_2026-12.md` (findings report written alongside this plan).

## Global Constraints

- Branch `claude/project-thread-qn07ph` off `latest-app`; PR into `latest-app`.
- Do not touch `ios/`, `docs/APP_STORE.md`, store metadata or screenshots (App Store thread owns them).
- Never contact a live Supabase project, Klaviyo or the deployed proxy. Local runs only.
- Migrations are append-only: add a new migration, never edit an applied one.

## Review Focus

- A proxy behind a load balancer with `TRUST_PROXY=1` and a client that sends its own `X-Forwarded-For` must still be rate-limited by its real address.
- A typo in `RATE_BURST` / `RATE_PER_MINUTE` / `DAILY_CAP` must not switch rate limiting off.
- A release build given an `http://` proxy, store or Supabase URL must refuse to use it.
- A shop feed product with a handle like `../cart/1:99` or `a%zz` must not produce a tappable link.
- Supabase's default `TRUNCATE` grant to `authenticated` must be gone after migrations.

---

### Task 1: AI proxy hardening

**Files:** Modify `backend/ai_proxy/src/server.js`, `backend/ai_proxy/src/rate_limit.js`; Test `backend/ai_proxy/test/proxy.test.js`

- [ ] Tests: `clientKey uses the right-most X-Forwarded-For entry` (header `1.1.1.1, 9.9.9.9` → key `9.9.9.9`, so spoofed first entries share the proxy-appended bucket); `invalid limiter numbers fall back to defaults` (`new TokenBucketLimiter({capacity: NaN, refillPerMinute: NaN, dailyCap: NaN})` still returns `ok:false` after 5 takes); `shared key compare is length-safe` (wrong-length key → 401, no throw).
- [ ] Run `npm test` → new tests FAIL.
- [ ] Implement: export `clientKey(req, trustProxy)` using the last non-empty XFF entry; `crypto.timingSafeEqual` on SHA-256 digests of both keys; `finiteOr(value, fallback)` in the limiter constructor; `startServer` logs a warning when `APP_SHARED_KEY` is empty.
- [ ] Run `npm test` → all PASS. Commit.

### Task 2: Database grants migration

**Files:** Create `backend/supabase/migrations/20261216000000_revoke_dangerous_grants.sql`; Test `backend/supabase/tests/rls_test.sql` (already written, tests 133–136 fail today)

- [ ] Run `backend/supabase/tests/run_rls_tests.sh` → 4 FAIL (TRUNCATE).
- [ ] Migration: `revoke truncate, references, trigger on public.vehicles, public.reports, public.customers, public.owned_products, public.consent_log, public.app_events, public.diagnostic_contributions from anon, authenticated;` and `revoke update on all sequences in schema public from anon, authenticated;`.
- [ ] Rerun → 0 FAIL, the REFERENCES/TRIGGER/sequence warnings gone. Commit with the test files.

### Task 3: Edge functions: pin deps, fix drifting test, email-confirmed guard

**Files:** Create `backend/supabase/functions/deno.json` (+ `deno.lock`); Modify `functions/sync-customer/index.ts`, `functions/delete-account/handler_test.ts`, `functions/sync-customer/handler_test.ts`

- [ ] Pin `@supabase/supabase-js` to an exact version via the import map (`"@supabase/supabase-js": "npm:@supabase/supabase-js@2.120.0"`) and switch imports to the bare specifier; `jsr:@std/assert` pinned likewise.
- [ ] Fix the delete-account fake fetch to answer `GET /auth/v1/admin/users/{id}` (cause of 15 failures with supabase-js 2.120).
- [ ] Test `sync-customer refuses an unconfirmed email` (user without `email_confirmed_at` → 403, Klaviyo never called) → FAIL, then implement the guard → PASS.
- [ ] `deno test --allow-env --allow-net=localhost` all PASS. Commit.

### Task 4: App: https-only endpoints

**Files:** Modify `lib/core/config/app_config.dart`; Test `test/core/app_config_test.dart`

- [ ] Test `isSecureEndpoint` accepts `https://x.com`, rejects `http://x.com`, `''`, `ftp://x`, `https://` (no host).
- [ ] Implement `static bool isSecureEndpoint(String url)`; `aiConfigured` and `cloudConfigured` require it; shop base URL falls back to the default when not https. Run test → PASS. Commit.

### Task 5: App: shop feed validation and fixed disclaimer

**Files:** Modify `lib/shop/product.dart`, `lib/shop/shop_controller.dart`, `lib/ai/ai_models.dart`; Tests under `test/shop/`, `test/ai/`

- [ ] Tests: product with handle `../cart/1:99`, `a%zz`, `Bad Handle` is dropped from the parsed feed; product URL is built from path segments; `AiMechanicAnswer.fromJson` ignores a server `disclaimer` and caps lists (5 causes, 5 checks, 8 unknowns, 6 notes).
- [ ] Implement, run `flutter test` on those files → PASS. Commit.

### Task 6: App: diagnostics log redaction

**Files:** Modify `lib/device/device_discovery.dart`; Test `test/device/`

- [ ] Test: discovering a non-scanner device named "Jane Smith's iPhone" leaves no entry containing that name in `DiagnosticLog.exportText`.
- [ ] Implement: log names only for devices classified as possible scanners; others as `Redactor.deviceId`. Run → PASS. Commit.

### Task 7: App: Supabase session in the Keychain

**Files:** Modify `pubspec.yaml`, `pubspec.lock`, `lib/app/app_services.dart`; Create `lib/account/secure_session_storage.dart`; Test `test/account/secure_session_storage_test.dart`

- [ ] Test the adapter against an in-memory fake of the secure store: persist/access/has/remove round-trip, and migration of an existing SharedPreferences session on first launch so users are not signed out.
- [ ] Implement `SecureSessionStorage extends LocalStorage` over `flutter_secure_storage` (`KeychainAccessibility.first_unlock_this_device`). Pass it in `FlutterAuthClientOptions(localStorage: ...)`. Run tests → PASS. Commit.

### Task 8: Full verification and report

- [ ] `npm test`, `deno test`, `run_rls_tests.sh`, `flutter analyze` (no new warnings), `flutter test` (whole suite). Record the outputs in the report.
- [ ] Finish `docs/SECURITY_REVIEW_2026-12.md`, push, open draft PR into `latest-app`.
