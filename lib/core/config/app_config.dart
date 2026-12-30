/// Build-time configuration, supplied with --dart-define. Nothing secret is
/// ever compiled into the app.
class AppConfig {
  const AppConfig._();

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
  static const String storeUrl = String.fromEnvironment(
    'STORE_URL',
    defaultValue: 'https://mygaragehero.com',
  );

  /// The privacy policy and terms. Linked wherever the app collects personal
  /// details (sign-up, profile, lead capture) and from Data & privacy.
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

  /// The name under the icon, which is also how iOS Settings lists the app.
  /// Keep it the same as CFBundleDisplayName in ios/Runner/Info.plist.
  static const String displayName = 'OBD2 Scanner';

  static bool get cloudConfigured =>
      supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;
}
