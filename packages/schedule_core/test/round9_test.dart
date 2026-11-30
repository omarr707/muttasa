import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  const fri = Day(2026, 11, 27); // إجازة
  const tue = Day(2026, 12, 1); // دوام
  final withWork = [...basicRules, rule('work', morningWork())];

  test('أول كوب ماء مع الصحيان', () {
    final e = ScheduleEngine(input(rules: withWork, today: tue));
    for (final d in [fri, tue]) {
      final p = e.day(d);
      final water = p.lines.where((l) => l.kind == LineKind.water).toList();
      expect(water, isNotEmpty);
      expect(water.first.minute - p.wake, lessThanOrEqualTo(10));
      expect(water.first.title, 'كوب ماء على الريق');
    }
  });

  test('تنفّس في نص الدوام، وما تمر ساعتين بدون شي', () {
    final e = ScheduleEngine(input(rules: withWork, today: tue));
    final p = e.day(tue);
    final work = p.items.firstWhere((i) => i.kind == ItemKind.work);
    expect(
      p.lines.any(
        (l) =>
            l.kind == LineKind.breathe &&
            l.minute > work.start &&
            l.minute < work.end,
      ),
      isTrue,
    );
    final end = p.bedtime.clamp(0, minutesPerDay) - 30;
    final pts = <int>{
      p.wake,
      end,
      for (final l in p.lines)
        if (l.kind != LineKind.sleep) l.minute,
      for (final i in p.items)
        if (i.kind != ItemKind.work) ...[i.start, i.end],
    }.where((m) => m >= p.wake && m <= end).toList()..sort();
    for (var i = 1; i < pts.length; i++) {
      expect(pts[i] - pts[i - 1], lessThanOrEqualTo(125), reason: '${pts[i]}');
    }
  });

  test('التذكيرات الخفيفة ما تجي ورا بعض بأقل من 20 د (غير الماء)', () {
    final e = ScheduleEngine(input(rules: withWork, today: tue));
    final lines = e
        .day(tue)
        .lines
        .where((l) => l.kind == LineKind.stand || l.kind == LineKind.breathe)
        .toList();
    for (var i = 1; i < lines.length; i++) {
      expect(lines[i].minute - lines[i - 1].minute, greaterThanOrEqualTo(20));
    }
  });

  test('الإعدادات القديمة للتنفّس ينضاف لها «نص اليوم» مرة وحدة', () {
    final old = RemindersConfig.fromJson({
      'breatheSlots': ['afternoon'],
    });
    expect(old.breatheSlots, {BreatheSlot.afternoon, BreatheSlot.midday});
    final saved = RemindersConfig.fromJson(
      const RemindersConfig(breatheSlots: {BreatheSlot.night}).toJson(),
    );
    expect(saved.breatheSlots, {BreatheSlot.night});
  });

  test('الرسائل تنحط داخل الدوام، والمكالمات بعده', () {
    final people = [
      for (var i = 0; i < 6; i++)
        Person(
          id: 'p$i',
          name: 'شخص $i',
          addedAt: const Day(2026, 11, 1),
          freq: const ContactEvery.daily(),
          method: i.isEven ? ContactMethod.call : ContactMethod.whatsapp,
        ),
    ];
    for (final atWork in [true, false]) {
      final e = ScheduleEngine(
        input(
          rules: withWork,
          today: tue,
          people: people,
          contacts: ContactsConfig(
            enabled: true,
            maxPerDay: 6,
            messagesAtWork: atWork,
          ),
        ),
      );
      final p = e.day(tue);
      final work = p.items.firstWhere((i) => i.kind == ItemKind.work);
      final contacts = p.items.where((i) => i.kind == ItemKind.contact);
      final msgs = contacts.where((i) => i.icon == 'message').toList();
      final calls = contacts.where((i) => i.icon == 'call').toList();
      expect(msgs, isNotEmpty);
      for (final c in calls) {
        expect(c.start >= work.end || c.end <= work.start, isTrue);
      }
      final inside = msgs.where(
        (m) => m.start >= work.start && m.end <= work.end,
      );
      expect(inside.isNotEmpty, atWork, reason: 'atWork=$atWork');
      // ما تتداخل مع صلاة.
      for (final m in inside) {
        for (final pr in p.items.where((i) => i.kind == ItemKind.prayer)) {
          expect(m.start >= pr.end || m.end <= pr.start, isTrue);
        }
      }
    }
  });
}
