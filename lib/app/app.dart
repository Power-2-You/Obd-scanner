import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../account/account_controller.dart';
import '../cloud/sync_controller.dart';
import '../customer/customer_repository.dart';
import '../customer/customer_sync.dart';
import '../customer/lead_service.dart';
import '../shop/shop_controller.dart';
import '../core/settings/settings_repository.dart';
import '../core/theme/app_theme.dart';
import '../presentation/home/home_shell.dart';
import '../presentation/onboarding/onboarding_screen.dart';
import '../presentation/widgets/splash.dart';
import 'app_services.dart';

class MghApp extends StatelessWidget {
  const MghApp({super.key, required this.services, this.showSplash = true});
  final AppServices services;

  /// The animated brand intro. Tests switch it off.
  final bool showSplash;

  @override
  Widget build(BuildContext context) {
    final s = services;
    return MultiProvider(
      providers: [
        Provider.value(value: s),
        ChangeNotifierProvider.value(value: s.log),
        ChangeNotifierProvider.value(value: s.settings),
        ChangeNotifierProvider.value(value: s.vehicles),
        ChangeNotifierProvider.value(value: s.care),
        ChangeNotifierProvider.value(value: s.batteryTests),
        ChangeNotifierProvider.value(value: s.history),
        ChangeNotifierProvider.value(value: s.discovery),
        ChangeNotifierProvider.value(value: s.connection),
        ChangeNotifierProvider.value(value: s.live),
        ChangeNotifierProvider.value(value: s.trip),
        ChangeNotifierProvider.value(value: s.faults),
        ChangeNotifierProvider.value(value: s.milestone),
        ChangeNotifierProvider.value(value: s.mechanic),
        ChangeNotifierProvider.value(value: s.consent),
        ChangeNotifierProvider<AccountController>.value(value: s.account),
        ChangeNotifierProvider<SyncController>.value(value: s.sync),
        ChangeNotifierProvider<ShopController>.value(value: s.shop),
        ChangeNotifierProvider<CustomerRepository>.value(value: s.customer),
        ChangeNotifierProvider<CustomerSync>.value(value: s.customerSync),
        Provider<LeadService>.value(value: s.lead),
      ],
      child: MaterialApp(
        title: 'My Garage Hero IQ',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark(),
        darkTheme: AppTheme.dark(),
        themeMode: ThemeMode.dark,
        // Honour the user's accessibility text size up to 200% (WCAG 1.4.4).
        // The gauges and the tab bar are drawn to a fixed layout, so they
        // clamp their own text lower.
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: 0.9,
          maxScaleFactor: 2.0,
          // On iPad / wide windows keep the phone-shaped layout the gauges and
          // cards are designed for, centred on the brand charcoal.
          child: ColoredBox(
            color: BrandColors.charcoal,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: child!,
              ),
            ),
          ),
        ),
        home: _SplashGate(
          enabled: showSplash,
          child: Selector<SettingsRepository, bool>(
            selector: (_, s) => s.onboardingComplete,
            builder: (_, done, _) => AnimatedSwitcher(
              duration: const Duration(milliseconds: 550),
              switchInCurve: Curves.easeOutCubic,
              transitionBuilder: (child, a) => FadeTransition(
                opacity: a,
                child: ScaleTransition(
                  scale: Tween(begin: 0.97, end: 1.0).animate(a),
                  child: child,
                ),
              ),
              child: done
                  ? const HomeShell(key: ValueKey('home'))
                  : const OnboardingScreen(key: ValueKey('onboarding')),
            ),
          ),
        ),
      ),
    );
  }
}

/// Plays the brand intro once per launch, then dissolves into the app.
class _SplashGate extends StatefulWidget {
  const _SplashGate({required this.enabled, required this.child});
  final bool enabled;
  final Widget child;

  @override
  State<_SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<_SplashGate> {
  late bool _splash = widget.enabled;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 600),
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, a) => FadeTransition(opacity: a, child: child),
      child: _splash
          ? MghSplash(
              key: const ValueKey('splash'),
              // Onboarding done means this is a returning launch: keep it quick.
              duration: context.read<SettingsRepository>().onboardingComplete
                  ? MghSplash.returning
                  : MghSplash.total,
              onDone: () {
                if (mounted) setState(() => _splash = false);
              },
            )
          : KeyedSubtree(key: const ValueKey('app'), child: widget.child),
    );
  }
}
