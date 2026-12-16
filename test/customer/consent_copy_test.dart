import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/privacy/communication_consent.dart';
import 'package:my_garage_hero_iq/core/privacy/consent_repository.dart';
import 'package:my_garage_hero_iq/presentation/account/consent_tiles.dart';

/// FNV-1a, 32 bit. Only used to notice that wording changed.
int fingerprint(String s) {
  var h = 0x811c9dc5;
  for (final unit in s.codeUnits) {
    h = ((h ^ unit) * 0x01000193) & 0xffffffff;
  }
  return h;
}

void main() {
  group('consent wording', () {
    test('every text says who is asking and how to stop', () {
      for (final k in CommunicationKind.values) {
        final text = CommunicationConsentCopy.textFor(k);
        expect(
          text,
          contains('My Garage Hero'),
          reason: '${k.name} names the sender',
        );
        expect(
          text.toLowerCase(),
          matches(RegExp(r'turn (this|it) off')),
          reason: '${k.name} says how to withdraw',
        );
      }
      expect(CommunicationConsentCopy.leadText, contains('My Garage Hero'));
      expect(
        CommunicationConsentCopy.leadText.toLowerCase(),
        contains('unsubscribe'),
      );
      expect(
        CommunicationConsentCopy.emailText.toLowerCase(),
        contains('unsubscribe'),
      );
      expect(CommunicationConsentCopy.smsText, contains('STOP'));
    });

    test('says what it is used for', () {
      expect(CommunicationConsentCopy.emailText, contains('tips'));
      expect(CommunicationConsentCopy.emailText, contains('offers'));
      expect(CommunicationConsentCopy.smsText, contains('text message'));
      expect(CommunicationConsentCopy.offersText, contains('more relevant'));
    });

    test('has no exclamation marks or pressure', () {
      for (final t in CommunicationConsentCopy.allText) {
        expect(t, isNot(contains('!')));
        expect(t.toLowerCase(), isNot(contains('don\'t miss')));
      }
    });

    test('a change to the wording needs a new version number', () {
      // If this fails you changed consent wording. Bump
      // CommunicationConsentCopy.version, keep a copy of the old wording as
      // evidence of what earlier versions said, then update both numbers here.
      const pinnedVersion = 1;
      const pinnedFingerprint = 0x0b943ac7;
      final now = fingerprint(CommunicationConsentCopy.allText.join('\n'));
      expect(
        (CommunicationConsentCopy.version, now),
        (pinnedVersion, pinnedFingerprint),
        reason: 'wording changed without a version bump',
      );
    });
  });

  group('backup and anonymous-data wording', () {
    test('the backup wording lists what backup really includes', () {
      final t = ConsentCopy.backupBody.toLowerCase();
      for (final part in [
        'garage',
        'reports',
        'profile details',
        'name',
        'postcode',
        'products',
        'answers',
        'vins are never uploaded',
        'phone number',
        'text messages',
      ]) {
        expect(t, contains(part), reason: 'backup says "$part"');
      }
      expect(t, isNot(contains('only you can read')));
    });

    test('a change to the wording needs a new policy version', () {
      // If this fails you changed wording on the privacy screen, account
      // screen or onboarding. Bump ConsentRepository.policyVersion (so people
      // are asked again), keep the old wording as a comment there, then update
      // both numbers here.
      const pinnedVersion = 2;
      const pinnedFingerprint = 0x328dde19;
      final now = fingerprint(ConsentCopy.allText.join('\n'));
      expect(
        (ConsentRepository.policyVersion, now),
        (pinnedVersion, pinnedFingerprint),
        reason: 'wording changed without a policy version bump',
      );
    });
  });
}
