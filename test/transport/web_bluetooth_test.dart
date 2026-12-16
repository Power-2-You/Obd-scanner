import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/device/discovered_device.dart';
import 'package:my_garage_hero_iq/transport/ble/ble_gateway.dart';
import 'package:my_garage_hero_iq/transport/ble/ble_profiles.dart';

void main() {
  test('a browser-picked device with no services becomes a candidate', () {
    const hit = BleScanHit(
      deviceId: 'abc',
      name: 'Some Scanner',
      rssi: null,
      serviceUuids: [],
      manufacturerIds: [],
    );
    final d = DiscoveredDevice.fromScan(hit);
    final c = d.asCandidate();
    expect(c.compatibility, DeviceCompatibility.likelyScanner);
    expect(c.id, d.id);
    expect(c.name, d.name);
  });

  test('every documented profile service can be declared to the browser', () {
    // Web Bluetooth refuses services that were not declared up front, so the
    // list passed as optionalServices must cover every profile we can write to.
    final declared = BleProfiles.serviceUuids.toSet();
    for (final p in BleProfiles.documented) {
      expect(declared, contains(p.serviceUuid));
    }
    expect(declared, isNotEmpty);
  });
}
