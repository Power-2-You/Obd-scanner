import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../dtc/fault_scan_controller.dart';
import '../../mechanic/fault_format.dart';
import '../widgets/design_system.dart';
import 'freeze_frame_card.dart';
import 'readiness_card.dart';
import 'since_cleared_card.dart';
import 'used_car_card.dart';
import 'used_car_check.dart';

/// What a scan reads besides the codes. Each has its own page, reached from
/// a row on the Codes tab that carries the short answer.
enum ScanCheck {
  usedCar('Used-car check', Icons.directions_car_outlined),
  readiness('Emissions readiness', Icons.fact_check_outlined),
  freezeFrame('Freeze frame', Icons.photo_camera_outlined),
  sinceCleared('Since codes were cleared', Icons.history_rounded);

  const ScanCheck(this.title, this.icon);
  final String title;
  final IconData icon;

  /// The answer in a few words. Unknown is said plainly. Call from build.
  String summary(BuildContext context) {
    final f = context.watch<FaultScanController>();
    switch (this) {
      case ScanCheck.usedCar:
        return usedCarCheck(context).title;
      case ScanCheck.readiness:
        final m = watchMonitor(context).status;
        final fitted = m?.supportedMonitors.length ?? 0;
        if (m == null || !m.hasReadiness || fitted == 0) {
          return 'Not reported by this car';
        }
        return m.notReadyCount == 0
            ? 'All self-tests ready'
            : '${m.readyCount} of $fitted self-tests ready';
      case ScanCheck.freezeFrame:
        final trigger = f.freezeFrame?.triggerCode;
        return trigger == null
            ? 'Readings saved with a code'
            : 'Readings saved with $trigger';
      case ScanCheck.sinceCleared:
        final km = f.sinceCleared?.distanceKm;
        return km == null
            ? 'Distance not reported by this car'
            : '${FaultFormat.distance(km)} driven';
    }
  }
}

/// The used-car verdict from the last scan and the newest readiness.
UsedCarCheck usedCarCheck(BuildContext context) {
  final f = context.watch<FaultScanController>();
  return UsedCarCheck.evaluate(
    readiness: watchMonitor(context).status,
    sinceCleared: f.sinceCleared,
    codes: f.allCodes.length,
    permanent: f.permanentKnown
        ? [for (final c in f.permanentCodes) c.code]
        : null,
    listed: [
      for (final c in [...?f.stored?.codes, ...?f.pending?.codes]) c.code,
    ],
  );
}

/// One of the scan's extra checks, in full.
class ScanCheckScreen extends StatelessWidget {
  const ScanCheckScreen(this.check, {super.key});
  final ScanCheck check;

  static Future<void> open(BuildContext context, ScanCheck check) =>
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => ScanCheckScreen(check)));

  @override
  Widget build(BuildContext context) {
    final f = context.watch<FaultScanController>();
    return Scaffold(
      appBar: AppBar(title: Text(check.title)),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            Space.screen,
            Space.s,
            Space.screen,
            Space.xl,
          ),
          // The scan can be replaced or forgotten while this is open.
          child: !f.hasResult
              ? Text(
                  'There’s no scan to show. Go back and scan for codes.',
                  style: Theme.of(context).textTheme.bodyLarge,
                )
              : switch (check) {
                  ScanCheck.usedCar => UsedCarCard(
                    check: usedCarCheck(context),
                  ),
                  ScanCheck.readiness => ReadinessCard(
                    monitor: watchMonitor(context),
                  ),
                  ScanCheck.freezeFrame => switch (f.freezeFrame) {
                    final frame? when !frame.isEmpty => FreezeFrameCard(
                      frame: frame,
                      code: frame.triggerCode,
                      twoBanks: FreezeFrameCard.hasTwoBanks(context),
                    ),
                    _ => Text(
                      'Your car didn’t save a freeze frame with this scan.',
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  },
                  ScanCheck.sinceCleared => SinceClearedCard(
                    history: f.sinceCleared,
                    milOn: f.monitor?.milOn,
                  ),
                },
        ),
      ),
    );
  }
}
