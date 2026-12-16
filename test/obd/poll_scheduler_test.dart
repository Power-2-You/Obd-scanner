import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/obd/poll_scheduler.dart';

const realtime = [Pids.rpm, Pids.speed];
const normal = [
  Pids.intakeAirTemp,
  Pids.oilTemp,
  Pids.runTime,
  Pids.stftB1,
  Pids.ltftB1,
  Pids.timingAdvance,
];
const slow = [
  Pids.fuelLevel,
  Pids.ambientTemp,
  Pids.odometer,
  Pids.baroPressure,
];
const once = [Pids.obdStandard, Pids.fuelType];
const all = [...realtime, ...normal, ...slow, ...once];

/// Runs [cycles] cycles in which every request is answered (or as
/// [outcome] says), returning how often each PID was read and the plan of
/// each cycle.
(Map<int, int>, List<List<int>>) run(
  PollScheduler s,
  int cycles, {
  List<int> pids = all,
  PollOutcome Function(int pid, int cycle)? outcome,
}) {
  final reads = <int, int>{};
  final plans = <List<int>>[];
  for (var c = 0; c < cycles; c++) {
    final plan = s.plan(c, pids);
    plans.add(plan);
    for (final pid in plan) {
      reads[pid] = (reads[pid] ?? 0) + 1;
      s.record(pid, c, outcome?.call(pid, c) ?? PollOutcome.value);
    }
  }
  return (reads, plans);
}

void main() {
  test(
    'realtime every cycle, normal every 3rd, slow every 15th, once once',
    () {
      final (reads, _) = run(PollScheduler(), 30);
      for (final pid in realtime) {
        expect(reads[pid], 30, reason: Pids.hex(pid));
      }
      for (final pid in normal) {
        expect(reads[pid], 10, reason: Pids.hex(pid));
      }
      for (final pid in slow) {
        // Every 15th cycle, plus at most one early first read.
        expect(reads[pid], inInclusiveRange(2, 3), reason: Pids.hex(pid));
      }
      for (final pid in once) {
        expect(reads[pid], 1, reason: Pids.hex(pid));
      }
    },
  );

  test('realtime values come first in each cycle', () {
    final plan = PollScheduler().plan(0, all.reversed.toList());
    expect(plan.take(2).toSet(), realtime.toSet());
  });

  test('a new connection fills in the slow values within a few cycles', () {
    final s = PollScheduler();
    final seen = <int>{};
    for (var c = 0; c < 3; c++) {
      final plan = s.plan(c, all);
      seen.addAll(plan);
      for (final pid in plan) {
        s.record(pid, c, PollOutcome.value);
      }
    }
    expect(seen.containsAll(slow), isTrue);
  });

  test('the work is spread evenly over cycles', () {
    final many = [...Pids.allLive.where((p) => !once.contains(p))];
    final (_, plans) = run(PollScheduler(), 45, pids: many);
    // Ignore the first cycles, which also fill in slow values.
    final sizes = plans.skip(15).map((p) => p.length).toList();
    final spread =
        sizes.reduce((a, b) => a > b ? a : b) -
        sizes.reduce((a, b) => a < b ? a : b);
    expect(spread, lessThanOrEqualTo(2), reason: '$sizes');
  });

  test('a once-per-connection read that missed is tried once more', () {
    final s = PollScheduler();
    final (reads, _) = run(
      s,
      20,
      pids: const [Pids.obdStandard],
      outcome: (_, _) => PollOutcome.missed,
    );
    expect(reads[Pids.obdStandard], 2);
    expect(s.wantsOnce(Pids.obdStandard), isFalse);
  });

  test('a rejected once-per-connection read is not repeated', () {
    final (reads, _) = run(
      PollScheduler(),
      10,
      pids: const [Pids.fuelType],
      outcome: (_, _) => PollOutcome.unsupported,
    );
    expect(reads[Pids.fuelType], 1);
  });

  test('a parameter that keeps missing is backed off, then resumes', () {
    final s = PollScheduler();
    // RPM misses in cycles 0 and 1, then answers again.
    final (reads, plans) = run(
      s,
      20,
      pids: const [Pids.rpm, Pids.speed],
      outcome: (pid, c) =>
          pid == Pids.rpm && c < 2 ? PollOutcome.missed : PollOutcome.value,
    );
    for (var c = 2; c < 16; c++) {
      expect(plans[c], isNot(contains(Pids.rpm)), reason: 'cycle $c');
      expect(plans[c], contains(Pids.speed));
    }
    expect(plans[16], contains(Pids.rpm));
    expect(plans[19], contains(Pids.rpm), reason: 'answered again at 16');
    expect(reads[Pids.speed], 20);
    expect(s.isBackedOff(Pids.rpm, 19), isFalse);
  });

  test('reset forgets everything for a new connection', () {
    final s = PollScheduler();
    run(s, 5, outcome: (pid, _) => PollOutcome.missed);
    expect(s.wantsOnce(Pids.obdStandard), isFalse);
    expect(s.isBackedOff(Pids.rpm, 5), isTrue);
    s.reset();
    expect(s.wantsOnce(Pids.obdStandard), isTrue);
    expect(s.isBackedOff(Pids.rpm, 5), isFalse);
  });
}
