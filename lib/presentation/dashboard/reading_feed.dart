import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../device/connection_controller.dart';
import '../../obd/derived_metrics.dart';
import '../../obd/live_data_controller.dart';
import '../../obd/trip_computer.dart';
import 'readings.dart';

/// One listenable for everything the dashboard shows, plus the short
/// histories the live-data controller does not keep itself: the calculated
/// values ([DerivedMetrics]) and the scanner's own port voltage.
///
/// It notifies whenever live data or the trip change, and when [refresh] is
/// called because time alone may have made a reading out of date. Samples
/// come only from current readings – one per answered polling cycle (the
/// port voltage each time the scanner measures it) – and are cleared when a
/// new connection starts, exactly like the controller's own series.
class ReadingFeed extends ChangeNotifier {
  ReadingFeed(this.live, this.trip) {
    live.addListener(_onLive);
    trip.addListener(_changed);
  }

  /// The feed of the app's live-data controller, created on first use and
  /// kept for as long as that controller.
  static ReadingFeed of(BuildContext context) {
    final live = Provider.of<LiveDataController>(context, listen: false);
    return _feeds[live] ??= ReadingFeed(
      live,
      Provider.of<TripComputer>(context, listen: false),
    );
  }

  static final Expando<ReadingFeed> _feeds = Expando('ReadingFeed');

  final LiveDataController live;
  final TripComputer trip;

  final Map<String, List<TimedValue>> _series = {};
  final Map<String, PidStats> _stats = {};
  DateTime? _session;
  int? _cycle;
  DateTime? _slowAt;
  Readings? _readings;

  /// What every reading shows right now, worked out once per change.
  Readings get readings => _readings ??= Readings(this);

  /// Timestamped values of a calculated reading or the port voltage this
  /// connection, oldest first.
  List<TimedValue> seriesOf(String key) => _series[key] ?? const [];

  /// Lowest, highest and average of [seriesOf].
  PidStats? statsOf(String key) => _stats[key];

  /// The latest values of [key], for a sparkline.
  List<double>? historyOf(String key) {
    final s = _series[key];
    if (s == null || s.isEmpty) return null;
    final from = math.max(0, s.length - LiveDataController.historyLength);
    return [for (var i = from; i < s.length; i++) s[i].value];
  }

  /// Re-checks every reading's age; nothing new has to have arrived.
  void refresh() => _changed();

  void _onLive() {
    final c = live.connection;
    final starting =
        c.phase == ConnectionPhase.idle ||
        c.phase == ConnectionPhase.connecting;
    if (starting || c.connectedAt != _session) {
      _session = c.connectedAt;
      _series.clear();
      _stats.clear();
      _cycle = null;
      _slowAt = null;
    }
    // One sample per answered cycle, taken when the cycle has finished.
    if (live.cycles != _cycle) {
      _cycle = live.cycles;
      final at = live.lastUpdate;
      if (at != null && live.cycles > 0) {
        final values = DerivedMetrics.all(
          live.freshValueByKey,
          fuelTypeCode: live.fuelTypeCode,
        );
        for (final d in values.values) {
          final v = d.value;
          if (v != null && v.isFinite) _add(d.key, at, v);
        }
      }
    }
    final slowAt = live.slowValuesAt;
    if (slowAt != null && slowAt != _slowAt) {
      _slowAt = slowAt;
      final v = live.adapterVoltage;
      if (v != null) _add(LiveDataController.adapterVoltageKey, slowAt, v);
    }
    _changed();
  }

  void _add(String key, DateTime at, double v) {
    final points = _series.putIfAbsent(key, () => <TimedValue>[]);
    points.add(TimedValue(at, v));
    final cutoff = at.subtract(LiveDataController.seriesWindow);
    var drop = 0;
    while (drop < points.length &&
        (points.length - drop > LiveDataController.seriesCapacity ||
            points[drop].time.isBefore(cutoff))) {
      drop++;
    }
    if (drop > 0) points.removeRange(0, drop);
    _stats[key] = _stats[key]?.add(v) ?? PidStats.first(v);
  }

  void _changed() {
    _readings = null;
    notifyListeners();
  }
}

/// Rebuilds [builder] only when [select] gives a different value, so a tile
/// whose reading did not change is left alone on a polling cycle. While its
/// page is hidden (another tab, or a screen pushed over it) it does no work
/// and catches up when shown again.
class FeedSelector<T> extends StatefulWidget {
  const FeedSelector({super.key, required this.select, required this.builder});

  final T Function(Readings readings) select;
  final Widget Function(BuildContext context, T value) builder;

  @override
  State<FeedSelector<T>> createState() => _FeedSelectorState<T>();
}

class _FeedSelectorState<T> extends State<FeedSelector<T>> {
  ReadingFeed? _feed;
  late T _value;
  bool _onstage = true;
  bool _dirty = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final feed = ReadingFeed.of(context);
    if (!identical(feed, _feed)) {
      _feed?.removeListener(_changed);
      _feed = feed..addListener(_changed);
      _value = widget.select(feed.readings);
      _dirty = false;
    }
    _onstage = isOnstage(context);
    if (_onstage && _dirty) {
      _dirty = false;
      _value = widget.select(feed.readings);
    }
  }

  @override
  void didUpdateWidget(covariant FeedSelector<T> old) {
    super.didUpdateWidget(old);
    _value = widget.select(_feed!.readings);
  }

  void _changed() {
    if (!_onstage) {
      _dirty = true;
      return;
    }
    final v = widget.select(_feed!.readings);
    if (v != _value) setState(() => _value = v);
  }

  @override
  void dispose() {
    _feed?.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _value);
}

/// Whether [context] is on screen: not in a hidden tab and not under another
/// route. Establishes a dependency, so callers hear when it changes.
bool isOnstage(BuildContext context) =>
    TickerMode.valuesOf(context).enabled && Visibility.of(context);

/// While its page is on screen and a scanner is connected, re-checks every
/// reading once a second, so a value that stops updating is marked out of
/// date even when nothing new arrives.
class FreshnessTicker extends StatefulWidget {
  const FreshnessTicker({super.key, required this.child});
  final Widget child;

  static const Duration period = Duration(seconds: 1);

  @override
  State<FreshnessTicker> createState() => _FreshnessTickerState();
}

class _FreshnessTickerState extends State<FreshnessTicker> {
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final feed = ReadingFeed.of(context);
    if (isOnstage(context)) {
      _timer ??= Timer.periodic(FreshnessTicker.period, (_) {
        if (feed.live.connection.isReady) feed.refresh();
      });
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
