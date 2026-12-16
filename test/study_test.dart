import 'package:flutter_test/flutter_test.dart';
import 'package:muttasa/data/repository.dart';
import 'package:muttasa/features/routine/study.dart';
import 'package:muttasa/state/providers.dart';
import 'package:schedule_core/schedule_core.dart';

void main() {
  final profile = UserProfile(
    name: 'طالب',
    country: 'SA',
    city: 'الرياض',
    lat: 24.7136,
    lng: 46.6753,
    timezone: 'Asia/Riyadh',
    joinedAt: DateTime(2026, 12, 1),
  );
  // الأحد 13 ديسمبر 2026.
  const sunday = Day(2026, 12, 13);

  Rule studyRule({Map<String, Object?> plan = const {}}) => Rule(
    id: 'r1',
    key: studyKey,
    validFrom: const Day(2026, 1, 1),
    config: FlexConfig(
      kind: RuleKind.habit,
      title: 'المذاكرة',
      icon: 'course',
      category: 'study',
      duration: 45,
      recurrence: const Weekdays({7, 1, 2, 3, 4}),
      windows: const [Window.afternoon],
      extra: {
        'subjects': ['رياضيات', 'علوم', 'إنجليزي'],
        'plan': plan,
        'review': 3,
      },
    ),
  );

  PlanItem studyItem(ScheduleEngine e, Day d) =>
      e.day(d).items.firstWhere((i) => i.ruleKey == studyKey);

  test('تقسيم الجلسة 25 + 5', () {
    List<(String, int)> f(int n) => [
      for (final s in pomodoroSteps(n)) (s.title, s.minutes),
    ];
    expect(f(45), [('جلسة مذاكرة', 25), ('استراحة', 5), ('جلسة مذاكرة', 15)]);
    expect(pomodoroSteps(60).fold(0, (a, s) => a + s.minutes), 60);
    expect(pomodoroSteps(30).fold(0, (a, s) => a + s.minutes), 30);
  });

  test('مادة الجلسة: بالدور، والتثبيت، ومراجعة الاختبار', () {
    final data = AppData(profile: profile, rules: [studyRule()]);
    final e = ScheduleEngine(buildInput(data, null, sunday));
    final subjects = [
      for (var k = 0; k < 3; k++)
        studyFocusFor(
          e,
          data,
          studyItem(e, sunday.add(k)),
          sunday.add(k),
        )!.subject,
    ];
    // ثلاث أيام متتالية = ثلاث مواد مختلفة.
    expect(subjects.toSet().length, 3);
    expect(isStudyItem(studyItem(e, sunday)), isTrue);

    // ثبّت العلوم يوم الاثنين.
    final fixed = AppData(
      profile: profile,
      rules: [
        studyRule(plan: {'${DateTime.monday}': 1}),
      ],
    );
    final e2 = ScheduleEngine(buildInput(fixed, null, sunday));
    final mon = sunday.add(1);
    expect(studyFocusFor(e2, fixed, studyItem(e2, mon), mon)!.subject, 'علوم');

    // اختبار إنجليزي يوم الأربعاء: الاثنين مراجعة قبله بيومين.
    const exam = OneOff(
      id: 'x1',
      kind: OneOffKind.event,
      title: 'اختبار إنجليزي',
      date: Day(2026, 12, 16),
      start: 8 * 60,
      duration: 60,
      icon: 'exam',
    );
    final withExam = AppData(
      profile: profile,
      rules: [studyRule()],
      oneOffs: const [exam],
      meta: {examMetaKey('x1'): '{"s":"إنجليزي","l":"الوحدة 4"}'},
    );
    final e3 = ScheduleEngine(buildInput(withExam, null, sunday));
    final f = studyFocusFor(e3, withExam, studyItem(e3, mon), mon)!;
    expect(f.subject, 'إنجليزي');
    expect(f.daysLeft, 2);
    expect(f.text, contains('بعد يومين'));
    expect(examsOf(withExam).single.lessons, 'الوحدة 4');
  });

  test('سجل المذاكرة: المادة والدقائق من التفاصيل', () {
    const i = ItemLog(
      date: sunday,
      itemKey: studyKey,
      status: ItemStatus.done,
      value: 40,
      category: 'study',
    );
    final data = AppData(
      profile: profile,
      rules: [studyRule()],
      logs: {'${sunday.key}|$studyKey': i},
      meta: {
        studyLogKey(sunday, studyKey): '{"s":"رياضيات","l":"الفصل 2","d":2}',
      },
    );
    final s = studySessions(data).single;
    expect(s.subject, 'رياضيات');
    expect(s.minutes, 40);
    expect(s.log!.level, 2);
  });
}
