import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../dtc/dtc.dart';
import '../dtc/fault_scan_controller.dart';
import '../obd/live_data_controller.dart';
import '../obd/readiness.dart';

/// The car's own status report – the check-engine light, how many stored
/// codes it counts and its readiness self-tests (mode 01 PID 01) – as it
/// stands now: live data's when that was read after the last fault scan and
/// is still current, otherwise the scan's.
///
/// The Faults tab, the mechanic guide and reports all use this one rule, so
/// they never disagree about the light. When live data shows the light or
/// the code count changed after the scan, [changedSinceScan] says so: the
/// scan's codes are then out of date, never an all-clear.
@immutable
class CurrentMonitor {
  const CurrentMonitor({
    this.status,
    this.readAt,
    this.live = false,
    this.scanned,
    this.scannedAt,
  });

  /// Null when neither the scan nor live data has one.
  final MonitorStatus? status;

  /// When [status] was read from the car.
  final DateTime? readAt;

  /// [status] came from live data rather than the scan.
  final bool live;

  /// The last scan's own status; null when it couldn't read one or there
  /// hasn't been a scan.
  final MonitorStatus? scanned;

  /// When the last scan finished; null when there hasn't been one.
  final DateTime? scannedAt;

  /// Live data's [fresh] status (already known to be current) when it was
  /// read after the scan, or the scan has none; otherwise the scan's.
  static CurrentMonitor pick({
    MonitorStatus? scanned,
    DateTime? scannedAt,
    MonitorStatus? fresh,
    DateTime? freshAt,
  }) {
    final newer =
        fresh != null &&
        freshAt != null &&
        (scanned == null || scannedAt == null || freshAt.isAfter(scannedAt));
    return newer
        ? CurrentMonitor(
            status: fresh,
            readAt: freshAt,
            live: true,
            scanned: scanned,
            scannedAt: scannedAt,
          )
        : CurrentMonitor(
            status: scanned,
            readAt: scannedAt,
            scanned: scanned,
            scannedAt: scannedAt,
          );
  }

  /// From the app's controllers. Without live data the scan's status is
  /// used.
  static CurrentMonitor of(
    FaultScanController faults, [
    LiveDataController? live,
  ]) => pick(
    scanned: faults.monitor,
    scannedAt: faults.scannedAt,
    fresh: live?.freshMonitorStatus,
    freshAt: live?.slowValuesAt,
  );

  /// The check-engine light now; null when it hasn't been read.
  bool? get milOn => status?.milOn;

  /// How many stored codes the car counts now; null when not read.
  int? get reportedCount => status?.dtcCount;

  /// Live data read the light or the stored-code count differently after
  /// the scan, so the scan's codes no longer describe the car.
  bool get changedSinceScan {
    final now = status, before = scanned;
    return live &&
        now != null &&
        before != null &&
        (now.milOn != before.milOn || now.dtcCount != before.dtcCount);
  }

  /// Live data read the check-engine light on after a scan that read it
  /// off, so the code behind it hasn't been read yet.
  bool get lightCameOn => changedSinceScan && status!.milOn && !scanned!.milOn;

  /// Notes where the car's own report and the codes the scan read don't add
  /// up; see [crossChecks]. [now] decides whether the scan's time needs a
  /// date.
  List<String> notes({
    required FaultScanState state,
    required int storedCount,
    required int pendingCount,
    DateTime? now,
  }) {
    final changed = changedSinceScan;
    return crossChecks(
      state: state,
      storedCount: storedCount,
      pendingCount: pendingCount,
      milOn: milOn,
      reportedCount: reportedCount,
      scanMilOn: changed ? scanned!.milOn : null,
      scanReportedCount: changed ? scanned!.dtcCount : null,
      scannedAt: scannedAt,
      now: now,
    );
  }

  /// Calm notes where the car's report and the codes read disagree, from
  /// plain values so a saved report words them the same way.
  ///
  /// [milOn] and [reportedCount] are the newest reading. [scanMilOn] and
  /// [scanReportedCount] are what the scan read, given only when that newer
  /// reading differs from it: then the one note says what changed, and the
  /// scan's own cross-checks – about a moment that has passed – are left
  /// out. Otherwise these are `FaultScanChecks.notes`.
  static List<String> crossChecks({
    required FaultScanState state,
    required int storedCount,
    required int pendingCount,
    bool? milOn,
    int? reportedCount,
    bool? scanMilOn,
    int? scanReportedCount,
    DateTime? scannedAt,
    DateTime? now,
  }) {
    final change = _changeNote(
      milOn: milOn,
      reportedCount: reportedCount,
      scanMilOn: scanMilOn,
      scanReportedCount: scanReportedCount,
      scannedAt: scannedAt,
      now: now,
    );
    if (change != null) return [change];
    return FaultScanChecks.notes(
      state: state,
      storedCount: storedCount,
      pendingCount: pendingCount,
      reportedCount: reportedCount,
      milOn: milOn,
    );
  }

  static String? _changeNote({
    bool? milOn,
    int? reportedCount,
    bool? scanMilOn,
    int? scanReportedCount,
    DateTime? scannedAt,
    DateTime? now,
  }) {
    if (milOn == null ||
        reportedCount == null ||
        scanMilOn == null ||
        scanReportedCount == null) {
      return null;
    }
    final scan = scannedAt == null
        ? 'the last scan'
        : 'the last scan at ${_time(scannedAt, now ?? DateTime.now())}';
    final more = reportedCount - scanReportedCount;
    if (milOn && !scanMilOn) {
      final next = switch (more) {
        1 => 'read the new code',
        > 1 => 'read the new codes',
        _ => 'see what your car has stored',
      };
      return 'The check-engine light came on after $scan – scan again to '
          '$next.';
    }
    if (!milOn && scanMilOn) {
      return 'The check-engine light went off after $scan. That does not '
          'mean the fault is fixed – scan again to see what is stored now.';
    }
    if (more > 0) {
      return 'Your car now reports ${_codes(reportedCount)}, $more more than '
          'at $scan – scan again to read ${more == 1 ? 'it' : 'them'}.';
    }
    if (more < 0) {
      return 'Your car now reports ${_codes(reportedCount)}, ${-more} fewer '
          'than at $scan – scan again to see what is stored now.';
    }
    return null;
  }

  static String _codes(int n) => switch (n) {
    0 => 'no stored codes',
    1 => '1 stored code',
    _ => '$n stored codes',
  };

  /// "2:31 PM", or "2:31 PM, 26 Oct" on another day. A no-break space keeps
  /// "PM" with its time when the note wraps.
  static String _time(DateTime t, DateTime now) {
    final sameDay =
        t.year == now.year && t.month == now.month && t.day == now.day;
    return DateFormat(sameDay ? 'h:mm\u00a0a' : 'h:mm\u00a0a, d MMM').format(t);
  }
}
