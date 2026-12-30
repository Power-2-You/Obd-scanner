import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/settings/settings_repository.dart';
import '../widgets/design_system.dart';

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
    return MghCard(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // A heading VoiceOver can find, then the words, then the button:
          // each its own stop, in reading order.
          Semantics(
            container: true,
            header: true,
            child: Text(LiveDataSafetyNotice.title, style: text.titleMedium),
          ),
          const SizedBox(height: Space.xs),
          Semantics(
            container: true,
            child: Text(LiveDataSafetyNotice.body, style: text.bodyMedium),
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

/// The honesty note at the foot of the Live data tab.
class DashboardFootnote extends StatelessWidget {
  const DashboardFootnote({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, Space.xl, 4, 0),
      child: Text(
        'Shows only what your vehicle reports. Nothing is filled in. '
        'Readings marked ≈ calc are worked out by the app from those '
        'readings, and ≈ est. ones also rest on assumptions. Tap one to see '
        'how. Battery at port is measured by the scanner itself.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    );
  }
}
