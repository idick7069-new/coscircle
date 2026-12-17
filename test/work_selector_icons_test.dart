import 'package:coscircle/core/models/work.dart';
import 'package:coscircle/core/repositories/work_repository.dart';
import 'package:coscircle/features/works/presentation/work_icon.dart';
import 'package:coscircle/features/works/presentation/work_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _knownWork = WorkTag(id: '2', name: 're0');
const _newWork = WorkTag(id: 'new', name: '新作品');

class _WorkRepository implements WorkRepository {
  @override
  Future<List<WorkTag>> searchWorks(String query) async => [
    _knownWork,
    _newWork,
  ];

  @override
  Future<WorkTag> createWork(String name) async => _newWork;
}

void main() {
  testWidgets(
    'booking work picker keeps the icon when selected and supports new works',
    (tester) async {
      WorkTag? selected;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workRepositoryProvider.overrideWithValue(_WorkRepository()),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => SingleChildScrollView(
                  child: WorkSingleSelector(
                    label: '作品',
                    selected: selected,
                    onChanged: (work) => setState(() => selected = work),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      final search = find.byType(TextField);
      await tester.enterText(search, 're');
      await tester.pumpAndSettle();

      final icons = find.byType(WorkIcon);
      expect(icons, findsNWidgets(2));
      final knownAsset = tester.widget<Image>(
        find.descendant(of: icons.first, matching: find.byType(Image)),
      );
      expect(knownAsset.image, isA<AssetImage>());
      expect(knownAsset.filterQuality, FilterQuality.none);
      expect(
        find.descendant(of: icons.last, matching: find.text('新')),
        findsOneWidget,
      );

      await tester.tap(find.text(_knownWork.name));
      await tester.pumpAndSettle();
      final selectedAsset = tester.widget<Image>(
        find.descendant(of: icons, matching: find.byType(Image)),
      );
      expect(selectedAsset.image, knownAsset.image);
      expect(find.byTooltip('移除 re0'), findsOneWidget);

      await tester.tap(find.byTooltip('移除 re0'));
      await tester.pumpAndSettle();
      expect(icons, findsNothing);

      await tester.enterText(search, '新');
      await tester.pumpAndSettle();
      await tester.tap(find.text(_newWork.name));
      await tester.pumpAndSettle();
      expect(find.byTooltip('移除 新作品'), findsOneWidget);
      expect(
        find.descendant(of: icons, matching: find.text('新')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
