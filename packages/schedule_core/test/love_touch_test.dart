import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  EngineInput withWife(Set<String> features) {
    final base = input();
    return EngineInput(
      profile: base.profile,
      settings: base.settings,
      rules: base.rules,
      logs: const {},
      people: [
        Person(
          id: 'w',
          name: 'أم أسامة',
          relation: Relation.wife,
          times: 0,
          addedAt: const Day(2026, 11, 1),
          features: features,
        ),
      ],
      contacts: const ContactsConfig(enabled: true),
      prayers: base.prayers,
      today: base.today,
      nowMinute: 0,
    );
  }

  test('لفتة حب: الأحد في طريق البيت، والأربعاء اتصال أو ورقة', () {
    final e = ScheduleEngine(withWife({'loveTouch'}));
    const sun = Day(2026, 11, 22);
    const wed = Day(2026, 11, 25);
    final a = e.day(sun).byKey('loveTouch:w');
    expect(a, isNotNull);
    expect(a!.icon, 'love');
    expect(a.start, greaterThanOrEqualTo(16 * 60));
    final b = e.day(wed).byKey('loveTouch:w');
    expect(b, isNotNull);
    expect(b!.title.contains('اتصل') || b.title.contains('ورقة'), isTrue);
    expect(e.day(const Day(2026, 11, 23)).byKey('loveTouch:w'), isNull);
  });

  test('لفتة حب ما تطلع إذا مطفية', () {
    final e = ScheduleEngine(withWife(const {}));
    expect(e.day(const Day(2026, 11, 22)).byKey('loveTouch:w'), isNull);
  });

  test('صيغة الزوج تخاطب الزوجة', () {
    final p = Person(
      id: 'h',
      name: 'أبو أسامة',
      relation: Relation.husband,
      addedAt: const Day(2026, 11, 1),
    );
    expect(loveTouches(p).any((t) => t.$1.startsWith('اتصلي')), isTrue);
  });
}
