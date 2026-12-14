import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:muttasa/data/repository.dart';
import 'package:muttasa/features/car/car_model.dart';
import 'package:muttasa/features/logs/logs.dart';
import 'package:muttasa/features/logs/report_pdf.dart';
import 'package:schedule_core/schedule_core.dart';

void main() {
  const d1 = Day(2026, 12, 1);
  const d2 = Day(2026, 12, 2);

  ItemLog reading(Day d, int n, int v, {int? v2, int at = 480}) => ItemLog(
    date: d,
    itemKey: 'health:g#$n',
    status: ItemStatus.done,
    plannedStart: n == 1 ? 420 : 1200,
    doneAt: at,
    value: v,
    value2: v2,
    category: 'health',
    title: 'قياس السكر',
  );

  test('السكر: أعمدة بأوقات الجدول، ومتوسط وأعلى وأقل', () {
    final data = AppData(
      logs: {
        for (final l in [
          reading(d1, 1, 100),
          reading(d1, 2, 140),
          reading(d2, 1, 120),
        ])
          recordKey(l.date, l.itemKey): l,
      },
    );
    final s = allSeries(data).single;
    expect(s.id, 'health:g');
    expect(s.kind, LogKind.number);
    expect(s.cols.map((c) => c.id), ['1', '2']);
    expect(s.cols.first.label, fmtTime(420));
    final st = statsOf(s, s.between(d1, d2), 2);
    expect(st.avg, 120);
    expect(st.max, 140);
    expect(st.min, 100);
    expect(st.days, 2);
  });

  test('الضغط رقمين، والماء باللتر، والدوام بالساعات', () {
    final data = AppData(
      logs: {
        recordKey(d1, 'health:p#1'): const ItemLog(
          date: d1,
          itemKey: 'health:p#1',
          status: ItemStatus.done,
          value: 120,
          value2: 80,
          category: 'health',
          title: 'قياس الضغط',
        ),
        recordKey(d1, 'water'): const ItemLog(
          date: d1,
          itemKey: 'water',
          status: ItemStatus.pending,
          value: 1500,
          category: 'water',
        ),
      },
      overrides: {
        recordKey(d1, workArriveKey): const DayOverride(
          date: d1,
          itemKey: workArriveKey,
          start: 470,
        ),
        recordKey(d1, workLeaveKey): const DayOverride(
          date: d1,
          itemKey: workLeaveKey,
          start: 470 + 8 * 60,
        ),
      },
    );
    final all = {for (final s in allSeries(data)) s.id: s};
    final p = all['health:p']!;
    expect(p.kind, LogKind.pair);
    expect(cellText(p, p.points.single), '120/80 · طبيعي');
    final w = all['water']!;
    expect(w.points.single.v, 1.5);
    final work = all['work']!;
    expect(work.points.firstWhere((x) => x.col == 'h').v, 480);
  });

  test('السيارة: الزيت بالكيلو أو الشهور، أيهما أول', () {
    const today = Day(2026, 12, 7);
    const car = Car(km: 50000, kmAt: today, perMonth: 1500);
    final oil = defaultCarTasks
        .firstWhere((t) => t.id == 'oil')
        .copyWith(lastKm: 45300, lastDate: today.add(-60));
    final due = dueOf(oil, car, today)!;
    expect(due.kmLeft, 300);
    expect(due.soon, isTrue);
    // بعد شهر: العداد المقدّر 51500، فتعدّى.
    expect(dueOf(oil, car, today.add(30))!.overdue, isTrue);
    // الأوراق: تنبيه قبل أسبوعين وقبل يوم.
    final meta = {
      carKey: jsonEncode(car.toJson()),
      carTasksKey: jsonEncode([
        for (final t in defaultCarTasks)
          (t.id == 'reg' ? t.copyWith(expires: today.add(20)) : t).toJson(),
      ]),
    };
    final n = carNotifications(meta, today);
    expect(n.map((x) => x.date), [today.add(6), today.add(19)]);
  });

  test('تقرير PDF يطلع بالعربي بدون أخطاء', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final data = AppData(
      logs: {recordKey(d1, 'health:g#1'): reading(d1, 1, 110)},
    );
    final bytes = await buildLogReport(
      allSeries(data),
      from: d1,
      to: d2,
      name: 'تقرير قياس السكر',
    );
    expect(bytes.length, greaterThan(1000));
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });

  test(
    'سجلّاتي: القيلولة والمشروبات واللي صار فجأة، والرياضة والعناية بقسمها',
    () {
      final data = AppData(
        meta: {
          'naps.${d1.key}': jsonEncode([
            {'s': '2026-12-01T14:00:00.000', 'm': 40},
          ]),
          'drink.${d1.key}': jsonEncode([
            {'m': 600, 't': 'coffee', 'ml': 200},
          ]),
        },
        oneOffs: const [
          OneOff(
            id: 'o1',
            kind: OneOffKind.event,
            title: 'ضيوف · أبو خالد',
            date: d2,
            start: 1200,
            duration: 60,
            note: 'sudden:guests',
          ),
        ],
        logs: {
          for (final l in [
            const ItemLog(
              date: d1,
              itemKey: 'care:barber',
              status: ItemStatus.done,
              category: 'care',
              title: 'الحلاق',
            ),
            const ItemLog(
              date: d1,
              itemKey: 'habit:sport',
              status: ItemStatus.done,
              category: 'sport',
              title: 'الرياضة',
            ),
          ])
            recordKey(l.date, l.itemKey): l,
        },
      );
      final all = {for (final s in allSeries(data)) s.id: s};
      expect(all['naps']!.points.single.v, 40);
      expect(all['naps']!.group, 'sleep');
      expect(all['drinks']!.points.single.text, contains('قهوة'));
      expect(all['sudden']!.points.single.col, 'guests');
      expect(all['sudden']!.group, 'day');
      expect(all['care:barber']!.group, 'care');
      expect(all['habit:sport']!.group, 'sport');
    },
  );
}
