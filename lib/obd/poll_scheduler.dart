import 'pids.dart';

/// What came back when a parameter was asked for.
enum PollOutcome {
  /// The vehicle gave a value.
  value,

  /// The module rejected the request (negative response).
  unsupported,

  /// No usable answer: NO DATA, a read error or a timeout.
  missed,
}

/// Decides which parameters to read in each polling cycle, so fast-moving
/// values stay current while slower ones share a slow Bluetooth link evenly
/// (each request costs about 50–150 ms on real hardware).
///
/// * [PidTier.realtime] – every cycle.
/// * [PidTier.normal] – a third of them each cycle, so each is read every
///   3rd cycle.
/// * [PidTier.slow] – a fifteenth of them each cycle (each every 15th
///   cycle), plus up to [firstReadsPerCycle] not yet read, so a new
///   connection fills in within a few cycles instead of fifteen.
/// * [PidTier.once] – one per cycle until each has answered; a read that
///   failed is tried again, up to [onceAttempts] times per connection (and
///   afresh after [retryOnce]).
///
/// A parameter that misses [missesBeforeBackoff] times in a row is only
/// tried again after [backoffCycles] cycles, so one silent parameter cannot
/// slow every cycle down. It returns to its normal pace once it answers.
///
/// Pure logic with no I/O; [LiveDataController] owns one per connection.
class PollScheduler {
  PollScheduler({
    this.firstReadsPerCycle = 2,
    this.missesBeforeBackoff = 2,
    this.backoffCycles = 15,
    this.onceAttempts = 2,
  });

  final int firstReadsPerCycle;
  final int missesBeforeBackoff;
  final int backoffCycles;
  final int onceAttempts;

  final Set<int> _asked = {};
  final Set<int> _onceDone = {};
  final Map<int, int> _onceTries = {};
  final Map<int, int> _misses = {};
  final Map<int, int> _resumeAt = {};

  /// Forgets everything, for a new connection.
  void reset() {
    _asked.clear();
    _onceDone.clear();
    _onceTries.clear();
    _misses.clear();
    _resumeAt.clear();
  }

  /// Whether a once-per-connection parameter still needs reading.
  bool wantsOnce(int pid) =>
      !_onceDone.contains(pid) && (_onceTries[pid] ?? 0) < onceAttempts;

  /// Reads once-per-connection [pid] again, with its full [onceAttempts]:
  /// for a fact whose reading could no longer be confirmed.
  void retryOnce(int pid) {
    _onceDone.remove(pid);
    _onceTries.remove(pid);
  }

  /// True while [pid] is being skipped after repeated misses.
  bool isBackedOff(int pid, int cycle) => cycle < (_resumeAt[pid] ?? 0);

  /// The parameters from [pids] (in display order) to read in [cycle]:
  /// realtime first, then normal, slow and once-per-connection ones.
  List<int> plan(int cycle, List<int> pids) {
    final realtime = <int>[];
    final normal = <int>[];
    final slow = <int>[];
    int? once;
    for (final pid in pids) {
      switch (Pids.all[pid]?.tier ?? PidTier.realtime) {
        case PidTier.realtime:
          if (!isBackedOff(pid, cycle)) realtime.add(pid);
        case PidTier.normal:
          normal.add(pid);
        case PidTier.slow:
          slow.add(pid);
        case PidTier.once:
          if (once == null && wantsOnce(pid)) once = pid;
      }
    }
    final out = [...realtime];
    final normalPeriod = PidTier.normal.periodCycles;
    for (var i = 0; i < normal.length; i++) {
      if (i % normalPeriod == cycle % normalPeriod &&
          !isBackedOff(normal[i], cycle)) {
        out.add(normal[i]);
      }
    }
    final slowPeriod = PidTier.slow.periodCycles;
    for (var i = 0; i < slow.length; i++) {
      if (i % slowPeriod == cycle % slowPeriod &&
          !isBackedOff(slow[i], cycle)) {
        out.add(slow[i]);
      }
    }
    // First reads come from the end of the list, away from the next few
    // cycles' turns, so nothing is read twice in a row.
    var firsts = 0;
    for (var i = slow.length - 1; i >= 0; i--) {
      if (firsts >= firstReadsPerCycle) break;
      final pid = slow[i];
      if (_asked.contains(pid) || out.contains(pid)) continue;
      out.add(pid);
      firsts++;
    }
    if (once != null) out.add(once);
    return out;
  }

  /// Records what came back for [pid] in [cycle].
  void record(int pid, int cycle, PollOutcome outcome) {
    _asked.add(pid);
    if (Pids.all[pid]?.tier == PidTier.once) {
      _onceTries[pid] = (_onceTries[pid] ?? 0) + 1;
      // A rejection is a final answer too; only a miss is worth a retry.
      if (outcome != PollOutcome.missed) _onceDone.add(pid);
      return;
    }
    if (outcome == PollOutcome.value) {
      _misses.remove(pid);
      _resumeAt.remove(pid);
      return;
    }
    final misses = (_misses[pid] ?? 0) + 1;
    _misses[pid] = misses;
    if (misses >= missesBeforeBackoff) _resumeAt[pid] = cycle + backoffCycles;
  }
}
