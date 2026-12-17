import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  const sun = Day(2026, 11, 22); // أحد
  test('«بعد ساعة» يدخل داخل الدوام بدل ما ينزل لبعده', () {
    final rules = [...basicRules, rule('work', morningWork())];
    final plan = ScheduleEngine(input(rules: rules)).day(sun);
    final work = plan.byKey('work#0')!;
    // عنصر وهمي قصير، والحين قبل الدوام بنص ساعة.
    final now = work.start - 30;
    final item = plan.items.firstWhere((i) => !i.fixed && i.duration <= 30);
    final slot = postponeHourSlot(plan, item, now, frameKeys: {work.key})!;
    expect(slot, greaterThanOrEqualTo(now + 60));
    expect(slot, lessThan(work.end), reason: 'المفروض داخل وقت الدوام');
  });
}
