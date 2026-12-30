import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_services.dart';
import '../../dtc/dtc_database.dart';
import '../../dtc/dtc_guidance.dart';
import '../account/consent_tiles.dart';
import '../widgets/design_system.dart';

// The two first-run pages: what the app does, shown with a real code, and
// Bluetooth with what stays on the phone.

/// Shared page frame: scrolls when text is large or the screen is short. When
/// more content sits below the fold a line marks the edge, so a cut-off
/// sentence reads as "keep scrolling" rather than as a mistake.
class OnboardingPageFrame extends StatefulWidget {
  const OnboardingPageFrame({super.key, required this.children});
  final List<Widget> children;

  @override
  State<OnboardingPageFrame> createState() => _OnboardingPageFrameState();
}

class _OnboardingPageFrameState extends State<OnboardingPageFrame> {
  bool _more = false;

  bool _track(ScrollMetrics m) {
    // The page ends in Space.xl of padding, which is not "more content".
    final more = m.extentAfter > Space.xl + 1;
    if (more != _more) setState(() => _more = more);
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) => _track(n.metrics),
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) => _track(n.metrics),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: _more ? AppColors.hairline : Colors.transparent,
                ),
              ),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                Space.screen,
                Space.xl,
                Space.screen,
                Space.xl,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: widget.children,
              ),
            ),
          ),
        ),
      );
}

class _Headline extends StatelessWidget {
  const _Headline(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(text, style: Theme.of(context).textTheme.headlineLarge),
  );
}

// ------------------------------------------------------------------ page 1

/// What the app is for, with one real code as it explains them.
class IntroPage extends StatelessWidget {
  const IntroPage({super.key});

  static const _jobs = [
    ('Read', 'Every code your car reports.'),
    ('Diagnose', 'What it means and what to check.'),
    ('Clear', 'Erase codes once the fault is fixed.'),
  ];

  @override
  Widget build(BuildContext context) => OnboardingPageFrame(
    children: [
      const _MadeBy(),
      const SizedBox(height: Space.m),
      const _Headline('Read, diagnose and clear fault codes'),
      const SizedBox(height: Space.l),
      const CodeExample(),
      const SizedBox(height: Space.s),
      for (final (i, (title, body)) in _jobs.indexed) ...[
        if (i > 0) const Divider(height: 1),
        _Job(title: title, body: body),
      ],
    ],
  );
}

/// Whose app this is, said once and quietly above the first headline.
class _MadeBy extends StatelessWidget {
  const _MadeBy();

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const ExcludeSemantics(child: MghMark(size: 22)),
      const SizedBox(width: Space.s),
      Expanded(
        child: Text(
          'OBD2 Scanner by My Garage Hero',
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: AppColors.muted),
        ),
      ),
    ],
  );
}

class _Job extends StatelessWidget {
  const _Job({required this.title, required this.body});
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final name = Text(title, style: text.titleLarge?.copyWith(height: 1.2));
    final detail = Text(
      body,
      style: text.bodyMedium?.copyWith(color: AppColors.muted),
    );
    // Side by side, or stacked when large text needs the width.
    final roomy = MediaQuery.textScalerOf(context).scale(1) <= 1.3;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.m),
        child: roomy
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 92, child: name),
                  Expanded(child: detail),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [name, const SizedBox(height: 2), detail],
              ),
      ),
    );
  }
}

/// One code as the app explains it, under the scanner that reads it: P0301
/// from the app's own code list and guidance. Marked "Example", because it
/// is not a reading, and read by VoiceOver as one sentence that says so.
class CodeExample extends StatelessWidget {
  const CodeExample({super.key});

  static const code = 'P0301';

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final meaning = _sentenceCase(
      DtcDatabase.describe(code) ?? 'Cylinder 1 misfire detected',
    );
    final checks = DtcGuidance.forCodeString(code).commonAreas
        .take(1)
        .map(_lowerFirst)
        .join();
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: 'Example fault code $code: $meaning. Check $checks first.',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.ink,
          borderRadius: BorderRadius.circular(Radii.card),
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: ObdPort(
                  // Short phones (iPhone SE) still fit the page.
                  width: MediaQuery.sizeOf(context).height < 700 ? 152 : 224,
                  lit: 1,
                  onDark: true,
                ),
              ),
              const SizedBox(height: Space.l),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: Space.s,
                children: [
                  Text(
                    code,
                    style: text.numeral(34, color: AppColors.onAccent),
                  ),
                  Text(
                    'Example',
                    style: text.bodySmall?.copyWith(
                      color: AppColors.onInkMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.xs),
              Text(
                meaning,
                style: text.titleMedium?.copyWith(color: AppColors.onAccent),
              ),
              const SizedBox(height: 2),
              Text(
                'Check $checks first.',
                style: text.bodyMedium?.copyWith(color: AppColors.onInkMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// "Cylinder 1 Misfire Detected" → "Cylinder 1 misfire detected".
  static String _sentenceCase(String s) => s.isEmpty
      ? s
      : s[0] +
            s
                .substring(1)
                .split(' ')
                .map(
                  (w) => w.length > 1 && w != w.toUpperCase()
                      ? w.toLowerCase()
                      : w,
                )
                .join(' ');

  /// "Spark plugs" → "spark plugs", leaving acronyms ("EGR valve") alone.
  static String _lowerFirst(String s) =>
      s.length > 1 && s[1] == s[1].toLowerCase()
      ? s[0].toLowerCase() + s.substring(1)
      : s;
}

// ------------------------------------------------------------------ page 2

/// Why the phone will ask about Bluetooth, what the app does with the car,
/// and what leaves the phone – with the two anonymous-data switches (both
/// off) when this build has a backend.
class SetupPage extends StatelessWidget {
  const SetupPage({super.key});

  /// What leaves the phone in a build with no backend. Nothing about the
  /// person or their car does – but the shop does fetch the store's
  /// products, so the page does not say "nothing at all".
  static const offlineNote =
      'The app never sends anything about you or your car. The shop loads '
      'its products from mygaragehero.com.';

  @override
  Widget build(BuildContext context) {
    final cloud = context.read<AppServices>().cloud.isAvailable;
    final text = Theme.of(context).textTheme;
    return OnboardingPageFrame(
      children: [
        const _Headline('Allow Bluetooth'),
        const SizedBox(height: Space.m),
        Text(
          'Your phone will ask next. The app only uses Bluetooth to find and '
          'talk to your scanner.',
          style: text.bodyLarge?.copyWith(color: AppColors.muted),
        ),
        const SizedBox(height: Space.xl),
        _Fact(
          'Your data stays on your phone',
          'Vehicles and reports are kept here'
              '${cloud ? ', unless you choose to back them up' : ''}. Your '
              'VIN is never uploaded and your location is never tracked.',
        ),
        const Divider(height: 1),
        const _Fact(
          'Nothing on your car changes unless you ask',
          'Scanning only reads. Clearing codes is the one thing that changes '
              'anything, and the app asks you to confirm first.',
        ),
        const Divider(height: 1),
        if (cloud) ...[
          const SizedBox(height: Space.s),
          const AnonymousDataSwitches(),
          const SizedBox(height: Space.s),
          Text(
            'Both are off until you turn them on. You can change them any '
            'time in Data & privacy.',
            style: text.bodySmall,
          ),
        ] else
          // Say everything that leaves the phone, and no more.
          const _Fact('What the app sends', offlineNote),
      ],
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.title, this.body);
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: text.titleMedium),
            const SizedBox(height: Space.xs),
            Text(
              body,
              style: text.bodyMedium?.copyWith(color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}
