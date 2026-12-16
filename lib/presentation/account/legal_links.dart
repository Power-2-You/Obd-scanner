import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/haptics.dart';

/// Opens a web address outside the app. Replaced in tests.
typedef LinkOpener = Future<bool> Function(Uri uri);

/// Web pages outside the app – the privacy policy, the terms and the contact
/// page – and how they are opened.
abstract final class LegalLinks {
  static Uri get privacy => Uri.parse(AppConfig.privacyPolicyUrl);
  static Uri get terms => Uri.parse(AppConfig.termsUrl);

  /// The contact page, tagged so the website can tell the visit came from
  /// the app.
  static Uri get support {
    final u = Uri.parse(AppConfig.supportUrl);
    return u.replace(
      queryParameters: {
        ...u.queryParameters,
        'utm_source': AppConfig.utmSource,
        'utm_medium': 'app',
        'utm_campaign': 'support',
      },
    );
  }

  @visibleForTesting
  static LinkOpener opener = (uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  /// Never throws: a link that cannot open is simply a link that does nothing.
  static Future<void> open(Uri uri) async {
    try {
      await opener(uri);
    } catch (_) {}
  }
}

/// A quiet text link to a web page. It always opens in the browser, says so
/// to a screen reader, and keeps a 44 pt touch target.
class LegalLink extends StatelessWidget {
  const LegalLink({super.key, required this.label, required this.uri});

  /// The "Privacy policy" link every screen that asks for personal details
  /// shows.
  LegalLink.privacy({Key? key})
    : this(key: key, label: 'Privacy policy', uri: LegalLinks.privacy);

  /// The "Terms" link shown beside it at sign-up.
  LegalLink.terms({Key? key})
    : this(key: key, label: 'Terms', uri: LegalLinks.terms);

  final String label;
  final Uri uri;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      link: true,
      hint: 'Opens in your browser',
      child: TextButton.icon(
        onPressed: () {
          Haptics.tap();
          LegalLinks.open(uri);
        },
        style: TextButton.styleFrom(
          foregroundColor: BrandColors.lightGrey,
          minimumSize: const Size(44, 44),
          padding: const EdgeInsets.symmetric(horizontal: Space.s),
          // From the theme, so the link uses the app's typeface.
          textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            decoration: TextDecoration.underline,
          ),
        ),
        iconAlignment: IconAlignment.end,
        icon: const Icon(
          Icons.north_east_rounded,
          size: 14,
          color: BrandColors.muted,
        ),
        label: Text(label),
      ),
    );
  }
}
