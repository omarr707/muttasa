import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

const thu = Day(2026, 12, 3);

void main() {
  test('الفترات الفاضية: بين الأنشطة وقبل النوم، والقصيرة كمان', () {
    final e = ScheduleEngine(
      input(rules: [...basicRules, rule('work', morningWork())], today: thu),
    );
    final plan = e.day(thu);
    final gaps = freeGaps(plan, from: plan.wake);
    expect(gaps, isNotEmpty);
    for (final g in gaps) {
      expect(g.end - g.start, greaterThanOrEqualTo(10));
      expect(g.end, lessThanOrEqualTo(plan.bedtime));
      for (final b in plan.busy) {
        expect(b.span.overlapsRange(g.start, g.end), isFalse);
      }
    }
    // من بعد وقت معيّن: ولا فترة تبدأ قبله.
    final late = freeGaps(plan, from: 18 * 60);
    expect(late.every((g) => g.start >= 18 * 60), isTrue);
  });
}
