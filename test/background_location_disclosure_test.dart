import 'package:coscircle/features/current_event/presentation/widgets/background_location_disclosure.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final accept in [false, true]) {
    testWidgets('background disclosure requires explicit consent: $accept', (
      tester,
    ) async {
      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await confirmBackgroundLocationDisclosure(context);
                },
                child: const Text('分享'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('分享'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      expect(find.textContaining('精確位置'), findsOneWidget);
      await tester.ensureVisible(find.text(accept ? '同意並設定權限' : '只用前景分享'));
      await tester.tap(find.text(accept ? '同意並設定權限' : '只用前景分享'));
      await tester.pumpAndSettle();
      expect(result, accept);
      expect(find.byType(AlertDialog), findsNothing);
    });
  }
}
