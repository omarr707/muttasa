import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:muttasa/data/repository.dart';
import 'package:muttasa/features/challenges/challenges.dart';
import 'package:schedule_core/schedule_core.dart';

void main() {
  const start = Day(2026, 12, 14);
  const today = Day(2026, 12, 17); // اليوم الرابع

  ItemLog walk(Day d, {int? mins, ItemStatus st = ItemStatus.done}) => ItemLog(
    date: d,
    itemKey: 'habit:walk',
    status: st,
    actualSeconds: mins == null ? null : mins * 60,
    category: 'sport',
    title: 'المشي',
  );

  Map<String, ItemLog> logs(List<ItemLog> l) => {
    for (final x in l) recordKey(x.date, x.itemKey): x,
  };

  Challenge ch({
    String src = 'habit:walk',
    ChallengeMetric m = ChallengeMetric.amount,
    num? n = 20,
    ChallengeUnit? u = ChallengeUnit.minutes,
    int days = 7,
    int? goal,
  }) => Challenge(
    id: 'c1',
    src: src,
    title: 'المشي',
    icon: 'walk',
    metric: m,
    target: n,
    unit: u,
    days: days,
    goal: goal ?? days,
    start: start,
  );

  test('يحفظ ويرجع من meta', () {
    final c = ch(goal: 6);
    final back = challengesOf({
      challengesKey: encodeChallenges([c]),
    }).single;
    expect(back.src, 'habit:walk');
    expect(back.target, 20);
    expect(back.unit, ChallengeUnit.minutes);
    expect(back.goal, 6);
    expect(back.end, const Day(2026, 12, 20));
    expect(back.goalText, contains('20 د'));
  });

  test('المشي بالدقائق: كامل، ناقص، فات، واليوم', () {
    final data = AppData(
      logs: logs([
        walk(start, mins: 25),
        walk(start.add(1), mins: 10),
        // اليوم الثالث ما مشى.
        walk(today, mins: 20),
      ]),
    );
    final p = progressOf(ch(), data, today);
    expect(p.marks.take(4), [
      DayMark.met,
      DayMark.partial,
      DayMark.missed,
      DayMark.met,
    ]);
    expect(p.marks.skip(4), everyElement(DayMark.future));
    expect(p.met, 2);
    expect(p.todayMet, isTrue);
    expect(p.dayNumber, 4);
    expect(p.streak, 1);
    expect(p.reachable, isFalse); // 2 + 3 باقية < 7
  });

  test('«تمّ» بدون كمية ينحسب يوم كامل، و«تخطّيت» ما ينحسب', () {
    final data = AppData(
      logs: logs([walk(start), walk(start.add(1), st: ItemStatus.skipped)]),
    );
    final p = progressOf(ch(), data, today);
    expect(p.marks[0], DayMark.met);
    expect(p.marks[1], DayMark.missed);
  });

  test('بالأيام: أي تسجيل في اليوم يكفي، والسماح بيوم', () {
    final data = AppData(
      logs: logs([
        walk(start, mins: 5),
        walk(start.add(1), mins: 5),
        walk(start.add(2), mins: 5),
      ]),
    );
    final p = progressOf(
      ch(m: ChallengeMetric.days, n: null, u: null, goal: 6),
      data,
      today,
    );
    expect(p.met, 3);
    expect(p.streak, 3); // اليوم لسا ما تمّ، العدّ من أمس
    expect(p.reachable, isTrue);
    expect(p.todayMet, isFalse);
    expect(p.marks[3], DayMark.today);
  });

  test('الصلاة: في وقتها بس، القضاء ما ينحسب', () {
    ItemLog pr(String n, {int? v}) => ItemLog(
      date: start,
      itemKey: 'prayer:$n',
      status: ItemStatus.done,
      value: v,
    );
    final data = AppData(
      logs: logs([
        pr('fajr', v: 1), // قضاء
        pr('dhuhr'),
        pr('asr'),
        pr('maghrib'),
        pr('isha'),
      ]),
    );
    final c5 = ch(src: 'prayer', n: 5, u: ChallengeUnit.prayers);
    expect(progressOf(c5, data, today).marks[0], DayMark.partial);
    final c4 = ch(src: 'prayer', n: 4, u: ChallengeUnit.prayers);
    expect(progressOf(c4, data, today).marks[0], DayMark.met);
  });

  test('الماء باللتر والنوم بالساعات', () {
    final data = AppData(
      logs: {
        recordKey(start, 'water'): const ItemLog(
          date: start,
          itemKey: 'water',
          status: ItemStatus.done,
          value: 2000,
        ),
      },
      meta: {
        'sleep.n.${start.key}': jsonEncode({
          's': '2026-12-14T23:00:00',
          'e': '2026-12-15T06:30:00',
        }),
      },
    );
    final w = progressOf(
      ch(src: 'water', n: 2, u: ChallengeUnit.liters),
      data,
      today,
    );
    expect(w.marks[0], DayMark.met);
    final s = progressOf(
      ch(src: 'sleep', n: 7, u: ChallengeUnit.hours),
      data,
      today,
    );
    expect(s.marks[0], DayMark.met);
    expect(s.amounts[0], closeTo(7.5, .01));
    final s8 = progressOf(
      ch(src: 'sleep', n: 8, u: ChallengeUnit.hours),
      data,
      today,
    );
    expect(s8.marks[0], DayMark.partial);
  });

  test('الصيام المتقطع: يوم ملتزم = صيام بدون «فطرت قبل الوقت»', () {
    final data = AppData(meta: {'fast.broke.${start.add(1).key}': '600'});
    final c = ch(src: 'fast', m: ChallengeMetric.days, n: null, u: null);
    final p = progressOf(c, data, today, fasting: (d) => d != start.add(2));
    expect(p.marks.take(4), [
      DayMark.met,
      DayMark.partial, // فطر قبل الوقت: ناقص
      DayMark.missed, // يوم بدون صيام
      DayMark.today, // اليوم ما ينحسب لين يخلص
    ]);
    expect(p.met, 1);
  });

  test('الصيام: «نفّذته» يحسب اليوم على طول، واليوم اللي مو في الخطة', () {
    final c = ch(src: 'fast', m: ChallengeMetric.days, n: null, u: null);
    AppData d(Map<String, String> m) => AppData(meta: m);
    final done = progressOf(
      c,
      d({'fast.done.${today.key}': '1', 'fast.done.${start.key}': '1'}),
      today,
      fasting: (_) => false,
    );
    expect(done.todayMet, isTrue);
    expect(done.marks.first, DayMark.met);
    // فطر بعدها: الأقل يغلب.
    final less = progressOf(
      c,
      d({'fast.done.${today.key}': '1', 'fast.broke.${today.key}': '300'}),
      today,
      fasting: (_) => true,
    );
    expect(less.todayMet, isFalse);
  });

  test('بعد التسجيل: سطر التحدي لما يتمّ يومه، ومرة وحدة بس', () {
    final c = ch();
    final meta = {
      challengesKey: encodeChallenges([c]),
    };
    final before = AppData(meta: meta, logs: logs([walk(today, mins: 10)]));
    final after = AppData(meta: meta, logs: logs([walk(today, mins: 25)]));
    expect(challengeNewsOf(before, after, today), [contains('تحدي المشي')]);
    expect(challengeNewsOf(after, after, today), isEmpty);
  });

  test('التحدي الموقوف ينتقل لإنجازاتنا ويوقف العدّ', () {
    final c = ch().copyWith(stopped: start.add(1));
    final data = AppData(
      logs: logs([walk(start, mins: 30), walk(today, mins: 30)]),
    );
    final p = progressOf(c, data, today);
    expect(c.overOn(today), isTrue);
    expect(p.met, 1);
    expect(p.todayIndex, -1);
  });

  test('المصادر: الماء والنوم دائمًا، والأدوية لا', () {
    const data = AppData(
      rules: [
        Rule(
          id: 'r1',
          key: 'med:x',
          validFrom: start,
          config: FlexConfig(
            kind: RuleKind.habit,
            title: 'دواء',
            duration: 5,
            category: 'meds',
          ),
        ),
      ],
    );
    final ids = challengeSources(data, today).map((s) => s.id);
    expect(ids, containsAll(['water', 'sleep', 'habit:walk']));
    expect(ids, isNot(contains('med:x')));
  });
}
