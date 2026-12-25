import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  EngineInput withPerson(Relation r, Set<String> features) {
    final base = input();
    return EngineInput(
      profile: base.profile,
      settings: base.settings,
      rules: base.rules,
      logs: const {},
      people: [
        Person(
          id: 'p',
          name: 'أمي',
          relation: r,
          times: 0,
          addedAt: const Day(2026, 11, 1),
          features: features,
          giftBudget: 150,
        ),
      ],
      contacts: const ContactsConfig(enabled: true),
      prayers: base.prayers,
      today: base.today,
      nowMinute: 0,
    );
  }

  test('لفتة بدون مناسبة: يوم واحد بالشهر، والفكرة فيها الميزانية', () {
    final e = ScheduleEngine(withPerson(Relation.parent, {'surprise'}));
    final days = [
      for (var i = 1; i <= 30; i++)
        if (e.day(Day(2026, 11, i)).byKey('surprise:p') != null) i,
    ];
    expect(days, hasLength(1));
    final it = e.day(Day(2026, 11, days.single)).byKey('surprise:p')!;
    expect(it.icon, 'gift');
    expect(it.subtitle, contains('150'));
  });

  test('اليوم يتغيّر من شهر لشهر، وما تطلع إذا مطفية', () {
    final p = withPerson(Relation.wife, const {}).people.single;
    final ds = {for (var m = 1; m <= 12; m++) surpriseDay(p, 2027, m)};
    expect(ds.length, greaterThan(3));
    final off = ScheduleEngine(withPerson(Relation.wife, const {}));
    for (var i = 1; i <= 30; i++) {
      expect(off.day(Day(2026, 11, i)).byKey('surprise:p'), isNull);
    }
  });

  test('صيغة الأنثى: g() والتنبيهات', () {
    femaleUser = true;
    addTearDown(() => femaleUser = false);
    expect(g('سجّل', 'سجّلي'), 'سجّلي');
    expect(phraseLibrary[PhraseMood.nearGoal]!.join(), contains('كمّلي'));
    femaleUser = false;
    expect(g('سجّل', 'سجّلي'), 'سجّل');
  });
}
