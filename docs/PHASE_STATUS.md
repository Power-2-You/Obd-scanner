# Phase status

Legend: ✅ done and tested here · 🟡 built, needs a Mac/iPhone or hardware to
verify · ⛔ blocked on information · ⬜ not started.

## Where things stand (27 Oct 2026, after the redesign and review fixes)

Checks run for this report on a Mac (macOS 26, Flutter 3.47.7 / Dart
3.13.5) – with no iOS build, no iOS Simulator and no signing identity:

* `flutter analyze` – no issues
* `flutter test` – all pass (1,385 tests; the 108 screenshot tests are
  skipped unless run with `--dart-define=SCREENSHOTS=true`)
* Screens are checked with the screenshot harness (`test/screenshots/`,
  Roboto rather than San Francisco) at 393 pt and at 200 % text on a
  320 pt phone; `test/widget/large_text_test.dart` checks 130 % and 200 %
* **Not run here:** `flutter build ios`, an Xcode archive or upload, the app
  on an iPhone or in the iOS Simulator, a real IQ, a real car, a real
  Supabase or Klaviyo project.

**What is verified, and how.** The redesigned app (the "instrument cluster
at night" design system in [DESIGN.md](DESIGN.md)) works end to end with
its built-in demo scanner: seven simulated cars, generated at byte level,
so the same parser runs as with real hardware, and every screen showing
them labelled "Simulated data". Live data, fault codes (stored, pending
and permanent), readiness, freeze frames, the trip, the battery test, the
health score, reports, the garage and the mechanic guide are covered by
unit, integration and widget tests against those cars and against scripted
ELM327 replies. None of it has met a real IQ or a real car.

**What is still needed before release:**
1. **A real IQ in a real car** – Milestone 1 (below). A launch blocker for
   the current listing, which says the app works with the IQ.
2. **A Mac with the owner's signing identity** (Apple Developer team) to
   archive, upload and run TestFlight on a real iPhone: VoiceOver, 200 %
   text, Reduce Motion and Bluetooth-off / permission-denied flows on the
   device (APP_STORE.md › *Build, upload and submit*).
3. **The owner's privacy policy** describing the app – a submission
   blocker (Release checklist below).

| Phase | Status | What actually works | Needs hardware / Mac |
|---|---|---|---|
| 1. Environment, assumptions, project | ✅ | Flutter project (iOS first; Android + web structure), deps, analysis | Xcode signing with the owner's identity |
| 2. Branded UI with mock scanner | ✅ / 🟡 | Every screen on the redesigned design system (one gold accent, status colours only for status, text to 200 %, 44 pt targets, Reduce Motion), demo scanner with 7 simulated cars | Visual and VoiceOver check on a real iPhone |
| 3. Transport abstraction + BLE discovery | 🟡 | Transport interface; BLE discovery/connection code; a failed connection can be retried on the same scanner (`retryLast`); tested against a fake radio | Real BLE scan on iPhone |
| 4. Scanner communication + OBD parsing | ✅ / 🟡 | ELM327 session, queue, timeouts, retries, CAN 11/29, ISO-TP, legacy, multi-ECU, error states, all unit-tested with synthetic fixtures | Real ELM327 responses from the IQ |
| 5. Tests + diagnostic logs | ✅ | 1,336 unit, integration (simulated) and widget tests; redacted log; Account › Scanner diagnostics; milestone runner in builds with the developer tools | Recorded fixtures from the IQ |
| 6. IQ integration | 🟡 / ⛔ | Command layer confirmed by the supplier document (ELM327 AT set, protocols 1–9) and already implemented, including unbranded-banner acceptance | **Radio link details** (BLE UUIDs / name, or Wi-Fi address) – see questions in HARDWARE_INVESTIGATION.md |
| 7. Garage, history, reports | ✅ | Vehicle profiles, VIN read/mask, service log and reminders, odometer from the car (only for the right car), battery tests, saved reports as text and PDF | Share sheet on device |
| 8. Mechanic guide (offline) | ✅ | Built-in mechanic guide worked out on the phone (`lib/mechanic/`, screen in `lib/presentation/mechanic/`); nothing is sent anywhere. The AI mechanic and its proxy were removed on 16 Dec 2026 by the owner's decision | – |
| 9. Performance, permissions, privacy, release | 🟡 | Info.plist purpose strings, privacy manifest, Android permissions, portrait lock, export-compliance flag, privacy design, App Store package | See release checklist below |

## Milestone 1 – real scanner connectivity

**Not passed.** The nine-step pipeline passes end to end against the simulated
scanner (`test/obd/session_integration_test.dart` and the in-app runner).
It has not run against an IQ. The in-app runner reports "Milestone NOT passed"
until it runs against real hardware.

## Release checklist (Phase 9)

The submission package – listing, review notes, privacy answers, screenshot
plan and step-by-step checklist – is in [APP_STORE.md](APP_STORE.md). It
recommends shipping 1.0 as build A, the offline build (no Supabase), which
needs no server and collects no data. Build B adds the Supabase accounts
backend (`SUPABASE_URL`).

- [ ] **Launch blocker:** Milestone 1 on a real IQ (the listing says the app
      works with the IQ over Bluetooth)
- [ ] **Submission blocker (owner): a privacy policy that describes the
      app.** The page the app and the listing link to
      (`https://mygaragehero.com/policies/privacy-policy`) is the web store's
      policy; checked 27 Oct, it never mentions the app, Bluetooth/OBD,
      vehicles or VINs, Klaviyo, Supabase or deleting app data (Guideline
      5.1.1(i)). Publish one covering exactly what APP_STORE.md › *Privacy
      policy* lists – the data kept only on the phone, the scanner, the Shop,
      the diagnostic log, export and deletion; the Supabase account and backup,
      Klaviyo emails and texts, anonymous analytics and fault data, retention
      and account deletion when `SUPABASE_URL` is set – then build with
      `--dart-define=PRIVACY_POLICY_URL=<its address>` and paste the same
      address into App Store Connect. The app cannot change the website; its
      Data & privacy screen now summarises all of this for the build it is.
- [x] `PrivacyInfo.xcprivacy` registered in the Runner target. Reviewed
      27 Oct: vehicle scan data is declared as "Other data types" (it is about
      the car, not app diagnostics); app error types as unlinked "Other
      diagnostic data". The committed manifest is build A's; build B's is
      switched in with `tool/privacy_manifest.sh full` (APP_STORE.md).
- [ ] App Store privacy "nutrition label" – answers per build in
      APP_STORE.md (offline build: "Data Not Collected")
- [ ] Privacy policy text updated to describe the app (owner) – the
      blocker above
- [ ] Support URL (owner): confirm `https://mygaragehero.com/pages/contact`
      (on 27 Oct it redirected to `/pages/contact-us`) shows a real email
      address or form. The app opens it from Account › *Help & support*, the
      Connect screen's tips and Data & privacy (`AppConfig.supportUrl`,
      `--dart-define=SUPPORT_URL`)
- [ ] Refresh `assets/shop/catalogue.json` from the live store before each
      release (APP_STORE.md › Build, upload and submit)
- [x] Info.plist purpose strings checked against the code: Bluetooth (the
      IQ's scanner or another compatible Bluetooth scanner) and local network
      (only for a Wi-Fi scanner the person chooses). Export-compliance flag set.
- [x] iPhone-only target, portrait, iOS 15; launch screen (charcoal + gold
      mark) reviewed. App icon: every size listed in `Contents.json` is present
      and none has an alpha channel (checked with a script – no Xcode build)
- [ ] Confirm the current app icon is the final artwork (owner)
- [x] No "coming soon" or disabled placeholder in the Mechanic tab or the
      Account area of a build without a backend: the tab is a working
      built-in mechanic guide (test/widget/mechanic_guide_screen_test.dart)
- [x] No "coming soon" wording: the tab is *Mechanic*, the fault page asks
      "the mechanic guide", and the profile doesn't offer email or text
      choices without accounts
- [x] AI mechanic removed (16 Dec 2026, owner's decision), with its
      `AI_PROXY_URL` switch and its server, so there is no proxy to deploy or
      protect and no dormant feature in the binary
- [ ] Archive, upload and TestFlight on a Mac (`flutter build ipa`) – not run
      here
- [ ] Test Bluetooth permission denial / Bluetooth off / airplane mode flows
- [ ] Test on the oldest supported iPhone (iOS 15) and with large text sizes
- [ ] Battery/heat check: 20 minutes of live polling at 1 s on device
- [ ] Legal review of guidance and built-in guide wording (Australian
      Consumer Law)
- [ ] Optional: `bluetooth-central` background mode only if a background
      feature is added (currently not requested, so not declared)


## Accounts, data and design pass

- [x] Optional accounts (Supabase email/password), guest mode default, in-app deletion
- [x] Consent-gated analytics, anonymous fault data and account backup (all default OFF)
- [x] Offline-first sync (vehicles last-write-wins, reports mirrored, deletions replayed)
- [x] Vehicle health score (real readings only), Account + Data & privacy screens
- [x] Design system: backdrop, haptics, press feedback, native transitions, animated readings
- [ ] Apply `backend/supabase/migrations` (all six, in order) to a dedicated project, **then** deploy the functions
- [ ] Update the App Store privacy nutrition label to match `ios/Runner/PrivacyInfo.xcprivacy`
- [x] `PrivacyInfo.xcprivacy` added and registered in the Xcode project (**a person must check the declared data types and purposes**, especially for Klaviyo)
- [x] Privacy policy linked in-app (`AppConfig.privacyPolicyUrl`). Checked 27 Oct: the linked page is the web store's policy and does not describe the app – a submission blocker for the owner (Release checklist above).

## Quality pass (26 Oct 2026)

Checks: `flutter analyze` clean · `flutter test` 487 pass (two consecutive runs) ·
`deno test --allow-env` in `backend/supabase/functions` 76 pass · web build
walked at 375×667 (iPhone SE) and in `test/widget/large_text_test.dart` at
130 % and 200 % text. Still **not run**: a real iPhone, a real IQ, a real
Supabase/Klaviyo project, the AI proxy tests (`npm ci` first: the SDK is not
installed in this checkout; the proxy has since been removed).

What changed, by area:
* **Honest diagnostics.** An unanswered fault-code read is "Result unknown", never
  a green "No fault codes"; unscanned/failed scans were not sent to the AI
  (since removed) or saved as "zero codes"; stale readings are marked out of date instead of live; replies are
  matched to requests; a timed-out BLE connect no longer connects later; storage
  failures no longer lose data silently.
* **Privacy and consent.** Account deletion refuses (retryably) if marketing
  withdrawal at Klaviyo cannot be confirmed, then erases the Klaviyo profile; consent
  ordering uses server time; subscribe is sent only for a *new* grant; a second
  account on a shared phone starts with backup off; phone is uploaded only with SMS
  consent; one-time AI disclosure before the first question (the AI mechanic
  has since been removed).
* **Accessibility and polish.** Text follows the system size to 200 %; contrast
  fixed (`faint` is decorative only); errors are announced; Reduce Motion honoured
  everywhere; 44 pt targets; one gold primary per screen; pinned primary actions on
  small phones; shorter splash for returning users; demo reachable from the empty
  dashboard.

### Launch blockers that need a product or legal decision
- [ ] **SMS marketing has no number verification.** Anyone can enter any number.
      Add OTP / double opt-in, or hide the text-message option until it exists.
- [ ] **Klaviyo.** Confirm the list's opt-in mode and that the private key has
      `data-privacy:write`; add the unsubscribe webhook (see backend README).
- [ ] **Account deletion is blocked while Klaviyo is unreachable** (by design, so
      nobody stays subscribed with no record). Decide if that trade-off is right.
- [ ] **Privacy policy** must describe the app's data, Klaviyo, Supabase and SMS
      (submission blocker – what it must cover is in APP_STORE.md ›
      *Privacy policy*).
- [ ] `capture-lead` abuse protection (App Attest / Turnstile) before public launch.
- [ ] The BLE allow-list is deliberately narrow.

## Integration pass (27 Oct 2026)

Checks: `flutter analyze` clean · `flutter test` 1011 pass (71 screenshot
tests skipped; `test/screenshots/integration_shots_test.dart` renders this
pass's screens). Still **not run**: a real IQ or a real vehicle – permanent
codes and the battery test's timing are verified against the simulator and
scripted scanner replies only.

- [x] **Permanent DTCs (mode 0A) are read** with every fault scan, best effort,
      after the stored and pending codes. NO DATA, a rejection or a scanner
      that answers `?` is "not reported by this car", never "no permanent
      codes"; a scanner error leaves them unread and never fails the scan.
      The Faults tab groups them, a code that is also stored says so on its
      tile instead of being listed twice, and a scan with only permanent codes
      is never an all-clear. The used-car check adds a hedged "permanent codes"
      signal. Simulator: the check-engine and recently-cleared cars keep P0420,
      the healthy car none, the ISO 9141 car answers NO DATA. Reports keep
      them too (so they reach the person's own backup when that is on);
      anonymous fault data still carries stored and pending codes only.
- [x] Saved reports and the built-in mechanic guide know about permanent
      codes: a car that keeps one with nothing stored is never "No fault
      codes" in either.
- [x] Battery test: while the engine starts, each voltage request waits at
      most 500 ms (`Elm327Session.readAdapterVoltage(timeout:)`), so one lost
      reply can't hide the dip; live polling is still paused for the test and
      always handed back.
- [x] One app-wide battery test store (`AppServices.batteryTests`), disposed
      with the app like the service log; removing a vehicle removes its battery
      tests; the vehicle page shows the latest test; *Export my data* includes
      service history and battery tests, and Data & privacy says they stay on
      this phone.
- [x] Garage wording talks about the mechanic guide, not an AI (the AI
      mechanic was removed on 16 Dec 2026).

## Review fixes – account, profile, Shop and Connect (27 Oct 2026)

Checked with `flutter analyze`, the full `flutter test` and
`test/screenshots/support_privacy_shots_test.dart` (each screen at 393 pt
and at 200 % text on a 320 pt phone). Not run: a real iPhone, a real IQ, a
Wi-Fi scanner, the live store.

- [x] **"Registered" only when it is true.** A product reaches My Garage Hero
      only when the person is signed in with backup on. Otherwise the nudge,
      the offer after the first real connection, the form and the profile say
      *Save your IQ's details*, *Add a product*, *Save product* and *saved on
      this phone*, and nobody is told "you are registered".
- [x] **A way to reach us.** Account › *Help & support*, *Still stuck? Contact
      us* at the end of the Connect screen's tips, and *Contact us* in Data &
      privacy open the website's contact page (`AppConfig.supportUrl`). The
      owner still has to confirm that page (Release checklist).
- [x] **Scanner diagnostics.** Account › *Scanner diagnostics* is the one,
      visible way into the support screen in every build, and the screen is
      titled that too. The Dashboard logo's long-press opens it only in builds
      with the developer tools (debug, profile or `DEV_TOOLS=true`).
- [x] **Data & privacy is a complete summary** for the build it is: the
      scanner, the Shop, the diagnostic log and removing data, plus the
      account, backup and Klaviyo when there is a backend. *Export my data*
      shares a dated JSON file, says when it could not, and ignores taps while
      it runs. The published policy is still the owner's blocker (Release
      checklist).
- [x] **The Shop on a first launch without the store** shows the catalogue
      bundled with the app, marked as such: prices may have changed, no sale
      or sold-out claims, and *Buy on our website* opens the product's page.
      Opening the Shop again retries (the store's 2-minute rate-limit pause is
      kept) and the live catalogue replaces it. The bundled file is the
      recorded test feed (`test/fixtures/products_fixture.json`, 4 products)
      until it is refreshed from the live store before release.
- [x] The hidden Shop tab rebuilds only when its *For your car* suggestion
      changes, not for every live reading.
- [x] **Wi-Fi scanners on iPhone:** a failed connection and the Wi-Fi sheet
      say where to allow local network access (Settings › Privacy & Security
      › Local Network).
- [x] Above 150 % text, Account and Data & privacy rows leave out their
      decorative icon, so a long title word ("diagnostics") never breaks
      mid-word on a 320 pt phone.
- [x] APP_STORE.md: the fault-code bullet no longer claims a title for every
      code; the App Privacy table, review notes and rejection risks describe
      the diagnostics, support link, export file and bundled catalogue.

## Review fixes – health score, reports, saved data and copy (27 Oct 2026)

Checked with `flutter analyze` and the full `flutter test` (1,385 pass).
Verified against the demo cars and scripted replies only – not a real IQ,
a real car or an iPhone.

- [x] **The health score never calls unknown codes "none".** Before a scan
      it scores the check-engine light and the car's own stored-code count
      ("Check-engine light on · 3 stored codes reported – scan to read
      them"), and pending codes that weren't read are an information line,
      not a tick. A permanent code no stored or pending code covers costs 16
      (the *Codes recently cleared* car is "Worth a closer look", never
      "Looking healthy"); unfinished self-tests are listed with the distance
      since a recent clear. Reports and saved reports are scored by the same
      inputs (`ReportBuilder.healthInputs` / `savedHealthInputs`).
- [ ] The dashboard's health card, its fault-code chip and the not-connected
      view switching to those inputs (and the chip counting pending and
      permanent codes after a scan) – requested from the dashboard owner.
- [x] **Reports:** fuel flow that is just the engine's own fuel rate is no
      longer listed again as "calculated"; the trip's fuel badge comes from
      the trip computer's own record (`TripSnapshot.fuelEstimated`), so it
      holds after disconnecting.
- [x] **Saved data:** saved reports that can't be read are set aside once,
      and a reports file that can't be opened is never written over
      (`HistoryRepository`, like the garage and service log); a saved file
      with bad bytes is set aside like bad JSON, so it can't block battery
      test saves; battery tests a removed vehicle left behind are removed at
      the next start. The garage notice for reports is requested from the
      garage owner.
- [x] **One voltage rule:** the Shop's jump-starter suggestion uses the
      dashboard's `VoltageLevel` (tested at every 0.05 V). The Shop's
      catalogue is fetched at launch only once onboarding is done.
- [x] **Demo battery:** a demo car that answers the scanner reads a little
      under its resting voltage with the engine off (its ignition is on),
      matching the result's "measured with the ignition on" note; the usual
      readings (12.6, 12.2 and 12.7 V) are unchanged.
- [x] **Connecting:** the controller keeps what each attempt went to and
      `retryLast()` tries that scanner again – never a different,
      remembered one, and also after a first-time failure. The screen's
      *Try again* button and expanded tips are requested from the Connect
      owner.
- [x] **Plain English:** fault statuses no longer show request numbers
      ("mode 03", "mode 0A"), and the permanent one matches the Faults list;
      the demo sheet App Review is sent to reads in everyday words; the two
      tile labels cut off at standard size are shorter (*Throttle target*,
      *Avg fuel*); times keep "AM"/"PM" with the time when a line wraps.
- [x] The mechanic guide shows bank 2's fuel trims in a freeze frame that
      holds them (a lean bank-2 code, say).
- [x] APP_STORE.md: review notes and screenshot plan name the *Mechanic*
      tab, screenshot 1 shows the car idling with the parked line, the
      archive is built without `DEV_TOOLS`, and the 1.4 and 2.3.1 rows
      describe the safety notices and the open diagnostics row.
