import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/ble/ble_elm_transport.dart';
import 'package:my_garage_hero_iq/transport/ble/ble_gateway.dart';

import 'connection_harness.dart';

/// A store whose writes fail like a full or read-only disk would.
class _BrokenStore extends MemoryDocumentStore {
  @override
  Future<void> write(String key, Object json) async =>
      throw const _DiskError('No space left on device');
}

class _DiskError implements Exception {
  const _DiskError(this.message);
  final String message;
  @override
  String toString() => 'FileSystemException: $message';
}

Matcher _transportFailure(TransportFailure f) =>
    isA<TransportException>().having((e) => e.failure, 'failure', f);

void main() {
  group('Remembering the scanner is best effort', () {
    test(
      'a failing settings write does not tear down a verified link',
      () async {
        final h = ConnectionHarness(store: _BrokenStore());
        await h.controller.connectBle(h.device);
        expect(h.controller.error, isNull);
        expect(h.controller.phase, ConnectionPhase.ready);
        expect(h.controller.isLinked, isTrue);
        expect(
          h.log.entries.any((e) => e.message.contains('Could not remember')),
          isTrue,
        );
      },
    );

    test('and when it works the scanner is remembered', () async {
      final h = ConnectionHarness();
      await h.controller.connectBle(h.device);
      expect(h.controller.isReady, isTrue);
      expect(h.settings.savedDevice?.id, ConnectionHarness.deviceId);
    });
  });

  group('A dropped link releases everything it held', () {
    test('channel closed, transport disposed, listener removed', () async {
      final h = ConnectionHarness();
      await h.controller.connectBle(h.device);
      expect(h.controller.isReady, isTrue);
      final session = h.controller.session!;
      final transport = h.controller.transport! as BleElmTransport;

      await h.gateway.disconnect(ConnectionHarness.deviceId); // link drops
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(h.controller.phase, ConnectionPhase.failed);
      expect(h.controller.session, isNull);
      // The old channel no longer listens: it refuses work as "closed".
      await expectLater(
        session.channel.send('ATI'),
        throwsA(
          isA<ObdException>().having(
            (e) => e.userMessage,
            'message',
            contains('session closed'),
          ),
        ),
      );
      // Transport streams are closed (a disposed broadcast stream is done).
      final done = Completer<void>();
      transport.incoming.listen((_) {}, onDone: done.complete);
      await done.future.timeout(const Duration(seconds: 1));
    });

    test(
      'reconnecting after a drop works and leaves one live channel',
      () async {
        final h = ConnectionHarness();
        await h.controller.connectBle(h.device);
        await h.gateway.disconnect(ConnectionHarness.deviceId);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await h.controller.connectBle(h.device);
        expect(h.controller.isReady, isTrue);
        final r = await h.controller.channel!.send('ATRV');
        expect(r.isOk, isTrue);
      },
    );
  });

  group('Saved-device connect checks Bluetooth first', () {
    test(
      'permission denied gives the permission message, not "could not connect"',
      () async {
        final h = ConnectionHarness();
        h.gateway
          ..permissionError = Exception('denied')
          ..connectError = Exception('not authorised');
        await h.controller.connectSavedBle(h.saved);

        expect(h.controller.phase, ConnectionPhase.failed);
        expect(
          h.controller.error,
          _transportFailure(TransportFailure.permissionDenied),
        );
        expect(h.controller.error!.userMessage, contains('Settings'));
        expect(h.gateway.connectCalls, 0); // never reached the radio
      },
    );

    test('Bluetooth switched off is named as such', () async {
      final h = ConnectionHarness();
      h.gateway.availabilityValue = BleAvailability.poweredOff;
      await h.controller.connectSavedBle(h.saved);
      expect(
        h.controller.error,
        _transportFailure(TransportFailure.bluetoothOff),
      );
      expect(h.controller.error!.userMessage, contains('turned off'));
      expect(h.gateway.connectCalls, 0);
    });

    test('with Bluetooth ready it connects as before', () async {
      final h = ConnectionHarness();
      await h.controller.connectSavedBle(h.saved);
      expect(h.controller.isReady, isTrue);
      expect(h.gateway.permissionRequests, 1);
    });
  });

  group('Connect attempts that never complete', () {
    test('a failed BLE connect is cancelled at the radio', () async {
      final h = ConnectionHarness();
      h.gateway.connectError = TimeoutException('connect timed out');
      await h.controller.connectBle(h.device);
      expect(h.controller.phase, ConnectionPhase.failed);
      expect(h.gateway.disconnectCalls, greaterThanOrEqualTo(1));
      expect(h.gateway.connected, isFalse);
    });

    test('a late link from a cancelled attempt is dropped', () async {
      final h = ConnectionHarness();
      final gate = Completer<void>();
      h.gateway.connectGate = gate;
      final attempt = h.controller.connectBle(h.device); // stuck connecting
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await h.controller.disconnect(); // the user backs out
      expect(h.controller.phase, ConnectionPhase.idle);
      gate.complete(); // the radio connects after all
      await attempt;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      // Nobody owns that link, so it must not stay up behind the app's back.
      expect(h.gateway.connected, isFalse);
      expect(h.controller.phase, ConnectionPhase.idle);
    });

    test('a replaced attempt never drops the newer attempt\'s link', () async {
      final h = ConnectionHarness();
      final gate = Completer<void>();
      h.gateway.connectGate = gate;
      final first = h.controller.connectBle(h.device); // stuck connecting
      await Future<void>.delayed(const Duration(milliseconds: 20));
      h.gateway.connectGate = null;
      await h.controller.connectBle(h.device); // replaces it, same device
      expect(h.controller.isReady, isTrue);
      gate.complete(); // the first radio connect finally returns
      await first;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(h.controller.isReady, isTrue);
      expect(h.gateway.connected, isTrue);
    });
  });
}
