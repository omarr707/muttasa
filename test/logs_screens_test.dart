import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muttasa/core/theme.dart';
import 'package:muttasa/data/database.dart';
import 'package:muttasa/data/repository.dart';
import 'package:muttasa/features/car/car_page.dart';
import 'package:muttasa/features/logs/log_page.dart';
import 'package:muttasa/features/logs/records_view.dart';
import 'package:muttasa/state/providers.dart';
import 'package:schedule_core/schedule_core.dart';

import 'app_test.dart' show loadDefaults;

Widget wrapFor(Widget child, AppData data) => ProviderScope(
  overrides: [
    repositoryProvider.overrideWithValue(
      Repository(AppDatabase.memory(), 'test'),
    ),
    defaultsProvider.overrideWithValue(loadDefaults()),
    initialDataProvider.overrideWithValue(data),
  ],
  child: MaterialApp(
    theme: buildTheme(Brightness.light),
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(body: child),
    ),
  ),
);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  const wrap = wrapFor;

  AppData sample() {
    final today = Day.fromDateTime(DateTime.now());
    return AppData(
      logs: {
        for (var k = 0; k < 5; k++)
          recordKey(today.add(-k), 'health:g#1'): ItemLog(
            date: today.add(-k),
            itemKey: 'health:g#1',
            status: ItemStatus.done,
            plannedStart: 420,
            doneAt: 425,
            value: 100 + k * 5,
            category: 'health',
            title: 'قياس السكر',
          ),
      },
    );
  }

  testWidgets('صفحة السجل: الإحصائيات والجدول', (tester) async {
    await tester.pumpWidget(
      wrap(const LogPage(id: 'health:g', title: 'قياس السكر'), sample()),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('المتوسط'), findsOneWidget);
    expect(find.text('110'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('طلّع تقرير PDF'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('طلّع تقرير PDF'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('الكل'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('الكل'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('«سجلّاتي» تعرض السكر (والسيارة تتضاف من روتيني)', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(const RecordsView(), sample()));
    await tester.pumpAndSettle();
    expect(find.text('قياس السكر'), findsWidgets);
    expect(find.text('صحتك آخر 30 يوم'), findsOneWidget);
    expect(find.text('أضف سيارتك'), findsNothing);
  });

  testWidgets('«سيارتي»: الإضافة ثم الصيانة', (tester) async {
    await tester.pumpWidget(wrap(const CarPage(), const AppData()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('أضف سيارتك'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), '52000');
    await tester.tap(find.text('احفظ'));
    await tester.pumpAndSettle();
    expect(find.text('تغيير الزيت'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('الاستمارة'), 200);
    expect(find.text('الاستمارة'), findsOneWidget);
  });
}
