# App Store submission package – My Garage Hero IQ 1.0

Everything needed to submit version 1.0 to the App Store (Australian market,
English (Australia)), written against the code in this repository. Items
marked **OWNER** need a decision, an account or a fact only the owner has.
Character counts were checked with a script; keep them under the limits if
you edit.

> **Read first – launch blockers.** The app has **not yet been connected to a
> real Boost N' Inflate IQ** (README, `docs/HARDWARE_INVESTIGATION.md`,
> Milestone 1 "not passed"). The listing below says the app works with the
> IQ over Bluetooth. Do not submit until a real IQ has connected and read
> live data and codes through the app, or change the listing so it does not
> claim the IQ works. App Review rejects apps whose main advertised hardware
> does not work (Guidelines 2.1, 2.3.1). See *Rejection risks* at the end.
>
> **Second blocker – the privacy policy.** The policy the app and the listing
> link to (`https://mygaragehero.com/policies/privacy-policy`) is the web
> store's policy. Checked on 27 Oct: it never mentions the app, Bluetooth,
> OBD, vehicles, VINs, Klaviyo or Supabase, and says nothing about deleting
> app data. Guideline 5.1.1(i) needs a policy that describes the app. Publish
> one (what it must say is under *Privacy policy* below), build with
> `--dart-define=PRIVACY_POLICY_URL=<its address>` (or change the default in
> `lib/core/config/app_config.dart`) and paste the same address into App Store
> Connect. The app cannot fix this on its own; in the meantime its Data &
> privacy screen summarises everything the app does with data, for the build
> it is.

## Which build this describes

The app has one optional service, the accounts backend, switched on at build
time with `--dart-define`. What you declare to Apple depends on whether you
include it. (There is no AI mechanic: it was removed on 16 Dec 2026, along
with its server. The Mechanic tab is the built-in, offline mechanic guide in
every build.)

| Build | `SUPABASE_URL` + `SUPABASE_PUBLISHABLE_KEY` | Privacy manifest | Account screen |
|---|---|---|---|
| **A – offline (recommended for 1.0)** | – | `tool/privacy_manifest.sh a` (the committed one) | "Your data stays on this phone" |
| B – with accounts | set | `tool/privacy_manifest.sh full` before archiving | Optional account, backup, deletion |

Build A has no features that depend on a server the owner has to run, sends
nothing about the person, and is the simplest to get through review. This
document assumes build A unless a section says otherwise.

## Listing

| Field | Text | Limit |
|---|---|---|
| App name | `My Garage Hero IQ` | 17 / 30 |
| Subtitle | `Check-engine codes, explained` | 29 / 30 |
| Primary category | Utilities | |
| Secondary category | Reference | |
| Primary language | English (Australia) | |
| Price | Free (no in-app purchases) | |

**OWNER:** confirm the name is free in App Store Connect (names are unique
across the store). Fallback: `Garage Hero IQ: Car Scanner` (27). The home-screen
label is `Garage Hero IQ` (`CFBundleDisplayName`); on some iPhones it may be
cut to "Garage Hero…". If that matters, shorten it (for example `Hero IQ`).

### Promotional text (155 / 170)

```
See what your car reports – live readings, fault codes and readiness – with plain-English answers worked out on your phone. Try the demo without a scanner.
```

### Keywords (97 / 100)

```
obd2,obd,scanner,car,diagnostic,engine light,fault,dtc,mechanic,readiness,battery,vehicle,ute,4wd
```

No competitor or trademarked product names, no words already in the name or
subtitle (Apple indexes those separately), no spaces after commas.

### Description (2,847 / 4,000) – build A

Every bullet matches a feature in the code. **Before submitting, check each
bullet against the final build** (other screens were still being finished
when this was written).

```
My Garage Hero IQ is the companion app for the Boost N' Inflate IQ. Plug the IQ's OBD-II scanner into your car's diagnostic port, connect over Bluetooth, and see what your car is reporting – explained in plain English.

LIVE DASHBOARD
• Engine speed and road speed on clear gauges, plus coolant temperature, battery voltage, engine load, throttle and many more readings your car supports
• Each reading shows what's typical, so you can see at a glance when something is outside the usual range
• Readings your car doesn't report are marked "Not supported by vehicle", and readings that stop updating are marked out of date – never guessed or filled in
• Calculated values, such as fuel use, are labelled as calculated and say how they're worked out

FAULT CODES, EXPLAINED
• Reads stored and pending fault codes, and whether the check-engine light is on
• Common codes come with their standard title; every code shows the system it relates to, how soon to get it looked at and what a workshop usually checks
• Shows the readings your car saved when a fault was stored (freeze frame), and how far it's been driven with the light on
• Read-only by design: the app never clears codes or changes anything in your car

MECHANIC GUIDE
Ask the built-in guide: What do my codes mean? What should I check first? Is it safe to keep driving? Could this be expensive? Is my car ready for an inspection? What do these readings mean? Answers are worked out on your phone from your scan and the app's built-in knowledge – no internet needed, nothing sent anywhere. It's general information, not a diagnosis, and it never makes up prices.

READINESS
See whether your car's emissions self-tests have finished – handy before an inspection, or when you're looking at a used car.

BATTERY & CHARGING TEST
A guided four-step check at the diagnostic port: resting voltage, the dip while starting, and charging at idle and under load, explained in plain English.

GARAGE AND REPORTS
Keep your vehicles in one place with their odometer, tyre pressures, service history and reminders, and create a diagnostic report to share with your mechanic.

TRY IT WITHOUT A SCANNER
The demo scanner lets you explore every screen with a simulated car. Demo data is always clearly labelled as simulated.

YOUR DATA STAYS ON YOUR PHONE
No account needed. Your garage, reports and VIN stay on your phone. The app has no ads and no tracking.

WHAT YOU NEED
• An iPhone with Bluetooth
• The Boost N' Inflate IQ, or another ELM327-compatible Bluetooth LE OBD-II scanner that uses a standard serial connection. Wi-Fi ELM327 scanners can also be added from the Connect screen.
• A car with an OBD-II port – most cars sold in Australia since the mid-2000s have one. Not every car reports every reading.

Please use the app only when you're parked. Never use your phone while driving. The app gives general information, not a mechanical diagnosis – have a qualified mechanic inspect your car before replacing parts, or if you're worried about safety.

SHOP
Browse the My Garage Hero range in the Shop tab. Purchases are made on mygaragehero.com in your browser; there are no in-app purchases.
```

Why the scanner wording is careful: the app talks to ELM327-compatible
scanners over Bluetooth LE only when they use one of three documented serial
layouts (`lib/transport/ble/ble_profiles.dart`: FFF0, FFE0, 18F0), and to
Wi-Fi ELM327 scanners over TCP (`lib/transport/wifi`). Bluetooth Classic
adapters cannot work on iPhone without Apple's MFi programme. Do not name
other brands of scanner.

**Build B (accounts) addition** (replace the "Your data stays on your phone" section):

```
YOUR DATA, YOUR CHOICE
Your garage, reports and VIN stay on your phone. An account is optional: with one you can back up your garage and reports, and you can delete the account and its backup in the app at any time. Anonymous usage data and fault-data sharing are off until you switch them on. No ads, no tracking.
```

### What's New in this version (228 characters)

App Store Connect does not show this field for a first version; use it as
the TestFlight "What to Test" note now, and adapt it for 1.0.1.

```
The first release of My Garage Hero IQ: live readings from your car, fault codes in plain English, a built-in mechanic guide that works offline, readiness checks, shareable reports and a demo scanner to try it all without a car.
```

### URLs and copyright

| Field | Value | |
|---|---|---|
| Support URL (required) | `https://mygaragehero.com/pages/contact` | The same page the app opens from Account › *Help & support* and from the Connect screen's *Can't connect?* tips (`AppConfig.supportUrl`; change it with `--dart-define=SUPPORT_URL=…`). On 27 Oct it redirected to `/pages/contact-us`. **OWNER:** confirm the address and that the page shows a real email address or form – Apple requires both an in-app contact route and real contact details (Guideline 1.5). |
| Marketing URL (optional) | `https://mygaragehero.com` | **OWNER:** or the IQ's product page once its address is confirmed. |
| Privacy policy URL (required) | **BLOCKER – OWNER.** Today: `https://mygaragehero.com/policies/privacy-policy` (the web store's policy, which does not describe the app) | Must be a policy that describes the app – see *Privacy policy* below. Use the identical address here and in the build (`--dart-define=PRIVACY_POLICY_URL=…`, read by `AppConfig.privacyPolicyUrl`), for example a page such as `https://mygaragehero.com/pages/garage-hero-iq-privacy`. |
| Copyright | `© 2026 My Garage Hero` | **OWNER:** use the legal entity name (e.g. "… Pty Ltd"). |

## Age rating

Answer **None / No** to every question in the current questionnaire
(App Store Connect › App Information › Age Rating). Expected result: **4+**.

| Question group | Answer | Why |
|---|---|---|
| Violence, sexual content, profanity, horror, alcohol/tobacco/drugs, mature themes | None | |
| Medical or treatment information; health or wellness topics | None | Vehicle information only |
| Gambling, simulated gambling, contests, loot boxes | None | |
| Unrestricted web access | No | Web links (shop, policies) open in Safari, outside the app |
| User-generated content shared with others; messaging or chat with other people | No | Nothing is published or shared between people |
| Advertising | No | |
| Parental controls / age assurance | No | |

Apple revised the questionnaire in 2025; if a question is worded
differently, answer by the reasons above.

## App Review information

**Sign-in required:** No. Leave the demo account fields empty.

**Contact:** **OWNER** – name, phone and email of the person App Review
should call.

**Notes** (paste; they match the current screens – re-check the button names
on the final build):

```
No account or hardware is needed to review this app. It includes a demo scanner with a simulated car, and every screen that shows demo data is labelled "Simulated data".

To try it:
1. Open the app. Tap to skip the short brand animation if you like.
2. Tap "Skip intro" (top right), then "Explore the app first".
3. On the Dashboard, tap "Try the demo IQ" and choose "Check-engine light on". (iOS may ask for Bluetooth access when the Connect screen opens – either answer is fine; the demo does not use Bluetooth.)
4. When it says "Demo scanner connected", tap "Done". The Dashboard now shows simulated live readings.
5. Faults tab: tap "Scan for codes" to read the simulated fault codes. Tap a code for details.
6. Mechanic tab: the built-in mechanic guide answers questions about the scan. Tap any question. Answers are worked out on the phone; nothing is sent anywhere.
7. Account (person icon, top right of the Dashboard) › Data & privacy shows that data stays on the phone, summarises everything the app does with data, and has Export my data (a JSON file through the share sheet).

Account › Help & support opens our contact page in Safari. Account › Scanner diagnostics is a read-only support screen: the scanner connection's status and a log of it, with personal details removed, which the person can choose to share through the share sheet. Nothing is sent automatically.

The real hardware is the Boost N' Inflate IQ (a jump starter and tyre inflator sold by My Garage Hero at mygaragehero.com) with a built-in OBD-II scanner. It plugs into the car's diagnostic port and connects to the app over Bluetooth Low Energy. The app also works with other ELM327-compatible Bluetooth LE scanners. The app only reads data: it cannot clear codes or change anything in the car, and it never controls the IQ's jump-start, inflator or light.

The Shop tab shows products from our website; purchases open in Safari on mygaragehero.com. There are no in-app purchases. If the website cannot be reached the first time the Shop opens, it shows the products that came with the app, labelled as such with a note that prices may have changed; buying then opens the product's page in Safari.
```

For **build B** add:

```
Accounts are optional. To test them, tap the person icon › Create account. Account deletion: person icon › Delete account (removes the account and its cloud backup).
```

**Attachment (recommended, OWNER):** a short screen recording on a real
iPhone showing the IQ connecting to a car and the Dashboard updating. Review
of hardware-dependent apps goes faster with one.

## App Privacy ("nutrition label")

Derived from `ios/Runner/PrivacyInfo.xcprivacy` and the code paths that send
data (`lib/cloud/*`, `lib/customer/*`, `lib/account/*`, `lib/ai/*`,
`lib/shop/*`). The app has no advertising SDK, no IDFA, and no tracking in
any build: answer **No** to "used for tracking" everywhere.

### Build A (no backend) – "Data Not Collected"

Nothing about the person or their car leaves the phone:

| Path | What happens | Collection? |
|---|---|---|
| Shop catalogue | GET `https://mygaragehero.com/products.json` (public feed, no identifiers). With no network on a first launch, the copy bundled in the app (`assets/shop/catalogue.json`) is shown instead | No – nothing about the person is sent |
| Shop, policies, "Shop My Garage Hero" and "Help & support" (Account), "Contact us" (Data & privacy, Connect tips) | Opened in Safari; the website's own policy applies | No (outside the app) |
| Analytics, fault-data sharing, backup, email sign-up | Not available: `OfflineCloudGateway` sends nothing | No |
| Mechanic guide | Worked out on the phone; no network | No |
| Diagnostic log | Kept in memory while the app runs. Personal details (VINs, device addresses) are taken out before anything is logged. Leaves the phone only if the person shares it from Account › Scanner diagnostics › Log (iOS share sheet, every build) | No – only ever an explicit share by the person |
| Export my data | A JSON file handed to the iOS share sheet (Data & privacy); where it goes is the person's choice | No |

Choose **"No, we do not collect data from this app."**

### Build B (accounts backend) – matches `ios/privacy/PrivacyInfo.full.xcprivacy`

| Apple category | Data | Linked | Tracking | Purposes | When |
|---|---|---|---|---|---|
| Contact Info › Email Address | Account email; marketing email if agreed | Yes | No | App Functionality; Developer's Advertising or Marketing | Account; email sign-up |
| Contact Info › Name | First and last name (optional profile) | Yes | No | Product Personalisation; Developer's Advertising or Marketing | Profile |
| Contact Info › Phone Number | Mobile, only with text-message consent | Yes | No | Developer's Advertising or Marketing | Profile |
| Location › Coarse Location | State and postcode typed into the profile | Yes | No | Product Personalisation; Developer's Advertising or Marketing | Profile |
| Purchases › Purchase History | Registered products (serial, date, order number) | Yes | No | App Functionality | Your products, only while signed in with backup on (otherwise they stay on the phone and the app says "saved on this phone", not "registered") |
| User Content › Other User Content | Vehicles and nicknames (backup), profile answers | Yes | No | App Functionality; Product Personalisation | Backup, profile |
| Identifiers › User ID | Account id | Yes | No | App Functionality | Account |
| Identifiers › Device ID | Random per-install id sent with analytics (not the IDFA or IDFV) | No | No | Analytics | Analytics switched on |
| Usage Data › Product Interaction | Screens used, connect success/failure, scanner model | No | No | Analytics | Analytics switched on |
| Diagnostics › Other Diagnostic Data | Error type (never its message) | No | No | Analytics | Analytics switched on |
| Other Data › Other Data Types | Scan reports, fault codes and readings (backup); anonymous fault data | Yes | No | App Functionality; Analytics | Backup, fault-data sharing |

Notes:
* Two manifests are kept in `ios/privacy/`: `PrivacyInfo.build-a.xcprivacy`
  (collects nothing; the one committed in `ios/Runner/`) and
  `PrivacyInfo.full.xcprivacy` (build B). Switch with
  `tool/privacy_manifest.sh a|full` before archiving; a test
  (`test/ios/privacy_manifest_test.dart`) keeps both declaring the same
  required-reason APIs. Build A's manifest, Xcode's privacy report and the
  "Data Not Collected" answer now agree.
* Vehicle scan data is declared as **Other Data Types**, not
  "Other Diagnostic Data": Apple's diagnostics categories are about the app,
  not the car.
* Required-reason APIs declared by the app: UserDefaults (CA92.1 – small
  settings kept by the sign-in library in build B; the sign-in session itself
  is in the iOS Keychain, this device only, once the security fixes land), file timestamps (C617.1 – the app checks its own
  files in its Documents folder). Plug-ins bring their own manifests: check
  Xcode › Product › Archive › Generate Privacy Report before uploading.

## Export compliance

`ITSAppUsesNonExemptEncryption` is **false** in `ios/Runner/Info.plist`: the
app only uses encryption built into iOS (HTTPS). App Store Connect will not
ask per build. If asked: "Does your app use encryption?" → only exempt
(standard HTTPS) → no documentation needed.

## iOS project review (done for this package)

| Item | State | Notes |
|---|---|---|
| Bundle id | `au.com.mygaragehero.iq` | All three configurations. RunnerTests: `.RunnerTests`. |
| Devices | iPhone only (`TARGETED_DEVICE_FAMILY = 1`), portrait | iPhone apps also run on iPad in compatibility mode and App Review sometimes tests there; the layout keeps a phone width (max 560 pt), so it works. |
| Minimum iOS | 15.0 | |
| Version / build | `pubspec.yaml` `1.0.0+1` → `CFBundleShortVersionString` / `CFBundleVersion` | `AppConfig.appVersion` is hard-coded `1.0.0` (shown in Account): keep it in step. |
| Signing | Automatic, team `W35D528NZV` | **OWNER:** confirm this is your team. |
| Bluetooth purpose string | Updated: names the IQ's OBD-II scanner "or another compatible Bluetooth scanner", reading live data and fault codes | iOS shows it the first time the Connect screen opens. |
| Local network purpose string | Updated: only when the person chooses a Wi-Fi OBD-II scanner | The Wi-Fi option is real (`lib/transport/wifi`). |
| Background modes | None | Correct: nothing runs in the background. |
| Export compliance | `ITSAppUsesNonExemptEncryption = false` | |
| App icon | 15 PNGs, every one listed in `Contents.json`, RGB with **no alpha channel** (checked: colour type 2, no `tRNS`), 1024 marketing icon present | **OWNER:** PHASE_STATUS asked for "official artwork" – confirm the current gold house-and-wrench mark is final. |
| Launch screen | `LaunchScreen.storyboard`: charcoal `#17191C` with the 96 pt gold mark centred; matches the in-app splash | |
| Privacy manifest | Registered in the Runner target; vehicle data reclassified (see above) | |

Nothing found in `ios/` that would cause a rejection on its own.

## Screenshots

Required: the **6.9-inch** set, **1320 × 2868** portrait (Apple scales it for
smaller iPhones). 6–8 shots. Take them on an iPhone 16/17 Pro Max simulator
(⌘S) or device with the demo scanner, so the real typeface (San Francisco)
is used. Simulated data shows a "Simulated data" banner: that is honest and
allowed – do not edit it out. Never mock up readings that the app did not
show.

Draft renders for layout checks (Roboto, not San Francisco) come from the
screenshot harness, e.g.
`flutter test test/screenshots/mechanic_account_shots_test.dart --dart-define=SCREENSHOTS=true`
(`build/screenshots/b5-*.png`). The harness can render 1320 × 2868 directly
with `tester.view.physicalSize = Size(1320, 2868)` and `devicePixelRatio = 3`.

| # | Screen and state (demo scenario) | Caption |
|---|---|---|
| 1 | Dashboard, live gauges at idle (Check-engine light on, 0 km/h), with the line under the dials – "Check live data only when parked, or let a passenger hold the phone." – in view. Tap *Got it* on the one-time *For your safety* card first (keep one shot with it for review if you like) | See what your car is telling you |
| 2 | Faults after a scan (Check-engine light on) | Fault codes in plain English |
| 3 | Fault detail for P0301 | Know how soon to act |
| 4 | Mechanic tab, the built-in guide with the scan summary | Answers from your own scan |
| 5 | Guide: "Is it safe to keep driving?" opened | Is it safe to keep driving? |
| 6 | Guide: "Is my car ready for an inspection?" (Codes recently cleared) | Ready for an inspection? |
| 7 | Report screen or Garage | Reports for your mechanic |
| 8 | Account › Data & privacy | Your data stays on your phone |

Keep captions short, calm and true; never "AI" (the app has none).

### Ready-made set (27 Oct 2026)

`docs/app-store-screenshots/` holds a 6.9-inch set (RGB PNGs with no alpha channel, 1320 × 2868, iPhone 17
Pro Max simulator, San Francisco type, demo scanner – each shows the honest
"Simulated data" strip). Suggested captions:

| File | Caption |
|---|---|
| 01-dashboard.png (Turbo-diesel ute) – **retake before upload (OWNER):** it shows the car at 106 km/h, which contradicts the driving-safety position above (guideline 1.4). Retake parked at 0 km/h, e.g. `{"screen":"dashboard","scenario":"checkEngine"}` | See what your car is telling you |
| 02-reading-detail.png (boost, live chart) – caught mid-cycle: the headline (53) is newer than the session stats (Highest 51), which only count finished polling cycles. Not a bug, but a retake looks tidier | Every reading, explained |
| 03-used-car-check.png (Codes recently cleared) | Spot codes that were just cleared |
| 04-fault-detail.png (P0301) | Fault codes in plain English |
| 05-mechanic-guide.png | Answers from your own scan |
| 06-battery-test.png | Test your battery and charging |
| 07-report.png | Reports for your mechanic |

To regenerate: build with `flutter build ios --simulator --debug
--dart-define=PREVIEW=true`, install it on an iPhone 17 Pro Max simulator,
and before each launch write `Documents/preview.json` in the app's container
(`xcrun simctl get_app_container <udid> au.com.mygaragehero.iq data`), e.g.
`{"screen":"metric","scenario":"turboDiesel","metric":"boost_pressure"}`.
Screens: dashboard, faults, fault, ai, shop, garage, report, account, connect,
battery, metric, vehicle, disconnected. A Garage shot is worth adding once a
car has real service history in it.

## Privacy policy (OWNER – submission blocker)

**Status on 27 Oct 2026: not done.** The address the app opens and the
listing names (`https://mygaragehero.com/policies/privacy-policy`) is the web
store's policy and does not describe the app. Apple checks that the policy
describes the app and matches the App Privacy answers (Guideline 5.1.1(i)).
The app cannot change the website, so this needs the owner (and, ideally, a
legal review against the Australian Privacy Principles):

1. Publish an app privacy page, or an app section of the store's policy with
   its own anchor – for example `https://mygaragehero.com/pages/garage-hero-iq-privacy`.
2. Build with `--dart-define=PRIVACY_POLICY_URL=<that address>` (or change
   the default in `lib/core/config/app_config.dart`).
3. Paste the identical address into App Store Connect (*Privacy policy URL*).

What the published policy must say, by build (each point is what the code
does today; the app's Data & privacy screen says the same in short):

**Every build (A and B)**
* Who we are and how to contact us (legal entity, an email address or the
  contact page).
* **Kept on the phone:** vehicles (make, model, year, engine, nickname, VIN
  if entered or read from the car), odometer and tyre details, service
  history and reminders, battery test results, saved diagnostic reports
  (readings, fault codes, freeze frame, readiness), and the profile (name,
  email, mobile, state and postcode, answers to the profile questions,
  products added with serial number, purchase date, where bought and order
  number, communication choices). In build A none of it is collected; build
  B sends only what is listed below for it, and only when the person
  asks or switches it on.
* **The scanner:** the app connects to the person's OBD-II scanner over
  Bluetooth, or Wi-Fi if they choose one (iOS asks for local network access
  only then). It only reads from the car; it never clears codes or changes
  anything.
* **The Shop:** product details and prices are loaded from mygaragehero.com
  (no personal information is sent); purchases happen on the website in the
  browser, under the website's policy; the app never handles payment.
* **Diagnostic log:** kept in memory while the app runs, with VINs and device
  addresses removed; it leaves the phone only if the person shares it from
  Account › Scanner diagnostics.
* **No advertising, no tracking, no data sold.**
* **Export:** Account › Data & privacy › *Export my data* (a JSON file
  through the iOS share sheet).
* **Deletion:** delete vehicles, reports, battery results and the profile in
  the app at any time (removing a vehicle removes its service history and
  battery tests); deleting the app removes everything on the phone.

**Build B – accounts and the backend** (only with `SUPABASE_URL`)
* **Account (optional):** email address and password (held by the sign-in
  service, Supabase); the account's email and text-message choices, each
  with its time and wording version.
* **Backup (off until switched on):** garage (never VINs), reports, profile
  and products, kept in the person's own account.
* **Emails and texts – Klaviyo** (only with consent): email address and first
  name; the mobile number only with text-message consent; with
  "personalised offers" and backup on, also state, postcode, products and
  answers. Guest email sign-ups go to Klaviyo with double opt-in.
  Unsubscribe from any email, reply STOP to a text, or change the choice in
  the app.
* **Anonymous usage analytics (off until switched on):** a random per-install
  ID (never the account), screens used, whether scanners connect, scanner
  model and protocol, and error types.
* **Anonymous fault data (off until switched on):** fault codes with make,
  model and year from real scans only – no VIN, no IDs, nothing from the demo
  scanner.
* **Retention** for each of the above (the owner decides – for example
  account data until the account is deleted).
* **Deletion:** Account › *Delete account* deletes the account and
  everything backed up to it, withdraws marketing consent and erases the
  Klaviyo profile. *Stop all sharing* turns everything off and resets the
  anonymous ID; data already contributed anonymously cannot be traced back,
  so it cannot be removed.
* **Where data is stored:** say which countries the backend and Klaviyo
  store data in (Australian Privacy Principle 8).

## Build, upload and submit – checklist

1. **Hardware (blocker):** run Milestone 1 with a real IQ in a car
   (README › "Your first real-hardware test"). It must pass before
   submitting with the current listing.
2. **Apple Developer Program (OWNER):** membership active; the bundle id
   `au.com.mygaragehero.iq` registered (Xcode automatic signing can do it).
3. **App Store Connect (OWNER):** My Apps › + › New App – platform iOS, name,
   primary language English (Australia), bundle id, SKU (e.g.
   `MGH-IQ-IOS-001`), full access.
4. **Versions:** `pubspec.yaml` `version: 1.0.0+1` and
   `AppConfig.appVersion = '1.0.0'`. Each upload needs a new build number
   (`--build-number`).
5. **Archive and upload** on a Mac with **Xcode 26 or later and the iOS 26
   SDK**: since 28 April 2026 App Store Connect rejects uploads built with
   anything older. The project is ready for it (UIScene lifecycle, Swift
   Package Manager, no deprecated plist keys). The repo is tested on Flutter
   3.47.7 and 3.50.3 (`flutter test` passes on both); not run in this
   repository's checks. First refresh the Shop's built-in catalogue, which is shown only
   when the store cannot be reached on a first launch:
   `curl -fsS 'https://mygaragehero.com/products.json?limit=250' -o assets/shop/catalogue.json`
   (check it parses and lists the products; then run `flutter test test/shop`).
   ```bash
   flutter clean && flutter pub get
   flutter build ipa --release --build-name 1.0.0 --build-number 1 \
     --dart-define=PRIVACY_POLICY_URL=https://…   # the app's own policy (blocker)
   # build B: add the SUPABASE_* defines and run tool/privacy_manifest.sh full first
   open build/ios/archive/Runner.xcarchive   # Organizer › Distribute App › App Store Connect › Upload
   ```
   Or upload `build/ios/ipa/*.ipa` with Apple's Transporter app. Before
   uploading: Organizer › Generate Privacy Report.
   The App Store archive is built **without** `DEV_TOOLS`. Internal
   TestFlight hardware-capture builds that need the Milestone, Traffic and
   Hardware tools add `--dart-define=DEV_TOOLS=true` and are never submitted
   for review.
6. **TestFlight:** install on at least one real iPhone (iOS 15 if possible
   and a current one). Walk the review notes above, connect a real IQ, scan a
   real car, try Bluetooth off / permission denied, 200 % text, VoiceOver on
   the main tabs, and an iPad in iPhone mode.
7. **Listing:** paste the name, subtitle, promotional text, keywords and
   description; categories; age rating; URLs; copyright; screenshots.
8. **App Privacy:** answer for the build you uploaded (build A: Data Not
   Collected). **Blocker:** the privacy policy URL must point at a published
   policy that describes the app (see *Privacy policy*), the same address the
   build was made with (`PRIVACY_POLICY_URL`).
9. **Pricing and availability:** Free; Australia (add other countries only if
   the copy and support suit them). Untick "Make this app available on Mac"
   unless it has been tested on an Apple silicon Mac.
10. **App Review information:** contact, notes, optional video. Sign-in not
    required.
11. **Submit for review**, choose manual or automatic release.

### Owner must do

- [ ] Get Milestone 1 passing on a real IQ – or remove the IQ/Bluetooth claims
      from the listing.
- [ ] Decide the build (A recommended). For B: deploy the Supabase backend
      and run `tool/privacy_manifest.sh full` before archiving.
- [ ] Confirm the app name is available; decide the home-screen name.
- [ ] Confirm the signing team, register the bundle id, create the App Store
      Connect record.
- [ ] Support URL with contact details – confirm `https://mygaragehero.com/pages/contact`
      (the app's *Help & support* opens it) shows a real email address or
      form; marketing URL; copyright holder.
- [ ] **Blocker:** publish a privacy policy that describes the app (see
      *Privacy policy* for exactly what it must say), build with
      `PRIVACY_POLICY_URL` set to it and use the same address in App Store
      Connect.
- [ ] Refresh `assets/shop/catalogue.json` from the live store before each
      release.
- [ ] Confirm the app icon is the final artwork.
- [ ] Take the 6.9-inch screenshots on a simulator or device.
- [ ] App Review contact details; optional video with a real IQ.
- [ ] Legal review of the mechanic guide wording (Australian Consumer Law) –
      already on the PHASE_STATUS list.

## Rejection risks found (and what was done)

| Risk | Guideline | Status |
|---|---|---|
| IQ never connected to the app | 2.1, 2.3.1 | **Open – owner (launch blocker).** |
| AI tab said "AI mechanic coming soon" with a disabled box | 2.1 / 2.2 | Fixed: the tab is a working built-in mechanic guide when no AI is configured; no placeholder text. |
| Account screen said "Accounts and cloud backup are coming soon" | 2.1 | Fixed: "Your data stays on this phone", with how to keep a copy and remove data. |
| Data & privacy described analytics switches and the AI in a build without them | 5.1.1 | Fixed: the text now matches what the build can send. |
| The tab was labelled "AI Mechanic" in build A, where it is a built-in guide | 2.3.1 (accuracy) | Fixed: without `AI_PROXY_URL` the tab is *Mechanic* (book icon) and the page *Mechanic guide*. |
| Customer profile said "Accounts are coming soon" in the communication choices (no backend) | 2.1 | Fixed: without accounts the email and text choices are not offered ("Email and text updates are not offered in this version of the app."). |
| Fault detail button "Ask the AI Mechanic about P0301" in build A | 2.3.1 | Fixed: in build A it reads "Ask the mechanic guide about P0301" and opens the guide's answer for that code. |
| AI mechanic sending scan data to a third-party AI | 5.1.2(i), 2.5.19 | Removed (16 Dec 2026): the AI mechanic, its `AI_PROXY_URL` switch and its server are gone, so no dormant feature is left in the binary. The built-in guide is offline. |
| Account deletion (build B) | 5.1.1(v) | Handled in the app (Account › Delete account). |
| Using the phone while driving | 1.4 | The first time live data starts, a one-time *For your safety* card above the dials says "Live data is for when you’re parked, or for a passenger to watch. Never use your phone while driving." and is remembered once the person taps *Got it*. A standing line under the dials says "Check live data only when parked, or let a passenger hold the phone." The trip card says "It adds up by itself – no need to watch it while you drive." The listing keeps "Please use the app only when you're parked", the store screenshots show the car idling, and the review notes state the app is read-only. |
| Privacy policy is the web store's and does not describe the app | 5.1.1(i) | **Open – owner (launch blocker).** What it must cover is under *Privacy policy*. Meanwhile the in-app Data & privacy screen is a complete, per-build summary of what the app does with data, with the policy link and a *Contact us* link. |
| "Register your IQ … so support is quick" and "Thanks, you are registered" while nothing left the phone | 2.3.1, 5.1.1 (and Australian Consumer Law) | Fixed: unless the person is signed in with backup on, the nudge, the connect moment, the form and the profile say "Save your IQ's details", "Add a product", "Save product" and "Saved on this phone". "Register" is used only when the details reach the account. |
| No way to contact the company from the app | 1.5 | Fixed: Account › *Help & support* and *Still stuck? Contact us* at the end of the Connect screen's tips open the Support URL; Data & privacy links to it too. |
| Shop tab empty with an error on a first launch when the store rate-limits or is offline | 2.1 | Fixed: the bundled catalogue is shown, labelled "Prices may have changed"; opening the Shop again retries (respecting the 2-minute rate-limit pause), and the live catalogue replaces it. |
| Diagnostics reachable in release through a hidden long-press while this document said "debug builds" | 2.3.1 (accuracy) | Fixed: Account keeps one visible row, *Scanner diagnostics*, in every build, described in the review notes and App Privacy table above. The Dashboard logo's long-press exists only in builds with the developer tools (debug, profile or `DEV_TOOLS=true`), never the App Store archive. |
| Hidden gestures or features in the App Store build | 2.3.1 | None: the App Store archive has no hidden gestures, and the scanner diagnostics are an open row in Account. The Milestone, Traffic and Hardware tools exist only in internal builds (see *Archive and upload*). |
| "Each code comes with its standard title" (only about 200 common codes have one) | 2.3.1 | Fixed in the description: "Common codes come with their standard title". |
| A Wi-Fi scanner failure never mentioned iOS Local Network access | 2.1 | Fixed: on iPhone the error and the Wi-Fi sheet say where to allow it (Settings › Privacy & Security › Local Network). |
| Hidden, dormant or undocumented features (new guideline 2.5.19, Oct 2026) | 2.5.19, 2.3.1 | Checked 16 Dec 2026: the preview harness (`PREVIEW`) and developer tools (`DEV_TOOLS`, debug/profile) are compile-time switches that are off in the App Store archive; no remote config or feature flags. The AI mechanic and its `AI_PROXY_URL` switch were removed rather than left switched off. |
| Connect screen said "Bluetooth isn't available on this device" if the iOS Bluetooth prompt stayed open more than 10 s on first launch | 2.1 | Fixed 16 Dec 2026: a state query that times out is "unknown", never "unsupported", and the screen follows the radio's later states (also clears "Bluetooth is turned off" once it is switched on). |
| Bluetooth messages pointed to "Settings › My Garage Hero IQ", a name iOS does not list | 2.1 | Fixed: "Settings › Garage Hero IQ" (the display name). |
| Offline Shop showed blank white photo tiles | 2.1, 4.0 | Fixed: the brand mark and "Photo shows when you're online". |
| Privacy manifest declared eleven data types while App Store Connect says "Data Not Collected" (build A) | 5.1.1 | Fixed: the committed manifest is build A's; build B's is switched in with `tool/privacy_manifest.sh full`. |
| Sign-in and account deletion could spin for a minute or more on a bad network (build B) | 2.1 | Fixed: 20-second limit with a plain message. |
| Upload rejected if built with an old Xcode | Upload requirement | Since 28 Apr 2026 uploads need Xcode 26 / iOS 26 SDK; stated in *Archive and upload*. |
| Store screenshots carried an alpha channel | Upload | Fixed: flattened to RGB on 16 Dec 2026. |
