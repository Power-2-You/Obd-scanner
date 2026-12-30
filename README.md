# OBD2 Scanner

An iPhone app (Flutter) that connects to an OBD2 scanner, reads a car's fault
codes in plain English, says what to check first, clears codes and shows live
data. Made by My Garage Hero.

> **Honest status:** the Bluetooth/ELM327 stack is built and tested against a
> simulated scanner that lives in the test suite. It has **not yet been
> connected to a real scanner or a real car, and clearing codes has never been
> tried on a real car**. The app itself has no demo mode or sample data. See
> [docs/PHASE_STATUS.md](docs/PHASE_STATUS.md).

## What it does

Four tabs: **Scan**, **Codes**, **Live data** and **Garage**.

* **Connect your OBD2 scanner.** Searches for Bluetooth scanners, remembers
  yours, shows each step, and explains what to try when it doesn't work
  (ignition off, Bluetooth off, permission denied). Wi-Fi scanners work too.
* **Read codes.** Stored, pending and **permanent** codes, each with its
  meaning, system, source module and how soon to get it looked at. Also
  emissions readiness, the freeze frame saved with a code, and a hedged
  **used-car check** for signs of a recent clear. A car that doesn't answer is
  "unknown", never "no codes".
* **Diagnose.** An offline guide that answers "What do my codes mean?", "What
  should I check first?", "Is it safe to keep driving?" and more from the
  person's own scan (`lib/mechanic/mechanic_guide.dart`). Deterministic,
  labelled general information, and it never invents prices. There is no AI:
  the owner removed it on 16 Dec 2026.
* **Clear codes.** Lists what will go and what else resets, needs the engine
  off, asks for confirmation, then scans again and reports what is left. It
  says permanent codes stay and that clearing doesn't fix a fault.
* **Live data.** Speed and RPM dials, readings you pin, and up to 55 OBD2
  values with typical ranges and charts. Unsupported and out-of-date readings
  are labelled, never filled in. Calculated values say how.
* **Battery test.** Four guided steps at the diagnostic port: resting voltage,
  the dip while starting, charging at idle and under load.
* **Garage and reports.** Vehicles (VIN optional and masked), service log and
  reminders, odometer, saved reports, and a report to share as text or PDF. An
  odometer read from the car is saved only once the car is known to be the
  right one.
* **Account** (person icon). Data & privacy, *Export my data*, Help & support,
  a link to the shop, and the **Connection log**: connection status and a
  redacted log that leaves the phone only if the person shares it.

## Project layout

```
lib/
  main.dart, app/                 app bootstrap, dependency wiring
  core/                           theme, config, settings, errors, telemetry (redacted log)
  presentation/                   home (Scan), connect, faults (Codes, Clear codes),
                                  dashboard (Live data), mechanic (Diagnose), battery,
                                  garage, report, account, widgets
  device/                         discovery, connection state machine
  transport/                      ObdTransport + ble / wifi / iq adapters
  obd/                            ELM327 session, command channel + allow-list, clear codes,
                                  parsing (framer, replies, CAN/legacy frames), PIDs,
                                  live data poller
  dtc/                            DTC decoding, SAE J2012 descriptions, guidance, scan
  vehicle/, history/, storage/    garage, reports, JSON document store
  mechanic/                       the offline guide behind Diagnose, its controller
test/                             unit, integration and widget tests; support/simulator is
                                  the simulated scanner they run against
integration_test/                 on-device end-to-end test
docs/                             design system, architecture, App Store package, phase
                                  status, hardware investigation
ios/, android/, web/              platform projects (web = preview only)
tool/make_app_icon.py             draws the app icon and launch image
```

More detail: [docs/DESIGN.md](docs/DESIGN.md) ·
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) ·
[docs/PHASE_STATUS.md](docs/PHASE_STATUS.md).

## Run it on your iPhone (Mac required)

iOS apps can only be built on a Mac with Xcode.

1. Install **Xcode** (App Store) and **Flutter**
   (<https://docs.flutter.dev/get-started/install/macos>). Then run
   `flutter doctor` and fix anything it reports under *Xcode*.
2. Get the code:
   ```bash
   git clone https://github.com/Power-2-You/Obd-scanner.git
   cd Obd-scanner
   git checkout claude/project-thread-f8o4p7   # until the PR is merged
   flutter pub get
   ```
3. Open `ios/Runner.xcworkspace` in Xcode › *Runner* › *Signing &
   Capabilities* › choose your **Team**. Change the bundle id
   (`au.com.mygaragehero.garageheroiq`) if it is taken.
4. Plug in your iPhone (enable *Developer Mode* on the phone when asked) and
   run:
   ```bash
   flutter devices          # find your iPhone's id
   flutter run -d <iphone-id>
   ```
   Bluetooth does **not** work in the iOS Simulator. Use a real iPhone
   and an OBD2 scanner.

## Old pairing mockup (Expo Go)

`mockups/expo-iq` is an early, separate React Native prototype of the pairing
flow. It doesn't match the app's current design or name (open app → *Pair device* → Bluetooth list like finding earphones → tap →
connected, no PIN → dashboard). It runs in the free **Expo Go** app on iPhone
or Android from any computer with Node.js. **Every device and reading in it is
simulated** – Expo Go cannot use Bluetooth, so it never talks to a scanner.
Steps and screenshots: [mockups/expo-iq/README.md](mockups/expo-iq/README.md).

## Accounts, data and privacy

Everything cloud-related is optional and **off until configured and opted into**:

| Feature | Off by default | What is sent |
|---|---|---|
| Account backup | yes | Vehicles (no VIN) and reports, to the user's own rows (RLS) |
| Usage analytics | yes | Anonymous events: screens, connect success/fail, scanner model/protocol. Random install id; never the account |
| Anonymous fault data | yes | Fault codes + make/model/year. No VIN, no ids |

Set up the backend once (see [backend/supabase/README.md](backend/supabase/README.md)),
then build with:

```bash
flutter run -d <iphone-id> \
  --dart-define=SUPABASE_URL=https://<ref>.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=<publishable key>
```

Without those defines the app is fully offline: the Account screen says
"Your data stays on this phone" and Data & privacy says nothing is shared.
In every build Data & privacy
also summarises everything the app does with data (the scanner, the Shop, the
diagnostic log, removing data and – with a backend – the account, backup and
Klaviyo), and *Export my data* shares a JSON file. Products added in the
profile are called *registered* only when they reach the account (signed in
with backup on); otherwise the app says they are saved on this phone. The App
Store **privacy nutrition label** depends on which defines a build has – the
answers for each are in
[docs/APP_STORE.md](docs/APP_STORE.md#app-privacy-nutrition-label).

## App Store

[docs/APP_STORE.md](docs/APP_STORE.md) is the submission package: name,
description, keywords, review notes, App Privacy answers per build, the
screenshot plan, a build-and-submit checklist and an **owner must do** list.

**Three things block submission:** a test with a real scanner and car
(including clearing a code); a video of that, or a scanner, for App Review,
because reviewers have no demo; and a privacy policy that describes the app.
The Xcode archive, TestFlight and new screenshots are also still to do.

## Run the checks

```bash
flutter analyze
flutter test                                   # unit, integration and widget tests
flutter test integration_test -d <device-id>   # on a phone or simulator
```

## Your first real-car test

Film this in one take: App Review needs the video (docs/APP_STORE.md).

1. Park, plug the scanner into the car's OBD2 port and turn the ignition **on**
   (engine running is best). Fully close any other OBD app: a Bluetooth scanner
   accepts one connection.
2. In the app: *Connect scanner* › allow Bluetooth › tap the scanner.
3. **If it connects:** open *Live data* and compare RPM with the car's
   tachometer at idle and about 2,000 rpm. Then *Scan for codes* and compare
   with another code reader if you have one.
4. **Clear a code** only if the fault is fixed or you can afford to lose it:
   clearing also resets the emissions self-tests. First try it with the engine
   running, which the app should refuse. Then engine off, ignition on, clear,
   and check the scan that follows is right.
5. **Whatever happens**, share Account › *Connection log*.
   "Does not use a documented OBD-II Bluetooth profile" is the safety gate
   working: nothing was sent to that device.

What is still unknown about My Garage Hero's own scanner, and the questions for
its supplier, are in
[docs/HARDWARE_INVESTIGATION.md](docs/HARDWARE_INVESTIGATION.md).

## Safety guarantees in code

* Writes go only to documented ELM327 serial characteristics, and only after
  the device identifies as ELM327/STN.
* Everything sent goes through an allow-list of read requests
  (`lib/obd/commands/command_policy.dart`). The one exception is clearing codes
  (mode 04): its own route, which can send nothing else, only after a scan and
  a confirmation, with the engine off, and never retried.
* Actuator tests, coding, security access/immobiliser and flashing are blocked
  with no route at all.

## Licences of key dependencies

`universal_ble` (BSD-3), `provider` (MIT), `share_plus` / `path_provider`
(BSD-3), `http` / `intl` / `uuid` (BSD-3 / MIT).
The BLE profile UUIDs are documented in SwiftOBD2 (MIT, © 2024 Kemo Konteh).
Barlow Semi Condensed is under the SIL Open Font Licence (`assets/fonts/OFL.txt`).
`flutter_blue_plus` was deliberately not used: its licence requires a paid
commercial licence for for-profit companies.
