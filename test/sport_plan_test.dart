import 'package:flutter_test/flutter_test.dart';
import 'package:muttasa/features/routine/sport_log.dart';
import 'package:muttasa/features/routine/sport_plan.dart';
import 'package:schedule_core/schedule_core.dart';

void main() {
  test('قالب التقسيم حسب الأيام والهدف والعمر', () {
    List<String> f(int n, {String goal = 'general', String? age}) => [
      for (final d in sportSplit(type: 'gym', goal: goal, days: n, age: age))
        d.focus,
    ];
    expect(f(3), ['جسم كامل (أ)', 'جسم كامل (ب)', 'جسم كامل (أ)']);
    expect(f(4), ['علوي', 'سفلي', 'علوي', 'سفلي']);
    expect(f(5).first, startsWith('دفع'));
    expect(f(4, age: '60+').every((x) => x.startsWith('جسم كامل')), isTrue);
    expect(f(3, goal: 'upper'), ['علوي', 'سفلي', 'علوي']);
    final senior = sportSplit(
      type: 'home',
      goal: 'general',
      days: 2,
      age: '60+',
    );
    expect(senior.first.items.any((e) => e.$1.contains('توازن')), isTrue);
    expect(
      sportSplit(type: 'outdoor', goal: 'dunes', days: 1).single.focus,
      'طعس وكثبان',
    );
    expect(whoNote('25–34'), contains('150–300'));
  });

  test('أوزان التمارين: الحفظ وآخر مرة', () {
    final gym = sportSplit(type: 'gym', goal: 'general', days: 3).first;
    expect(loggableExercises(gym), contains('بنش برس'));
    expect(loggableExercises(gym), isNot(contains('إحماء')));
    final swim = sportSplit(type: 'swim', goal: 'general', days: 1).first;
    expect(loggableExercises(swim), isEmpty);
    final d1 = const Day(2026, 12, 1);
    final meta = {sportLogKey(d1): '{"بنش برس":[3,10,425]}'};
    final l = lastSet(meta, 'بنش برس', const Day(2026, 12, 3))!;
    expect(l.kg, 42.5);
    expect(lastSet(meta, 'بنش برس', d1), isNull);
    expect(sportHistory(meta).single.$1, d1);
  });
}
