import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  setUpAll(initTz);
  const start = Day(2026, 12, 1); // الثلاثاء

  Med med(
    String id, {
    MedFreq freq = MedFreq.daily,
    Set<int>? days,
    int monthDay = 1,
    int everyN = 2,
    Day? end,
    List<MedTime>? times,
  }) => Med(
    id: id,
    name: 'دواء $id',
    dose: 'حبة',
    freq: freq,
    days: days ?? allWeekdays,
    monthDay: monthDay,
    everyN: everyN,
    start: start,
    end: end,
    times: times ?? const [MedTime(MedAnchor.fixed, 9 * 60)],
  );

  test('متى يكون للدواء موعد', () {
    expect(med('a').dueOn(start.prev), isFalse);
    expect(med('a').dueOn(start), isTrue);
    expect(
      med('w', freq: MedFreq.weekly, days: {5}).dueOn(const Day(2026, 12, 4)),
      isTrue,
    );
    expect(
      med('w', freq: MedFreq.weekly, days: {5}).dueOn(const Day(2026, 12, 5)),
      isFalse,
    );
    expect(
      med(
        'm',
        freq: MedFreq.monthly,
        monthDay: 31,
      ).dueOn(const Day(2027, 2, 28)),
      isTrue,
    );
    expect(
      med('n', freq: MedFreq.everyN, everyN: 3).dueOn(const Day(2026, 12, 4)),
      isTrue,
    );
    expect(
      med('n', freq: MedFreq.everyN, everyN: 3).dueOn(const Day(2026, 12, 5)),
      isFalse,
    );
    expect(
      med('c', end: const Day(2026, 12, 7)).dueOn(const Day(2026, 12, 8)),
      isFalse,
    );
    expect(med('p', freq: MedFreq.asNeeded).dueOn(start), isFalse);
  });

  test('سطر الدواء في يومه، مع الفطور ووقت ثابت، وتنبيه + تذكير ثاني', () {
    const d = Day(2026, 12, 6);
    final rules = [
      ...basicRules,
      rule(
        'meds',
        MedsConfig(
          meds: [
            med(
              'a',
              times: const [
                MedTime(MedAnchor.breakfast),
                MedTime(MedAnchor.fixed, 21 * 60),
              ],
            ),
          ],
        ),
      ),
    ];
    final plan = ScheduleEngine(input(rules: rules, today: d)).day(d);
    final lines = plan.lines.where((l) => l.kind == LineKind.med).toList();
    expect(lines.map((l) => l.key), ['med:a#1', 'med:a#2']);
    expect(lines.last.minute, 21 * 60);
    final bf = plan.items.where((i) => i.key == 'meal:breakfast').firstOrNull;
    if (bf != null) expect(lines.first.minute, bf.start);
    final n = planNotifications(
      plan,
      const AppSettings(),
      today: d,
      now: 0,
    ).send.where((x) => x.med).toList();
    expect(n.length, 4);
    expect(n.where((x) => x.title == 'ما سجّلت دواءك').length, 2);
  });
}
