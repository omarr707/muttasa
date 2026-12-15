import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  const tue = Day(2026, 12, 1);

  test('دوام التهيئة 7:30–3:30 يطلع في الجدول حتى لو فيه دوام قديم', () {
    final old = rule(
      'work',
      morningWork(start: 600, end: 1080, bs: null, be: null),
    );
    final fresh = Rule(
      id: 'new',
      key: 'work',
      validFrom: tue,
      config: morningWork(start: 450, end: 930),
    );
    for (final order in [
      [old, fresh],
      [fresh, old],
    ]) {
      final e = ScheduleEngine(
        input(rules: [...basicRules, ...order], today: tue),
      );
      final w = e.day(tue).items.firstWhere((i) => i.kind == ItemKind.work);
      expect(w.start, 450);
      expect(w.end, 930);
    }
  });

  test('كتلة الصلاة: الأذان + انتظار الإقامة + مدة الصلاة', () {
    final e = ScheduleEngine(input(today: tue));
    final p = e.day(tue);
    final fajr = p.items.firstWhere((i) => i.key == 'prayer:fajr');
    expect(fajr.iqamaAt, fajr.start + 25);
    expect(fajr.end, fajr.start + 25 + 10);
    final maghrib = p.items.firstWhere((i) => i.key == 'prayer:maghrib');
    expect(maghrib.end - maghrib.start, 20);
    expect(const PrayersConfig().iqamaFor('asr', 'EG'), 20);
    final custom = PrayersConfig.fromJson(
      const PrayersConfig(iqama: {'isha': 15}, prayerMinutes: 12).toJson(),
    );
    expect(custom.iqamaFor('isha', 'SA'), 15);
    expect(custom.prayerMinutes, 12);
  });

  test('الصحيان مع الفجر يتحرك يوميًا، واقتراح النوم يكمل 7 ساعات', () {
    final p = riyadh().copyWith(wakeFajr: () => -20);
    expect(UserProfile.fromJson(p.toJson()).wakeFajr, -20);
    final e = ScheduleEngine(input(profile: p, today: tue));
    final pr = e.prayersFor(tue);
    expect(e.wakeOn(tue), pr.fajr - 20);
    expect(e.day(tue).wake, pr.fajr - 20);
    expect(e.suggestedBedtime(tue), (pr.fajr - 20 - 435) % 1440);
    final summer = const Day(2026, 6, 21);
    expect(e.wakeOn(summer), lessThan(e.wakeOn(tue)));
    final fixed = ScheduleEngine(input(today: tue));
    expect(fixed.wakeOn(tue), riyadh().wake);
  });

  test('العبارات: حسب الحالة والتكرار، وتسقط أول شي مع الحد اليومي', () {
    expect(phraseDue(tue, PhraseFreq.daily), isTrue);
    expect(
      [for (var k = 0; k < 4; k++) phraseDue(tue.add(k), PhraseFreq.everyOther)]
          .where((x) => x)
          .length,
      2,
    );
    expect(phraseFor(PhraseMood.weak, tue), isNotEmpty);
    expect(phraseFor(PhraseMood.weak, tue), phraseFor(PhraseMood.weak, tue));
    final s = AppSettings.fromJson(
      const AppSettings(
        motivation: MotivationSettings(freq: PhraseFreq.twiceWeek),
        rewards: RewardSettings(budget: RewardBudget.free),
      ).toJson(),
    );
    expect(s.motivation.freq, PhraseFreq.twiceWeek);
    expect(s.rewards.budget, RewardBudget.free);
    expect(const AppSettings().dailyCap, 8);

    final e = ScheduleEngine(
      input(rules: [...basicRules, rule('work', morningWork())], today: tue),
    );
    final phrase = phraseNotification(
      e,
      const MotivationSettings(freq: PhraseFreq.daily),
      tue,
    )!;
    final plan = planNotifications(
      e.day(tue),
      const AppSettings(dailyCap: 2),
      today: tue,
      now: 0,
      extra: [phrase],
    );
    expect(plan.send.any((n) => n.itemKey == 'phrase'), isFalse);
    expect(plan.dropped.any((n) => n.title == 'مُتَّسَع'), isTrue);
    final roomy = planNotifications(
      e.day(tue),
      const AppSettings(dailyCap: 40),
      today: tue,
      now: 0,
      extra: [phrase],
    );
    expect(roomy.send.any((n) => n.itemKey == 'phrase'), isTrue);
  });

  test('كافئ نفسك: بعد 7 أيام التزام، مرة بالأسبوع، وبدون أكل وقت الصيام', () {
    final logs = <String, ItemLog>{
      for (var k = 1; k <= 7; k++)
        recordKey(tue.add(-k), 'quran:wird'): ItemLog(
          date: tue.add(-k),
          itemKey: 'quran:wird',
          status: ItemStatus.done,
        ),
    };
    final e = ScheduleEngine(input(today: tue, logs: logs));
    final t = rewardTrigger(e, today: tue);
    expect(t, isNotNull);
    expect(t!.reason, RewardReason.streak);
    expect(t.text, contains('7 أيام'));
    expect(rewardTrigger(e, today: tue, lastReward: tue.add(-3)), isNull);
    final none = ScheduleEngine(input(today: tue));
    expect(rewardTrigger(none, today: tue), isNull);
    final fasting = rewardOptions(RewardBudget.big, fasting: true);
    expect(fasting.any((r) => r.food), isFalse);
    expect(
      rewardOptions(
        RewardBudget.free,
        fasting: false,
      ).every((r) => r.budget == RewardBudget.free),
      isTrue,
    );
  });
}
