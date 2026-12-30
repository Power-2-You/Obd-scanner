import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/theme/app_theme.dart';
import 'package:my_garage_hero_iq/history/history_repository.dart';
import 'package:my_garage_hero_iq/presentation/garage/garage_notices.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/vehicle/vehicle_repository.dart';
import 'package:provider/provider.dart';

/// Saved reports that could not be read are never shown as an empty history
/// without a word: the garage's saved-data notice says so.
void main() {
  Future<HistoryRepository> pump(WidgetTester tester, LoadProblem? p) async {
    final history = HistoryRepository(MemoryDocumentStore())..loadProblem = p;
    await tester.pumpWidget(
      ChangeNotifierProvider<HistoryRepository>.value(
        value: history,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: SavedDataNotice()),
        ),
      ),
    );
    return history;
  }

  testWidgets('an unreadable report history is announced with a retry', (
    tester,
  ) async {
    await pump(tester, LoadProblem.unreadable);
    expect(
      find.textContaining('saved reports couldn’t be opened'),
      findsOneWidget,
    );
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('a reset history says it was set aside, and OK dismisses it', (
    tester,
  ) async {
    final history = await pump(tester, LoadProblem.reset);
    expect(
      find.textContaining('saved reports couldn’t be read'),
      findsOneWidget,
    );
    await tester.tap(find.text('OK'));
    await tester.pump();
    expect(history.hasLoadNotice, isFalse);
  });

  testWidgets('nothing shows when the history loaded normally', (tester) async {
    await pump(tester, null);
    expect(find.byType(SavedDataNotice), findsOneWidget);
    expect(find.textContaining('saved reports'), findsNothing);
  });
}
