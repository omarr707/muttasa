import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  const thu = Day(2026, 11, 26);
  const fri = Day(2026, 11, 27);

  ScheduleEngine engineWith(WorkConfig w) =>
      ScheduleEngine(input(rules: [...basicRules, rule('work', w)]));

  test('بدون طريق: ما في سطر ولا حجز', () {
    final p = engineWith(morningWork()).day(thu);
    expect(p.lines.where((l) => l.kind == LineKind.commute), isEmpty);
  });

  test('الطريق يحجز قبل الدوام وبعده ويطلع سطرين', () {
    final w = morningWork().copyWith(
      commute: CommuteMode.drive,
      commuteTo: 30,
      commuteBack: 20,
    );
    final p = engineWith(w).day(thu);
    final lines = p.lines.where((l) => l.kind == LineKind.commute).toList();
    expect(lines.map((l) => l.key), [
      'commute:to:drive',
      'commute:back:drive',
    ]);
    expect(lines.first.minute, 450 - 30);
    expect(lines.last.minute, 960);
    expect(
      p.busy.where((b) => b.label == 'الطريق').map((b) => b.span),
      containsAll([const Span(420, 450), const Span(960, 980)]),
    );
    // ما ينحط شي مرن داخل الطريق.
    for (final i in p.items.where((i) => !i.fixed && !i.companion)) {
      final inTo = i.start < 450 && i.end > 420;
      final inBack = i.start < 980 && i.end > 960;
      expect(inTo || inBack, isFalse, reason: i.key);
    }
  });

  test('يوم الإجازة: ما في طريق', () {
    final w = morningWork().copyWith(
      commute: CommuteMode.ride,
      commuteTo: 20,
      commuteBack: 20,
    );
    final p = engineWith(w).day(fri);
    expect(p.lines.where((l) => l.kind == LineKind.commute), isEmpty);
  });

  test('«اطلع الحين» على وقت الطلعة للدوام', () {
    final w = morningWork().copyWith(
      commute: CommuteMode.drive,
      commuteTo: 30,
      commuteBack: 20,
    );
    final p = engineWith(w).day(thu);
    final n = planNotifications(p, const AppSettings(), today: thu, now: 0);
    final all = [...n.send.map((x) => (x.itemKey, x.minute, x.title))];
    expect(all, contains(('commute:to:drive', 420, 'اطلع الحين عشان توصل')));
  });

  test('الطريقة تنحفظ وترجع', () {
    final w = morningWork().copyWith(
      commute: CommuteMode.walk,
      commuteTo: 15,
      commuteBack: 15,
    );
    final back = WorkConfig.fromJson(w.toJson());
    expect(back.commute, CommuteMode.walk);
    expect(back.commuteTo, 15);
    expect(WorkConfig.fromJson(morningWork().toJson()).hasCommute, isFalse);
  });

  test('الدوام الثابت: «وصلت» متأخر يحرّك البداية، و«طلعت» يحرّك النهاية', () {
    final rules = [...basicRules, rule('work', morningWork())];
    final arrive = DayOverride(date: thu, itemKey: workArriveKey, start: 540);
    final leave = DayOverride(date: thu, itemKey: workLeaveKey, start: 900);
    final e = ScheduleEngine(
      input(
        rules: rules,
        overrides: {
          recordKey(thu, workArriveKey): arrive,
          recordKey(thu, workLeaveKey): leave,
        },
      ),
    );
    final w = e.day(thu).items.firstWhere((i) => i.kind == ItemKind.work);
    expect((w.start, w.end), (540, 900));
    expect(w.subtitle, contains('وصلت'));
    // الاستراحة 12:00 داخل الفترة فتبقى.
    expect(w.workBreak, const Span(720, 750));
  });

  test('الخروج يتبع الوصول: تكمل نفس الساعات من وقت ما وصلت', () {
    final work = morningWork().copyWith(leaveFollowsArrive: true);
    expect(WorkConfig.fromJson(work.toJson()).leaveFollowsArrive, isTrue);
    final base = ScheduleEngine(
      input(rules: [...basicRules, rule('work', morningWork())]),
    ).day(thu).items.firstWhere((i) => i.kind == ItemKind.work);
    final len = base.end - base.start;
    final arrive = DayOverride(date: thu, itemKey: workArriveKey, start: 532);
    final e = ScheduleEngine(
      input(
        rules: [...basicRules, rule('work', work)],
        overrides: {recordKey(thu, workArriveKey): arrive},
      ),
    );
    final w = e.day(thu).items.firstWhere((i) => i.kind == ItemKind.work);
    expect((w.start, w.end), (532, 532 + len));
  });
}
