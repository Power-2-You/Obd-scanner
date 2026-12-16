import 'package:flutter/foundation.dart';

import '../../storage/document_store.dart';
import '../../transport/obd_transport.dart';

/// The last scanner that connected AND identified successfully.
@immutable
class SavedDevice {
  const SavedDevice({required this.kind, required this.id, required this.name});
  final TransportKind kind;

  /// BLE device id (iOS: per-app UUID) or host:port for Wi-Fi.
  final String id;
  final String name;

  Map<String, Object> toJson() => {'kind': kind.name, 'id': id, 'name': name};

  static SavedDevice? fromJson(Object? j) {
    if (j is! Map) return null;
    try {
      return SavedDevice(
        kind: TransportKind.values.byName(j['kind'] as String),
        id: j['id'] as String,
        name: j['name'] as String,
      );
    } catch (_) {
      return null;
    }
  }
}

class SettingsRepository extends ChangeNotifier {
  SettingsRepository(this._store);

  final DocumentStore _store;
  static const _key = 'settings';

  bool onboardingComplete = false;

  /// The person has been told what the AI mechanic sends to a third-party AI
  /// service and chose to continue. Asked once, before the first question.
  bool aiDisclosureAccepted = false;

  /// The person has read the one-time "live data is for when you're parked"
  /// notice the dashboard shows the first time live data starts, and put it
  /// away. The short reminder under the dials stays.
  bool liveDataSafetySeen = false;
  SavedDevice? savedDevice;
  int pollingIntervalMs = 1000;
  String wifiHost = '192.168.0.10';
  int wifiPort = 35000;

  /// Metric keys pinned to the top of the dashboard, in order. A pinned
  /// reading the connected vehicle does not report is simply not shown.
  List<String> dashboardPins = defaultDashboardPins;
  bool loaded = false;

  /// What the dashboard pins until the person chooses their own.
  static const List<String> defaultDashboardPins = [
    'coolant_temp',
    'module_voltage',
    'fuel_level',
    'engine_load',
    'boost_pressure',
    'fuel_economy',
  ];

  /// Transient (not persisted): open the connect screen when home appears.
  bool openConnectOnHome = false;

  Future<void> load() async {
    try {
      final j = await _store.read(_key);
      if (j is Map) {
        onboardingComplete = j['onboardingComplete'] == true;
        aiDisclosureAccepted = j['aiDisclosureAccepted'] == true;
        liveDataSafetySeen = j['liveDataSafetySeen'] == true;
        savedDevice = SavedDevice.fromJson(j['savedDevice']);
        pollingIntervalMs = (j['pollingIntervalMs'] as num?)?.toInt() ?? 1000;
        wifiHost = j['wifiHost'] as String? ?? wifiHost;
        wifiPort = (j['wifiPort'] as num?)?.toInt() ?? wifiPort;
        final pins = j['dashboardPins'];
        if (pins is List) {
          dashboardPins = List.unmodifiable(pins.whereType<String>().toSet());
        }
      }
    } catch (_) {
      // Corrupt settings fall back to defaults.
    }
    loaded = true;
    notifyListeners();
  }

  Future<void> _save({bool notify = true}) async {
    // Listeners hear about the change even if the write fails: the new value
    // is already in memory, and a screen waiting on it must not look stuck.
    try {
      await _store.write(_key, {
        'onboardingComplete': onboardingComplete,
        'aiDisclosureAccepted': aiDisclosureAccepted,
        'liveDataSafetySeen': liveDataSafetySeen,
        if (savedDevice != null) 'savedDevice': savedDevice!.toJson(),
        'pollingIntervalMs': pollingIntervalMs,
        'wifiHost': wifiHost,
        'wifiPort': wifiPort,
        'dashboardPins': dashboardPins,
      });
    } finally {
      if (notify) notifyListeners();
    }
  }

  bool isPinned(String metricKey) => dashboardPins.contains(metricKey);

  /// Replaces the pinned readings (duplicates are dropped, order is kept).
  Future<void> setDashboardPins(List<String> metricKeys) async {
    dashboardPins = List.unmodifiable(metricKeys.toSet());
    await _save();
  }

  /// Pins [metricKey] to the end of the dashboard's pinned readings, or
  /// unpins it.
  Future<void> setPinned(String metricKey, bool pinned) {
    if (pinned == isPinned(metricKey)) return Future.value();
    return setDashboardPins(
      pinned
          ? [...dashboardPins, metricKey]
          : [
              for (final k in dashboardPins)
                if (k != metricKey) k,
            ],
    );
  }

  Future<void> resetDashboardPins() => setDashboardPins(defaultDashboardPins);

  Future<void> completeOnboarding() async {
    onboardingComplete = true;
    await _save();
  }

  Future<void> acceptAiDisclosure() async {
    aiDisclosureAccepted = true;
    await _save();
  }

  /// Puts the one-time live-data notice away. It leaves the screen at once,
  /// even if the phone then fails to save that it was read (it would only
  /// come back on the next launch).
  Future<void> acknowledgeLiveDataSafety() async {
    if (liveDataSafetySeen) return;
    liveDataSafetySeen = true;
    notifyListeners();
    await _save(notify: false);
  }

  Future<void> rememberDevice(SavedDevice? d) async {
    savedDevice = d;
    await _save();
  }

  Future<void> setPollingInterval(int ms) async {
    pollingIntervalMs = ms;
    await _save();
  }

  Future<void> setWifiEndpoint(String host, int port) async {
    wifiHost = host;
    wifiPort = port;
    await _save();
  }
}
