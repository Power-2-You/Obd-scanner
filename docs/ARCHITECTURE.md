# Architecture

```
┌──────────────────────────── presentation/ ─────────────────────────────┐
│ home (Scan) · connect · faults (Codes, Clear) · dashboard (Live data)  │
│ mechanic (Diagnose) · battery · garage · report · account · widgets    │
└───────────────▲───────────────────────────▲────────────────────────────┘
                │ ChangeNotifier (provider) │
┌───────────────┴──────────┐  ┌─────────────┴─────────────┐  ┌───────────┐
│ device/                  │  │ obd/live_data_controller  │  │ mechanic/ │
│  DeviceDiscovery (scan)  │  │ dtc/fault_scan_controller │  │  guide    │
│  ConnectionController    │  │ history/report_builder    │  │ (offline) │
│                          │  └─────────────┬─────────────┘  └───────────┘
└───────────────┬──────────┘                │
                │                 ┌─────────┴─────────┐
                │                 │ obd/              │
                └────────────────►│  Elm327Session    │  identify → init → PIDs → reads, freeze frame
                                  │  ElmChannel       │  queue · timeouts · retries · resync
                                  │  CommandPolicy    │  read-only allow-list
                                  │  PollScheduler    │  which PIDs each live cycle reads
                                  │  parsing/         │  framer · ElmReply · FrameParser · PIDs
                                  └─────────┬─────────┘
                                            │ bytes
┌───────────────────────────── transport/ ─┴──────────────────────────────┐
│ ObdTransport ┬─ BleElmTransport (documented GATT profiles only)         │
│              ├─ WifiElmTransport (TCP)                                  │
│              └─ iq/IqAdapterSpec (our own scanner, unverified)          │
└──────────────────────────────────────────────────────────────────────────┘
storage/ (JSON document store) ← vehicle/ (garage, care log, battery tests), history/,
         core/settings/ (incl. dashboard pins), core/privacy/
account/ (AuthService → Supabase) · cloud/ (CloudGateway, SyncController,
         CloudTelemetrySink, DiagnosticContributor) – all optional, consent-gated
core/telemetry/ (redacted DiagnosticLog, Telemetry sink) · core/errors/ (typed exceptions)
```

## Module map (requested → code)

| # | Module | Code |
|---|---|---|
| 1 | Presentation layer | `lib/presentation/` |
| 2 | Device discovery and connection | `lib/device/` |
| 3 | Hardware transport | `lib/transport/` |
| 4 | OBD command execution | `lib/obd/commands/`, `lib/obd/elm327_session.dart` |
| 5 | OBD response parsing | `lib/obd/parsing/`, `lib/obd/pids.dart`, `lib/obd/readiness.dart` |
| 6 | Vehicle models | `lib/vehicle/` |
| 7 | Fault code decoding | `lib/dtc/` (codes, freeze frame, since-cleared history) |
| 8 | Diagnostic history | `lib/history/`, `lib/storage/` |
| 9 | Mechanic guide (offline) | `lib/mechanic/`, `lib/presentation/mechanic/` |
| 10 | Error handling and telemetry | `lib/core/errors/`, `lib/core/telemetry/` |

## Key decisions

* **BLE library: `universal_ble` (BSD-3).** `flutter_blue_plus` now requires a
  paid commercial licence for for-profit organisations and sends build-time
  telemetry (its LICENSE, v1.6), so it was not used. `universal_ble` supports
  iOS, Android, macOS, Windows, Linux and web.
* **State management: `provider` + `ChangeNotifier`.** Small, stable and easy
  for a new team to follow.
* **Storage: JSON documents** in the app's private Documents directory with
  atomic writes. Every record has an `id` and `updatedAt`, so a cloud sync
  implementation of `DocumentStore` can be added later.
* **Headers on (`ATH1`)** so every response is attributed to the module that
  sent it (multi-ECU support and "source" on fault codes).
* **Simulated scanner in the tests only.** `test/support/simulator/` emits
  exactly what an ELM327 prints, including echo, `SEARCHING...`, ISO-TP
  frames, padding, legacy checksums and 20-byte BLE-sized chunks, so tests run
  the same parser as real hardware. None of it is in the app: there is no demo
  mode, and demo reports or battery tests saved by earlier builds are dropped
  when they load.
* ***Diagnose* works on the phone.** The guide works its answers out from the
  scan, readiness, freeze frame and live readings, offline and the same way
  every time; nothing is sent anywhere. (An optional AI mechanic behind a
  proxy was removed, with its server, on 16 Dec 2026 by the owner's
  decision.)

## Reading the vehicle

Each request costs about 50–150 ms over Bluetooth, so the app asks for what
the car supports, as often as it is worth asking.

* **Parameters.** `Pids.all` holds every decoded mode 01 parameter (SAE
  J1979 formulas; keys such as `fuel_rate` are stable). Each has a
  `PidTier`: *realtime* (engine speed, road speed, load, fuel rate …),
  *normal* (temperatures, trims, oxygen sensors, fuel system status …),
  *slow* (fuel level, distances, odometer …) or *once* (fuel type, OBD
  standard, reference torque). Enumerated parameters decode to their code;
  `describe` gives the plain-English meaning. `Pids.allLive` is the display
  order.
* **Discovery.** `discoverSupportedPids` follows the bitmap chain 00 → 20 →
  40 → 60 → 80 → A0. A range whose bitmap could not be read (no answer,
  NO DATA or an unreadable reply) stays *unknown*, and so do the ones after
  it; the vehicle has already answered 0100, so that never fails the
  connection (a dropped link still does). Once a bitmap says nothing
  follows, the later ranges are known to be unsupported.
  `SupportedPids.stateOf` reports supported / unsupported / unknown.
* **Polling** (`LiveDataController` + `PollScheduler`). Each cycle asks
  for `PollScheduler.plan(cycle, activePids)`: realtime parameters every
  cycle, normal ones a third per cycle, slow ones a fifteenth per cycle
  (plus up to two not-yet-read ones per cycle, so a new connection fills in
  quickly), and at most one once-per-connection fact (a failed first read is
  tried once more). Monitor status and adapter voltage every tenth cycle.
  When a cycle runs longer than the chosen interval (the full set takes
  20-odd requests), the dials – engine speed and road speed – are read
  again between the slower parameters once that interval has passed, at
  most every four of them, so they keep to the chosen rate as far as the
  link allows; `dialRefresh` is the rate they actually reach.
  `record()` notes each outcome: a failed request marks only that reading
  stale, is counted (`failureCounts`) and the cycle carries on; a parameter
  that misses twice is backed off and retried every 15 cycles. Three
  unanswered requests in a row pause live data; a dropped link stops it at
  once. The scheduler's state is reset with every new connection.
* **Freshness per parameter.** `maxAgeFor(pid)` is `maxReadingAge` for
  realtime values and scales with the tier's period and the real cycle
  length for the others (never shorter); once-per-connection facts stay
  current until the link drops. A fact the scanner could no longer confirm
  (it stopped answering, or the car did) is read again when live data
  resumes or `refreshOnce` runs – torque, power and the petrol fuel
  estimate depend on them, and a scanner with its own battery can
  outlast the car it was plugged into. `isFresh` / `freshValue` / `isStale`
  use it.
* **History for charts.** `stats` (min / max / mean / count since
  connecting), `series` (timestamped values, last 10 minutes, at most 600
  per parameter) and `history` (last 60, for sparklines). Status codes are
  never charted. All are cleared when a new connection starts.
* **Readiness.** `MonitorStatus` decodes PID 01 bytes B–D into
  `ReadinessMonitor`s for spark or compression ignition. Several modules
  are combined: codes add up, and a test only counts as complete when no
  module reports it incomplete. Unknown readiness is never "all ready".
  The check-engine light, the car's stored-code count and readiness shown
  anywhere – the Codes tab, live data, *Diagnose*, reports – come from
  `CurrentMonitor` (`lib/mechanic/current_monitor.dart`): the newer of the last
  scan's status and a current live reading.
* **Fault scan** (`FaultScanController.scan`): stored (mode 03) and pending
  (07) codes, then the monitor status, then – best effort, never failing a
  scan – permanent codes (mode 0A), the counters since codes were cleared
  (`ClearedHistory`: PIDs 30, 31, 4E, 21, 4D) and, when the light is on or
  codes are stored, freeze frame 0 (`FreezeFrame`, mode 02). Unsupported
  parameters are skipped, never shown as zero, and nothing more is asked
  once the scanner stops answering (a timeout or a dropped link). The
  frame's parameter list and values come only from the module that stored
  it (with headers on), so another module's snapshot is never mixed in, and
  bank 2's fuel trims are read when the frame holds them.
  `CommandPolicy` allows exactly `02 <pid> 00` – one parameter from frame 0
  – and nothing else new. Everything the scan read is cleared when a new
  connection starts, and a scan still running then keeps nothing.
* **Permanent codes** (`FaultScanController.permanent`, `permanentKnown`,
  `permanentCount`). The car keeps them until its own self-tests confirm the
  fault is fixed; clearing codes doesn't remove them, which makes them the
  used-car buyer's signal. NO DATA, a `7F` rejection or a scanner that
  answers `?` leave them *not reported* (an answer with no responding
  module) – never "none"; an error leaves them unread and the scan carries
  on. `allCodes` lists stored, then pending, then permanent codes, a
  permanent code that was also read as stored or pending appearing once
  under that status (`isAlsoPermanent` keeps the second status visible on
  its tile). Reports keep them as well (see *Saved reports*), so they reach
  the person's own backup only when that is switched on; anonymous fault
  data, the backup row's `code_count` and the scan's
  telemetry count still carry stored and pending codes only.
* **Health score** (`HealthScore`, `lib/vehicle/health_score.dart`). A
  transparent heuristic, every deduction listed. Its inputs come from one
  rule: `ReportBuilder.healthInputs` gives them for this moment – for the
  dashboard's card and for a report made now, so the two agree – and
  `ReportBuilder.savedHealthInputs` for a saved report. Fault codes count
  only once a scan has read them; before that, the light and the car's own
  stored-code count are scored and nothing is said about codes nobody has
  read (never "no codes"). Pending codes that weren't read are an
  information line, not a tick. A permanent code no stored or pending code
  covers – cleared, not yet proven fixed – costs 16 (up to 24 for several),
  so such a car is never "Looking healthy". Unfinished self-tests cost
  nothing but are listed, with the distance since the clear when it is
  under `ClearedHistory.recentDistanceKm` (150 km, the used-car check's
  line). Coolant and battery use the dashboard's own limits.
* **Test cars.** The simulator's scenarios (`test/support/simulator/`) cover a
  healthy car, a check-engine light, recently cleared codes, an older ISO 9141
  car and a turbo-diesel. Related values are computed from each other, and a
  clear request behaves as a car's would.

## Clearing codes

The one thing the app can change in a car, and it has a single narrow route.

* `CommandPolicy.isAllowed('04')` is false, like every other write, so the
  ordinary command path refuses it. `ElmChannel.sendClearCodes()` can send mode
  04 and nothing else, and only `Elm327Session.clearDtcs()` calls it. Actuator
  tests (mode 08) and every UDS service stay blocked with no route at all.
* The request is **never retried**. If the reply is lost, the app says it can't
  confirm rather than sending it again.
* `FaultScanController.clearCodes()` needs a connection and a scan result. It
  reads engine speed first and refuses if the engine is running, sends the
  request, then scans again and reports what the car says now.
* Results are typed: `CodesCleared`, `ClearedWithRemaining` (codes came back, or
  only permanent ones are left), `ClearEngineRunning`, `ClearRefused`,
  `ClearNotConfirmed`, `ClearDisconnected`, `ClearFailed`. Only `CodesCleared`
  is shown as an unqualified success.
* A clear also resets the freeze frame and the emissions self-tests, and never
  removes permanent codes. `ClearCodesScreen` says so before the confirmation.

**Status:** covered by unit and widget tests against the simulated scanner and
scripted replies. **It has not been tried on a real car.**

## Sharing the scanner

One `ElmChannel` per connection carries every request, strictly one at a
time; `accept` predicates match each reply to its request, and after a
timeout the channel waits for the late prompt before sending anything
else – up to `resyncWindow` (4 s), and no longer than the timed-out
request's own `resync` (twice its timeout unless it gives one). A reply
later than that is dropped by the next request's `accept` unless it
answers that request too (the same command sent again): an `ATRV` voltage
is never taken for a vehicle answer, nor a vehicle answer for the voltage.

* **Live data** owns the channel while it polls (see *Polling*).
* **Fault scans** queue their requests on the same channel between polling
  requests; nothing is paused, and each reply is matched to its own request.
* **The battery test** (`BatteryTestController`) needs the scanner to itself
  so it can sample quickly. It pauses live polling when the test begins,
  remembering whether polling was on, and hands it back on results, cancel,
  a lost link or when its screen closes (a microtask later, while the tree
  is torn down); polling that was off stays off. It only sends `ATRV` and,
  while the car answers, engine speed and module voltage. While starting the
  engine it samples `ATRV` every ~15 ms and waits at most 500 ms for each
  reply (`crankReplyTimeout`, passed through
  `Elm327Session.readAdapterVoltage(timeout:)`, which also bounds the wait
  for that reply to turn up late to the same 500 ms), so a reply lost in
  the dip costs about a second, not the channel's usual 3 s and then 4 s;
  other steps keep the usual wait. Three timeouts in a row, or a dropped
  link, stop the test calmly with what was measured so far. It waits for a
  fault scan in progress to finish (`FaultScanController.scanning`) before
  it starts. When the car wasn't answering and a start stayed under 13 V,
  the car is asked once with `010C` (up to 10 s, `carWakeTimeout`, with no
  re-detection of the car); a start that still can't be confirmed is saved
  with `started` null, never "didn't start". The resting and starting
  windows begin once that car check is done, so a slow answer never
  shortens them.

## Saved reports (schema 2)

`DiagnosticReport.currentSchema` is 2. Schema 2 reports add readiness, the
since-cleared counters, the freeze frame, every captured reading, the
calculated values (with how), the trip and the health score. Each new part
is optional on read and one unreadable part is dropped rather than costing
the report; `recordsDetails` (schema ≥ 2) tells "never captured" (a schema 1
report) apart from "not reported by the vehicle".

Reports also keep these optional fields inside the same JSON:
`permanentCodes` / `permanentAnswered` (the permanent codes, and whether
the car answered that request at all); `scanMilOn` /
`scanReportedDtcCount`, what the scan itself read, kept only when a live
reading taken after the scan differed (so the report can say the scan was
out of date); and `trip.fuelEstimated`, which the trip computer records as
it adds up each stretch (`TripSnapshot.fuelEstimated`: true once any of
the trip's fuel came from the petrol airflow estimate). Fuel flow that is
simply the engine's own fuel-rate reading (`DerivedValue.fromVehicle`) is
not listed again under calculated values. The health snapshot is built by
the dashboard's own rule (see *Health score*).

Cloud backup is unchanged in shape: `SyncController` mirrors each report as
one row (`id`, `created_at`, `is_simulated` (always false now), `code_count`, `mil_on`, `data`),
and `data` is the report's JSON. The schema 2 parts travel inside that
existing `data` JSON, so the row shape and the database schema did not
change (no migration). `code_count` stays stored plus pending codes.

## Data kept on this phone

Everything below lives in the app's `DocumentStore` (JSON documents in its
private folder). None of it is backed up, synced or sent anywhere.

| Document | Owner | What |
|---|---|---|
| `vehicle_care` | `VehicleCareRepository` (`AppServices.care`) | Service records, reminders, care profiles (odometer and where it came from, tyre placard) and dismissed set-up prompts; `schemaVersion` 1 |
| `vehicle_care_quarantine` | `VehicleCareRepository` | Items that could not be read on load, set aside for support instead of being dropped |
| `battery_tests` | `BatteryTestStore` (`AppServices.batteryTests`) | Battery and charging test results, newest first, at most 20 per vehicle; `schemaVersion` 1. Entries this version can't read are kept as saved, and a failed read never leads to a write |
| `settings` → `dashboardPins` | `SettingsRepository` | The readings pinned to the top of the dashboard (a display preference, defaulting to `defaultDashboardPins`) |

* **Odometer from the car.** A reading from the car is saved to a vehicle
  only once the car is known to be the vehicle in use: its VIN matches,
  the person tapped *Use … km*, or – with no VIN to go by – the reading is
  a believable drive on from the saved one. Otherwise the garage asks
  (`VehicleCareRepository.carCheck`) and nothing is saved until it is
  settled.
* **Unreadable saved data.** The garage (`vehicles`), the service log and
  the saved reports (`reports`, `HistoryRepository`) set unreadable items
  aside once (into `*_quarantine`, for support) and save the rest without
  them; each exposes `hasLoadNotice` / `dismissLoadNotice()` /
  `retryLoad()` so the garage can say so once (`SavedDataNotice`). A file
  that can't be opened at all (`LoadProblem.unreadable`, such as a phone
  still locked after a restart) is never written over: every save reads it
  again first and refuses while it still fails.
* **Removed vehicles.** The `vehicles` document (backed up when backup is
  on, so not in the table) also keeps `removedIds`, the latest 50 vehicle
  ids the person removed. At start the care log removes whatever it still
  keeps for those vehicles, including their set-aside items
  (`VehicleCareRepository.bindScanner`), and the battery test store their
  results (`BatteryTestStore.removeVehicles`, writing nothing when there is
  nothing to remove), in case removing them failed at the time or the app
  closed in between. A vehicle that is only missing is never one of them.
* **One instance each.** `AppServices` creates the care repository and the
  battery test store once, loads them at start with the other stores,
  provides them app-wide (both are `ChangeNotifier`s, so the garage and the
  battery screen update as results are saved) and disposes them in
  `dispose()`. The battery screen uses the provided store; it never makes
  its own.
* **Export.** Data & privacy › *Export my data* (`PrivacyScreen.buildExport`)
  puts `serviceHistory` (`care.exportJson()`) and `batteryTests` (every
  result) under `onThisPhone`, beside vehicles, reports and the profile.
  Dashboard pins are a display preference and, like the other app settings,
  are not exported.
* **Deletion.** Removing a vehicle removes its service records, reminders,
  care profile and battery test results (`care.removeVehicle`,
  `batteryTests.removeVehicle`); saved reports stay in the history. A
  battery result can also be deleted on its own from the battery test's
  history. Deleting the account removes only what was backed up to it, so
  none of these (never uploaded) are affected. Both stores have `clearAll()`
  for an "erase this phone" action, which no screen offers yet; deleting the
  app removes everything.

## Error handling

Typed failures (`TransportException`, `ObdException`, `StorageException`) carry a plain-English `userMessage` for the UI and a
`detail` for the connection log. ELM status lines (`NO DATA`,
`UNABLE TO CONNECT`, `BUS INIT: ...ERROR`, `CAN ERROR`, `STOPPED`, `?`, …) are
classified in `ElmReply`. Transient ones are retried once. Timeouts trigger a
resync, and every request's `accept` predicate checks the reply answers it,
so a late reply is never attributed to a different command.

A failed connection keeps what it was made to
(`ConnectionController.lastTarget`: a Bluetooth scanner, or a Wi-Fi
host and port), and `retryLast()` tries that same scanner again –
checking Bluetooth first – never a different, remembered one, and also
after a first-ever attempt that nothing was remembered from.

## Privacy

* VINs are never logged (mode 09 responses are summarised).
* Device identifiers are masked in logs and exports.
* The Shop reads the store's public product feed, which carries nothing
  about the person or the car: at launch, only once onboarding is done
  (`AppServices.warmShopAfterOnboarding`).
* **Nothing leaves the phone by default.** Cloud features only exist when the
  build has a backend configured (`SUPABASE_URL` / `SUPABASE_PUBLISHABLE_KEY`)
  and every category is a separate, default-OFF opt-in
  (`core/privacy/consent_repository.dart`):
  * *Usage analytics* – `CloudTelemetrySink` batches `Telemetry` events,
    re-checks consent per event and again at send time, and tags them with a
    random per-install id (never the account). Errors are sent by type only.
  * *Anonymous fault data* – `DiagnosticContributor` sends one record per
    scan (fault codes + make/model/year). VINs,
    nicknames and ids are excluded (tested).
  * *Account backup* – `SyncController` mirrors vehicles/reports to the
    signed-in user's rows (RLS-protected, last-write-wins). VINs are never
    uploaded.
* Accounts are optional (guest mode is the default and fully functional),
  with in-app account deletion (App Store 5.1.1(v)) via the
  `delete-account` edge function.
* Schema, RLS and the owner-only `analytics.*` views:
  `backend/supabase/` (see its README).

## Customer information

The app can learn who its customers are, but only if they choose to say, and it
works fully without any of it. Code in `lib/customer/`, wording in
`lib/core/privacy/communication_consent.dart`, backend in `backend/supabase/`.

* **Local first.** `CustomerRepository` keeps the profile (name, optional
  phone/email, state and postcode, seven single-tap answers, registered
  products, marketing consents) in the `DocumentStore` under `customer_profile`.
  Guests can fill all of it in; nothing is uploaded for a guest.
* **Asking well.** `nextStep()` offers one thing at a time: register a product,
  answer a question, add an email, finish name and location. At most one prompt
  every 3 days, "Not now" hides a step for 7 days, a closed nudge stays closed
  for 14, answered questions never repeat, and it stops when there is nothing
  left to ask (`PromptCadence`, `ProfileQuestions`).
* **Consent is its own thing.** Email, text messages and "personalised offers"
  are three separate, unticked, specific choices. Every choice, yes or no, is an
  append-only record with a time, the **wording version** and where it was made
  (`ConsentEvent`). Changing the wording needs a new
  `CommunicationConsentCopy.version` – a test pins a fingerprint of the text.
  Saying yes needs an account (`setConsent` returns why not); saying no always
  works. "Stop all sharing" (`ConsentRepository.revokeAll`) and account deletion
  both withdraw every marketing consent first.
* **What reaches the server** (`CustomerSync`):
  * guest: nothing;
  * signed in, backup off: consent records and a small `sync-customer` request;
  * signed in, backup on (the existing `ConsentKind.cloudBackup`): also the
    profile and products, merged both ways – newer details win, answers and
    products are combined, the latest consent record per kind wins.
  A withdrawal is queued on the phone until it is delivered (retried with
  backoff, survives restarts) and is never sent to a different account.
* **Klaviyo only through the server.** The app never holds a Klaviyo key. After
  a consent change or a registered product it asks the `sync-customer` edge
  function to bring Klaviyo in line with the account's latest consent records
  (idempotent). Guests go through `LeadService` → `capture-lead` (honeypot,
  rate limit, double opt-in) and can be removed again with the token issued at
  sign-up.
* **Telemetry carries no personal data.** Only `profile.question_answered {id}`,
  `profile.details_saved`, `product.registered {source, handle}`,
  `lead.captured {source}` and `consent.marketing {kind, granted}`.
* **Account switches.** Signing out keeps the local profile. Signing in as a
  *different* account starts a blank one, so details and consents are never
  attributed to the wrong person (`CustomerRepository.linkAccount`).
