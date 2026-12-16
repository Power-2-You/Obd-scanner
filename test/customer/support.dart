import 'package:my_garage_hero_iq/account/account_controller.dart';
import 'package:my_garage_hero_iq/cloud/cloud_gateway.dart';
import 'package:my_garage_hero_iq/core/privacy/consent_repository.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/customer/customer_repository.dart';
import 'package:my_garage_hero_iq/customer/customer_sync.dart';
import 'package:my_garage_hero_iq/customer/lead_service.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

import '../cloud/fakes.dart';

/// A clock the test moves by hand.
class TestClock {
  TestClock([DateTime? start]) : now = start ?? DateTime(2026, 11, 2, 9);
  DateTime now;
  DateTime call() => now;
  void advance(Duration d) => now = now.add(d);
}

/// Records every telemetry event so tests can check what would be sent.
class RecordingSink implements TelemetrySink {
  final events = <({String name, Map<String, Object> props})>[];

  @override
  void event(String name, Map<String, Object> properties) =>
      events.add((name: name, props: properties));

  @override
  void error(Object error, StackTrace? stack, {String? context}) {}

  Iterable<String> get names => events.map((e) => e.name);
}

class FakeLeadRemote implements LeadRemote {
  bool available = true;
  final sent = <Map<String, Object?>>[];
  FunctionResult Function(Map<String, Object?> body) answer = (_) =>
      const FunctionResult(200, {'ok': true, 'status': 'subscribed'});

  @override
  bool get isAvailable => available;

  @override
  Future<FunctionResult> send(Map<String, Object?> body) async {
    sent.add(body);
    return answer(body);
  }
}

/// Everything a customer-data test needs, wired the way AppServices wires it.
class Harness {
  Harness._(
    this.store,
    this.clock,
    this.sink,
    this.cloud,
    this.auth,
    this.account,
    this.consent,
    this.customer,
    this.sync,
  );

  final MemoryDocumentStore store;
  final TestClock clock;
  final RecordingSink sink;
  final FakeCloud cloud;
  final FakeAuth auth;
  final AccountController account;
  final ConsentRepository consent;
  final CustomerRepository customer;
  final CustomerSync sync;

  static Future<Harness> create({
    MemoryDocumentStore? store,
    TestClock? clock,
    FakeCloud? cloud,
    FakeAuth? auth,
    Duration debounce = const Duration(hours: 1),
  }) async {
    final s = store ?? MemoryDocumentStore();
    final c = clock ?? TestClock();
    final sink = RecordingSink();
    final cl = cloud ?? FakeCloud();
    final au = auth ?? FakeAuth();
    final account = AccountController(au);
    final consent = ConsentRepository(s);
    await consent.load();
    final customer = CustomerRepository(
      s,
      telemetry: Telemetry(log: DiagnosticLog(), sink: sink),
      clock: c.call,
    );
    await customer.load();
    final sync = CustomerSync(
      account: account,
      consent: consent,
      customer: customer,
      gateway: cl,
      store: s,
      debounce: debounce,
      settle: debounce,
      backoff: [debounce],
    );
    await sync.load();
    return Harness._(s, c, sink, cl, au, account, consent, customer, sync);
  }

  Future<void> signIn([String email = 'tom@example.com']) async {
    await account.signIn(email, 'correct-horse');
    // The sync links the account on the next microtask turn.
    await Future<void>.delayed(Duration.zero);
  }

  Future<void> backupOn() => consent.set(ConsentKind.cloudBackup, true);

  void dispose() => sync.dispose();
}
