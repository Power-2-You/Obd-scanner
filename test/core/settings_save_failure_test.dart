import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

class _FullDisk extends MemoryDocumentStore {
  @override
  Future<void> write(String key, Object json) async =>
      throw const FileSystemLikeError();
}

class FileSystemLikeError implements Exception {
  const FileSystemLikeError();
}

void main() {
  test(
    'a failed save still moves the screen on (the change is in memory)',
    () async {
      final settings = SettingsRepository(_FullDisk());
      var notified = 0;
      settings.addListener(() => notified++);

      await expectLater(
        settings.completeOnboarding(),
        throwsA(isA<FileSystemLikeError>()),
      );
      expect(settings.onboardingComplete, isTrue);
      expect(notified, 1);
    },
  );
}
