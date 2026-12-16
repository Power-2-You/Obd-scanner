import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app/app.dart';
import 'app/app_services.dart';
import 'app/preview_harness.dart';
import 'core/telemetry/telemetry.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Install the error hooks before anything else can fail, and forward to
  // telemetry once it exists (it is built inside AppServices.create).
  Telemetry? telemetry;
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    telemetry?.recordError(
      details.exception,
      details.stack,
      context: 'flutter',
    );
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    telemetry?.recordError(error, stack, context: 'platform');
    return true;
  };

  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);

  final services = await AppServices.create();
  telemetry = services.telemetry;
  await PreviewHarness.apply(services); // no-op outside web preview builds

  // Warm the shop (cached catalogue first, then a quiet refresh) once
  // onboarding is done – never before the person has seen the app.
  services.warmShopAfterOnboarding();

  runApp(MghApp(services: services));
}
