import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../mechanic/current_monitor.dart';
import '../../core/settings/settings_repository.dart';
import '../../dtc/fault_scan_controller.dart';
import '../../obd/metric_catalog.dart' show MonitorCatalog;
import '../../obd/readiness.dart';
import '../battery/battery_test_screen.dart';
import '../home/home_shell.dart';
import '../widgets/design_system.dart';
import 'reading_feed.dart';

/// The emissions self-tests (readiness monitors) in one card: how many are
/// ready and which are not yet. Opens the Faults tab, where each is
/// explained. The readiness is the newer of the scan's and a current live
/// reading ([CurrentMonitor]), as everywhere else in the app.
class ReadinessCard extends StatelessWidget {
  const ReadinessCard({super.key});

  @override
  Widget build(BuildContext context) {
    final faults = context.watch<FaultScanController>();
    return FeedSelector<_Readiness>(
      select: (r) => _Readiness.of(CurrentMonitor.of(faults, r.live).status),
      builder: (context, s) => _ReadinessView(state: s),
    );
  }
}

@immutable
class _Readiness {
  const _Readiness({
    required this.known,
    required this.ready,
    required this.total,
    required this.notReady,
  });

  factory _Readiness.of(MonitorStatus? m) => _Readiness(
    known: m != null,
    ready: m?.readyCount ?? 0,
    total: m?.supportedMonitors.length ?? 0,
    notReady: [
      for (final s in m?.supportedMonitors ?? const <MonitorState>[])
        if (s.notReady)
          MonitorCatalog.forKey(s.monitor.key)?.name ?? s.monitor.label,
    ],
  );

  /// The vehicle has answered the readiness request.
  final bool known;
  final int ready;

  /// Self-tests this vehicle runs.
  final int total;
  final List<String> notReady;

  @override
  bool operator ==(Object other) =>
      other is _Readiness &&
      other.known == known &&
      other.ready == ready &&
      other.total == total &&
      listEquals(other.notReady, notReady);

  @override
  int get hashCode =>
      Object.hash(known, ready, total, Object.hashAll(notReady));
}

class _ReadinessView extends StatelessWidget {
  const _ReadinessView({required this.state});
  final _Readiness state;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final s = state;
    final tabs = HomeTabs.of(context);
    final headline = !s.known
        ? 'Not read yet'
        : s.total == 0
        ? 'Not reported by this vehicle'
        : s.ready == s.total
        ? 'All ${s.total} ready'
        : '${s.ready} of ${s.total} ready';
    final detail = !s.known
        ? 'They’re read with the live data, or with a fault scan.'
        : s.total == 0
        ? 'Your vehicle didn’t say which self-tests it runs.'
        : s.notReady.isEmpty
        ? 'Every self-test your car runs has finished.'
        : 'Not finished yet: ${s.notReady.join(', ')}. That means a test '
              'hasn’t run to the end – not that it failed.';
    void open() => tabs?.select(HomeTabs.faults);
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: tabs != null,
      label: 'Emissions self-tests. $headline. $detail',
      hint: 'Opens the Faults tab',
      onTap: tabs == null ? null : open,
      child: MghCard(
        onTap: tabs == null ? null : open,
        child: Row(
          children: [
            ScoreRing(
              value: s.known && s.total > 0 ? s.ready.toDouble() : null,
              max: s.total == 0 ? 1 : s.total.toDouble(),
              segments: s.total > 0 ? s.total : null,
              size: 60,
            ),
            const SizedBox(width: Space.l),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Emissions self-tests', style: text.labelMedium),
                  const SizedBox(height: 2),
                  Text(headline, style: text.titleMedium),
                  const SizedBox(height: Space.xs),
                  Text(detail, style: text.bodySmall),
                ],
              ),
            ),
            if (tabs != null) ...[
              const SizedBox(width: Space.s),
              const Icon(
                Icons.chevron_right_rounded,
                size: 22,
                color: BrandColors.faint,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The way into the guided battery and charging-system test.
class BatteryTestCard extends StatelessWidget {
  const BatteryTestCard({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    void open() => BatteryTestScreen.open(context);
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: true,
      label:
          'Battery and charging test. A few guided checks of your battery '
          'and alternator, done parked with the handbrake on.',
      onTap: open,
      child: MghCard(
        onTap: open,
        child: Row(
          children: [
            const _IconWell(icon: Icons.battery_charging_full_rounded),
            const SizedBox(width: Space.l),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Battery & charging test', style: text.titleMedium),
                  const SizedBox(height: Space.xs),
                  Text(
                    'A few guided checks of your battery and alternator, done '
                    'parked with the handbrake on.',
                    style: text.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: Space.s),
            const Icon(
              Icons.chevron_right_rounded,
              size: 22,
              color: BrandColors.faint,
            ),
          ],
        ),
      ),
    );
  }
}

/// The first time live data is on screen: a calm word that it is for when
/// the car is parked, or for a passenger to watch. "Got it" puts it away for
/// good (remembered on the phone, not asked again on every launch); the short
/// reminder under the dials stays. Renders nothing once it has been read.
class LiveDataSafetyNotice extends StatelessWidget {
  const LiveDataSafetyNotice({super.key});

  static const title = 'For your safety';
  static const body =
      'Live data is for when you’re parked, or for a passenger to watch. '
      'Never use your phone while driving.';

  @override
  Widget build(BuildContext context) {
    final seen = context.select<SettingsRepository, bool>(
      (s) => s.liveDataSafetySeen,
    );
    final child = seen
        ? const SizedBox(width: double.infinity)
        : const Padding(
            padding: EdgeInsets.only(bottom: Space.m),
            child: _SafetyCard(),
          );
    // Under Reduce Motion the dials simply move up. (An AnimatedSize with no
    // duration would re-lay itself out mid-layout.)
    if (Motion.reduced(context)) return child;
    return AnimatedSize(
      duration: Motion.base,
      curve: Motion.enter,
      alignment: Alignment.topCenter,
      child: child,
    );
  }
}

class _SafetyCard extends StatelessWidget {
  const _SafetyCard();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // Above 150% text the words get the card's whole width.
    final large = MediaQuery.textScalerOf(context).scale(10) > 15;
    return MghCard(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!large) ...[
                const ExcludeSemantics(
                  child: _IconWell(icon: Icons.local_parking_rounded),
                ),
                const SizedBox(width: Space.l),
              ],
              // A heading VoiceOver can find, then the words, then the button
              // – each its own stop, in reading order.
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      container: true,
                      header: true,
                      child: Text(
                        LiveDataSafetyNotice.title,
                        style: text.titleMedium,
                      ),
                    ),
                    const SizedBox(height: Space.xs),
                    Semantics(
                      container: true,
                      child: Text(
                        LiveDataSafetyNotice.body,
                        style: text.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.xs),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: () {
                Haptics.tap();
                context
                    .read<SettingsRepository>()
                    .acknowledgeLiveDataSafety()
                    .catchError((Object _) {});
              },
              style: TextButton.styleFrom(minimumSize: const Size(64, 44)),
              child: const Text('Got it'),
            ),
          ),
        ],
      ),
    );
  }
}

class _IconWell extends StatelessWidget {
  const _IconWell({required this.icon});
  final IconData icon;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 52,
    child: CustomPaint(
      foregroundPainter: const LitEdgePainter(
        borderRadius: BorderRadius.all(Radius.circular(26)),
        fade: 20,
      ),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: Surfaces.raised,
        ),
        child: Icon(icon, color: BrandColors.lightGrey, size: 24),
      ),
    ),
  );
}

/// The honesty note at the foot of the dashboard.
class DashboardFootnote extends StatelessWidget {
  const DashboardFootnote({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, Space.xl, 4, 0),
      child: Text(
        'Shows only what your vehicle reports – nothing is filled in. '
        'Readings marked ≈ calc are worked out by the app from those '
        'readings, and ≈ est. ones also rest on assumptions; tap one to see '
        'how. Battery at port is measured by the scanner itself.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    );
  }
}
