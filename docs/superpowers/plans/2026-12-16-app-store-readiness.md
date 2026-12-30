# App Store Readiness Fixes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix every code- and doc-level App Store risk found in the 16 Dec 2026 audit of `latest-app` (ceac18c), so that only owner actions stand between the repo and submission.

**Architecture:** Small, independent fixes on branch `claude/project-thread-x4uob0` off `latest-app`, each with its own test, then one PR into `latest-app`. No new dependencies (the security thread owns `pubspec.yaml`/`pubspec.lock`).

**Tech Stack:** Flutter 3.47.7 / Dart 3.13.5 (the repo's toolchain); tests also kept green on Flutter 3.50.3.

**Spec:** Audit findings (four parallel audits: iOS & Apple rules, crash risks, UI & accessibility, Flutter 3.50 upgrade), summarised in the PR description.

## Global Constraints

- Do not touch files the security thread (branch `claude/project-thread-qn07ph`) is changing: `lib/core/config/app_config.dart`, `lib/ai/ai_models.dart`, `lib/shop/product.dart`, `lib/shop/shop_controller.dart`, `lib/app/app_services.dart`, `pubspec.*`, `backend/**`. `lib/device/device_discovery.dart` is shared: change only `refreshAvailability`, `_start` error text and the constructor/dispose.
- Australian English, plain words, no em dashes in user copy changes.
- The iOS Settings entry name is the display name `Garage Hero IQ` (Info.plist `CFBundleDisplayName`).
- `flutter analyze` must stay at "No issues found" on 3.47.7; full `flutter test` must pass on 3.47.7 and 3.50.3.

## Review Focus

1. Bluetooth permission prompt left open over 10 s on first launch: Connect must not decide "Bluetooth isn't available"; it must recover when the state arrives. (Task 1)
2. Bluetooth switched on in Control Centre while Connect is open: the "turned off" error clears. (Task 1)
3. Offline first launch of Shop: tiles must not be blank white squares. (Task 3)
4. Withdrawing AI consent then asking again re-shows the disclosure (builds B/C). (Task 4)
5. Session statistics: "Highest" never below the current reading. (Task 5)

---

### Task 1: Bluetooth availability never becomes "unsupported" on a timeout

**Files:** Modify `lib/device/device_discovery.dart`, `lib/device/bluetooth_status.dart`. Test: `test/device/device_discovery_availability_test.dart` (new).

- [ ] Failing tests: `availability() throws TimeoutException -> refreshAvailability() == BleAvailability.unknown`; `a later availabilityChanges event poweredOn updates availability and clears a Bluetooth error`; `start() surfaces a plain message (no exception text) when startScan throws`.
- [ ] `refreshAvailability`: map any error to `BleAvailability.unknown`, log it.
- [ ] Constructor subscribes to `gateway.availabilityChanges`; on event set `availability`, clear `error` if it was a Bluetooth-blocked message and the new state is ready; cancel in `dispose`.
- [ ] `_start` scan failure message: `Could not start searching. Turn Bluetooth off and on, then try again.`; exception to log only.
- [ ] Permission failure while radio unsupported shows the unsupported message.
- [ ] Settings path text: `Garage Hero IQ` in `bluetooth_status.dart`.
- [ ] Run tests; commit.

### Task 2: Robustness

**Files:** `lib/account/supabase_auth_service.dart` (20 s timeout in `_guard`), `lib/core/settings/settings_repository.dart` (`notifyListeners` in `finally` of `_save`), `lib/presentation/shop/product_detail_screen.dart` and `lib/presentation/connect/connect_screen.dart` (try/catch + snackbar for share and `app-settings:`), `lib/dtc/dtc.dart` (`fromJson` rejects invalid codes with `FormatException`). Tests next to existing ones for each.

### Task 3: Copy and layout

- Offline Shop tile: dark surface tile with the brand mark and "Photo shows when you're online" instead of a white box (`lib/presentation/shop/product_widgets.dart` errorBuilder).
- Dashboard subtitle without the bus name; connection step labels "Start talking to your car" / "Find your car's language".
- Report app-bar title fits at 200% on 320 pt; profile nudge stacks its icon above the text at text scale >= 1.5.
- Update the tests that pin the old text.

### Task 4: Privacy

- Commit a build A manifest `ios/privacy/PrivacyInfo.build-a.xcprivacy` (only the accessed-API entries) and the full one `ios/privacy/PrivacyInfo.full.xcprivacy`; `tool/privacy_manifest.sh a|full` copies the chosen one over `ios/Runner/PrivacyInfo.xcprivacy`. Committed default stays the full superset (safe direction).
- AI disclosure names the provider (Anthropic) and says the chat so far is sent; Data & privacy gets "Stop using the AI mechanic" that resets `aiDisclosureAccepted` (builds B/C only).

### Task 5: Session statistics lag (systematic debugging)

- Reproduce "Highest 51 kPa while current 53 kPa" (screenshot 02) in a test against `lib/obd/live_stats.dart`, find root cause, fix, keep test.

### Task 6: Flutter 3.50 test compatibility

- Apply the verified test-only diff (`tester.runAsync` for disconnect and font loading) in 5 test files.

### Task 7: Docs and assets

- `docs/APP_STORE.md`: Xcode 26 / iOS 26 SDK requirement; guideline 2.5.19 note; description bullets for battery test, service reminders and Shop; screenshot 01 must be retaken idle (owner); Keychain session note; AI provider wording; privacy manifest script; version guard.
- Flatten `docs/app-store-screenshots/*.png` to RGB.
- `test/config/app_version_test.dart`: `AppConfig.appVersion` equals the pubspec version name.
- Final: analyze + full tests on both Flutter versions, code review, PR into `latest-app`.
