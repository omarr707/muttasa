import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muttasa/features/logs/logs.dart' show shopSeries;
import 'package:muttasa/features/shop/shop_model.dart';
import 'package:muttasa/features/shop/shop_page.dart';
import 'package:muttasa/data/repository.dart';
import 'package:muttasa/state/providers.dart';
import 'package:schedule_core/schedule_core.dart';

import 'logs_screens_test.dart' show wrapFor;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  const today = Day(2026, 12, 9);

  group('تسوّق البيت: النموذج', () {
    const house = ShopList(
      id: 'h',
      title: 'مقاضي البيت',
      budget: 500,
      items: [
        ShopItem(id: '1', title: 'حليب', done: true, keep: true),
        ShopItem(id: '2', title: 'خبز', done: true),
        ShopItem(id: '3', title: 'رز'),
      ],
    );

    test('بعد المشوار: المشطوب ينحذف، المتكرر يرجع، والباقي ينتقل', () {
      // قائمة تتكرر كاملة: كل شي يرجع بدون شطب.
      final full = afterTrip(house);
      expect(full.items.map((i) => i.title), ['حليب', 'خبز', 'رز']);
      expect(full.items.every((i) => !i.done), isTrue);
      // «مرة وحدة»: المشطوب ينحذف.
      final after = afterTrip(house.copyWith(keepAll: false));
      expect(after.items.map((i) => i.title), ['حليب', 'رز']);
      expect(after.items.first.done, isFalse);
      expect(after.items.last.carries, 1);
    });

    test('الميزانية تنحسب من بداية الفترة', () {
      final spends = [
        const ShopSpend(
          id: 'a',
          list: 'h',
          date: today,
          minute: 600,
          amount: 300,
        ),
        ShopSpend(
          id: 'b',
          list: 'h',
          date: today.add(-30),
          minute: 600,
          amount: 900,
        ),
      ];
      expect(spentIn(house, spends, today), 300);
      expect(budgetText(300, 500), contains('300'));
      expect(budgetText(650, 500), contains('زاد'));
    });

    test('المستحقة: فيها أغراض، أو لها ميزانية وما تسوّقت منها', () {
      const empty = ShopList(id: 'e', title: 'فاضية');
      const budgeted = ShopList(id: 'b', title: 'ميزانية', budget: 100);
      final due = dueLists([house, empty, budgeted], const [], today);
      expect(due.map((l) => l.id), ['h', 'b']);
      final after = dueLists(
        [budgeted],
        [
          const ShopSpend(
            id: 'x',
            list: 'b',
            date: today,
            minute: 0,
            amount: 50,
          ),
        ],
        today,
      );
      expect(after, isEmpty);
    });

    test('الأسعار: المتوقع، النتيجة، والمعتاد', () {
      const l = ShopList(
        id: 'h',
        title: 'البيت',
        items: [
          ShopItem(id: '1', title: 'حليب', price: 12),
          ShopItem(id: '2', title: 'رز', price: 40),
          ShopItem(id: '3', title: 'ملح'),
        ],
      );
      expect(l.planned, 52);
      expect(plannedOf(const [ShopItem(id: 'x', title: 'y')]), isNull);
      expect(tripResult(amount: 45, planned: 52), contains('أقل من المتوقع'));
      expect(tripResult(amount: 60, planned: 52), contains('أكثر من المتوقع'));
      expect(
        tripResult(amount: 60, budgetLeft: 100),
        contains('باقي من الميزانية'),
      );
      expect(tripResult(amount: 60), isNull);
      final spends = [
        for (var k = 0; k < 3; k++)
          ShopSpend(
            id: '$k',
            list: 'h',
            date: today.add(-k * 7),
            minute: 0,
            items: const ['خبز', 'بيض'],
          ),
      ];
      expect(usualItems(l, spends), containsAll(['خبز', 'بيض']));
      expect(parseItemPrice('حليب 12 ريال'), ('حليب', 12));
      expect(parseItemPrice('بيض 30'), ('بيض 30', null));
    });

    test('موعد عيد الفطر الجاي بعد اليوم', () {
      final eid = nextSeasonDay(ShopSeason.eidFitr, today);
      expect(eid.isAfter(today), isTrue);
      expect(eid.difference(today), lessThan(400));
    });

    test('سجلّاتي: المشوار بقائمته ومبلغه', () {
      final meta = {
        shopListsKey: encodeShopLists([house]),
        shopSpendsKeyForTest: encodeShopSpends([
          const ShopSpend(
            id: 'a',
            list: 'h',
            date: today,
            minute: 600,
            amount: 470,
          ),
        ]),
      };
      final s = shopSeries(meta);
      expect(s.points.where((p) => p.col == 'what').single.text, 'مقاضي البيت');
      expect(s.points.where((p) => p.col == 'cost').single.v, 470);
    });
  });

  testWidgets('تسوّق البيت: قائمة، غرض، ثم «تسوّقت» بمبلغ', (tester) async {
    final container = <AppData Function()>[];
    await tester.pumpWidget(
      wrapFor(
        Consumer(
          builder: (context, ref, _) {
            container
              ..clear()
              ..add(() => ref.read(appDataProvider));
            return const ShopPage();
          },
        ),
        const AppData(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('اختر أول قائمة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مقاضي البيت'));
    await tester.pumpAndSettle();
    // صفحة القائمة: نضيف غرض.
    await tester.enterText(find.byType(TextField).first, 'حليب');
    await tester.enterText(find.byType(TextField).at(1), '12');
    await tester.tap(find.byTooltip('أضف'));
    await tester.pumpAndSettle();
    expect(find.text('حليب'), findsOneWidget);
    expect(find.textContaining('المجموع'), findsOneWidget);
    // نحط ميزانية من الإعدادات.
    await tester.tap(find.byTooltip('إعدادات القائمة'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '500');
    await tester.tap(find.text('احفظ').last);
    await tester.pumpAndSettle();
    // «ابدأ التسوّق»: وضع المتجر، نشطب ثم «تسوّقت».
    await tester.tap(find.text('ابدأ التسوّق'));
    await tester.pumpAndSettle();
    expect(find.textContaining('اشتريت'), findsOneWidget);
    await tester.tap(find.text('حليب'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تسوّقت').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '120');
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('سجّل').last);
    await tester.pumpAndSettle();
    // 120 أكثر من 5 أضعاف المتوقع: نتأكد قبل التسجيل.
    await tester.tap(find.text('صحيح، سجّله'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    final data = container.first();
    final spends = shopSpendsOf(data.meta);
    expect(spends.single.amount, 120);
    expect(spends.single.bought, 1);
    expect(spends.single.planned, 12);
    expect(spends.single.items, ['حليب']);
    // قائمة أسبوعية: ترجع كاملة للمرة الجاية.
    final after = shopListsOf(data.meta).single.items;
    expect(after.map((i) => i.title), ['حليب']);
    expect(after.single.done, isFalse);
  });
}

const shopSpendsKeyForTest = shopSpendKey;
