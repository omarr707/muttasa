import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

FlexConfig _meal(String t, Window w, int p, int d) => FlexConfig(
  kind: RuleKind.meal,
  title: t,
  icon: 'meal',
  duration: d,
  windows: [w],
  preferred: p,
  category: 'meals',
);

void main() {
  const tue = Day(2026, 12, 1);
  for (final first in [10 * 60, 12 * 60, 14 * 60]) {
    for (final pat in [FastPattern.p16, FastPattern.p18, FastPattern.p20]) {
      test('الصيام المتقطع ${fmtTime(first)} $pat: ما فيه أكل وقت الصيام', () {
        final fast = FastingConfig(pattern: pat, firstMeal: first);
        final p = ScheduleEngine(
          input(
            rules: [
              ...basicRules,
              rule('work', morningWork()),
              rule('meal:breakfast', _meal('الفطور', Window.morning, 390, 25)),
              rule('meal:lunch', _meal('الغداء', Window.any, 810, 30)),
              rule('meal:dinner', _meal('العشاء', Window.night, 1170, 30)),
              rule('fasting', fast),
            ],
            today: tue,
          ),
        ).day(tue);
        final meals = p.items.where((i) => i.kind == ItemKind.meal).toList()
          ..sort((a, b) => a.start.compareTo(b.start));
        expect(meals, isNotEmpty);
        for (final m in meals) {
          expect(
            m.start >= fast.firstMeal && m.end <= fast.lastMeal,
            isTrue,
            reason: '$m',
          );
          for (final r in p.rails.where((r) => r.kind == RailKind.fast)) {
            expect(m.end <= r.start || m.start >= r.end, isTrue, reason: '$m');
          }
        }
        // الاسم حسب مكانها، والوجبات ما تتكدس ورا بعض.
        if (meals.length > 1) {
          expect(meals.first.title, 'أول وجبة');
          expect(meals.last.title, 'آخر وجبة');
          expect(meals.last.start - meals.first.end, greaterThanOrEqualTo(60));
        }
      });
    }
  }

  group('تعديل الصيام لليوم', () {
    const tue = Day(2026, 12, 1);
    const fast = FastingConfig(firstMeal: 12 * 60);
    DayPlan plan(DayOverride? ov) => ScheduleEngine(
      input(
        rules: [
          ...basicRules,
          rule('meal:lunch', _meal('الغداء', Window.any, 810, 30)),
          rule('meal:dinner', _meal('العشاء', Window.night, 1170, 30)),
          rule('fasting', fast),
        ],
        overrides: {recordKey(tue, fastingKey): ?ov},
        today: tue,
      ),
    ).day(tue);

    test('أجّله ساعة: الوجبات والخط ينتقلون', () {
      final p = plan(
        const DayOverride(date: tue, itemKey: fastingKey, start: 13 * 60),
      );
      final meals = p.items.where((i) => i.kind == ItemKind.meal);
      expect(meals.every((m) => m.start >= 13 * 60), isTrue);
      expect(
        p.rails.any((r) => r.kind == RailKind.fast && r.end == 13 * 60),
        isTrue,
      );
    });

    test('بدون صيام اليوم: ما فيه خط صيام والفطور يرجع', () {
      final p = plan(
        const DayOverride(date: tue, itemKey: fastingKey, off: true),
      );
      expect(p.rails.where((r) => r.kind == RailKind.fast), isEmpty);
      expect(p.items.any((i) => i.key == 'meal:breakfast'), isTrue);
    });
  });
}
