import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/presentation/customer/customer_moments.dart';

import 'customer_ui_support.dart';

void main() {
  testWidgets('connecting a scanner is never interrupted by a request to '
      'register it', (tester) async {
    useView(tester);
    final kit = await UiKit.create();
    await kit.mount(
      tester,
      const CustomerMoments(child: Scaffold(body: Text('Home'))),
    );
    kit.connection.update(ready: true);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    expect(
      find.textContaining(RegExp('regist|warranty', caseSensitive: false)),
      findsNothing,
    );
    await kit.finish(tester);
  });
}
