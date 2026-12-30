import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../device/connection_controller.dart';
import '../../mechanic/fault_format.dart';
import '../../dtc/freeze_frame.dart';
import '../../obd/metric_catalog.dart' as catalog;
import '../../obd/pids.dart';
import '../widgets/design_system.dart';
import 'fault_widgets.dart';

/// "When it happened": the readings the car saved at the moment it stored a
/// code (mode 02 freeze frame), each with its unit and what it tells you.
/// These are the car's own numbers from that moment – never live values.
///
/// Cars keep a single freeze frame. When it belongs to a different code
/// than [code], the card says so instead of implying it describes this one.
class FreezeFrameCard extends StatelessWidget {
  const FreezeFrameCard({
    super.key,
    required this.frame,
    this.code,
    this.twoBanks = false,
  });

  final FreezeFrame frame;

  /// The code being viewed; null on the freeze frame's own page.
  final String? code;

  /// The car has a second bank of cylinders (it reports bank 2's fuel
  /// trims), so bank 1's trims say "bank 1" even when the frame holds only
  /// theirs.
  final bool twoBanks;

  /// Whether the connected car reports a second bank's fuel trims, so its
  /// frame's bank 1 trims are named as bank 1's. Call from build.
  static bool hasTwoBanks(BuildContext context) =>
      context.select<ConnectionController, bool>((c) {
        final supported = c.session?.supported;
        return supported != null &&
            (supported.supports(Pids.stftB2) ||
                supported.supports(Pids.ltftB2));
      });

  /// Whether [frame] was stored with [code].
  static bool belongsTo(FreezeFrame frame, String? code) =>
      frame.triggerCode == code;

  /// Section title for [frame] seen from [code]'s detail page.
  static String titleFor(FreezeFrame frame, String code) =>
      belongsTo(frame, code) ? 'When it happened' : 'Your car’s freeze frame';

  /// The order readings appear in: what the engine was doing first, then
  /// mixture and air, then the rest. Anything else follows in PID order.
  static const List<int> order = [
    Pids.rpm,
    Pids.speed,
    Pids.coolantTemp,
    Pids.engineLoad,
    Pids.stftB1,
    Pids.ltftB1,
    Pids.stftB2,
    Pids.ltftB2,
    Pids.intakeMap,
    Pids.maf,
    Pids.intakeAirTemp,
    Pids.throttle,
    Pids.timingAdvance,
    Pids.moduleVoltage,
    Pids.fuelSystemStatus,
    Pids.runTime,
  ];

  /// Short, in-the-moment meanings for the readings freeze frames usually
  /// hold: (label, what it tells you). Others fall back to the metric
  /// catalogue.
  static const Map<int, (String, String)> meanings = {
    Pids.rpm: ('Engine speed', 'How fast the engine was turning.'),
    Pids.speed: ('Vehicle speed', '0 means the car was standing still.'),
    Pids.coolantTemp: (
      'Coolant temperature',
      'Whether the engine was cold or warm.',
    ),
    Pids.engineLoad: ('Engine load', 'How hard the engine was working.'),
    Pids.stftB1: (
      'Short-term fuel trim',
      'Quick fuel correction. Plus means adding fuel.',
    ),
    Pids.ltftB1: (
      'Long-term fuel trim',
      'Learned fuel correction. Plus means adding fuel.',
    ),
    Pids.stftB2: (
      'Short-term fuel trim, bank 2',
      'Quick fuel correction on the other bank.',
    ),
    Pids.ltftB2: (
      'Long-term fuel trim, bank 2',
      'Learned fuel correction on the other bank.',
    ),
    Pids.intakeMap: (
      'Manifold pressure',
      'Intake air pressure. Low at idle, high under load.',
    ),
    Pids.maf: ('Airflow', 'How much air the engine was drawing in.'),
    Pids.intakeAirTemp: (
      'Intake air temperature',
      'The air going into the engine.',
    ),
    Pids.throttle: ('Throttle position', 'How far the throttle was open.'),
    Pids.timingAdvance: ('Ignition timing', 'How early the spark was firing.'),
    Pids.moduleVoltage: (
      'Control module voltage',
      'Electrical supply to the engine computer.',
    ),
    Pids.fuelSystemStatus: (
      'Fuel system',
      'Whether the oxygen sensor was fine-tuning the mixture.',
    ),
    Pids.runTime: (
      'Time since engine start',
      'How long the engine had been running.',
    ),
  };

  static const _trims = {Pids.stftB1, Pids.ltftB1, Pids.stftB2, Pids.ltftB2};

  /// The frame's readings in display order.
  static List<int> pidsOf(FreezeFrame frame) => [
    for (final pid in order)
      if (frame.values.containsKey(pid)) pid,
    ...(frame.values.keys.where((p) => !order.contains(p)).toList()..sort()),
  ];

  /// [value] of [pid] as shown: the reading with its unit, a sign on fuel
  /// trims, the meaning of a status code, and run time as minutes.
  static String format(int pid, double value) {
    final def = Pids.all[pid];
    if (def == null) return value.toStringAsFixed(1);
    if (pid == Pids.runTime) return FaultFormat.seconds(value.round());
    final s = def.formatValue(value);
    final rounded = double.tryParse(def.formatValue(value, withUnit: false));
    return _trims.contains(pid) && (rounded ?? 0) > 0 ? '+$s' : s;
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final mine = code != null && belongsTo(frame, code);
    final trigger = frame.triggerCode;
    // Judged against the catalogue's limits for a running (or stopped)
    // engine, as the frame itself recorded it.
    final running = catalog.MetricCatalog.isEngineRunning(
      frame.value(Pids.rpm),
    );
    final hasBank2 =
        twoBanks ||
        frame.values.containsKey(Pids.stftB2) ||
        frame.values.containsKey(Pids.ltftB2);
    final pids = pidsOf(frame);
    const rule = Divider(height: 1, color: AppColors.hairline);

    final intro = mine
        ? 'A freeze frame is a snapshot of readings your car saved at the '
              'moment it stored this code.'
        : trigger == null
        ? 'A freeze frame is a snapshot of readings your car saved when it '
              'stored a code. Cars keep only one, and yours didn’t say which '
              'code it belongs to.'
        : code == null
        ? 'A freeze frame is a snapshot of readings your car saved at the '
              'moment it stored $trigger. Show it to your mechanic: it helps '
              'them recreate the fault.'
        : 'A freeze frame is a snapshot of readings your car saved when it '
              'stored a code. Cars keep only one, and yours belongs to '
              '$trigger, so it may not describe $code.';

    final source = [
      'Read from your car at ${DateFormat('h:mm\u00a0a').format(frame.readAt)}',
      ?frame.ecu,
    ].join(', ');

    return MghCard(
      padding: const EdgeInsets.fromLTRB(Space.l, 18, Space.l, Space.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(intro, style: text.bodySmall),
          const SizedBox(height: Space.s),
          for (var i = 0; i < pids.length; i++) ...[
            if (i > 0) rule,
            _Reading(
              pid: pids[i],
              value: frame.values[pids[i]]!,
              running: running,
              bank1: hasBank2,
            ),
          ],
          rule,
          const SizedBox(height: Space.m),
          Text(source, style: text.bodySmall),
        ],
      ),
    );
  }
}

class _Reading extends StatelessWidget {
  const _Reading({
    required this.pid,
    required this.value,
    required this.running,
    required this.bank1,
  });

  final int pid;
  final double value;
  final bool? running;

  /// The car has two banks, so bank 1's trims say so.
  final bool bank1;

  @override
  Widget build(BuildContext context) {
    final def = Pids.all[pid];
    final info = def == null ? null : catalog.MetricCatalog.forKey(def.key);
    var (label, meaning) =
        FreezeFrameCard.meanings[pid] ??
        (info?.title ?? def?.name ?? 'PID ${Pids.hex(pid)}', info?.whatItIs);
    if (bank1 && (pid == Pids.stftB1 || pid == Pids.ltftB1)) {
      label = '$label, bank 1';
    }
    var shown = FreezeFrameCard.format(pid, value);
    Color? color;
    if (info != null && def?.isText != true) {
      final status = info.statusOf(value, engineRunning: running);
      if (status == catalog.MetricStatus.unusual ||
          status == catalog.MetricStatus.alert) {
        final limits = info.limitsFor(engineRunning: running);
        final high =
            (limits.alertAbove != null && value > limits.alertAbove!) ||
            (limits.cautionAbove != null && value > limits.cautionAbove!);
        final alert = status == catalog.MetricStatus.alert;
        // Said in words as well as colour.
        shown = '$shown (${alert ? 'very ' : ''}${high ? 'high' : 'low'})';
        color = alert ? AppColors.danger : AppColors.caution;
      }
    }
    return FactRow(
      label: label,
      detail: meaning,
      value: shown,
      valueColor: color,
      // A phrase (fuel system) reads better under its label than squeezed
      // into the value column.
      stacked: def?.isText == true,
    );
  }
}
