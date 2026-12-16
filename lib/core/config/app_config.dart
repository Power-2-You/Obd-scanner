import 'package:flutter/foundation.dart' show kReleaseMode;

/// Build-time configuration, supplied with --dart-define. Nothing secret is
/// ever compiled into the app: the AI provider key lives only on the backend
/// proxy (see backend/ai_proxy).
class AppConfig {
  const AppConfig._();

  /// Base URL of the AI mechanic proxy, e.g. https://ai.mygaragehero.com.au
  /// Empty = no AI in this build: the tab is the built-in mechanic guide
  /// ("Mechanic"), which answers from the scan on the phone and sends
  /// nothing anywhere.
  static const String aiProxyUrl = String.fromEnvironment('AI_PROXY_URL');

  /// Public app identifier sent to the proxy for rate-limiting/abuse
  /// controls. This is NOT a secret and must not be treated as one.
  static const String appClientId = String.fromEnvironment(
    'APP_CLIENT_ID',
    defaultValue: 'mgh-iq-ios',
  );

  /// Optional value for the proxy's APP_SHARED_KEY check. Deters casual
  /// abuse only – it is extractable from the binary, so it is not a secret.
  static const String appSharedKey = String.fromEnvironment('APP_SHARED_KEY');

  /// Supabase project URL and *publishable* key for accounts, cloud
  /// backup and opt-in analytics. Both are public by design – row-level
  /// security in backend/supabase protects the data, not key secrecy. Leave
  /// empty and the app runs fully offline in guest mode.
  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );

  /// The My Garage Hero storefront. Products are read from its public
  /// `/products.json` feed (no key needed) and every purchase happens on the
  /// website, so the app never handles payment details.
  static const String _storeUrlDefine = String.fromEnvironment(
    'STORE_URL',
    defaultValue: _defaultStoreUrl,
  );
  static const String _defaultStoreUrl = 'https://mygaragehero.com';

  /// The store address in use: the `STORE_URL` build setting when it is a
  /// valid https address, otherwise the default (see [isSecureEndpoint]).
  static String get storeUrl =>
      isSecureEndpoint(_storeUrlDefine) ? _storeUrlDefine : _defaultStoreUrl;

  /// The privacy policy and terms. Linked wherever the app collects personal
  /// details (sign-up, profile, lead capture, AI mechanic) and from Data &
  /// privacy.
  ///
  /// The default is the web store's policy, which does not describe the app.
  /// Before App Store submission, publish a policy that does (what it must
  /// cover is in docs/APP_STORE.md › Privacy policy) and build with
  /// `--dart-define=PRIVACY_POLICY_URL=<its address>`, or change the default
  /// here. Use the same address in App Store Connect.
  static const String privacyPolicyUrl = String.fromEnvironment(
    'PRIVACY_POLICY_URL',
    defaultValue: 'https://mygaragehero.com/policies/privacy-policy',
  );
  static const String termsUrl = String.fromEnvironment(
    'TERMS_URL',
    defaultValue: 'https://mygaragehero.com/policies/terms-of-service',
  );

  /// Where people reach a person at My Garage Hero: the website's contact
  /// page, opened from Account › Help & support and the Connect screen's
  /// tips. Keep it the same as the App Store Support URL.
  static const String supportUrl = String.fromEnvironment(
    'SUPPORT_URL',
    defaultValue: 'https://mygaragehero.com/pages/contact',
  );

  /// Added to every outbound link so website analytics can attribute traffic
  /// from the app.
  static const String utmSource = 'garage_hero_iq_app';

  static const String appVersion = '1.0.0';

  /// True for an `https://host...` address without credentials in it.
  ///
  /// Every endpoint the app talks to must pass this. Requests made with
  /// `package:http` and `dart:io` are NOT covered by iOS App Transport
  /// Security, so an `http://` build setting would really send scan data,
  /// sign-in tokens and personal details in the clear. A build given one
  /// treats that feature as not configured instead.
  static bool isSecureEndpoint(String url) {
    final uri = Uri.tryParse(url.trim());
    return uri != null &&
        uri.scheme.toLowerCase() == 'https' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty;
  }

  /// [isSecureEndpoint], except that a non-[release] build also accepts
  /// `http://host...`, so a developer can point a debug build at a proxy or
  /// a local Supabase on their own computer. Release builds never do.
  static bool isUsableEndpoint(String url, {bool release = kReleaseMode}) {
    if (isSecureEndpoint(url)) return true;
    if (release) return false;
    final uri = Uri.tryParse(url.trim());
    return uri != null &&
        uri.scheme.toLowerCase() == 'http' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty;
  }

  static bool get aiConfigured => isUsableEndpoint(aiProxyUrl);
  static bool get cloudConfigured =>
      isUsableEndpoint(supabaseUrl) && supabasePublishableKey.isNotEmpty;
}
