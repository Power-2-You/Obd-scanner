/// The ways My Garage Hero may contact a customer, or use what they have told
/// us. Each is its own choice: separate, specific, never pre-ticked, never
/// bundled with creating an account or with anything else.
enum CommunicationKind {
  /// Tips, new-product news and offers by email.
  marketingEmail('marketing_email'),

  /// Offers and updates by text message. Needs a mobile number.
  marketingSms('marketing_sms'),

  /// Use answers, state/postcode and registered products to tailor what we
  /// send. Only takes effect while account backup is on.
  personalisedOffers('personalised_offers');

  const CommunicationKind(this.wire);

  /// The value stored in the `consent_log.kind` column.
  final String wire;

  static CommunicationKind? fromWire(Object? v) {
    for (final k in values) {
      if (k.wire == v) return k;
    }
    return null;
  }
}

/// The exact words a person agrees to, and their version number.
///
/// Every consent record stores [version]. If you change ANY wording below you
/// MUST bump [version] – a test pins a fingerprint of the text so a silent edit
/// fails the build. Keep a copy of each shipped version's wording: it is the
/// evidence of what each person agreed to.
abstract final class CommunicationConsentCopy {
  /// Bump whenever any text in this class changes.
  static const int version = 1;

  /// Who is asking.
  static const sender = 'My Garage Hero (mygaragehero.com)';

  static const emailTitle = 'Email from My Garage Hero';
  static const emailText =
      'Send me tips, new product news and offers by email from $sender. '
      'I can turn this off at any time in this app, or with the unsubscribe '
      'link in any email.';

  static const smsTitle = 'Text messages from My Garage Hero';
  static const smsText =
      'Send me offers and updates by text message from $sender, to the mobile '
      'number I have given. I can turn this off at any time in this app, or '
      'by replying STOP.';

  static const offersTitle = 'Make what I get more relevant';
  static const offersText =
      'Use my answers, my state and postcode, and the products I have '
      'registered to make the tips and offers I get from $sender more '
      'relevant. This only takes effect while "Back up to my account" is on. '
      'I can turn it off at any time.';

  /// Shown beside the email box for people without an account.
  static const leadTitle = 'Tips and new product news';
  static const leadText =
      'Email me tips and new product news from $sender. I can unsubscribe at '
      'any time with the link in any email.';

  /// The wording for [kind].
  static String textFor(CommunicationKind kind) => switch (kind) {
    CommunicationKind.marketingEmail => emailText,
    CommunicationKind.marketingSms => smsText,
    CommunicationKind.personalisedOffers => offersText,
  };

  static String titleFor(CommunicationKind kind) => switch (kind) {
    CommunicationKind.marketingEmail => emailTitle,
    CommunicationKind.marketingSms => smsTitle,
    CommunicationKind.personalisedOffers => offersTitle,
  };

  /// Every consent sentence, in a fixed order, for fingerprinting.
  static const List<String> allText = [
    emailText,
    smsText,
    offersText,
    leadText,
  ];
}
