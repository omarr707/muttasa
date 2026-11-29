import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

void main() {
  const start = Day(2026, 11, 1);
  const smoking = QuitPlan(
    id: 's',
    kind: QuitKind.smoking,
    startDay: start,
    perDay: 20,
    packPrice: 25,
    cravings: [
      Craving(when: CravingTime.lunch),
      Craving(when: CravingTime.stress),
      Craving(when: CravingTime.bed, alt: 'كوب بابونج'),
    ],
  );

  ItemLog log(Day d, String key, ItemStatus s, {int? value}) =>
      ItemLog(date: d, itemKey: key, status: s, value: value);

  test('الزلّة ما تصفّر: 3 نظيف + زلّة + نظيف = 4 من 5', () {
    final logs = <String, ItemLog>{};
    for (var i = 0; i < 5; i++) {
      final d = start.add(i);
      logs[recordKey(d, smoking.checkKey)] = log(
        d,
        smoking.checkKey,
        i == 3 ? ItemStatus.notDone : ItemStatus.done,
        value: i == 3 ? 4 : null,
      );
    }
    logs[recordKey(start, smoking.urgeKey)] = log(
      start,
      smoking.urgeKey,
      ItemStatus.done,
      value: 2,
    );
    final p = quitProgress(smoking, logs, start.add(4));
    expect(p.clean, 4);
    expect(p.slips, 1);
    expect(p.elapsed, 5);
    expect(p.bestStreak, 3);
    expect(p.currentStreak, 1);
    expect(p.urges, 2);
    expect(p.checkedToday, isTrue);
    // 5 أيام × 20 سيجارة − 4 في يوم الزلّة = 96 سيجارة × 25/20.
    expect(p.saved, 120);
    expect(p.dayNumber, 5);
    expect(p.stage, QuitStage.start);
  });

  test('اليوم بدون تسجيل ما يدخل المجموع، والأمس بدون تسجيل يدخل', () {
    final p = quitProgress(smoking, const {}, start.add(2));
    expect(p.elapsed, 2);
    expect(p.clean, 0);
    expect(p.checkedToday, isNull);
  });

  test('التخفيف التدريجي: 15 ثم 10 ثم 5 ثم صفر، و«خفّف» يرجع خطوة', () {
    expect(smoking.targetOn(start), 15);
    expect(smoking.targetOn(start.add(7)), 10);
    expect(smoking.targetOn(start.add(14)), 5);
    expect(smoking.targetOn(start.add(21)), 0);
    expect(smoking.targetOn(start.add(14), easeWeeks: 1), 10);
    final q = smoking.copyWith(
      method: QuitMethod.quitDay,
      quitDay: start.add(3),
    );
    expect(q.targetOn(start.add(2)), 20);
    expect(q.targetOn(start.add(3)), 0);
  });

  test('البدائل بوقتها من يوم المستخدم، والتوتر بدون وقت', () {
    final lines = quitLines(
      [smoking],
      start.add(1),
      wake: 6 * 60,
      bedtime: 23 * 60,
      lunch: 13 * 60,
    );
    expect(lines.length, 2);
    expect(lines.first.minute, 13 * 60 + 40);
    expect(lines.last.minute, 23 * 60 - 20);
    expect(lines.last.title, contains('كوب بابونج'));
    // قبل بداية الخطة: لا شيء.
    expect(
      quitLines([smoking], start.add(-1), wake: 360, bedtime: 1380),
      isEmpty,
    );
  });

  test('العادة الخاصة: اسم محايد وبدائلها «وقت الهدوء»', () {
    const priv = QuitPlan(
      id: 'p',
      kind: QuitKind.private,
      name: 'حماية البصر',
      startDay: start,
      cravings: [Craving(when: CravingTime.bed)],
    );
    expect(priv.title, 'حماية البصر');
    final l = quitLines([priv], start, wake: 360, bedtime: 1380).single;
    expect(l.title, startsWith('وقت الهدوء'));
    expect(l.title, isNot(contains('خاصة')));
    final back = QuitPlan.fromJson(priv.toJson());
    expect(back.isPrivate, isTrue);
    expect(back.cravings.single.when, CravingTime.bed);
  });

  test('المراحل: 30 بداية، 90 ثبات، 180 تحرّر', () {
    expect(smoking.stageOn(start.add(29)), QuitStage.start);
    expect(smoking.stageOn(start.add(30)), QuitStage.steady);
    expect(smoking.stageOn(start.add(120)), QuitStage.free);
  });

  test('«خفّف الخطة» يرجع خطوة في التخفيف، والحد يتحفظ', () {
    final eased = smoking.copyWith(ease: 1, limit: 3);
    final wk2 = start.add(8);
    expect(eased.targetOn(wk2), smoking.targetOn(start));
    final back = QuitPlan.fromJson(eased.toJson());
    expect(back.ease, 1);
    expect(back.limit, 3);
  });
}
