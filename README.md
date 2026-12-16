# My Garage Hero IQ

Branded iPhone app (Flutter) for the **Boost N' Inflate IQ**. It reads live
engine data and check-engine codes through the IQ's OBD-II scanner, explains
them in plain English with a built-in mechanic guide (and an AI mechanic in
builds that have one), and keeps a garage of vehicles and shareable
diagnostic reports.

> **Honest status:** the app is fully functional with its built-in
> **simulated scanner**, and the Bluetooth/ELM327 stack is implemented and
> tested against synthetic data. The supplier's protocol document confirms
> the IQ's OBD module uses the ELM327 AT command set the app implements, but
> the app has **not yet been connected to a real IQ** and the Bluetooth
> details are still unconfirmed. See
> [docs/HARDWARE_INVESTIGATION.md](docs/HARDWARE_INVESTIGATION.md).

| Dashboard | Fault codes | Fault detail | AI mechanic |
|---|---|---|---|
| ![](docs/screenshots/03-dashboard.png) | ![](docs/screenshots/05-faults.png) | ![](docs/screenshots/06-fault-detail.png) | ![](docs/screenshots/07-ai-mechanic.png) |

(Screenshots are from the web preview build with simulated data, so they are
clearly labelled as simulated.)

## What's in the box

Everything below works today with the built-in **demo scanner** and has
been tested against simulated cars and synthetic scanner replies. **None of
it has been tested on a real IQ or in a real vehicle yet** (see *Honest
status* above).

* **Onboarding** with Bluetooth permission guidance and *Connect My IQ*.
* **Device connection:** passive BLE scan, classified device list, saved
  scanner reconnect, step-by-step progress, timeouts, troubleshooting,
  "ignition off" handling, demo scanner and an advanced Wi-Fi option.
* **Dashboard:** RPM and speed dials, the health score, readings you pin to
  the top, and every reading the car reports – up to 55 OBD-II values,
  grouped (engine, temperatures, fuel, air, electrical, emissions …) and
  filterable – plus battery voltage at the port and polling controls (pause
  and 0.5–5 s rate). Polling is tiered: fast-changing values every cycle,
  slower ones less often, fixed facts once. Each reading opens a page with a
  live chart, its typical range and a plain-English explanation. Values the
  app works out (boost, fuel flow and economy, torque, power) are labelled
  as calculated, and airflow-based fuel figures as estimates; a trip card
  adds up distance, time, speed and fuel since connecting. Unsupported
  values show as *Not supported by vehicle* and stale ones as *Out of date*
  – never estimated or held over.
* **Fault codes:** stored, pending and **permanent** codes (permanent ones
  stay until the car's own self-tests confirm the fault is fixed – clearing
  codes doesn't remove them), each with description, category,
  generic/manufacturer type, source module, guidance level and a "further
  diagnosis required" notice. Also emissions readiness (which self-tests
  have finished), the freeze frame saved with a code, the counters since
  codes were last cleared, and a hedged **used-car check** (signs of a
  recent clear, permanent codes, questions for the seller). A car that
  doesn't answer is "unknown", never "no codes". **No code clearing**
  (blocked at the protocol layer).
* **Battery & charging test:** a guided four-step check read at the
  diagnostic port – resting voltage, the dip while starting, charging at
  idle and under load – explained in plain English, with the IQ's jump
  starter suggested only when a reading justifies it. The resting step works
  with the ignition off. Results stay on the phone, per vehicle, and the
  latest shows on the vehicle's page.
* **Mechanic tab** (*AI Mechanic* in a build with the AI proxy): always has
  a **built-in mechanic guide** that answers
  "What do my codes mean?", "What should I check first?", "Is it safe to keep
  driving?", "Could this be expensive?", "Is my car ready for an inspection?"
  and "What do these readings mean?" from the scan, readiness, freeze frame
  and live readings – worked out on the phone, offline, deterministic,
  labelled *general information, not a diagnosis*, and never inventing prices
  (`lib/ai/mechanic_guide.dart`). With an AI proxy configured the tab also
  offers the **AI mechanic**, which separates *confirmed data* (from the car)
  from *possible causes*, *next checks*, *safety*, *cost outlook* and
  *unknowns*. It runs through a backend proxy, so no API key is in the app and
  VINs are never sent.
* **Accounts & cloud backup (optional):** guest mode is the default. With a
  backend configured, users can create an account to back up their garage and
  reports and sync across phones, and delete the account in-app. **Nothing
  leaves the phone unless the user switches it on** – see *Accounts, data and
  privacy* below.
* **Shop (mygaragehero.com):** live product catalogue read from the store's
  public feed (cached on the phone, works offline, handles the store's rate
  limit and tries again each time the Shop opens), parallax featured
  carousel, categories, search, product pages with gallery/variants, and a
  *For your car* suggestion only when the car's own battery reading
  justifies it. On a first launch with no connection it shows the catalogue
  that ships with the app (`assets/shop/catalogue.json`), marked as such –
  prices may have changed, no sale claims, and buying opens the product's
  page. Purchases happen on the website via a cart permalink with UTM
  attribution – the app never handles payment. The catalogue is fetched
  only once onboarding is done (and whenever the Shop opens); the request
  carries nothing about you or your car.
* **Motion:** animated brand splash (tap to skip), living backdrop, glass tab
  bar with a gliding indicator, staggered entrances, gauge sweeps, shared-element
  product transitions. All of it honours iOS *Reduce Motion*.
* **Vehicle health score** on the dashboard and in reports, built only from
  readings the car actually reports, with every deduction explained. Codes
  nobody has read are never called "none", and in reports a permanent code
  left after the codes were cleared keeps the car from looking healthy (see
  ARCHITECTURE.md › *Health score*).
* **Garage:** vehicle profiles (VIN optional, masked), a service log with
  in-app reminders by date and odometer, the odometer (typed in, or read
  from the car when it reports one), tyre placard pressures, the latest
  battery test, and the vehicle's saved reports. Service history and
  battery tests stay on this phone; removing a vehicle removes them too,
  and *Export my data* includes them. An odometer read from the car is
  saved only once the car is known to be the vehicle in use (its VIN
  matches, you tap *Use … km*, or the reading is a believable drive on from
  the saved one); otherwise the garage asks first. Saved data that can't be
  read is set aside once and mentioned once, and a file that can't be
  opened is never written over.
* **Reports:** readiness, freeze frame, every reading, calculated values
  (with how), the trip and the health score, shared through the iOS share
  sheet as text or a printable PDF. Simulated reports say so on every page.
* **Scanner diagnostics** (Account › *Scanner diagnostics*, in every build):
  connection state and a redacted log you can share. Builds made for the
  team – debug, profile or `--dart-define=DEV_TOOLS=true`, never the App
  Store archive – add the **Milestone 1 runner** (*Milestone*), commands and
  responses with decoded values (*Traffic*), and the read-only GATT
  inspector with a shareable hardware report (*Hardware*); in those builds
  a long-press on the Dashboard logo opens the same screen. Nothing leaves
  the phone unless shared.
* **Help & support** (Account, and the end of the Connect screen's tips):
  opens the website's contact page (`AppConfig.supportUrl`).

## Project layout

```
lib/
  main.dart, app/                 app bootstrap, dependency wiring, preview harness
  core/                           theme, config, settings, errors, telemetry (redacted log)
  presentation/                   onboarding, connect, dashboard, faults, ai, garage,
                                  report, developer, home shell, widgets
  device/                         discovery, connection state machine, milestone runner
  transport/                      ObdTransport + simulated / ble / wifi / iq adapters
  obd/                            ELM327 session, command channel + allow-list,
                                  parsing (framer, replies, CAN/legacy frames), PIDs,
                                  live data poller
  dtc/                            DTC decoding, SAE J2012 descriptions, guidance, scan
  vehicle/, history/, storage/    garage, reports, JSON document store
  ai/                             AI models, proxy client, controller
backend/ai_proxy/                 Node.js AI proxy (holds the API key) + tests
test/                             unit, integration (simulated) and widget tests
integration_test/                 on-device end-to-end test
docs/                             hardware investigation, architecture, phase status,
                                  screenshots
ios/, android/, web/              platform projects (web = preview only)
```

More detail: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) ·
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
   git checkout claude/stoic-clarke-ydvngh   # until the PR is merged
   flutter pub get
   ```
3. Open `ios/Runner.xcworkspace` in Xcode › *Runner* › *Signing &
   Capabilities* › choose your **Team**. Change the bundle id
   (`au.com.mygaragehero.iq`) if it is taken.
4. Plug in your iPhone (enable *Developer Mode* on the phone when asked) and
   run:
   ```bash
   flutter devices          # find your iPhone's id
   flutter run -d <iphone-id>
   ```
   Bluetooth does **not** work in the iOS Simulator. Use a real iPhone for
   the IQ. The demo scanner works everywhere.
5. With the AI mechanic (after deploying `backend/ai_proxy`):
   ```bash
   flutter run -d <iphone-id> --dart-define=AI_PROXY_URL=https://your-proxy.example.com
   ```

## Mockup for a mate's phone (Expo Go, no Mac)

`mockups/expo-iq` is a separate React Native prototype of the pairing flow
(open app → *Pair device* → Bluetooth list like finding earphones → tap →
connected, no PIN → dashboard). It runs in the free **Expo Go** app on iPhone
or Android from any computer with Node.js. **Every device and reading in it is
simulated** – Expo Go cannot use Bluetooth, so it never talks to a real IQ.
Steps and screenshots: [mockups/expo-iq/README.md](mockups/expo-iq/README.md).

## Accounts, data and privacy

Everything cloud-related is optional and **off until configured and opted into**:

| Feature | Off by default | What is sent |
|---|---|---|
| Account backup | yes | Vehicles (no VIN) and reports, to the user's own rows (RLS) |
| Usage analytics | yes | Anonymous events: screens, connect success/fail, scanner model/protocol. Random install id; never the account |
| Anonymous fault data | yes | Fault codes + make/model/year from **real** scans only. No VIN, no ids, no demo data |

Set up the backend once (see [backend/supabase/README.md](backend/supabase/README.md)),
then build with:

```bash
flutter run -d <iphone-id> \
  --dart-define=SUPABASE_URL=https://<ref>.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=<publishable key> \
  --dart-define=AI_PROXY_URL=https://your-proxy.example.com
```

Without those defines the app is fully offline: the Account screen says
"Your data stays on this phone", Data & privacy says nothing is shared, and the
AI Mechanic tab is the built-in mechanic guide. In every build Data & privacy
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
subtitle, promotional text, description, keywords, categories, age rating,
URLs, App Review notes with the exact taps for the demo scanner, App Privacy
answers per build, export compliance, the 6.9-inch screenshot plan, the
iOS project review and a build-upload-submit checklist with an
**owner must do** list.

Honest status: the listing, privacy answers and iOS project settings are
ready to review, and the app passes `flutter analyze` and `flutter test`.
**Not done or not verified here:** connecting a real IQ (Milestone 1 – a
launch blocker for the current listing), an Xcode archive/upload, TestFlight
on a device, App Store Connect setup, the final screenshots, and the privacy
policy – a submission blocker: the page the app links to is the web store's
policy and does not describe the app (APP_STORE.md › *Privacy policy* lists
what it must cover).

## Run the checks

```bash
flutter analyze
flutter test                                   # unit, integration and widget tests
flutter test integration_test -d <device-id>   # on a phone or simulator
cd backend/ai_proxy && npm install && npm test # 16 tests
```

## Your first real-hardware test (Milestone 1)

Use a build with the developer tools – debug (`flutter run`), profile, or
any build with `--dart-define=DEV_TOOLS=true`: the *Milestone*, *Traffic*
and *Hardware* tabs used below are not in the App Store build.

1. Plug the IQ's OBD-II scanner into a car, ignition **on** (engine running
   is best), and **fully close Mini OBDII**.
2. In the app: *Connect My IQ* › *Search for scanners* › tap the IQ.
3. Then:
   * **If it connects:** open Account (the person icon, top right) ›
     *Scanner diagnostics* › *Milestone* › *Run milestone test*. Compare the
     RPM with the car's tachometer. Then *Hardware* › *Share hardware
     report* and send it to me.
   * **If it says "does not use a documented OBD-II Bluetooth profile":**
     that's the safety gate working. Nothing was sent to it. Go to the
     *Hardware* tab › *Share hardware report* and send it to me.
   * **If the IQ doesn't appear:** *Hardware* › *Scan all nearby devices*,
     then share the report. Also check whether the IQ shows up under iPhone
     *Settings › Wi-Fi* or *Settings › Bluetooth*.

## What I still need about the IQ

1. The supplier's answers to the questions at the end of
   [docs/HARDWARE_INVESTIGATION.md](docs/HARDWARE_INVESTIGATION.md)
   (Bluetooth UUIDs / device name, or Wi-Fi address; `ATI` text). They're
   written in English and Chinese.
2. Mini OBDII's connection setting for the IQ (Bluetooth 4.0 / Wi-Fi), as a
   screenshot.
3. The hardware report from step 3 above (or an nRF Connect screenshot of
   the IQ's services and characteristics).

Details and the full verification checklist:
[docs/HARDWARE_INVESTIGATION.md](docs/HARDWARE_INVESTIGATION.md).

## Safety guarantees in code

* Writes go only to documented ELM327 serial characteristics, and only after
  the device identifies as ELM327/STN.
* Read-only allow-list (`lib/obd/commands/command_policy.dart`): no clearing
  codes, actuator tests, coding, security access/immobiliser, or flashing.
* The IQ's jump-start, inflation, light and charging functions are never
  addressed.

## Licences of key dependencies

`universal_ble` (BSD-3), `provider` (MIT), `share_plus` / `path_provider`
(BSD-3), `http` / `intl` / `uuid` (BSD-3 / MIT), `@anthropic-ai/sdk` (MIT).
The BLE profile UUIDs are documented in SwiftOBD2 (MIT, © 2024 Kemo Konteh).
`flutter_blue_plus` was deliberately not used: its licence requires a paid
commercial licence for for-profit companies.
