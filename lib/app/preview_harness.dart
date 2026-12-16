import '../transport/simulated/simulated_vehicle.dart';
import 'app_services.dart';
import 'preview_env.dart';

/// Screenshot/preview helper for preview builds ONLY.
///
/// Active only when compiled with `--dart-define=PREVIEW=true`, so it is a
/// no-op in every App Store build. On the web it reads `?screen=…&scenario=…`
/// from the URL; in the iOS Simulator it reads the same keys from
/// `Documents/preview.json` in the app container. It skips onboarding and
/// connects the clearly-labelled simulated scanner.
class PreviewHarness {
  const PreviewHarness._();

  static const bool enabled = bool.fromEnvironment('PREVIEW');

  static String screen = '';
  static int initialTab = 0;

  /// Every option given to the preview (e.g. `metric` for a metric page).
  static Map<String, String> params = const {};

  static Future<void> apply(AppServices s) async {
    if (!enabled) return;
    final q = await previewParameters();
    params = q;
    screen = q['screen'] ?? '';
    if (screen.isEmpty || screen == 'onboarding') return;

    await s.settings.completeOnboarding();
    // Steady-state shots: the one-time "check live data only when parked"
    // card has been seen, unless the preview asks for it (`safety: show`).
    if (q['safety'] != 'show') await s.settings.acknowledgeLiveDataSafety();
    // Simulator launches keep their storage, so add the sample car only once.
    if (q['vehicle'] != 'none' && s.vehicles.vehicles.isEmpty) {
      await s.vehicles.add(
        make: 'Toyota',
        model: 'HiLux SR5',
        year: 2019,
        engine: '2.8L turbo diesel',
        nickname: 'Work ute',
      );
    }
    initialTab = switch (screen) {
      'faults' || 'fault' => 1,
      'mechanic' => 2,
      'shop' => 3,
      'garage' => 4,
      _ => 0,
    };
    if (screen == 'disconnected' || screen == 'connect') return;
    final scenario = SimulationScenario.values.firstWhere(
      (v) => v.name == q['scenario'],
      orElse: () => SimulationScenario.checkEngine,
    );
    await s.connection.connectSimulated(scenario);
    if (screen == 'faults' ||
        screen == 'fault' ||
        screen == 'mechanic' ||
        screen == 'report') {
      s.live.start();
      await Future<void>.delayed(const Duration(seconds: 3));
      await s.faults.scan();
    }
  }
}
