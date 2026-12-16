import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/account/account_controller.dart';
import 'package:my_garage_hero_iq/cloud/sync_controller.dart';
import 'package:my_garage_hero_iq/core/privacy/consent_repository.dart';
import 'package:my_garage_hero_iq/history/diagnostic_report.dart';
import 'package:my_garage_hero_iq/history/history_repository.dart';
import 'package:my_garage_hero_iq/history/report_builder.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/vehicle/vehicle_repository.dart';

import '../cloud/fakes.dart';
import 'report_rig.dart';

/// One phone: its own storage, signed in with backup on.
class Phone {
  Phone._(this.history, this.sync);
  final HistoryRepository history;
  final SyncController sync;

  static Future<Phone> start(FakeCloud cloud, FakeAuth auth) async {
    final store = MemoryDocumentStore();
    final history = HistoryRepository(store);
    final vehicles = VehicleRepository(store);
    final consent = ConsentRepository(store);
    await Future.wait([history.load(), vehicles.load(), consent.load()]);
    final account = AccountController(auth);
    final sync = SyncController(
      account: account,
      consent: consent,
      vehicles: vehicles,
      history: history,
      gateway: cloud,
      store: store,
      debounce: const Duration(hours: 1),
    );
    await sync.load();
    await account.signIn('a@b.co', 'correct-horse');
    await consent.set(ConsentKind.cloudBackup, true);
    return Phone._(history, sync);
  }
}

void main() {
  test('a full report restores on another phone with every part', () async {
    final cloud = FakeCloud();
    final auth = FakeAuth();
    final first = await Phone.start(cloud, auth);
    final report = richReport(withAi: true);
    await first.history.save(report);
    await first.sync.syncNow();
    expect(cloud.reports.keys, [report.id]);

    // What the backend stores and returns is JSON.
    for (final id in cloud.reports.keys.toList()) {
      cloud.reports[id] = Map<String, Object?>.from(
        jsonDecode(jsonEncode(cloud.reports[id])) as Map,
      );
    }

    final second = await Phone.start(cloud, auth);
    await second.sync.syncNow();
    final restored = second.history.byId(report.id)!;
    expect(restored.schema, DiagnosticReport.currentSchema);
    expect(restored.readiness!.notReadyCount, report.readiness!.notReadyCount);
    expect(restored.freezeFrame!.triggerCode, 'P0301');
    expect(restored.trip!.distanceKm, report.trip!.distanceKm);
    expect(restored.health!.score, report.health!.score);
    expect(restored.calculated.length, 2);
    expect(ReportBuilder.toText(restored), ReportBuilder.toText(report));
    first.sync.dispose();
    second.sync.dispose();
  });

  test('a report backed up by the previous version still restores', () async {
    final cloud = FakeCloud();
    final auth = FakeAuth();
    final old = legacyJson();
    cloud.reports[old['id'] as String] = {
      'id': old['id'],
      'created_at': '2026-05-01T09:00:00.000Z',
      'is_simulated': false,
      'code_count': 1,
      'mil_on': true,
      'data': old,
    };
    final phone = await Phone.start(cloud, auth);
    await phone.sync.syncNow();
    final r = phone.history.byId('legacy-1')!;
    expect(r.schema, 1);
    expect(r.storedCodes.single.code, 'P0301');
    expect(r.readiness, isNull);
    phone.sync.dispose();
  });
}
