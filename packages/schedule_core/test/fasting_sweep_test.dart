import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

FlexConfig _meal(String t, Window w, int p, int d) => FlexConfig(
  kind: RuleKind.meal,
  title: t,
  icon: 'meal',
  duration: d,
  windows: [w],
  preferred: p,
  category: 'meals',
);

final _food = RegExp(r'فطور|غداء|عشاء|سحور|وجبة|سناك|أكل|قهوة|شاي');

bool _inEat(int s, int e, FastingConfig f) {
  // نافذة الأكل ممكن تعدّي نص الليل.
  final a = f.firstMeal, b = f.lastMeal;
  bool inside(int m) => (m >= a && m <= b) || (m + 1440 >= a && m + 1440 <= b);
  return inside(s) && inside(e);
}

void main() {
  final works = <String, WorkConfig?>{
    'بدون دوام': null,
    'دوام صباحي': morningWork(),
    'دوام مسائي': morningWork(
      start: 14 * 60,
      end: 22 * 60,
      bs: 18 * 60,
      be: 18 * 60 + 30,
    ),
    'دوام ليلي': morningWork(start: 22 * 60, end: 6 * 60, bs: null, be: null),
  };
  final problems = <String>[];
  var checked = 0;
  for (final w in works.entries) {
    for (var first = 6 * 60; first <= 20 * 60; first += 120) {
      for (final pat in [
        FastPattern.p14,
        FastPattern.p16,
        FastPattern.p18,
        FastPattern.p20,
      ]) {
        final fast = FastingConfig(pattern: pat, firstMeal: first);
        final e = ScheduleEngine(
          input(
            rules: [
              ...basicRules,
              if (w.value != null) rule('work', w.value!),
              rule('meal:lunch', _meal('الغداء', Window.any, 810, 30)),
              rule('meal:dinner', _meal('العشاء', Window.night, 1170, 30)),
              rule('fasting', fast),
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
                      ],
                    ),
                  ],
                ),
              ),
            ],
            today: const Day(2026, 12, 1),
          ),
        );
        for (var k = 0; k < 7; k++) {
          final d = const Day(2026, 12, 1).add(k);
          final p = e.day(d);
          checked++;
          for (final i in p.items) {
            final food =
                i.kind == ItemKind.meal ||
                (i.kind != ItemKind.prayer &&
                    !i.title.startsWith("صلاة") &&
                    _food.hasMatch(i.title));
            if (!food) continue;
            if (!_inEat(i.start, i.end, fast)) {
              problems.add(
                '${w.key} ${fmtTime(first)} ${pat.label} $d: ${i.title} ${fmtTime(i.start)}-${fmtTime(i.end)}',
              );
            }
          }
          for (final l in p.lines.where((l) => l.kind == LineKind.med)) {
            if (!_inEat(l.minute, l.minute, fast)) {
              problems.add(
                'دواء مع الأكل ${w.key} ${fmtTime(first)} ${pat.label} $d: ${fmtTime(l.minute)}',
              );
            }
          }
          final meals = p.items.where((i) => i.kind == ItemKind.meal).toList();
          for (var a = 0; a < meals.length; a++) {
            for (var b = a + 1; b < meals.length; b++) {
              if (meals[a].start < meals[b].end &&
                  meals[b].start < meals[a].end) {
                problems.add(
                  'تداخل ${w.key} ${fmtTime(first)} ${pat.label} $d: ${meals[a].title}/${meals[b].title}',
                );
              }
            }
          }
        }
      }
    }
  }
  test('مسح شامل: $checked يوم', () {
    expect(
      problems,
      isEmpty,
      reason: '${problems.length}\n${problems.take(40).join('\n')}',
    );
  });
}
