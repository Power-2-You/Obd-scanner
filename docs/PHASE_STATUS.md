# Phase status

Legend: ✅ done and tested here · 🟡 built, needs a Mac/iPhone or hardware to
verify · ⬜ not started.

## Where things stand (30 Dec 2026, scanner-first redesign)

The app is now **OBD2 Scanner**: a scanner app with quiet My Garage Hero
branding. What changed:

* Opens on **Scan**, with four tabs: Scan, Codes, Live data, Garage. *Diagnose*,
  *Clear codes*, *Battery test* and *Diagnostic report* open from Scan.
* **Clearing codes** added (OBD2 mode 04), with checks before and a scan after.
* **Demo mode, preview harness and developer tools removed** from the app. The
  simulated scanner now lives in `test/support/simulator/`.
* New light design ([DESIGN.md](DESIGN.md)), icon and launch screen.

**What is verified, and how.** Unit, integration and widget tests run the real
parser against the simulated scanner and scripted ELM327 replies. **Nothing has
met a real OBD2 scanner, a real car or an iPhone, and clearing codes has never
been tried on a real car.** Not run here: `flutter build ios`, an Xcode archive,
a real Supabase or Klaviyo project.

| Area | Status | What is there | Still needs |
|---|---|---|---|
| Connection (Bluetooth LE, Wi-Fi) | 🟡 | Discovery, connection steps, retry of the same scanner, plain-English errors; tested against a fake radio | A real scanner and iPhone |
| Reading codes, readiness, freeze frame | 🟡 | ELM327 session, CAN 11/29, ISO-TP, legacy protocols, several modules, permanent codes | A real car; recorded replies as fixtures |
| Clearing codes | 🟡 | Engine check, single request, follow-up scan, honest results | **A real car** |
| Live data and battery test | 🟡 | Tiered polling, 55 parameters, charts, guided test | A real car; 20 minutes of polling for battery and heat |
| Diagnose (offline guide) | ✅ | Worked out on the phone. No AI, by the owner's decision (16 Dec 2026) | Legal review of the wording |
| Garage, reports, history | ✅ | Vehicles, service log, reminders, saved reports, text and PDF | Share sheet on a device |
| Accounts and backup (optional) | 🟡 | Supabase, consent-gated, off by default | A real project; see below |
| Release | 🟡 | Purpose strings, privacy manifest, icon, launch screen, listing | The checklist below |

## Release checklist

The submission package is in [APP_STORE.md](APP_STORE.md). It recommends
shipping 1.0 as build A, the offline build (no Supabase).

**Blockers**
- [ ] **A real scanner in a real car**: connect, read codes and live data, clear
      a code (README › *Your first real-car test*)
- [ ] **A video of that, or a scanner, for App Review.** Reviewers have no demo
- [ ] **A privacy policy that describes the app (owner).** The linked page is
      the web store's (checked 27 Oct). APP_STORE.md › *Privacy policy* lists
      what it must cover. Build with `--dart-define=PRIVACY_POLICY_URL=<its
      address>` and use the same address in App Store Connect

**Also needed**
- [ ] Choose the App Store name (owner; APP_STORE.md › *Listing*)
- [ ] New 6.9-inch screenshots. `docs/app-store-screenshots/` and
      `docs/screenshots/` show the old design
- [ ] Confirm the new icon is final (owner)
- [ ] Support URL (owner): confirm `https://mygaragehero.com/pages/contact` shows
      a real email address or form
- [ ] App Privacy answers per build ("Data Not Collected" for build A)
- [ ] Refresh `assets/shop/catalogue.json` before each release
- [ ] Archive, upload and TestFlight on a Mac with Xcode 26 or later
- [ ] On a real iPhone: Bluetooth denied, Bluetooth off, airplane mode, iOS 15,
      200 % text, VoiceOver, Reduce Motion
- [ ] Legal review of the *Diagnose* and *Clear codes* wording (Australian
      Consumer Law)

**Done**
- [x] Info.plist purpose strings match the code (Bluetooth, including clearing
      codes; local network only for a Wi-Fi scanner)
- [x] Export-compliance flag; iPhone only, portrait, iOS 15
- [x] Privacy manifest registered; the committed one is build A's, and build B's
      is switched in with `tool/privacy_manifest.sh full`
- [x] No hidden features, disabled placeholders or "coming soon" wording

## Before switching on accounts (build B)

- [ ] Apply `backend/supabase/migrations` (all, in order) to a dedicated project,
      **then** deploy the functions
- [ ] **SMS marketing has no number verification.** Anyone can enter any number.
      Add OTP / double opt-in, or hide the text-message option until it exists
- [ ] **Klaviyo.** Confirm the list's opt-in mode and that the private key has
      `data-privacy:write`; add the unsubscribe webhook (see backend README)
- [ ] **Account deletion is blocked while Klaviyo is unreachable** (by design, so
      nobody stays subscribed with no record). Decide if that trade-off is right
- [ ] `capture-lead` abuse protection (App Attest / Turnstile)
- [ ] A person must check the declared data types and purposes in
      `ios/privacy/PrivacyInfo.full.xcprivacy`, especially for Klaviyo

## Rules kept from earlier passes

These came out of the October 2026 reviews and still hold:

* An unanswered fault-code read is "unknown", never "No codes found". A car with
  only permanent codes is never an all-clear.
* The health score never calls unread codes "none".
* Replies are matched to requests, so a late reply is never shown as another
  reading. A connection attempt that timed out never connects later.
* "Registered" is used only when a product reached the account.
* Saved data that can't be read is set aside once, and a file that can't be
  opened is never written over.
* Text follows the system size to 200 %, targets are at least 44 pt, and Reduce
  Motion is honoured everywhere.
* The Bluetooth allow-list is deliberately narrow (three documented layouts).

The detailed logs of those passes are in this file's git history.
