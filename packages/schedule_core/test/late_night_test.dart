import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

// الثلاثاء 1 ديسمبر 2026.
const thu = Day(2026, 12, 3);
const fri = Day(2026, 12, 4);
const sat = Day(2026, 12, 5);
const sun = Day(2026, 12, 6);

OneOff _event(Day d, int start, int dur, {String title = 'زواج'}) => OneOff(
  id: 'e-${d.key}-$start',
  kind: OneOffKind.event,
  title: title,
  date: d,
  start: start,
  duration: dur,
);

/// [late]: اخترت «أخّر نوم الليلة» يوم [lateOn].
ScheduleEngine _engine({
  List<OneOff> oneOffs = const [],
  ContactsConfig contacts = const ContactsConfig(),
  bool late = true,
  Day lateOn = thu,
}) => ScheduleEngine(
  input(
    rules: [...basicRules, rule('work', morningWork())],
    oneOffs: oneOffs,
    contacts: contacts,
    today: thu,
    overrides: {
      if (late)
        recordKey(lateOn, lateNightKey): DayOverride(
          date: lateOn,
          itemKey: lateNightKey,
          start: 0,
        ),
    },
  ),
);

void expectNoSleepDuring(DayPlan p, int from, int to) {
  for (final b in p.busy.where((b) => b.kind == BusyKind.sleep)) {
    expect(
      b.span.end <= from || b.span.start >= to,
      isTrue,
      reason: 'نوم ${fmtTime(b.span.start)}–${fmtTime(b.span.end)}',
    );
  }
}

void main() {
  test('بدون سهرة: النوم والصحيان كالعادة', () {
    final e = _engine();
    expect(e.day(thu).bedtime, 1350);
    expect(e.day(fri).wake, 270);
    expect(e.lateNightOn(thu), isNull);
  });

  test('مناسبة لين 3 الفجر بدون «أخّر نوم الليلة»: النوم كما هو وتنبيه', () {
    final e = _engine(oneOffs: [_event(thu, 21 * 60, 6 * 60)], late: false);
    expect(e.day(thu).bedtime, 1350);
    expect(e.day(fri).wake, 270);
    expect(e.lateNightOn(thu), isNull);
    final cf = e.lateConflictOn(thu)!;
    expect(cf.end, minutesPerDay + 3 * 60);
    expect(cf.title, 'زواج');
  });

  test('مناسبة لين 3 الفجر: النوم بعدها، والصحيان يتأخّر', () {
    final e = _engine(oneOffs: [_event(thu, 21 * 60, 6 * 60)]);
    final p = e.day(thu);
    expect(p.bedtime, greaterThanOrEqualTo(minutesPerDay + 3 * 60 + 15));
    expectNoSleepDuring(p, 21 * 60, minutesPerDay);
    final f = e.day(fri);
    // الجمعة بدون دوام: ينام مدته المعتادة من وقت نومه الجديد.
    expect(f.wake, greaterThan(270));
    expect(f.wake, greaterThanOrEqualTo(p.bedtime - minutesPerDay + 6 * 60));
    final tail = f.items.where((i) => i.key == 'late#tail').single;
    expect(tail.start, 0);
    expect(tail.end, 3 * 60);
    expect(tail.title, 'زواج');
    // ما فيه شي مرن بين نص الليل والصحيان (غير الصلاة).
    for (final i in f.items) {
      if (i.kind == ItemKind.prayer || i.key == 'late#tail') continue;
      if (i.fixed) continue;
      expect(
        i.start >= f.wake,
        isTrue,
        reason: '${i.title} ${fmtTime(i.start)}',
      );
    }
  });

  test('سهرة لين قبل الفجر بشوي: تصلي الفجر وتنام', () {
    final e0 = _engine();
    final fajr = e0.prayersFor(fri).fajr;
    final e = _engine(
      oneOffs: [_event(thu, 21 * 60, minutesPerDay - 21 * 60 + fajr - 30)],
    );
    final late = e.lateNightOn(thu)!;
    expect(late.bed, greaterThanOrEqualTo(minutesPerDay + fajr + 25));
    expect(e.day(fri).wake, greaterThan(fajr + 25));
  });

  test('سهرة قبل يوم دوام: الصحيان ما يتعدّى الدوام', () {
    final e = _engine(oneOffs: [_event(sat, 21 * 60, 5 * 60)], lateOn: sat);
    final s = e.day(sun);
    expect(s.wake, greaterThan(270));
    expect(s.wake, lessThanOrEqualTo(450 - 45));
  });

  test('شي يبدأ بعد نص الليل الصبح الباكر مو سهرة', () {
    final e = _engine(oneOffs: [_event(thu, 60, 60)]);
    expect(e.lateNightOn(thu), isNull);
    expect(e.day(thu).bedtime, 1350);
  });

  test('المناسبة الملغاة اليوم ما تأخّر النوم', () {
    final o = _event(thu, 21 * 60, 6 * 60);
    final e = ScheduleEngine(
      input(
        rules: [...basicRules, rule('work', morningWork())],
        oneOffs: [o],
        overrides: {
          '${thu.key}|${o.itemKey}': DayOverride(
            date: thu,
            itemKey: o.itemKey,
            off: true,
          ),
        },
        today: thu,
      ),
    );
    expect(e.lateNightOn(thu), isNull);
  });

  group('خرجة الأصحاب', () {
    ContactsConfig cfg({required bool suggested}) => ContactsConfig(
      outings: [
        OutingConfig(
          kind: OutingKind.friends,
          enabled: true,
          days: const {DateTime.thursday},
          windowStart: 21 * 60,
          windowEnd: 3 * 60,
          suggested: suggested,
        ),
      ],
    );

    test('ثابتة لين 3 الفجر: محجوزة كلها والنوم بعدها', () {
      final e = _engine(contacts: cfg(suggested: false));
      final p = e.day(thu);
      final o = p.items.where((i) => i.key == 'outing:friends').single;
      expect(o.start, 21 * 60);
      expect(o.end, minutesPerDay + 3 * 60);
      expect(p.bedtime, greaterThanOrEqualTo(minutesPerDay + 3 * 60 + 15));
      expectNoSleepDuring(p, 21 * 60, minutesPerDay);
      expect(e.day(fri).wake, greaterThan(270));
    });

    test('مقترحة: ما تغيّر نومك لين تثبّتها', () {
      final e = _engine(contacts: cfg(suggested: true));
      expect(e.day(thu).bedtime, 1350);
    });
  });
}
