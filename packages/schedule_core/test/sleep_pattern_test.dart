import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  const sun = Day(2026, 11, 22);
  const thu = Day(2026, 11, 26);

  List<Span> sleepsBeforeWake(DayPlan p) => [
    for (final b in p.busy)
      if (b.kind == BusyKind.sleep && b.span.start < p.wake) b.span,
  ];

  test('بدون سؤال النوم: الافتراضي يشتغل (نوم من 12 لين الصحيان)', () {
    final p = ScheduleEngine(input()).day(thu);
    expect(sleepsBeforeWake(p), [Span(0, p.wake)]);
    // ونوم المساء يعبر منتصف الليل.
    expect(
      p.busy.any(
        (b) => b.kind == BusyKind.sleep && b.span.end == minutesPerDay,
      ),
      isTrue,
    );
  });

  test('نوم يعبر منتصف الليل: 1:30 ص – 9:00 ص', () {
    final prof = riyadh().copyWith(wake: 9 * 60, sleep: 90);
    final engine = ScheduleEngine(input(profile: prof));
    final p = engine.day(thu);
    expect(p.wake, 9 * 60);
    expect(sleepsBeforeWake(p), [const Span(0, 9 * 60)]);
    expect(p.bedtime, minutesPerDay + 90);
    for (final i in p.items.where((i) => !i.fixed)) {
      expect(i.start >= p.wake, isTrue, reason: i.key);
    }
  });

  test('دوام ليلي: نوم النهار بالمدة المختارة بعد الوردية', () {
    final work = WorkConfig(
      pattern: WorkPattern.night,
      days: {
        DateTime.sunday: [const WorkPeriod(22 * 60, 6 * 60)],
      },
    );
    final prof = riyadh().copyWith(
      sleepPattern: SleepPattern.shift,
      shiftSleep: 6 * 60,
    );
    final engine = ScheduleEngine(
      input(profile: prof, rules: [...basicRules, rule('work', work)]),
    );
    final mon = engine.day(sun.next);
    expect(mon.wake, 390 + 360);
    final day = mon.busy.firstWhere(
      (b) => b.kind == BusyKind.sleep && b.span.start > 0,
    );
    expect(day.span, const Span(390, 750));
    // ليلة الوردية ما فيها نوم مساء.
    final s = engine.day(sun);
    expect(
      s.busy.any(
        (b) => b.kind == BusyKind.sleep && b.span.end == minutesPerDay,
      ),
      isFalse,
    );
  });

  test('على فترتين: فترتين نوم وبينهم صحيان', () {
    final prof = riyadh().copyWith(
      sleepPattern: SleepPattern.split,
      splitAt: 3 * 60,
      splitAwake: 45,
    );
    final p = ScheduleEngine(input(profile: prof)).day(thu);
    expect(sleepsBeforeWake(p), [const Span(0, 180), Span(225, p.wake)]);
  });

  test('على فترتين بس الصحيان قريب: نرجع لفترة وحدة', () {
    final prof = riyadh().copyWith(
      sleepPattern: SleepPattern.split,
      splitAt: 4 * 60,
      splitAwake: 30,
      wake: 4 * 60 + 40,
    );
    final p = ScheduleEngine(input(profile: prof)).day(thu);
    expect(sleepsBeforeWake(p), [Span(0, p.wake)]);
  });

  test('الملف يحفظ نمط النوم', () {
    final prof = riyadh().copyWith(
      sleepPattern: SleepPattern.split,
      splitAt: 200,
      splitAwake: 40,
      shiftSleep: 400,
    );
    final back = UserProfile.fromJson(prof.toJson());
    expect(back.sleepPattern, SleepPattern.split);
    expect(back.splitAt, 200);
    expect(back.splitAwake, 40);
    expect(back.shiftSleep, 400);
  });
}
