import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_services.dart';
import '../../core/config/app_config.dart';
import '../account/consent_tiles.dart';
import '../widgets/design_system.dart';
import 'onboarding_glimpses.dart';

// The four first-run pages: what the app is (with the live dashboard), what
// it does for you, your data, and Bluetooth. Each plays its entrance when it
// comes into view (`play`).

/// Phones as short as an iPhone SE need tighter gaps for each page to fit
/// without scrolling.
double _gap(BuildContext context, double normal, double short) =>
    MediaQuery.sizeOf(context).height < 700 ? short : normal;

/// Shared page frame: airy side margins, scrolls when text is large or the
/// screen is short, and can centre its content vertically. When more content
/// sits below the fold the bottom edge fades, so a cut-off line reads as
/// "keep scrolling" rather than as a mistake.
class OnboardingPageFrame extends StatefulWidget {
  const OnboardingPageFrame({
    super.key,
    required this.children,
    this.centered = false,
  });
  final List<Widget> children;
  final bool centered;

  @override
  State<OnboardingPageFrame> createState() => _OnboardingPageFrameState();
}

class _OnboardingPageFrameState extends State<OnboardingPageFrame> {
  static const _fade = 32.0;
  bool _more = false;

  bool _track(ScrollMetrics m) {
    // The page ends in Space.l of padding; scrolling past only that is not
    // "more content", and must not fade the last real line.
    final more = m.extentAfter > Space.l + 1;
    if (more != _more) setState(() => _more = more);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (_, box) => NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) => _track(n.metrics),
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) => _track(n.metrics),
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (rect) => LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.white,
                Colors.white,
                _more ? Colors.transparent : Colors.white,
              ],
              stops: [0, rect.height <= _fade ? 0 : 1 - _fade / rect.height, 1],
            ).createShader(rect),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: Space.xl),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: Column(
                  mainAxisAlignment: widget.centered
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.start,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ...widget.children,
                    const SizedBox(height: Space.l),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A page's headline: large, white, and a heading for VoiceOver.
class _Headline extends StatelessWidget {
  const _Headline(this.text, {this.centered = false});
  final String text;
  final bool centered;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      textAlign: centered ? TextAlign.center : TextAlign.start,
      style: Theme.of(context).textTheme.headlineLarge,
    ),
  );
}

class _Lead extends StatelessWidget {
  const _Lead(this.text, {this.centered = false});
  final String text;
  final bool centered;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: centered ? TextAlign.center : TextAlign.start,
    style: Theme.of(context).textTheme.bodyLarge
        ?.copyWith(color: BrandColors.muted, height: 1.5),
  );
}

/// A quiet round well holding a page's symbol, lit from above like a card.
class _IconWell extends StatelessWidget {
  const _IconWell(this.icon);
  final IconData icon;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 64,
    child: CustomPaint(
      foregroundPainter: const LitEdgePainter(
        borderRadius: BorderRadius.all(Radius.circular(32)),
        color: BrandColors.litEdgeStrong,
        fade: 26,
      ),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: Surfaces.raised,
        ),
        child: Icon(icon, color: BrandColors.lightGrey, size: 28),
      ),
    ),
  );
}

// ------------------------------------------------------------------ page 1

/// Welcome: the promise in one line, and the live dashboard it leads to.
class IntroPage extends StatelessWidget {
  const IntroPage({super.key, required this.play});
  final bool play;

  @override
  Widget build(BuildContext context) {
    return OnboardingPageFrame(
      centered: true,
      children: [
        Reveal(
          play: play,
          scale: 0.94,
          offset: const Offset(0, 12),
          duration: Motion.hero,
          child: const DashboardGlimpse(),
        ),
        SizedBox(height: _gap(context, Space.xxl, Space.l)),
        Reveal(
          play: play,
          index: 2,
          child: const _Headline('Your IQ just got smarter.', centered: true),
        ),
        const SizedBox(height: Space.m),
        Reveal(
          play: play,
          index: 3,
          child: const _Lead(
            'The Boost N\' Inflate IQ already jump starts, inflates and lights '
            'the way. Plug in its OBD\u2060-\u2060II scanner to see your car\'s '
            'health, live.',
            centered: true,
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ page 2

/// What the app does for you, each shown with a miniature of the real thing.
class FeaturesPage extends StatelessWidget {
  const FeaturesPage({super.key, required this.play});
  final bool play;

  static List<(GlimpseKind, String, String)> get _features => [
    (
      GlimpseKind.readiness,
      'Readiness and used-car check',
      'See which emissions self-tests are done, and whether codes were '
          'cleared recently.',
    ),
    (
      GlimpseKind.battery,
      'Battery and charging test',
      'A guided check of your battery and alternator, done while parked.',
    ),
    (
      GlimpseKind.service,
      'Service reminders',
      'Your service history, and what is due next.',
    ),
    // Only promise answers this build can give.
    if (AppConfig.aiConfigured)
      (
        GlimpseKind.mechanic,
        'AI mechanic',
        'Ask about your scan in plain English, kept apart from your car\'s '
            'own data.',
      )
    else
      (
        GlimpseKind.guide,
        'Mechanic guide',
        'Plain-English help for every code, and what to ask your mechanic.',
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final features = _features;
    return OnboardingPageFrame(
      children: [
        SizedBox(height: _gap(context, Space.l, Space.s)),
        Reveal(play: play, child: const _Headline('Know your car inside out.')),
        const SizedBox(height: Space.s),
        Reveal(
          play: play,
          index: 1,
          child: const _Lead('Straight from your car, in plain English.'),
        ),
        SizedBox(height: _gap(context, Space.l + Space.xs, Space.l)),
        Reveal(play: play, index: 2, child: const FaultCodeGlimpse()),
        SizedBox(height: _gap(context, Space.l + Space.xs, Space.l)),
        for (final (i, (kind, title, body)) in features.indexed) ...[
          if (i > 0) SizedBox(height: _gap(context, Space.m + 2, Space.m)),
          Reveal(
            play: play,
            index: i + 3,
            child: FeatureGlimpseRow(kind: kind, title: title, body: body),
          ),
        ],
      ],
    );
  }
}

// ------------------------------------------------------------------ page 3

/// Your data: what stays on the phone, and the two anonymous-data switches
/// (both off) when this build has a backend.
class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key, required this.play});
  final bool play;

  /// What leaves the phone in a build with no backend and no AI mechanic.
  /// Nothing about the person or their car does – but the Shop tab does
  /// fetch the store's products, so the page does not say "nothing at all".
  static const offlineNote =
      'The app never sends anything about you or your car. The Shop tab '
      'loads products from mygaragehero.com.';

  /// What leaves the phone in a build with the AI mechanic but no backend:
  /// everything the AI request carries, as the disclosure before the first
  /// question says it.
  static const aiNote =
      'This version keeps your garage, reports and VIN on your phone. When '
      'you ask the AI mechanic, it sends your question, the chat so far, '
      'your car’s make, model, year and engine, and its fault codes and '
      'readings to an AI service – never your VIN, name or email.';

  @override
  Widget build(BuildContext context) {
    final cloud = context.read<AppServices>().cloud.isAvailable;
    return OnboardingPageFrame(
      children: [
        SizedBox(height: _gap(context, Space.xl, Space.s)),
        Reveal(
          play: play,
          scale: 0.8,
          offset: Offset.zero,
          child: const Align(
            alignment: Alignment.centerLeft,
            child: _IconWell(Icons.shield_outlined),
          ),
        ),
        SizedBox(height: _gap(context, Space.xl, Space.l)),
        Reveal(
          play: play,
          index: 1,
          child: const _Headline('Your data, your call.'),
        ),
        const SizedBox(height: Space.m),
        Reveal(
          play: play,
          index: 2,
          child: const _Lead(
            'Your garage, reports and VIN stay on your phone. You decide if '
            'anything more is shared, and can change your mind any time in '
            'Account › Data & privacy.',
          ),
        ),
        const SizedBox(height: Space.xl),
        Reveal(
          play: play,
          index: 3,
          child: MghCard(
            padding: const EdgeInsets.symmetric(
              horizontal: Space.l,
              vertical: Space.s,
            ),
            child: cloud
                ? const AnonymousDataSwitches()
                : OnboardingCheck(
                    // Say everything that leaves the phone, and no more.
                    AppConfig.aiConfigured ? aiNote : offlineNote,
                  ),
          ),
        ),
        if (cloud) ...[
          const SizedBox(height: Space.l),
          Reveal(
            play: play,
            index: 4,
            child: const InfoNote(
              text:
                  'Both are off until you turn them on. You can also create '
                  'an optional account later to back up your garage.',
              icon: Icons.toggle_off_outlined,
            ),
          ),
        ],
      ],
    );
  }
}

// ------------------------------------------------------------------ page 4

/// Bluetooth: why iOS will ask, what the app will and will not do with your
/// car, and the one thing to do before connecting.
class BluetoothPage extends StatelessWidget {
  const BluetoothPage({super.key, required this.play});
  final bool play;

  @override
  Widget build(BuildContext context) {
    return OnboardingPageFrame(
      children: [
        SizedBox(height: _gap(context, Space.m, 0)),
        Reveal(
          play: play,
          scale: 0.8,
          offset: Offset.zero,
          child: Align(
            alignment: Alignment.centerLeft,
            // The IQ calling out, as on the connect screen. Still under
            // Reduce Motion.
            child: ExcludeSemantics(
              child: Transform.translate(
                offset: const Offset(-14, 0),
                child: IqHeroGraphic(
                  size: _gap(context, 112, 92),
                  animate: play,
                ),
              ),
            ),
          ),
        ),
        SizedBox(height: _gap(context, Space.m, Space.s)),
        Reveal(play: play, index: 1, child: const _Headline('Allow Bluetooth')),
        const SizedBox(height: Space.m),
        Reveal(
          play: play,
          index: 2,
          child: const _Lead(
            'When you tap Connect, iOS will ask permission to use Bluetooth. '
            'The app needs it to find and talk to your IQ.',
          ),
        ),
        SizedBox(height: _gap(context, Space.xl, Space.m)),
        Reveal(
          play: play,
          index: 3,
          child: const MghCard(
            padding: EdgeInsets.symmetric(
              horizontal: Space.l,
              vertical: Space.s,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                OnboardingCheck(
                  'Only reads diagnostic data – it never changes your car\'s '
                  'settings',
                ),
                OnboardingCheck(
                  'Cannot clear codes, reprogram modules or affect your IQ\'s '
                  'jump-start, inflate or light functions',
                ),
                OnboardingCheck(
                  'No location tracking. Your VIN is never uploaded',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: Space.l),
        Reveal(
          play: play,
          index: 4,
          child: const InfoNote(
            text:
                'Before connecting: park with the handbrake on, plug the IQ\'s '
                'OBD⁠-⁠II scanner into the port under your dashboard '
                'and turn the ignition on.',
            icon: Icons.lightbulb_outline,
          ),
        ),
      ],
    );
  }
}

/// One promise with a tick.
class OnboardingCheck extends StatelessWidget {
  const OnboardingCheck(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Space.s),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 1),
          child: Icon(
            Icons.check_rounded,
            size: 20,
            color: BrandColors.success,
          ),
        ),
        const SizedBox(width: Space.m),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: BrandColors.lightGrey),
          ),
        ),
      ],
    ),
  );
}
