# Design system: OBD2 Scanner

**A scan tool you can read in a garage.** Ink on a light page, one dark block
for the scanner, plain words, big numbers. It should feel like a well-made
instrument, not a marketing page.

This file is the source of truth. Tokens and theme live in `lib/core/theme/`,
components in `lib/presentation/widgets/`, and one import brings in both:

```dart
import '../widgets/design_system.dart';
```

## Principles

1. **The scanner comes first.** The app opens on the scanner and always shows
   the one next step: connect, scan, view codes. Everything else is a list row.
2. **Say what it does.** Buttons and rows name the job: *Read codes*,
   *Diagnose*, *Clear codes*, *Live data*. The scanner is "your OBD2 scanner",
   never a product name.
3. **Strong colour means status.** Green, amber, red and blue appear only when
   a reading or result has that status, and words always say it too.
4. **Numbers lead.** A reading is the largest thing on its card, in tabular
   figures. Label and unit are smaller and muted.
5. **Flat.** White cards with a 1-px outline on a grey page. No gradients,
   shadows, glass, glow or background art.
6. **Honest data.** See *Honest data* below. It outranks looks.
7. **Quiet branding.** See *Branding* below.

## Structure

Four tabs (`HomeTabs`), always in this order:

| Tab | What it is |
|---|---|
| **Scan** | Home. `ScannerPanel`, then the tools, the last scan and what is due next |
| **Codes** | Stored, pending and permanent codes, readiness, freeze frame, used-car check |
| **Live data** | Dials, pinned readings and everything the car reports |
| **Garage** | Vehicles, service log, reminders, battery tests, saved reports |

*Diagnose* (the offline guide), *Clear codes*, *Battery test* and *Diagnostic
report* open from Scan. Account is the person icon at the top right; it holds
data and privacy, help, the connection log and the link to the shop.

### Scan home

* **`ScannerPanel`** is the only dark block in the app. It shows the car's
  OBD2 socket (`ObdPort`), whose pins light gold as the connection progresses,
  one short title, one sentence, and one button for the next step. Never put a
  second competing action beside it.
* **`ToolList` / `ToolRow`**: icon, name, one line on what it is for, chevron.
  A red count appears beside *Read codes* once a scan has found some.
* **`LastScanCard`** shows the last saved result, with its time.

## Clearing codes

Clearing is the only thing the app changes in a car, so it is treated
differently from every other action:

* It has its own screen (`ClearCodesScreen`), never a shortcut or a swipe.
* Codes must have been read first. The screen lists exactly what will go.
* It says what else resets (freeze frame, emissions self-tests), that permanent
  codes stay, and that a fault that isn't fixed comes back.
* It asks for engine off, ignition on. If the engine is running it refuses.
* It offers *Save a report first*.
* The button names the action and count ("Clear 2 codes") and a dialog confirms.
* It scans again afterwards and reports what the car says now. "Codes cleared"
  appears only when the car accepted the request and the new scan is clean.
  Otherwise it says codes came back, the request was refused, or it can't
  confirm. It never retries by itself.

## Branding

The app belongs to My Garage Hero but is not an advert for it.

* The name and icon are the scanner's: "OBD2 Scanner" and the socket.
* `MghMark` and `MghWordmark` (ink or gold) appear small, and only where the
  company itself is speaking: Account, the profile and its products. Not in tab
  headers, not on the launch screen, not on scan results.
* Shop links live in Account. Elsewhere, a product may be suggested only where
  a reading justifies it, below the result.
* Gold is reserved for the scanner panel. It isn't a general accent.

## Tokens

### Colour (`AppColors`)

| Token | Value | Use |
|---|---|---|
| `ink` / `accent` | #14171A | Titles, values, primary buttons, the scanner panel |
| `body` | #2B3036 | Body copy |
| `muted` | #59616A | Labels, units, captions (at least 4.5:1 on every surface) |
| `faint` | #9AA2AB | **Decorative only**: chevrons, dots. Never text |
| `canvas` | #F1F3F5 | The page |
| `surface` | #FFFFFF | Cards, sheets, bars |
| `surfaceRaised` / `surfaceHigh` | #F4F6F8 / #E6E9ED | Panels, chips and fields on a card / disabled fills |
| `hairline` | #DDE1E6 | Every outline and divider |
| `track` | #E2E6EA | Unfilled part of gauges, rings and bars |
| `accentSoft` | ink 8 % | Selected tint |
| `gold` | #EBC565 | Scanner panel only: lit pins and its button. Never text on light |
| `onInkMuted` | #B4BBC3 | Quiet text on the scanner panel |
| `success` `caution` `danger` `info` | #13743B #9A4B00 #BF2418 #1F5AB8 | Status only; `*Soft` (10 %) behind status text |

The app has one theme, `AppTheme.light()`, because it is used outdoors.

### Type

**Barlow Semi Condensed** (OFL, bundled in `assets/fonts`) for headings, fault
codes and readings; the system font for everything else. Sentence case.

| Style | Size / weight | Use |
|---|---|---|
| `displayLarge` | 40 / 700 | Rare hero text |
| `displayMedium`, `t.numeral(size)` | 38 / 600 tabular | Gauges, scores |
| `displaySmall` | 28 / 600 tabular | Tile readings |
| `headlineLarge/Medium/Small` | 32 / 30 / 24, 700 | Page titles, panel title |
| `titleLarge` | 21 / 600 | Card titles |
| `titleMedium` / `titleSmall` | 16 / 15, 600 | Row titles / section headings |
| `bodyLarge` / `bodyMedium` | 16 / 15 | Copy |
| `bodySmall` / `labelMedium` / `labelSmall` | 13 / 13 / 11.5, muted | Captions / reading labels / badges and axes |
| `t.unit(size)` | 500, muted | The unit after a number |

Commands and logs use `Menlo` with `['Courier', 'monospace']` as fallback:
iPhone has no font called "monospace".

### Spacing and shape

`Space`: `xs 4, s 8, m 12, l 16, xl 24, xxl 32`, page margin `screen 20`,
between sections `section 28`.
`Radii`: `card 12, control 10, chip 8, sheet 16, pill 999`.
Outlines are drawn by `HairlinePainter`, always 1 px of `hairline`.

### Motion (`Motion`)

Short and only for a reason: a press, a screen arriving, a pin lighting, a
gauge easing to a new value. Digits never count up. `Motion.of(context, d)`
returns zero under Reduce Motion, and loops hold still.

## Components

| Component | Use |
|---|---|
| `MghCard(tone)` | The content surface. Don't nest cards: use `CardTone.raised` for a panel inside one. `emphasis` at most once per screen |
| `Pressable` | Anything tappable that isn't a Material button: press feedback, haptic, button role, focus ring |
| `TabHeader` | A tab's title and its actions |
| `SectionHeader` | Heading over a group, with an optional count and one text action. A VoiceOver heading |
| `ObdPort(width, lit, busy, onDark)` | The J1962 socket. `lit` runs 0 to 1. Decorative: the words beside it carry the state |
| `ConnectionPill` | Scanner status in a header. Opens Connect |
| `AppTabBar(items, index, onSelect)` / `NavItem` | The 56-pt white tab bar with a hairline on top. Badge dots are spoken as "Needs attention" |
| `PinnedActionBar` | A primary action pinned under a scrolling page |
| `ArcGauge` | The one or two readings someone glances at (engine and road speed). Everything else is a `MetricTile` |
| `MetricTile` | A reading on a card, with a `RangeBar` or a `Sparkline` |
| `RangeBar`, `ReadingScale`, `TypicalBand` | Where a value sits on its scale. Always call the band "typical" |
| `LiveLineChart`, `ChartPoint` | A reading over time. Straight segments; gaps break the line; the right edge is always now |
| `ScoreRing`, `HealthCard` | A score or a count of checks. `null` is an empty ring and a dash |
| `StatChip` | A compact fact in a summary row |
| `InfoRow` | One fact in a list. Stacks above 150 % text |
| `FilterChips` | Single-select filter row, 36-pt chips on 44-pt targets. Scrolls only itself, never the page |
| `Pill` | Status or tag. Wraps to a second line, never an ellipsis |
| `InfoNote(live)` | A quiet note. `live: true` for errors and progress so VoiceOver announces them |
| `EmptyState` | Nothing here yet: title, one sentence, at most one action |

Filled buttons are ink, 54 high, one per screen (gold only on the scanner
panel). Outlined or text buttons for the rest. Destructive confirmations use
`danger`.

## Honest data

* Anything that looks live is live. A reading that stops updating is labelled
  *Out of date*, and its chart stops short.
* Unknown is never zero and never an all-clear. A car that didn't answer is
  "Scan incomplete", not "No codes found".
* A value the car doesn't report is *Not supported by vehicle*, never estimated.
* Calculated and estimated values are labelled (*≈ calc*, *≈ est.*) and say how
  they were worked out.
* There is no demo mode and no sample data in the app. Example pictures on
  first-run pages carry an *Example* tag and never look live.
* Guidance says what a workshop would check. It never claims a diagnosis or
  makes up a price.

## Accessibility

* **Contrast.** Text is `ink`, `body`, `muted` or a status colour: at least
  4.5:1 on every surface. `faint`, `track` and `gold` are never text on light.
* **Text size.** Every screen works at 200 % on a 320-pt phone. Above 150 %,
  side-by-side content stacks and decorative icons drop out.
* **Targets** are at least 44 pt.
* **Custom paint speaks.** Gauges, tiles, rings, bars and charts each give
  VoiceOver one sentence ("Coolant, 92 °C, caution").
* **Changes are announced**, including the scanner panel's title.
* **Say why.** Prefer an enabled button that explains what is missing over a
  greyed-out one.
* **Reduce Motion** stops every loop and animated transition.

## Icon and launch screen

`tool/make_app_icon.py` draws every icon size and the launch image from the
same socket geometry as `ObdPort`. At 60 px and under it draws four thicker
pins a row so they stay legible. The launch screen is the socket, small, on
`canvas`, so it runs straight into the app.
