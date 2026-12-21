import 'dart:math';

import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

/// مسح عام: الإضافات كلها مع بعض (دوام، نوم، رمضان، صيام متقطع، سفر،
/// مذاكرة، طلعات، مناسبات، أدوية، أطفال) ونطلع أي تضارب.
/// فيه مكان للوجبة داخل نافذة الأكل خارج الدوام وكل المحجوز؟
bool _roomOutsideWork(DayPlan p, PlanItem meal) {
  final fast = p.rails.where((r) => r.kind == RailKind.fast).toList();
  final busy = [
    for (final b in p.busy)
      if (b.key != meal.key) b.span,
    for (final r in fast) Span(r.start, r.end),
  ];
  // نافذة الأكل = بين خط الصيام اللي قبل الوجبة واللي بعدها.
  var from = 0, to = minutesPerDay;
  for (final r in fast) {
    if (r.end <= meal.start + 1 && r.end > from) from = r.end;
    if (r.start >= meal.end - 1 && r.start < to) to = r.start;
  }
  for (var t = from; t + meal.duration <= to; t += 5) {
    final s = Span(t, t + meal.duration);
    final others = p.items.where(
      (i) => i.kind == ItemKind.meal && i.key != meal.key,
    );
    final apart = others.every(
      (o) => (o.start - t).abs() >= 60 + meal.duration,
    );
    final near = (t - meal.start).abs() <= 90;
    if (busy.every((b) => !b.overlaps(s)) && apart && near) return true;
  }
  return false;
}

void main() {
  final rnd = Random(20261217);
  final problems = <String, List<String>>{};
  void bad(String cat, String msg) => (problems[cat] ??= []).add(msg);

  FlexConfig meal(String t, Window w, int p, int d) => FlexConfig(
    kind: RuleKind.meal,
    title: t,
    icon: 'meal',
    duration: d,
    windows: [w],
    preferred: p,
    category: 'meals',
  );

  var days = 0;
  for (var trial = 0; trial < 160; trial++) {
    final feats = <String>[];
    final rules = <Rule>[
      ...basicRules,
      rule('meal:lunch', meal('الغداء', Window.any, 810, 30)),
      rule('meal:dinner', meal('العشاء', Window.night, 1170, 30)),
    ];
    final work = rnd.nextInt(4);
    if (work == 1) {
      rules.add(rule('work', morningWork()));
      feats.add('دوام صباحي');
    } else if (work == 2) {
      rules.add(
        rule(
          'work',
          morningWork(
            start: 14 * 60,
            end: 22 * 60,
            bs: 18 * 60,
            be: 18 * 60 + 30,
          ),
        ),
      );
      feats.add('دوام مسائي');
    } else if (work == 3) {
      rules.add(
        rule(
          'work',
          morningWork(start: 22 * 60, end: 6 * 60, bs: null, be: null),
        ),
      );
      feats.add('دوام ليلي');
    }
    if (rnd.nextBool()) {
      final first = (8 + rnd.nextInt(7)) * 60;
      final fc = FastingConfig(
        pattern: FastPattern.values[rnd.nextInt(4)],
        firstMeal: first,
      );
      rules.add(rule('fasting', fc));
      feats.add('صيام متقطع ${fmtTime(first)}–${fmtTime(fc.lastMeal % 1440)}');
    }
    if (rnd.nextBool()) {
      rules.add(
        rule(
          'habit:study',
          FlexConfig(
            kind: RuleKind.habit,
            title: 'مذاكرة',
            icon: 'study',
            duration: 45,
            windows: [Window.values[rnd.nextInt(Window.values.length)]],
            category: 'study',
            recurrence: const TimesPerWeek(5),
          ),
        ),
      );
      feats.add('مذاكرة');
    }
    if (rnd.nextBool()) {
      rules.add(
        rule(
          'meds',
          MedsConfig(
            meds: [
              Med(
                id: 'm1',
                name: 'دواء',
                start: const Day(2026, 1, 1),
                times: const [
                  MedTime(MedAnchor.breakfast),
                  MedTime(MedAnchor.lunch),
                  MedTime(MedAnchor.dinner),
                  MedTime(MedAnchor.bed),
                ],
              ),
            ],
          ),
        ),
      );
      feats.add('أدوية');
    }
    if (rnd.nextBool()) {
      rules.add(
        rule(
          'kid:k',
          KidConfig(
            child: 'ولد',
            days: {
              for (final d in [7, 1, 2, 3, 4])
                d: const KidDay(drop: 400, pick: 780),
            },
          ),
        ),
      );
      feats.add('أطفال');
    }
    final pattern = rnd.nextInt(5) == 0
        ? SleepPattern.split
        : SleepPattern.night;
    if (pattern == SleepPattern.split) feats.add('نوم فترتين');
    final ramadan = rnd.nextInt(3) == 0;
    final start = ramadan
        ? Day(2027, 2, 2 + rnd.nextInt(30))
        : Day(2026, 1 + rnd.nextInt(11), 1 + rnd.nextInt(27));
    if (ramadan) feats.add('رمضان');
    final modes = <LifeMode>[
      if (rnd.nextInt(4) == 0)
        LifeMode(
          id: 'tr',
          kind: ModeKind.travel,
          from: start.add(2),
          to: start.add(8),
          workOff: rnd.nextBool(),
          country: 'EG',
          city: 'القاهرة',
          lat: 30.0444,
          lng: 31.2357,
          timezone: 'Africa/Cairo',
        ),
    ];
    if (modes.isNotEmpty) feats.add('سفر');
    final outing = rnd.nextBool();
    final lateOut = outing && rnd.nextBool();
    final contacts = ContactsConfig(
      outings: [
        OutingConfig(
          kind: OutingKind.friends,
          enabled: outing,
          days: {start.add(1).weekday},
          windowStart: 20 * 60,
          windowEnd: lateOut ? 2 * 60 : 23 * 60,
          suggested: rnd.nextBool(),
        ),
      ],
    );
    if (outing) feats.add(lateOut ? 'خرجة لين 2' : 'خرجة');
    final oneOffs = <OneOff>[
      if (rnd.nextBool())
        OneOff(
          id: 'occ',
          kind: OneOffKind.event,
          title: 'زواج',
          date: start.add(3),
          start: 21 * 60,
          duration: 120 + rnd.nextInt(5) * 60,
          icon: 'occ.wedding',
        ),
    ];
    if (oneOffs.isNotEmpty) feats.add('مناسبة');
    final wake = 240 + rnd.nextInt(10) * 15;
    final sleep = 1260 + rnd.nextInt(10) * 15;
    final engine = ScheduleEngine(
      input(
        profile: riyadh(
          wake: wake,
          sleep: sleep,
        ).copyWith(sleepPattern: pattern),
        rules: rules,
        modes: modes,
        contacts: contacts,
        oneOffs: oneOffs,
        today: start,
        settings: const AppSettings(
          season: SeasonSettings(ramadanYears: {1448: true}),
        ),
      ),
    );
    final tag = feats.join('، ');
    for (var k = 0; k < 12; k++) {
      final d = start.add(k);
      final p = engine.day(d);
      days++;
      final at = '[$tag] $d';
      final flex = p.items.where((i) => !i.fixed && !i.companion).toList();
      for (final i in p.items) {
        if (i.end <= i.start) bad('مدة صفر أو سالبة', '$at ${i.title}');
      }
      for (var a = 0; a < flex.length; a++) {
        for (var b = a + 1; b < flex.length; b++) {
          if (flex[a].span.overlaps(flex[b].span)) {
            bad(
              'عنصرين فوق بعض',
              '$at ${flex[a].title} ${fmtTime(flex[a].start)} / ${flex[b].title} ${fmtTime(flex[b].start)}',
            );
          }
        }
      }
      final fastRails = p.rails.where((r) => r.kind == RailKind.fast).toList();
      for (final f in flex) {
        for (final b in p.busy.where((b) => b.kind != BusyKind.flex)) {
          if (b.key == f.key) continue;
          // السهرة الطويلة فيها صلاة: تصليها وأنت هناك.
          if (f.key.startsWith('outing:') &&
              f.end - f.start > 2 * 60 &&
              b.label.startsWith('صلاة')) {
            continue;
          }
          // الصيام المتقطع ونافذة الأكل كلها وقت الدوام: تاكل في الدوام
          // (مقصود، بس بعد ما يجرّب الاستراحة وقبل/بعد الدوام).
          if (f.kind == ItemKind.meal &&
              b.kind == BusyKind.work &&
              fastRails.isNotEmpty &&
              !_roomOutsideWork(p, f)) {
            continue;
          }
          if (f.span.overlaps(b.span)) {
            bad(
              'مرن داخل ${b.kind.name}',
              '$at ${f.title} ${fmtTime(f.start)}–${fmtTime(f.end)} / ${b.label} ${fmtTime(b.span.start)}–${fmtTime(b.span.end)}',
            );
          }
        }
      }
      for (final m in p.items.where((i) => i.kind == ItemKind.meal)) {
        for (final r in fastRails) {
          if (m.start < r.end && r.start < m.end) {
            bad('أكل وقت الصيام', '$at ${m.title} ${fmtTime(m.start)}');
          }
        }
      }
      // رمضان: ما فيه أكل بين الفجر والمغرب.
      if (p.context?.fasting ?? false) {
        for (final m in p.items.where((i) => i.kind == ItemKind.meal)) {
          if (m.start > p.prayers.fajr && m.end < p.prayers.maghrib) {
            bad('أكل في نهار رمضان', '$at ${m.title} ${fmtTime(m.start)}');
          }
        }
        for (final l in p.lines.where((l) => l.kind == LineKind.water)) {
          if (l.minute > p.prayers.fajr + 5 &&
              l.minute < p.prayers.maghrib - 5) {
            bad('ماء في نهار رمضان', '$at ${fmtTime(l.minute)}');
          }
        }
      }
      // التنبيهات الخفيفة (ماء، حركة، تنفّس) ما ترن وقت النوم.
      for (final l in p.lines.where(
        (l) => const {
          LineKind.water,
          LineKind.stand,
          LineKind.breathe,
        }.contains(l.kind),
      )) {
        for (final b in p.busy.where((b) => b.kind == BusyKind.sleep)) {
          if (l.minute > b.span.start && l.minute < b.span.end) {
            bad(
              'تذكير وقت النوم',
              '$at ${l.kind.name} ${fmtTime(l.minute)} / ${b.label}',
            );
          }
        }
      }
      final shift = p.items.any(
        (i) =>
            i.kind == ItemKind.work && (i.start == 0 || i.end >= minutesPerDay),
      );
      if (!shift && p.bedtime - p.wake < 8 * 60) {
        bad(
          'يوم قصير جدًا',
          '$at صحيان ${fmtTime(p.wake)} نوم ${fmtTime(p.bedtime % 1440)}',
        );
      }
    }
  }
  test('مسح عام: $days يوم', () {
    final report = [
      for (final e in problems.entries)
        '${e.key}: ${e.value.length}\n  ${e.value.join('\n  ')}',
    ].join('\n');
    expect(problems, isEmpty, reason: report);
  });
}
