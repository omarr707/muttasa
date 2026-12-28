import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  const sun = Day(2026, 11, 22);
  OneOff o(String id, OneOffKind k, int s, int m) =>
      OneOff(id: id, kind: k, title: id, date: sun, start: s, duration: m);

  test('نقل اللي أضفته بوقت يغيّر مكانه', () {
    final plan = ScheduleEngine(
      input(
        rules: basicRules,
        oneOffs: [o('t', OneOffKind.task, 600, 30)],
        overrides: {
          recordKey(sun, 'once:t'): const DayOverride(
            date: sun,
            itemKey: 'once:t',
            start: 660,
          ),
        },
      ),
    ).day(sun);
    expect(plan.byKey('once:t')!.start, 660);
  });

  test('المهمة تنتقل لأقرب فراغ، والموعدين يبقون لصاحبهم', () {
    final plan = ScheduleEngine(
      input(
        rules: basicRules,
        oneOffs: [
          o('a', OneOffKind.event, 1000, 60),
          o('t', OneOffKind.task, 1010, 30),
          o('b', OneOffKind.event, 1180, 60),
          o('c', OneOffKind.event, 1200, 30),
        ],
      ),
    ).day(sun);
    final pairs = [
      for (final x in plan.conflicts)
        if ({
          x.a.kind,
          x.b.kind,
        }.difference({ItemKind.event, ItemKind.task}).isEmpty)
          x,
    ];
    final r = autoArrange(plan, pairs);
    expect(r.moves.keys, ['once:t']);
    final t = r.moves['once:t']!;
    for (final b in plan.busy) {
      if (b.key == 'once:t') continue;
      expect(b.span.overlapsRange(t, t + 30), isFalse, reason: b.label);
    }
    expect(r.failed.length, 1);
    // ما فيه مكان بعد «الحين»: أقرب فراغ في اليوم بدل ما يبقى متعارض.
    expect(autoArrange(plan, pairs, now: 1435).moves, isNotEmpty);
  });
}
