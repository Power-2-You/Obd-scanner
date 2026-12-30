# App Store submission package: OBD2 Scanner 1.0

Everything needed to submit version 1.0 to the App Store (Australian market,
English (Australia)), written against the code in this repository. Items
marked **OWNER** need a decision, an account or a fact only the owner has.

> **Read first: three blockers.**
>
> 1. **No real scanner has been tried yet.** The app has never been connected
>    to a real OBD2 scanner or a real car, and **clearing codes has never been
>    tried on a real car**. Do not submit until one scanner has connected, read
>    live data and codes, and cleared a code through the app. App Review
>    rejects apps whose main function does not work (Guidelines 2.1, 2.3.1).
> 2. **Reviewers can't try the app without a scanner.** There is no demo mode.
>    Apple asks for "a demo video or the hardware" when a feature needs
>    specific hardware, so one of those has to go with the submission. See
>    *App Review information*.
> 3. **The privacy policy.** The policy the app and the listing link to
>    (`https://mygaragehero.com/policies/privacy-policy`) is the web store's.
>    Checked on 27 Oct: it never mentions the app, Bluetooth, OBD, vehicles,
>    VINs, Klaviyo or Supabase, or deleting app data. Guideline 5.1.1(i) needs
>    a policy that describes the app. What it must say is under *Privacy
>    policy*; build with `--dart-define=PRIVACY_POLICY_URL=<its address>` and
>    paste the same address into App Store Connect.

## Which build this describes

The app has one optional service, the accounts backend, switched on at build
time with `--dart-define`. What you declare to Apple depends on whether you
include it. (There is no AI in the app: it was removed on 16 Dec 2026 with its
server. *Diagnose* is a built-in, offline guide in every build.)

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
| App name | `OBD2 Scanner: Read Codes` | 24 / 30 |
| Subtitle | `Check & clear engine codes` | 26 / 30 |
| Primary category | Utilities | |
| Secondary category | Reference | |
| Primary language | English (Australia) | |
| Price | Free (no in-app purchases) | |

**OWNER, your choice of name.** On the phone the app is called **OBD2
Scanner** (`CFBundleDisplayName`). App Store names are unique, and "OBD2
Scanner" on its own is probably taken or too generic to be accepted. The
suggestion above keeps the plain words people search for. Alternatives:
`OBD2 Scanner & Code Reader` (26), `OBD2 Scanner: My Garage Hero` (28). You
only find out what is free when you create the app in App Store Connect.

### Promotional text (129 / 170)

```
Connect your OBD2 scanner, read your car's fault codes in plain English, see what to check first, and clear them once it's fixed.
```

### Keywords (92 / 100)

```
obd,obdii,car,diagnostic,fault,dtc,check engine light,reader,mechanic,live data,battery,auto
```

No competitor or trademarked product names. Apple indexes the name and
subtitle separately, so most of their words aren't repeated here.

### Description, build A

Every bullet matches a feature in the code. **Before submitting, check each
bullet against the final build.**

```
Connect your OBD2 scanner and find out what your car is telling you.

Plug a Bluetooth OBD2 scanner into the port under your dash, connect it to the app and scan. You'll see each fault code in plain English, what to check first and, once the fault is fixed, you can clear the code and turn off the check-engine light.

READ CODES
• Stored, pending and permanent fault codes, and whether the check-engine light is on
• Common codes come with their standard title; every code shows the system it relates to and how soon to get it looked at
• The readings your car saved when the fault happened (freeze frame)
• If your car doesn't answer, the app says so. It never calls that an all-clear

DIAGNOSE
What do my codes mean? What should I check first? Is it safe to keep driving? Answers are worked out on your phone from your own scan, with no internet needed. It's general information, not a mechanical diagnosis.

CLEAR CODES
• See exactly what will be cleared, and what else resets, before you confirm
• Save a report first if you want a record
• The app scans again afterwards to show what's left
Clearing a code doesn't repair the fault. If it isn't fixed, the code comes back. Permanent codes stay until your car's own self-tests pass, and no scanner can remove them.

LIVE DATA
• Engine speed, road speed, coolant temperature, battery voltage, fuel trims and the other readings your car supports
• Each reading shows what's typical and a chart over time
• Readings your car doesn't report are marked, never guessed

ALSO INSIDE
• Battery and charging test in four guided steps
• Emissions readiness, handy before an inspection
• Used-car check that looks for signs of recently cleared codes
• A garage for your vehicles with service history and reminders
• Diagnostic reports to share with your mechanic

PRIVATE
No account needed. Your vehicles, reports and VIN stay on your phone. No ads and no tracking.

WHAT YOU NEED
• An ELM327-compatible OBD2 scanner that uses Bluetooth LE with a standard serial connection, or Wi-Fi. Scanners that only use classic Bluetooth don't work with iPhone apps.
• A car with an OBD2 port. Most cars sold in Australia since the mid-2000s have one. Not every car reports every reading.

Use the app only when you're parked. Never use your phone while driving. Have a qualified mechanic inspect your car before replacing parts, or if you're worried about safety.

Made by My Garage Hero.
```

Why the scanner wording is careful: the app talks to ELM327-compatible
scanners over Bluetooth LE only when they use one of three documented serial
layouts (`lib/transport/ble/ble_profiles.dart`: FFF0, FFE0, 18F0), and to
Wi-Fi ELM327 scanners over TCP (`lib/transport/wifi`). Bluetooth Classic
adapters cannot work on iPhone without Apple's MFi programme. Do not name
other brands of scanner.

**Build B (accounts)**: replace the PRIVATE section with:

```
YOUR DATA, YOUR CHOICE
Your garage, reports and VIN stay on your phone. An account is optional: with one you can back up your garage and reports, and you can delete the account and its backup in the app at any time. Anonymous usage data and fault-data sharing are off until you switch them on. No ads, no tracking.
```

### What's New in this version

App Store Connect does not show this field for a first version; use it as the
TestFlight "What to Test" note.

```
First release: connect your OBD2 scanner, read fault codes in plain English, see what to check first, clear codes and watch live data. Please tell us which scanner and which car you used.
```

### URLs and copyright

| Field | Value | |
|---|---|---|
| Support URL (required) | `https://mygaragehero.com/pages/contact` | The same page the app opens from Account › *Help & support* and from the Connect screen's *Can't connect?* tips (`AppConfig.supportUrl`; change it with `--dart-define=SUPPORT_URL=…`). On 27 Oct it redirected to `/pages/contact-us`. **OWNER:** confirm the address and that the page shows a real email address or form – Apple requires both an in-app contact route and real contact details (Guideline 1.5). |
| Marketing URL (optional) | `https://mygaragehero.com` | **OWNER:** or a page about the app. |
| Privacy policy URL (required) | **BLOCKER – OWNER.** Today: `https://mygaragehero.com/policies/privacy-policy` (the web store's policy, which does not describe the app) | Must be a policy that describes the app – see *Privacy policy* below. Use the identical address here and in the build (`--dart-define=PRIVACY_POLICY_URL=…`, read by `AppConfig.privacyPolicyUrl`), for example a page such as `https://mygaragehero.com/pages/obd2-scanner-privacy`. |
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

**Contact:** **OWNER**: name, phone and email of the person App Review
should call.

### Reviewers have no demo: supply a video or the hardware (OWNER, blocker)

The app has no demo mode. Without an OBD2 scanner plugged into a car, a
reviewer can only reach the Connect screen, the empty states, Garage and
Account. What Apple says (checked Dec 2026):

* App Review Guidelines, *Before You Submit*: "Provide App Review with full
  access to your app", including "any other hardware or resources that might be
  needed to review your app".
* [App Review page](https://developer.apple.com/distribute/app-review),
  *Incomplete information*: "If features require an environment that is hard to
  replicate or require specific hardware, be prepared to provide a demo video
  or the hardware."
* [Guideline 2.1(a)](https://developer.apple.com/app-store/review/guidelines/):
  submissions should be final, complete and tested on-device.

(2.1(a) also describes a built-in demo mode. That is a substitute for a demo
*account*, needs Apple's approval first, and doesn't apply: the app needs no
account.)

So, before submitting:

- [ ] Record **one continuous video on a real iPhone with a real scanner in a
      real car**, showing the phone and the plugged-in scanner in the same
      shot: open the app, allow Bluetooth, connect, scan, open a code, open
      *Diagnose*, watch live data change as the engine is revved (parked), then
      engine off and ignition on, clear a code, and the scan that follows.
- [ ] Don't edit, mock up or speed up what the app shows.
- [ ] Attach it under App Review Information › Attachment, or put an unlisted
      link in the notes that opens without signing in.
- [ ] Say in the notes that you can send a scanner if they want one, and have
      one ready to post.

**Notes** (paste, fill in the brackets, and re-check button names on the final
build):

```
This app needs a physical OBD2 scanner plugged into a car's diagnostic port. There is no demo mode, so we have supplied a video of the complete flow on a real iPhone, scanner and car: [LINK OR "see attachment"]. We can also send a scanner: [CONTACT].

Scanner used in the video: [MAKE AND MODEL]. Car: [MAKE, MODEL, YEAR]. The app works with ELM327-compatible OBD2 scanners over Bluetooth Low Energy, or Wi-Fi.

No account or sign-in is needed.

With a scanner:
1. Plug it into the car's OBD2 port and turn the ignition on.
2. Scan tab: tap "Connect scanner", allow Bluetooth and choose the scanner.
3. Tap "Scan for codes". The Codes tab lists what the car reports. Tap a code for details.
4. Scan tab > Diagnose: a built-in guide answers questions about the scan. It works on the phone and sends nothing.
5. Live data tab: readings from the car. For use when parked.
6. Scan tab > Clear codes: lists what will be cleared and asks for confirmation. It needs the engine off and the ignition on.

Clearing codes uses the standard OBD2 request (service 04), the same as any handheld code reader. It only runs when the person asks and confirms, and it is the only thing the app changes in a car. The app cannot reprogram, code or control anything.

Without a scanner you can still open: the Connect screen, Garage (add a vehicle, service history, reminders) and Account (person icon, top right), which has Data & privacy, Help & support, and the Connection log, a connection status page and a log with personal details removed that the person can choose to share.

There are no in-app purchases. "Shop My Garage Hero" in Account opens our website in Safari.
```

For **build B** add:

```
Accounts are optional. To test them, tap the person icon > Create account. Account deletion: person icon > Delete account (removes the account and its cloud backup).
```

## App Privacy ("nutrition label")

Derived from `ios/Runner/PrivacyInfo.xcprivacy` and the code paths that send
data (`lib/cloud/*`, `lib/customer/*`, `lib/account/*`,
`lib/shop/*`). The app has no advertising SDK, no IDFA, and no tracking in
any build: answer **No** to "used for tracking" everywhere.

### Build A (no backend) – "Data Not Collected"

Nothing about the person or their car leaves the phone:

| Path | What happens | Collection? |
|---|---|---|
| Shop catalogue | GET `https://mygaragehero.com/products.json` (public feed, no identifiers). With no network, the copy bundled in the app (`assets/shop/catalogue.json`) is used instead | No – nothing about the person is sent |
| Shop, policies, "Shop My Garage Hero" and "Help & support" (Account), "Contact us" (Data & privacy, Connect tips) | Opened in Safari; the website's own policy applies | No (outside the app) |
| Analytics, fault-data sharing, backup, email sign-up | Not available: `OfflineCloudGateway` sends nothing | No |
| Diagnose (the offline guide) | Worked out on the phone; no network | No |
| Diagnostic log | Kept in memory while the app runs. Personal details (VINs, device addresses) are taken out before anything is logged. Leaves the phone only if the person shares it from Account › Connection log (iOS share sheet, every build) | No – only ever an explicit share by the person |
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
| Bundle id | `au.com.mygaragehero.garageheroiq` | All three configurations. RunnerTests: `.RunnerTests`. |
| Devices | iPhone only (`TARGETED_DEVICE_FAMILY = 1`), portrait | iPhone apps also run on iPad in compatibility mode and App Review sometimes tests there; the layout keeps a phone width (max 560 pt), so it works. |
| Minimum iOS | 15.0 | |
| Version / build | `pubspec.yaml` `1.0.0+2` → `CFBundleShortVersionString` / `CFBundleVersion` | `AppConfig.appVersion` is hard-coded `1.0.0` (shown in Account): keep it in step. |
| Signing | Automatic, team `XU6H68K5H4` (My Garage Hero Pty Ltd) | The team the app is registered under in App Store Connect. |
| Bluetooth purpose string | Names your OBD2 scanner: reads live data and fault codes, and clears codes when you ask | iOS shows it the first time the Connect screen opens. |
| Local network purpose string | Only when the person chooses a Wi-Fi OBD2 scanner | The Wi-Fi option is real (`lib/transport/wifi`). |
| Background modes | None | Correct: nothing runs in the background. |
| Export compliance | `ITSAppUsesNonExemptEncryption = false` | |
| App icon | 15 PNGs, every one listed in `Contents.json`, RGB with **no alpha channel**, square corners, 1024 marketing icon present. Drawn by `tool/make_app_icon.py` | The car's OBD2 socket with gold pins. **OWNER:** confirm it is final. |
| Launch screen | `LaunchScreen.storyboard`: page grey `#F1F3F5` with the 96 pt socket centred | Runs straight into the light app. |
| Status bar | `UIStatusBarStyleDefault` (dark text) | The app is light only. |
| Privacy manifest | Registered in the Runner target; vehicle data reclassified (see above) | |

Nothing found in `ios/` that would cause a rejection on its own.

## Screenshots

> **The set in `docs/app-store-screenshots/` is out of date. Do not upload
> it.** It shows the old dark design, the old name and simulated cars. It is
> kept only until it is replaced.

Required: the **6.9-inch** set, **1320 × 2868** portrait (Apple scales it for
smaller iPhones), RGB with no alpha channel. **OWNER:** take them on a real
iPhone connected to a real car: the app has no sample data to photograph. The
video session above is the time to do it. Stay parked, and never mock up
readings the app did not show.

| # | Screen | Caption |
|---|---|---|
| 1 | Scan, connected, codes found | Connect your OBD2 scanner |
| 2 | Codes after a scan | Read fault codes in plain English |
| 3 | A code's page | Know what it means |
| 4 | Diagnose | See what to check first |
| 5 | Clear codes, listing what will go | Clear codes when it's fixed |
| 6 | Live data, engine idling, parked | Live data from your car |
| 7 | Battery test result | Test your battery |
| 8 | Diagnostic report | Send a report to your mechanic |

Keep captions short and true; never "AI" (the app has none).

## Privacy policy (OWNER – submission blocker)

**Status on 27 Oct 2026: not done.** The address the app opens and the
listing names (`https://mygaragehero.com/policies/privacy-policy`) is the web
store's policy and does not describe the app. Apple checks that the policy
describes the app and matches the App Privacy answers (Guideline 5.1.1(i)).
The app cannot change the website, so this needs the owner (and, ideally, a
legal review against the Australian Privacy Principles):

1. Publish an app privacy page, or an app section of the store's policy with
   its own anchor – for example `https://mygaragehero.com/pages/obd2-scanner-privacy`.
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
  only then). It reads from the car. The one thing it changes is clearing fault
  codes, only when the person asks and confirms.
* **The Shop:** product details and prices are loaded from mygaragehero.com
  (no personal information is sent); purchases happen on the website in the
  browser, under the website's policy; the app never handles payment.
* **Diagnostic log:** kept in memory while the app runs, with VINs and device
  addresses removed; it leaves the phone only if the person shares it from
  Account › Connection log.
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
  model and year – no VIN, no IDs.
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

1. **Hardware (blocker):** do the first real-car test (README › *Your first
   real-car test*), including clearing a code. It must pass before submitting.
2. **Apple Developer Program (OWNER):** membership active; the bundle id
   `au.com.mygaragehero.garageheroiq` registered (Xcode automatic signing can do it).
3. **App Store Connect (OWNER):** My Apps › + › New App – platform iOS, name,
   primary language English (Australia), bundle id, SKU (e.g.
   `OBD2-SCANNER-IOS-001`), full access.
4. **Versions:** `pubspec.yaml` `version: 1.0.0+2` and
   `AppConfig.appVersion = '1.0.0'`. Each upload needs a new build number
   (`--build-number`).
5. **Archive and upload** on a Mac with **Xcode 26 or later and the iOS 26
   SDK**: since 28 April 2026 App Store Connect rejects uploads built with
   anything older. The project is ready for it (UIScene lifecycle, Swift
   Package Manager, no deprecated plist keys). The repo is tested on Flutter
   3.47.7 and 3.50.3 (`flutter test` passes on both); not run in this
   repository's checks. First refresh the bundled product catalogue, which is used only
   when the store cannot be reached:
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
6. **TestFlight:** install on at least one real iPhone (iOS 15 if possible
   and a current one). Walk the review notes above with a real scanner and car, try Bluetooth off / permission denied, 200 % text, VoiceOver on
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
10. **App Review information:** contact, notes and the video (or hardware).
    Sign-in not required.
11. **Submit for review**, choose manual or automatic release.

### Owner must do

- [ ] **Blocker:** connect a real scanner to a real car, read codes and live
      data, and clear a code.
- [ ] **Blocker:** record the App Review video, or arrange to send a scanner.
- [ ] Decide the build (A recommended). For B: deploy the Supabase backend
      and run `tool/privacy_manifest.sh full` before archiving.
- [ ] Choose the App Store name and check it is free.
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
- [ ] Take the 6.9-inch screenshots on a real iPhone and car.
- [ ] App Review contact details.
- [ ] Legal review of the *Diagnose* and *Clear codes* wording (Australian Consumer Law) –
      already on the PHASE_STATUS list.

## Rejection risks

| Risk | Guideline | Status |
|---|---|---|
| The app has never connected to a real scanner or cleared a real car's codes | 2.1, 2.3.1 | **Open: owner (blocker).** |
| Reviewers can't use the main feature: it needs hardware and there is no demo | 2.1, *Before You Submit* | **Open: owner (blocker).** Supply the video or the hardware. |
| The privacy policy is the web store's and doesn't describe the app | 5.1.1(i) | **Open: owner (blocker).** The in-app Data & privacy screen is a complete summary in the meantime. |
| The listing's screenshots show the old app | 2.3.3 | **Open: owner.** New ones needed. |
| Clearing codes seen as unsafe or misleading | 1.4, 2.3.1 | Handled: only after a scan, engine off, with a confirmation that says it doesn't fix the fault, what else resets and that permanent codes stay. It is the standard OBD2 service 04; every other write is blocked in code. The listing and notes say the same. |
| Using the phone while driving | 1.4 | Handled: a one-time *For your safety* card and a standing line on Live data; the listing says parked only. |
| Hidden, dormant or undocumented features | 2.3.1, 2.5.19 | Handled: the demo mode, developer tools, preview harness and AI mechanic were removed, not switched off. The Connection log is an open row in Account and is in the review notes. |
| Account deletion (build B) | 5.1.1(v) | Handled in the app (Account › Delete account). |
| Privacy answers and manifest disagree | 5.1.1 | Handled: the committed manifest is build A's; build B's is switched in with `tool/privacy_manifest.sh full`. |
| No way to contact the company from the app | 1.5 | Handled: Account › *Help & support* and the Connect screen's tips. **OWNER:** confirm the page shows a real email address or form. |
| "Registered" said while nothing left the phone | 2.3.1 | Handled: "registered" is used only when the details reach the account. |
| A Wi-Fi scanner fails because Local Network access is off | 2.1 | Handled: the error says where to allow it. |
| App name too generic or taken | 2.3.7 | **Open: owner.** See *Listing*. |
| Upload rejected if built with an old Xcode | Upload | Since 28 Apr 2026 uploads need Xcode 26 / iOS 26 SDK. |
