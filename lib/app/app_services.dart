import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import '../account/account_controller.dart';
import '../account/auth_service.dart';
import '../account/secure_session_storage.dart';
import '../account/supabase_auth_service.dart';
import '../ai/ai_mechanic_controller.dart';
import '../ai/ai_mechanic_service.dart';
import '../cloud/cloud_gateway.dart';
import '../cloud/cloud_telemetry_sink.dart';
import '../cloud/diagnostic_contributor.dart';
import '../cloud/sync_controller.dart';
import '../core/config/app_config.dart';
import '../shop/shop_controller.dart';
import '../shop/shop_service.dart';
import '../core/privacy/consent_repository.dart';
import '../core/settings/settings_repository.dart';
import '../core/telemetry/diagnostic_log.dart';
import '../core/telemetry/telemetry.dart';
import '../customer/account_guard.dart';
import '../customer/customer_repository.dart';
import '../customer/customer_sync.dart';
import '../customer/lead_service.dart';
import '../device/connection_controller.dart';
import '../device/device_discovery.dart';
import '../device/milestone_runner.dart';
import '../dtc/fault_scan_controller.dart';
import '../history/history_repository.dart';
import '../obd/live_data_controller.dart';
import '../obd/trip_computer.dart';
import '../storage/document_store.dart';
import '../storage/platform_store.dart';
import '../transport/ble/ble_gateway.dart';
import '../vehicle/battery/battery_test_store.dart';
import '../vehicle/care/vehicle_care_repository.dart';
import '../vehicle/vehicle_repository.dart';

/// Composition root: creates every service once and wires dependencies.
class AppServices {
  AppServices._({
    required this.store,
    required this.log,
    required this.telemetry,
    required this.settings,
    required this.vehicles,
    required this.care,
    required this.batteryTests,
    required this.history,
    required this.discovery,
    required this.connection,
    required this.live,
    required this.trip,
    required this.faults,
    required this.milestone,
    required this.ai,
    required this.consent,
    required this.account,
    required this.cloud,
    required this.sync,
    required this.contributor,
    required this.shop,
    required this.customer,
    required this.customerSync,
    required this.lead,
    this.usingTemporaryStorage = false,
  });

  /// The app's on-phone document store, for features that keep their own
  /// small records.
  final DocumentStore store;
  final DiagnosticLog log;
  final Telemetry telemetry;
  final SettingsRepository settings;
  final VehicleRepository vehicles;
  final VehicleCareRepository care;

  /// Battery and charging test results, kept only on this phone. One store
  /// for the whole app, so every screen shows the same results as they
  /// change.
  final BatteryTestStore batteryTests;
  final HistoryRepository history;
  final DeviceDiscovery discovery;
  final ConnectionController connection;
  final LiveDataController live;

  /// Live trip summary (distance, time, fuel) for the current connection.
  final TripComputer trip;
  final FaultScanController faults;
  final MilestoneRunner milestone;
  final AiMechanicController ai;
  final ConsentRepository consent;
  final AccountController account;
  final CloudGateway cloud;
  final SyncController sync;
  final DiagnosticContributor contributor;
  final ShopController shop;
  final CustomerRepository customer;
  final CustomerSync customerSync;
  final LeadService lead;

  /// True when the phone's storage could not be opened, so this session runs
  /// on memory only: nothing saved now will survive closing the app.
  final bool usingTemporaryStorage;
  bool _storageNoticeShown = false;

  /// Returns true exactly once when the UI should calmly tell the user that
  /// this session's data will not be kept (see [usingTemporaryStorage]).
  bool takeStorageNotice() {
    if (!usingTemporaryStorage || _storageNoticeShown) return false;
    _storageNoticeShown = true;
    return true;
  }

  /// Waiting for onboarding to finish before warming the Shop.
  void Function()? _shopWait;

  /// Warms the Shop – its saved catalogue, then a quiet refresh from the
  /// store – but not before onboarding is done, so nothing is fetched until
  /// the person has seen what the app does. Opening the Shop tab still
  /// loads it on its own.
  void warmShopAfterOnboarding() {
    if (settings.onboardingComplete) {
      unawaited(shop.start());
      return;
    }
    if (_shopWait != null) return;
    void wait() {
      if (!settings.onboardingComplete) return;
      settings.removeListener(wait);
      _shopWait = null;
      unawaited(shop.start());
    }

    _shopWait = wait;
    settings.addListener(wait);
  }

  static Future<AppServices> create({
    DocumentStore? store,
    Future<DocumentStore> Function()? storeFactory,
    BleGateway? gateway,
    AiMechanicService? aiService,
    AuthService? authService,
    CloudGateway? cloudGateway,
    ShopService? shopService,
    CustomerRepository? customerRepository,
    LeadService? leadService,
  }) async {
    final log = DiagnosticLog();
    // If the app's storage folder cannot be opened, run on memory rather
    // than fail to start; the UI is told once via [takeStorageNotice].
    var temporaryStorage = false;
    DocumentStore docs;
    if (store != null) {
      docs = store;
    } else {
      try {
        docs = await (storeFactory ?? createPlatformDocumentStore)();
      } catch (e) {
        log.error(LogCategory.app, 'Storage unavailable, using memory: $e');
        docs = MemoryDocumentStore();
        temporaryStorage = true;
      }
    }
    final ble = gateway ?? UniversalBleGateway();

    final settings = SettingsRepository(docs);
    final vehicles = VehicleRepository(docs);
    final care = VehicleCareRepository(docs);
    final batteryTests = BatteryTestStore(docs);
    final history = HistoryRepository(docs);
    final consent = ConsentRepository(docs);
    await Future.wait([
      settings.load(),
      vehicles.load(),
      care.load(),
      batteryTests.load(),
      history.load(),
      consent.load(),
    ]);

    // Cloud features are optional: with no backend configured (or if it fails
    // to start) the app runs fully offline in guest mode.
    var auth = authService ?? const OfflineAuthService();
    var cloud = cloudGateway ?? const OfflineCloudGateway();
    if (authService == null &&
        cloudGateway == null &&
        AppConfig.cloudConfigured) {
      try {
        // supabase_flutter's own default key, so an existing session is
        // found and moved out of UserDefaults (see SecureSessionStorage).
        final sessionKey =
            'sb-${Uri.parse(AppConfig.supabaseUrl).host.split('.').first}'
            '-auth-token';
        await Supabase.initialize(
          url: AppConfig.supabaseUrl,
          publishableKey: AppConfig.supabasePublishableKey,
          authOptions: kIsWeb
              ? const FlutterAuthClientOptions()
              : FlutterAuthClientOptions(
                  localStorage: SecureSessionStorage(
                    key: sessionKey,
                    secrets: KeychainSecretStore(),
                    marker: FileInstallMarker(),
                    legacy: SharedPreferencesLocalStorage(
                      persistSessionKey: sessionKey,
                    ),
                  ),
                ),
        );
        final client = Supabase.instance.client;
        auth = SupabaseAuthService(client);
        cloud = SupabaseCloudGateway(client);
      } catch (_) {
        // Stay offline.
      }
    }

    // Analytics only ever leave the phone via this sink, which re-checks the
    // user's consent for every event.
    final telemetry = Telemetry(
      log: log,
      sink: cloud.isAvailable
          ? CloudTelemetrySink(gateway: cloud, consent: consent)
          : const NoopTelemetrySink(),
    );
    // Leaving an account (sign-out, deletion) first delivers any pending
    // marketing-consent change, so a withdrawal always reaches the server.
    final guard = CustomerAccountGuard(auth);
    final account = AccountController(guard, telemetry: telemetry);
    final customer =
        customerRepository ?? CustomerRepository(docs, telemetry: telemetry);
    await customer.load();
    final customerSync = CustomerSync(
      account: account,
      consent: consent,
      customer: customer,
      gateway: cloud,
      store: docs,
    );
    await customerSync.load();
    guard.bind(customer: customer, sync: customerSync);
    // "Stop all sharing" also withdraws every marketing consent.
    consent.onRevokeAll(customer.withdrawAllMarketing);
    final lead =
        leadService ??
        LeadService(remote: GatewayLeadRemote(cloud), customer: customer);
    lead.start();
    final sync = SyncController(
      account: account,
      consent: consent,
      vehicles: vehicles,
      history: history,
      gateway: cloud,
      store: docs,
    );
    await sync.load();

    final connection = ConnectionController(
      gateway: ble,
      settings: settings,
      log: log,
      telemetry: telemetry,
    );
    final faults = FaultScanController(
      connection: connection,
      telemetry: telemetry,
    );
    final contributor = DiagnosticContributor(
      gateway: cloud,
      consent: consent,
      faults: faults,
      connection: connection,
      vehicles: vehicles,
    );
    final live = LiveDataController(
      connection: connection,
      settings: settings,
      log: log,
    );
    care.bindScanner(live: live, connection: connection, vehicles: vehicles);
    // Battery results of vehicles removed from the garage that removing them
    // left behind; tried again at the next start if it fails now.
    unawaited(
      batteryTests
          .removeVehicles(
            vehicles.removedIds,
            inGarage: {for (final v in vehicles.vehicles) v.id},
          )
          .catchError((Object _) {}),
    );
    final trip = TripComputer(
      source: live,
      read: live.freshValueByKey,
      // A new connection starts a new trip.
      sessionKey: () => connection.isReady ? connection.connectedAt : null,
      fuelTypeCode: () => live.fuelTypeCode,
    );
    log.info(LogCategory.app, 'App started');
    telemetry.count('app.open', {'signed_in': account.signedIn});
    if (sync.enabled) unawaited(sync.syncNow());
    if (customerSync.active) unawaited(customerSync.syncNow());
    return AppServices._(
      store: docs,
      log: log,
      telemetry: telemetry,
      settings: settings,
      vehicles: vehicles,
      care: care,
      batteryTests: batteryTests,
      history: history,
      discovery: DeviceDiscovery(gateway: ble, log: log),
      connection: connection,
      live: live,
      trip: trip,
      faults: faults,
      milestone: MilestoneRunner(connection: connection, log: log),
      ai: AiMechanicController(
        service: aiService ?? createAiMechanicService(),
        log: log,
        telemetry: telemetry,
      ),
      consent: consent,
      account: account,
      cloud: cloud,
      sync: sync,
      contributor: contributor,
      shop: ShopController(
        service: shopService ?? StorefrontShopService(store: docs),
        telemetry: telemetry,
      ),
      customer: customer,
      customerSync: customerSync,
      lead: lead,
      usingTemporaryStorage: temporaryStorage,
    );
  }

  /// Stops timers and listeners. The app itself never calls this (services
  /// live for the whole process); tests do, so nothing outlives them.
  void dispose() {
    if (_shopWait case final wait?) settings.removeListener(wait);
    _shopWait = null;
    trip.dispose();
    // Unhooks it from live data and saves an odometer read from the car.
    care.dispose();
    batteryTests.dispose();
    final sink = telemetry.sink;
    if (sink is CloudTelemetrySink) sink.dispose();
    contributor.dispose();
    shop.dispose();
    lead.dispose();
    customerSync.dispose();
    sync.dispose();
    account.dispose();
  }
}
