import 'package:flutter/foundation.dart';

import '../core/config/app_config.dart';
import '../transport/ble/ble_gateway.dart';

/// Shown when the system refuses the Bluetooth permission prompt.
const String bluetoothPermissionMessage =
    'The app needs Bluetooth to find your scanner. '
    'Open Settings › ${AppConfig.displayName} › Bluetooth and allow access.';

/// Whether Bluetooth can be used, given what the radio reported. On the web
/// "unknown" only means the browser has not reported an adapter yet; its own
/// picker says so if there really is none.
bool bluetoothReady(BleAvailability a, {bool web = kIsWeb}) =>
    a == BleAvailability.poweredOn || (web && a == BleAvailability.unknown);

/// Plain-English reason Bluetooth cannot be used, or null when it can.
String? bluetoothBlockedMessage(BleAvailability a, {bool web = kIsWeb}) {
  if (bluetoothReady(a, web: web)) return null;
  return switch (a) {
    BleAvailability.poweredOff =>
      'Bluetooth is turned off. Turn it on, then search again.',
    BleAvailability.unauthorized =>
      'Bluetooth access is not allowed. Open Settings › '
          '${AppConfig.displayName} › Bluetooth.',
    BleAvailability.unsupported => 'Bluetooth is not available on this device.',
    _ => 'Bluetooth is not ready yet. Please try again.',
  };
}
