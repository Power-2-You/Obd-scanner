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
import 'app_services.dart';

class MghApp extends StatelessWidget {
  const MghApp({super.key, required this.services});
  final AppServices services;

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
        title: 'OBD2 Scanner',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        // Honour the user's accessibility text size up to 200% (WCAG 1.4.4).
        // The gauges and the tab bar are drawn to a fixed layout, so they
        // clamp their own text lower.
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: 0.9,
          maxScaleFactor: 2.0,
          // On iPad / wide windows keep the phone-shaped layout the gauges and
          // cards are designed for, centred on the page colour.
          child: ColoredBox(
            color: AppColors.canvas,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: child!,
              ),
            ),
          ),
        ),
        home: Selector<SettingsRepository, bool>(
          selector: (_, s) => s.onboardingComplete,
          builder: (_, done, _) => AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: done
                ? const HomeShell(key: ValueKey('home'))
                : const OnboardingScreen(key: ValueKey('onboarding')),
          ),
        ),
      ),
    );
  }
}
