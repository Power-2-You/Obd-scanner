import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The manifest shipped in the app must be one of the two maintained ones,
/// and both must declare the same required-reason APIs: only what is
/// collected differs between a build without accounts and one with them.
void main() {
  final runner = File('ios/Runner/PrivacyInfo.xcprivacy').readAsStringSync();
  final buildA = File('ios/privacy/PrivacyInfo.build-a.xcprivacy')
      .readAsStringSync();
  final full = File('ios/privacy/PrivacyInfo.full.xcprivacy')
      .readAsStringSync();

  String apis(String m) =>
      m.substring(m.indexOf('<key>NSPrivacyAccessedAPITypes</key>'));
  Iterable<String> types(String m) =>
      RegExp(r'<string>(NSPrivacyCollectedDataType[A-Za-z]+)</string>')
          .allMatches(m)
          .map((x) => x[1]!)
          .where((t) => !t.contains('Purpose'));

  test('the app ships one of the two maintained manifests', () {
    expect(
      runner == buildA || runner == full,
      isTrue,
      reason: 'run tool/privacy_manifest.sh a|full instead of editing it',
    );
  });

  test('build A collects nothing and does not track', () {
    expect(types(buildA), isEmpty);
    expect(buildA, contains('<key>NSPrivacyTracking</key>\n\t<false/>'));
  });

  test('the full manifest declares the account data', () {
    expect(
      types(full),
      containsAll([
        'NSPrivacyCollectedDataTypeEmailAddress',
        'NSPrivacyCollectedDataTypeUserID',
      ]),
    );
  });

  test('both declare the same required-reason APIs', () {
    expect(apis(buildA), apis(full));
    expect(apis(full), contains('CA92.1'));
    expect(apis(full), contains('C617.1'));
  });
}
