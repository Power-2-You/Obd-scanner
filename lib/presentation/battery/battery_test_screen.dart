import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../device/connection_controller.dart';
import '../../dtc/fault_scan_controller.dart';
import '../../obd/live_data_controller.dart';
import '../../obd/metric_catalog.dart';
import '../../obd/pids.dart';
import '../../vehicle/battery/battery_test_controller.dart';
import '../../vehicle/battery/battery_test_store.dart';
import '../../vehicle/care/vehicle_care_repository.dart';
import '../../vehicle/vehicle.dart';
import '../../vehicle/vehicle_repository.dart';
import '../connect/connect_screen.dart';
import '../widgets/design_system.dart';
import 'battery_intro.dart';
import 'battery_results.dart';
import 'battery_step.dart';
import 'battery_widgets.dart';

/// Guided battery and charging-system test: resting voltage, the dip while
/// starting, charging at idle and under load – read at the diagnostic port
/// and explained in plain English. Results stay on the phone, in the app's
/// one [BatteryTestStore] (provided app-wide), so the garage shows a new
/// result as soon as it is saved.
class BatteryTestScreen extends StatefulWidget {
  const BatteryTestScreen({super.key, this.clock});

  /// Times the measuring windows. Tests pass the fake-async clock.
  @visibleForTesting
  final DateTime Function()? clock;

  static Future<void> open(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const BatteryTestScreen()));

  /// The vehicle a finished test is kept with: the one in use – unless the
  /// car plugged in is known to be another one (its VIN is another car's,
  /// or the person said it isn't that vehicle). Then the result is kept
  /// without a vehicle rather than filed under the wrong car.
  @visibleForTesting
  static Vehicle? vehicleFor(
    VehicleRepository garage,
    VehicleCareRepository? care,
  ) {
    final v = garage.active;
    if (v == null || care?.carMatchFor(v.id) == CarMatch.different) {
      return null;
    }
    return v;
  }

  @override
  State<BatteryTestScreen> createState() => _BatteryTestScreenState();
}

class _BatteryTestScreenState extends State<BatteryTestScreen> {
  late final BatteryTestController _test;
  BatteryStepState? _lastState;

  @override
  void initState() {
    super.initState();
    final live = context.read<LiveDataController>();
    final garage = context.read<VehicleRepository>();
    // Knows whether the car plugged in is the vehicle in use.
    final care = Provider.of<VehicleCareRepository?>(context, listen: false);
    final store = context.read<BatteryTestStore>();
    // Picks up anything saved to the phone since the app opened.
    unawaited(store.load());
    _test = BatteryTestController(
      connection: context.read<ConnectionController>(),
      live: live,
      // A fault scan shares the scanner; the test waits for one to finish.
      faults: context.read<FaultScanController>(),
      store: store,
      vehicle: () => BatteryTestScreen.vehicleFor(garage, care),
      engineLastRunning: () => _lastSeenRunning(live),
      clock: widget.clock,
    )..addListener(_feedback);
  }

  /// When live data last showed the engine running, if it did recently.
  static DateTime? _lastSeenRunning(LiveDataController live) {
    final rpm = live.series[Pids.rpm];
    if (rpm == null) return null;
    for (final p in rpm.reversed) {
      if (p.value > MetricCatalog.runningRpm) return p.time;
    }
    return null;
  }

  /// A light tap when a step finishes; a firmer one when it needs a redo.
  void _feedback() {
    final s = _test.state;
    if (_lastState == BatteryStepState.measuring &&
        s != BatteryStepState.measuring) {
      _test.issue == null ? Haptics.success() : Haptics.warn();
    }
    _lastState = s;
  }

  @override
  void dispose() {
    // Hands live data back (and the demo car) even mid-measurement.
    _test
      ..removeListener(_feedback)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<BatteryTestController>.value(
      value: _test,
      child: const _Frame(),
    );
  }
}

/// App bar, body and pinned actions for wherever the test is.
class _Frame extends StatelessWidget {
  const _Frame();

  @override
  Widget build(BuildContext context) {
    final (step, lost) = context
        .select<BatteryTestController, (BatteryTestStep, bool)>(
          (c) => (c.step, c.issue == BatteryTestIssue.scannerLost),
        );
    final test = context.read<BatteryTestController>();
    final running = step.isMeasuring;
    final Widget body;
    final Widget actions;
    if (step == BatteryTestStep.results) {
      body = const _Results();
      actions = const _ResultActions();
    } else if (running && lost) {
      body = const _Lost();
      actions = const _LostActions();
    } else if (running) {
      body = const BatteryStepView();
      actions = const _StepActions();
    } else {
      body = const BatteryIntroView();
      actions = const _IntroActions();
    }
    return PopScope(
      // Mid-test, back stops the test (and hands live data back) first.
      canPop: !running,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) test.cancel();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Battery & charging'),
          leading: running
              ? IconButton(
                  tooltip: 'Stop the test',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: test.cancel,
                )
              : null,
        ),
        body: SafeArea(
          bottom: false,
          child: AnimatedSwitcher(
            duration: Motion.of(context, Motion.base),
            switchInCurve: Motion.enter,
            layoutBuilder: topAligned,
            child: KeyedSubtree(
              key: ValueKey(lost ? 'lost' : (running ? 'steps' : step.name)),
              child: body,
            ),
          ),
        ),
        bottomNavigationBar: actions,
      ),
    );
  }
}

class _IntroActions extends StatelessWidget {
  const _IntroActions();

  @override
  Widget build(BuildContext context) {
    final (canStart, waiting) = context
        .select<BatteryTestController, (bool, bool)>(
          (c) => (c.canStart, c.waitingForScan),
        );
    final busy = context.select<ConnectionController, bool>((c) => c.isBusy);
    final test = context.read<BatteryTestController>();
    return PinnedActionBar(
      children: [
        if (canStart)
          FilledButton(onPressed: test.begin, child: const Text('Start test'))
        else if (waiting)
          const _ScanFinishingButton()
        else if (busy)
          FilledButton(
            onPressed: () => ConnectScreen.open(context),
            child: const Text('View progress'),
          )
        else ...[
          FilledButton(
            onPressed: () => ConnectScreen.open(context),
            child: const Text('Connect My IQ'),
          ),
          const SizedBox(height: Space.xs),
          // Anyone without a scanner can still see how the test works.
          QuietButton(
            label: 'Try the demo IQ',
            onPressed: () => ConnectScreen.open(context, openDemo: true),
          ),
        ],
      ],
    );
  }
}

class _StepActions extends StatelessWidget {
  const _StepActions();

  @override
  Widget build(BuildContext context) {
    final (step, state, waiting) = context
        .select<
          BatteryTestController,
          (BatteryTestStep, BatteryStepState, bool)
        >((c) => (c.step, c.state, c.scanInProgress));
    final test = context.read<BatteryTestController>();
    final copy = StepCopy.of(step);
    final last = step == BatteryTestStep.load;
    return PinnedActionBar(
      children: switch (state) {
        BatteryStepState.ready => [
          if (waiting)
            const _ScanFinishingButton()
          else
            FilledButton(onPressed: test.measure, child: Text(copy.action)),
          const SizedBox(height: Space.xs),
          QuietButton(
            label: last ? 'Skip and see results' : 'Skip this step',
            onPressed: last ? test.finish : test.skip,
          ),
        ],
        BatteryStepState.measuring => [
          OutlinedButton(
            onPressed: test.cancel,
            child: const Text('Stop test'),
          ),
        ],
        BatteryStepState.done => [
          FilledButton(
            onPressed: test.next,
            child: Text(switch (step) {
              BatteryTestStep.resting => 'Next: start the engine',
              BatteryTestStep.cranking => 'Next: check charging',
              BatteryTestStep.charging => 'Next: under load',
              _ => 'See results',
            }),
          ),
          const SizedBox(height: Space.xs),
          if (step == BatteryTestStep.charging)
            QuietButton(label: 'See results now', onPressed: test.finish)
          else
            QuietButton(label: 'Measure again', onPressed: test.measure),
        ],
      },
    );
  }
}

/// In place of Start or Measure while a fault scan is still using the
/// scanner: it comes back by itself once the scan has finished.
class _ScanFinishingButton extends StatelessWidget {
  const _ScanFinishingButton();

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: const FilledButton(
      onPressed: null,
      child: Text('Finishing the fault scan…'),
    ),
  );
}

class _Results extends StatelessWidget {
  const _Results();

  @override
  Widget build(BuildContext context) {
    final (result, saveFailed) = context
        .select<BatteryTestController, (BatteryTestResult?, bool)>(
          (c) => (c.result, c.saveFailed),
        );
    if (result == null) return const SizedBox.shrink();
    return BatteryResultView(result: result, saveFailed: saveFailed);
  }
}

class _ResultActions extends StatelessWidget {
  const _ResultActions();

  @override
  Widget build(BuildContext context) {
    final test = context.read<BatteryTestController>();
    final result = context.select<BatteryTestController, BatteryTestResult?>(
      (c) => c.result,
    );
    return PinnedActionBar(
      children: [
        FilledButton(onPressed: test.done, child: const Text('Done')),
        if (result != null) ...[
          const SizedBox(height: Space.s),
          Builder(
            builder: (bctx) => OutlinedButton.icon(
              onPressed: () => shareBatteryResult(bctx, result),
              icon: const Icon(Icons.ios_share_rounded),
              label: const Text('Share result'),
            ),
          ),
        ],
      ],
    );
  }
}

/// The scanner went away mid-test.
class _Lost extends StatelessWidget {
  const _Lost();

  @override
  Widget build(BuildContext context) {
    final step = context.select<BatteryTestController, BatteryTestStep>(
      (c) => c.step,
    );
    final message = step == BatteryTestStep.cranking
        ? 'The IQ lost its connection while the engine was starting. That can '
              'happen when the voltage drops very low while starting, or if '
              'the scanner was knocked. Check it’s plugged in, reconnect and '
              'try again.'
        : 'The IQ stopped answering, so the test stopped. Check it’s plugged '
              'in firmly and switched on, then reconnect.';
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: Space.screen),
      children: [
        Semantics(
          container: true,
          liveRegion: true,
          child: EmptyState(
            icon: Icons.link_off_rounded,
            title: 'The scanner disconnected',
            message: message,
          ),
        ),
      ],
    );
  }
}

class _LostActions extends StatelessWidget {
  const _LostActions();

  @override
  Widget build(BuildContext context) {
    final has = context.select<BatteryTestController, bool>(
      (c) => c.hasReadings,
    );
    final test = context.read<BatteryTestController>();
    return PinnedActionBar(
      children: [
        if (has) ...[
          FilledButton(
            onPressed: test.finish,
            child: const Text('See results so far'),
          ),
          const SizedBox(height: Space.xs),
          QuietButton(label: 'Start again', onPressed: test.cancel),
        ] else
          FilledButton(
            onPressed: test.cancel,
            child: const Text('Start again'),
          ),
      ],
    );
  }
}
