# Design system – My Garage Hero IQ

**A high-end instrument cluster at night: calm, confident, uncluttered.**
Near-black charcoal, one warm light high behind the content, one gold accent,
generous space, numbers that lead. Depth comes from *light* – soft top-lit
gradients and a 1-px lit edge – never from outlines or drop shadows.

This file is the source of truth. Code lives in `lib/core/theme/` (tokens,
theme) and `lib/presentation/widgets/` (components); one import brings in
everything:

```dart
import '../widgets/design_system.dart';
```

To see every component with realistic values, run the gallery:

```sh
flutter test test/screenshots/design_system_shots_test.dart --dart-define=SCREENSHOTS=true
# build/screenshots/ds-gallery-instruments.png, ds-gallery-detail.png,
# ds-gallery-chrome.png, ds-gallery-instruments-200.png (200 % text, 320 pt)
```

## Principles

1. **One accent.** Gold (`BrandColors.yellow`) marks the primary action, the
   active tab, live values (gauge arcs, chart lines, the latest point) and the
   one card per screen that matters most. Everything else is white or grey.
2. **Status colours only mean status.** `success`, `caution`, `danger`,
   `info` appear only when a reading or result *has* that status – never as
   decoration, never as a category colour. Colour is never the only signal:
   say it in words too ("14.9 V · high", "caution" for VoiceOver).
3. **Depth through light, not lines.** Surfaces step up in tone
   (`Surfaces.*`) and carry a lit top edge. No card outlines, no shadows on
   content. Glass (blur) is for floating chrome only.
4. **Numbers lead.** Readings are the largest, brightest thing on a card,
   in tabular figures. Labels are small and muted; units smaller still.
5. **Space is the divider.** Prefer a gap to a rule; hairlines only between
   rows of a grouped list.
6. **Honest data.** Anything that looks live is live. Unknown is never shown
   as zero or "all clear". Stale is labelled. Calculated is labelled and says
   how. Simulated is always labelled. (Rules per component below.)
7. **Motion is purposeful and short.** Entrances settle, selection glides,
   live things breathe. Numbers never count. Everything honours Reduce Motion.

## Tokens

### Colour (`BrandColors`)

| Token | Value | Use |
|---|---|---|
| `charcoal` | #17191C | Canvas (level 0), text on gold |
| `yellow` | #EBC565 | The accent |
| `yellowBright` | #F8E3A3 | Head of an arc, latest chart point – decorative |
| `yellowDeep` | #C79E3F | Start of an arc – decorative |
| `yellowSoft` | gold 15 % | Selected / active tints |
| `white` / `lightGrey` | #FFF / #F3F3F3 | Values, titles / body text |
| `muted` | #9AA1A9 | Labels, units, secondary text (≥ 4.5:1 on every surface) |
| `faint` | #6B727A | **Decorative only**: chevrons, tracks, dots. Never text |
| `success` `caution` `danger` `info` | | Status only; `*Soft` (12 %) behind status text |
| `track` | #2A2E34 | Unfilled part of gauges, rings, bars |
| `grid` | white 6 % | Chart hairlines |
| `litEdge` / `litEdgeStrong` / `litEdgeGold` | white 7 % / white 12 % / gold 45 % | Lit top edge: cards / glass, sheets, dialogs / emphasis card |

### Surfaces and tonal elevation (`Surfaces`)

| Level | Fill | Edge | Where |
|---|---|---|---|
| 0 canvas | `charcoal` + `MghBackdrop` light | – | Behind every tab |
| 1 card | `Surfaces.card` (#23262B → #1B1D21) | `litEdge` | `MghCard`, tiles |
| 2 raised | `Surfaces.raised` (#2C3036 → #25292E) | `litEdge` | Panels in cards, chips, `StatChip`, `ConnectionPill` |
| emphasis | `Surfaces.emphasis` (warm gold tint) | `litEdgeGold` | One card per screen (`CardTone.emphasis`) |
| 3 glass | `Surfaces.glass` over a 24σ blur | `litEdgeStrong` | `FloatingNavBar`, `GlassPanel` – floating chrome only |
| sheet | `BrandColors.sheet` | `litEdgeStrong` | Bottom sheets, dialogs, menus, snack bars (themed) |

The lit edge is `LitEdgePainter` (any rounded box) or `LitEdgeBorder` (a
`ShapeBorder` for Material surfaces): bright along the top, fading out a
short way down the sides.

### Radii (`Radii`)

`card 22` · `control 14` (buttons, inputs, inner panels, snack bars) ·
`chip 12` · `sheet 28` · `pill 999`. `AppTheme.radius` = `Radii.card`,
`AppTheme.radiusControl` = `Radii.control`.

### Spacing (`Space`)

4-pt scale: `xs 4, s 8, m 12, l 16, xl 24, xxl 32`. Page margin
`Space.screen` 20; section gap `Space.section` 28. Card padding 20 (tiles 16).

### Type

System font (San Francisco on iPhone) – no font assets. Every style derives
from the theme's `TextTheme`; widgets take a theme style and `copyWith` it, so
one family applies everywhere. Sentence case, no wide tracking.

| Role | Style | Size / weight | Use |
|---|---|---|---|
| Hero numeral | `displayMedium` / `t.numeral(size)` | 34 / 600, tabular, −2.5 % | Gauges, scores |
| Tile numeral | `displaySmall` / `t.numeral(28)` | 28 / 600, tabular | `MetricTile`, chart headline |
| Display | `displayLarge` | 40 / 700 | Rare hero text |
| Headline | `headlineLarge/Medium/Small` | 32 / 28 / 24, 700 | Page titles, vehicle name |
| Title | `titleLarge/Medium` | 20 / 16, 600 | Card titles |
| Section | `titleSmall` | 15 / 600 (muted) | `SectionHeader` |
| Body | `bodyLarge/Medium` | 16 / 15 | Copy |
| Caption | `bodySmall` | 13, muted | Helper text, "how it was worked out" |
| Label | `labelMedium` | 13 / 500, muted | Reading labels ("Coolant") |
| Micro | `labelSmall` | 11.5 / 600, muted | Badges, chart axes, tick numbers |
| Unit | `t.unit(size)` | 500, muted | "°C", "km/h" next to a numeral |

`t` is `Theme.of(context).textTheme`; `numeral` and `unit` come from the
`MghTextTheme` extension in `app_theme.dart`.

**Fixed-width text** (commands, UUIDs, logs – scanner diagnostics only): there
is no font called `monospace` on iPhone, so naming it alone silently falls
back to the proportional system font. Use `fontFamily: 'Menlo'` with
`fontFamilyFallback: ['Courier', 'monospace']` (Menlo on iPhone, the
platform's own fixed-width face elsewhere), copied from a theme style.

### Motion (`Motion`)

| Token | Value | Use |
|---|---|---|
| `press` | 110 ms | Press dip (`Pressable`) |
| `quick` | 160 ms | Colour / opacity changes, chip selection |
| `base` | 320 ms | Nav pill glide, range-bar marker, tab colour |
| `slow` | 560 ms | Entrances (`Reveal`), ring fill |
| `hero` | 900 ms | First gauge sweep and arc easing |
| `enter` | easeOutCubic | Things arrive and settle |
| `glide` | (0.2, 0.8, 0.2, 1) | Selection sliding between positions |
| `pop` | overshoot | Badges and confirmations only |
| `loop` | easeInOutSine | Breathing loops (live dot) |

`Motion.of(context, d)` returns `d`, or zero under Reduce Motion. Under Reduce
Motion: presses dim instead of scale, the nav pill jumps, arcs and rings fill
at once, the live dot and backdrop hold still, `Reveal` shows content at once.

## Components

### Canvas and surfaces

**`MghBackdrop(child, intensity: 0.5)`** – the canvas behind every tab: charcoal
with one faint warm light above the top edge. Static by default; onboarding
raises `intensity` above 1 for a slow drift. Its foot is plain charcoal so it
meets the tab bar seamlessly.

**`MghCard(child, padding, onTap, onLongPress, tone, highlight, color, radius)`**
– the content surface. `CardTone.base` (default), `raised` (a panel nested in
a card or sheet), `emphasis` (the single most important card on a screen;
`highlight: true` is the same). `color` replaces the gradient with a flat fill.
Tappable cards dip while pressed and play a light haptic. Ink from `ListTile`
or `InkWell` inside still paints on the card.
- Do: one emphasis card per screen at most (the dashboard's is `HealthCard`).
- Don't: nest cards in cards (use `tone: raised`), add borders or shadows.

**`GlassPanel(child, borderRadius, padding, blur: 24, tint)`** – frosted,
translucent, brighter lit edge. **Floating chrome only** (nav bar, a floating
action bar, a header pinned over scrolling content). Never inside a scrolling
list or per tile – a blur is expensive.

**`Pressable(child, onTap, onLongPress, pressedScale: 0.97, haptic, borderRadius,
semanticLabel, semanticHint)`** – press feedback for anything tappable that is
not a Material button: dip (or dim under Reduce Motion), light haptic, button
role, keyboard activation, gold focus ring when `borderRadius` is set. It adds
no label: wrap in `MergeSemantics` or give the child a `Semantics` label when
several texts should read as one. Use 0.97 for cards, 0.94 for small chips.

### Headings

**`SectionHeader(title, icon, count, actionLabel, onAction, trailing, padding)`**
– heading over a group: optional muted icon, title (15 / 600 / muted), a small
count, one trailing text action ("See all", 44-pt target). The title is a
VoiceOver heading and the count is read with it ("Stored codes, 3"). Keeps the
same vertical rhythm with or without an action. The action moves under the
title above 150 % text, and at any size where, beside it, the title would
need more than two lines or break a word (a long action next to a count on
a narrow phone at 130–150 %) – it is measured, so nothing overflows.
**`SectionTitle(title, trailing, padding)`** is the older form and draws a
`SectionHeader`.

### Instruments

**`ArcGauge(label, unit, min, max, value, decimals, size: 180, unavailableText,
warnAbove, majorTicks: 8, minorTicks: 1, tickLabel, live)`** – a 270° dial:
track, minor and major ticks, an optional caution zone (`warnAbove`: a thin
orange band and orange ticks to the end), the value as a gold sweep that is
brightest and softly glowing at its head. Label above the big tabular number,
unit below. `tickLabel: (v) => …` numbers the major ticks (return null to skip
one); on a numbered dial the label moves to the dial's open foot so nothing
meets the numbers. `live: true` adds a breathing dot in the foot.
- Use for the one or two readings a driver glances at (engine speed, road
  speed, boost). Everything else is a `MetricTile`.
- Honest: no value → `unavailableText` ("Not supported by vehicle", "Out of
  date") and an empty track, never a zero. The arc eases between readings;
  the number is always the reading itself. A real zero rests a dot at the
  start of the scale.
- Text inside scales down to fit the ring at any text size. VoiceOver:
  "Engine 2450 rpm" (+ ", caution" inside the zone) – its own node, never
  merged into a parent's label.

**`MetricTile(label, unit, value, decimals, statusText, history, scale,
categoryIcon, calculated, estimated, status, statusLabel, icon, accent,
onTap)`** – a
reading on a card: muted category icon + label; the value (28 pt tabular) and
unit; and one quiet visual along the bottom – a `RangeBar` when `scale` is
given, else a `Sparkline` of `history`.
- Status shows only when there is one: `status: MetricStatus.caution|alert`
  adds a dot and tints the value (and the visual). `accent` / `icon` are the
  older way to pass a status colour / icon and still work.
- `calculated: true` shows "≈ calc" (just "≈" at very large text) for values
  worked out from other readings – say how on the detail page.
  `estimated: true` shows "≈ est." instead, for values that also rest on
  assumptions (fuel use worked out from airflow), and is spoken as
  "estimated".
- No value → `statusText` ("Not supported by vehicle", "Out of date",
  "Reading…") and no trend.
- Numbers never count up or ease: each one shown is a reading.
- In a grid, size cells `mainAxisExtent: 112 × textScale.clamp(1, 2)`; the
  tile also works in a list without a fixed height.
- VoiceOver: "Coolant, 92 °C", "Fuel use, 8.4 L/100 km, calculated",
  "Fuel flow, 3.1 L/h, estimated", "Oil temp, 124 °C, caution" (or
  `statusLabel`), "Intake air, Not supported by vehicle". Tappable tiles are
  buttons.

**`RangeBar(scale, value, unit, decimals, status, showLabels, label)`** with
**`ReadingScale(min, max, typical)`** and **`TypicalBand(low, high)`** – where a
value sits on its scale: a slim track, the typical band a little lighter, a
gold marker (status colour when `status` is set). No value → no marker.
`showLabels` adds min / "Typical 80–105 °C" / max underneath for detail pages.
VoiceOver: "Coolant: 92 °C, within typical (typical 80 to 105 °C)".
- The typical band is reference information: always call it "typical", never
  use it to fill in a missing value.

**`Sparkline(values, height: 18, color, showLatest)`** – a tiny trend: gold
line at low alpha, faint fill, a dot on the latest sample. Straight segments
only. Decorative (the holder speaks the value).

**`LiveLineChart(points, label, unit, decimals, now, window, typical, minY,
maxY, gapAfter, height: 200, color, showMinMax, emptyText)`** with
**`ChartPoint(time, value)`** / **`ChartPoint.gap(time)`** – a reading over time
for detail pages. Gold line with a soft fill, three hairlines with values, the
typical band shaded and labelled, lowest and highest marked, the latest point
lit. X labels are relative ("5 min ago · 2.5 min ago · now").
- Honest by construction: straight segments (no smoothing), `ChartPoint.gap`
  or `gapAfter` breaks the line, and the right edge is always *now*, so a
  reading that stopped visibly stops short.
- Pass `now` from the same clock as the samples. Empty → `emptyText`; one
  point → a dot.
- VoiceOver: "Coolant temperature chart, last 5 minutes. Latest 90 °C.
  Lowest 64, highest 95. Typical 80 to 105 °C." (+ "No current reading." /
  "Some readings are missing.").
- `LiveLineChart.relativeLabel(Duration)` formats "45 s ago", "2.5 min ago".

**`ScoreRing(value, max: 100, size: 64, strokeWidth, color, segments, center,
caption, semanticLabel)`** – a circular score: health out of 100, or
`segments: 6` for readiness monitors ("5/6"). Gradient fill brightest at the
head. `null` → empty track and a dash, never zero. Use a status colour when
the ring means status (health), gold for plain progress.

**`HealthCard(health)`** – the dashboard's emphasis card: `ScoreRing`, the
headline, "Calculated from N live checks", and up to three factors (concerns
first) with status dots. Tapping opens the sheet that shows every factor.
Above 150 % text the ring sits above the words, which then take the card's
full width and every line they need (nothing is cut to two lines).
`healthColor(level)` and `factorColor(status)` map levels to status colours.

**`StatChip(value, label, icon, unit, status, onTap, semanticLabel, compact)`**
– a compact fact for a summary row ("14.1 V · Battery"). Raised, lit edge,
≥ 44 pt tall. Pass the value formatted; "—" when unknown. VoiceOver:
"Battery, 14.1 V"; pass `semanticLabel` when the words should differ from
what is shown – "Self-tests ready, 5 of 6" for "5/6", "Fault codes, not read
yet" for "—", or a status the colour shows ("…, check-engine light on").
Stretched to a taller neighbour's height (`IntrinsicHeight` + stretch), the
content stays centred. `compact: true` trims the padding and the gap after
the icon for tight rows.

**`LiveDot(color, size: 7, pulse: true, semanticLabel)`** – a status dot that
breathes while something streams in. Silent unless given a label.

### Lists and controls

**`InfoRow(label, value, valueColor, icon, detail, trailing, onTap, padding,
stacked, sideBySide)`** – one fact in a detail list: muted label left, value right
(tabular, flush right, wraps past 60 % of the row). Put rows in
`MghCard(padding: EdgeInsets.symmetric(horizontal: Space.l))` with
`Divider(height: 1)` between. VoiceOver reads label and value together.
- Above 150 % text (the `SectionHeader` rule) the row stacks: label, then
  value, then detail, each the full width – side by side, a long label and
  its value both break mid-word on a small phone. The decorative icon is
  left out then; `trailing` (chevron, switch, pill) stays on the right.
- `stacked: true` stacks at every size – for values that are a phrase
  rather than a number ("Closed loop (using oxygen sensor)").
  `sideBySide: true` never stacks – only for a short label and a short
  value that share a line even at 200 % on a 320-pt phone ("Lowest 38 °C").
- No more screen-level `FactRow` copies: Faults' `FactRow` is now just a
  name for `InfoRow`, and the report's `FactRow` builds one.

**`FilterChips<T>(options, selected, onSelected, padding)`** with
**`FilterOption(value, label, icon, count)`** – a horizontally scrolling,
single-select row for filtering a list. Selected = gold, others raised; 36-pt
chips on 44-pt targets; announced as selected / not selected in a group; the
selected chip scrolls into view – within the row only. The page around it
never moves: the row centres the chip on its own scroll position
(`Scrollable.ensureVisible` would scroll every scroll view it sits in, so do
not use it for this), and the screen decides where the page goes (the
dashboard returns to the top of its readings only when they are scrolled up
under the pinned chips). Give it the page margin as `padding` and let it run
edge to edge.

**`Pill(label, color, icon, filled)`** – small status or tag label. Its text
stops growing at 160 % (`Pill.maxTextScale`, the badge rule) and wraps onto a
second line rather than hide the end of a state behind an ellipsis; the icon
grows with the text. One line is a capsule, two lines a softly rounded tag.
Use it for tags whose words are the status ("Check-engine light on") too –
the Faults screen's `StatusTag` is now a `Pill`.

**`InfoNote(text, icon, color, live)`** – a quiet note; `live: true` for errors
and progress so VoiceOver announces them.

**`SimulatedBanner(compact)`** – a slim strip, "Simulated data · not from a real
vehicle" (compact: "· demo scanner"); VoiceOver hears the full sentence. Show
it on every screen with demo-scanner data.

**`EmptyState(icon, title, message, action)`** – nothing to show yet: icon well,
title (a heading), one sentence, at most one action. Gold stays with the action.

**`ConnectionPill()`** – scanner status capsule in headers; opens Connect.
Says "Connect", "Connecting", "Demo" / "Connected", "No vehicle", "Retry" or
"Disconnecting"; the dot moves only while something is in progress, and
VoiceOver hears the full status ("Scanner connection: Disconnecting…").

### Examples on first-run pages

Onboarding shows what the app does with **small, still pictures built from
its real components** (`ArcGauge`, `StatChip`, `Pill`, fault-code rows) –
never stock art, never a screenshot. They are illustrations, not readings:

- Every example card carries `Pill('Example')` beside its title (the pill
  drops under the title at large text).
- The whole card is one VoiceOver sentence that starts with "Example"
  (`Semantics(container: true, excludeSemantics: true, label: 'Example of
  the live dashboard: engine 2450 rpm, coolant 92 °C, …')`) – the parts are
  not read one by one.
- Nothing looks live: no `LiveDot`, no `ArcGauge(live: true)`, no pulsing,
  counting or sweeping beyond the normal first draw; Reduce Motion as usual.
- Use plausible, healthy values, and promise only what this build can do
  (no AI example in a build without the AI proxy).

`lib/presentation/onboarding/onboarding_glimpses.dart` is the reference.

### Chrome

**`FloatingNavBar(items, index, onSelect)`** with **`NavItem(label, icon,
selectedIcon, badge)`** – a floating glass capsule inset 16 pt from the sides,
just above the home indicator. The active tab is a gold icon and label over a
soft gold pill that glides between tabs. Badge dots say "Needs attention" to
VoiceOver. Labels stop growing at 130 %.
- Use as `Scaffold.bottomNavigationBar`. Without `extendBody`, content fades
  into the canvas just above the bar. With `extendBody: true`, content scrolls
  under the glass – then every tab page must pad its scroll content's bottom by
  `MediaQuery.paddingOf(context).bottom + Space.xl` (the Scaffold sets that
  padding to the bar's height) and keep pinned controls (e.g. a composer)
  above it.
- `FloatingNavBar.height` (64), `sideInset`, `topGap`, `bottomGap(safeBottom)`
  describe its geometry.

### Material components (themed in `AppTheme.dark()`)

Filled button: gold, 54 high, `Radii.control` – one primary action per screen.
Outlined / text buttons for the rest. Bottom sheets: `sheet` fill, 28 radius,
strong lit edge, drag handle. Dialogs, popup menus, snack bars: lit-edge
shapes, no elevation. Switches: gold track when on. Chips and segmented
buttons: gold selected, raised unselected. Sliders and progress: gold on
`track`. Text fields: raised fill, gold focus line, red error line. Tooltips:
`surfaceHigh`, 13 pt. No ripples – a soft highlight while pressed.

### Brand and motion helpers

`MghMark`, `MghWordmark`, `MghLockup`, `BrandWordmark`, `IqBadge` – logo only
in `LogoTone.white|gold`; keep clear space ≥ ½ icon. `Reveal` – staggered
entrances (≤ 560 ms). `Shimmer` – skeletons while loading. `CountUp` – for
totals that are *not* readings (e.g. a report count); never for sensor values.

## Honest data, component by component

| Situation | Show |
|---|---|
| Not supported by the vehicle | `MetricTile(statusText: 'Not supported by vehicle')`, `ArcGauge(unavailableText: …)`, `InfoRow(value: 'Not supported by vehicle')` |
| Stale | `statusText: 'Out of date'`; charts end at the last reading with "now" at the right edge |
| Waiting for a first reading | `statusText: 'Reading…'` – never a placeholder number |
| Calculated from readings | `MetricTile(calculated: true)`; the detail page says how |
| Estimated (rests on assumptions) | `MetricTile(estimated: true)` – "≈ est.", spoken "estimated"; "≈" before the value elsewhere |
| Example on a first-run page | Real components, `Pill('Example')`, one VoiceOver sentence starting "Example", nothing live |
| Typical range | `TypicalBand`, always labelled "Typical" |
| Simulated | `SimulatedBanner` on the screen; `Pill('Simulated')` on saved items |
| No score yet | `ScoreRing(value: null)` → "–", "No score yet" |

## Live data and driving

Live readings – the speed dial, the trip – are for when the car is parked,
or for a passenger to watch. Say so calmly, where live data is, and never
with a wall:

- **Always:** one quiet line under the dials, on its own row (the live-data
  controls fill theirs at large text): `InfoNote` with the parking icon,
  `CockpitCard.parkedNote` – "Check live data only when parked, or let a
  passenger hold the phone."
- **Once:** the first time live data is on screen, `LiveDataSafetyNotice`
  sits above the dials – a card with a heading ("For your safety"), two
  short sentences and "Got it". Dismissing it is remembered on the phone
  (`SettingsRepository.liveDataSafetySeen`); it is never a dialog and never
  comes back on the next launch. It renders nothing once read.
- The trip card says it adds up by itself, so nobody needs to watch it on
  the road.

## No hidden doors

An App Store build has no hidden gestures. The dashboard logo's long-press
into the scanner diagnostics exists only in builds made for the team
(`DeveloperScreen.toolsInThisBuild`: debug, profile, or
`--dart-define=DEV_TOOLS=true` for an internal hardware-capture build –
never the App Store archive). In an App Store build the logo is just the
logo, and the scanner diagnostics are offered openly from Account as a
support view:
connection status and the redacted log, which stays on the phone unless the
person shares it. The team's tools – the milestone test, raw traffic,
hardware inspection – and their wording ("not verified", "NOT passed") stay
in the team's builds.

## Layout rules

- Max content width 560 (centred on iPad). Phone portrait is the target.
- Page margin 20; cards 22 radius; grids of tiles 2 columns with 12 gaps.
- Touch targets ≥ 44 pt – the whole box taps, not just the glyph.
- Text follows the system size up to 200 % on a 320-pt phone with no overflow.
  Only the tab bar (130 %), the gauges (fit inside their ring) and badges –
  `Pill`, the "≈ calc" / "≈ est." badge – (160 %) clamp.
  `test/widget/large_text_test.dart` and `test/widget/design_system_test.dart`
  walk this; keep them green.
- Above 150 % text (`MediaQuery.textScalerOf(context).scale(10) > 15`),
  side-by-side layouts stack rather than break words: `SectionHeader`'s
  action, `InfoRow`'s value, `HealthCard`'s ring, paired buttons
  (`EqualChoice`), the dashboard's update-rate menu. Where a pair can
  overflow below that (a long action, a narrow phone), measure and stack.
- Short phones (667 pt) must not hide the primary action: pin it or tighten.
- Page header: the Dashboard has the mark + wordmark on the left. Every other
  tab uses `TabHeader` (lib/presentation/widgets/tab_header.dart): the title in
  `headlineMedium` (28 pt) and at most two 44-pt actions on the right, the
  account button last (scanner tabs: connection pill, then account), placed
  with `TabHeader.margin` so the account button sits in the same spot on every
  tab. Titles never break mid-word at large text.

## Accessibility

- **Contrast.** Text is `white`, `lightGrey` or `muted` – ≥ 4.5:1 on every
  surface tone (tested). `faint` and `track` are decorative only.
- **Custom paint speaks.** Gauges, tiles, rings, range bars and charts give
  VoiceOver one sentence each; decorative paint is excluded.
- **Announce what changes.** Errors and progress use `InfoNote(live: true)`.
- **Say why a button does nothing.** Prefer an enabled button that explains
  the missing field over a greyed-out one.
- **Reduce Motion** stops every loop and animated transition (see Motion).
- **Honest ageing.** Anything that looks live is live; stale is marked stale;
  unknown is never "all clear".
