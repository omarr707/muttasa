import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  const sat = Day(2026, 11, 21); // بداية الأسبوع
  final people = [
    for (var i = 0; i < 6; i++)
      Person(
        id: 'p$i',
        name: 'شخص $i',
        addedAt: const Day(2026, 11, 1),
        freq: const ContactEvery.weekly(),
        method: i.isEven ? ContactMethod.call : ContactMethod.whatsapp,
      ),
    const Person(
      id: 'pin',
      name: 'أمي',
      pinned: true,
      addedAt: Day(2026, 11, 1),
      freq: ContactEvery.weekly(),
    ),
  ];
  const cfg = ContactsConfig(enabled: true);

  EngineInput withContacts({Map<String, ItemLog> logs = const {}}) {
    final base = input(logs: logs);
    return EngineInput(
      profile: base.profile,
      settings: base.settings,
      rules: base.rules,
      logs: logs,
      people: people,
      contacts: cfg,
      prayers: base.prayers,
      today: base.today,
      nowMinute: 0,
    );
  }

  test('كل شخص بتكراره، وما يزيد اليوم عن حد الاقتراحات', () {
    final e = ScheduleEngine(withContacts());
    final week = e.contactWeek(sat);
    final all = week.values.expand((l) => l).toList();
    expect(all.length, 7);
    for (final l in week.values) {
      expect(l.length, lessThanOrEqualTo(cfg.maxPerDay));
    }
    // كل اقتراح يظهر في خطة يومه داخل نافذة المساء.
    for (final entry in week.entries) {
      final plan = e.day(entry.key);
      for (final p in entry.value) {
        final item = plan.byKey(p.itemKey);
        expect(item, isNotNull);
        expect(item!.kind, ItemKind.contact);
        expect(item.start, greaterThanOrEqualTo(19 * 60));
        expect(item.end, lessThanOrEqualTo(21 * 60 + 30));
        expect(item.isExtra, isTrue);
      }
    }
  });

  test('كل يوم، كل يومين، وكل 10 أيام', () {
    final base = withContacts();
    EngineInput withPeople(
      List<Person> ps, {
      Map<String, ItemLog> logs = const {},
    }) => EngineInput(
      profile: base.profile,
      settings: base.settings,
      rules: base.rules,
      logs: logs,
      people: ps,
      contacts: cfg,
      prayers: base.prayers,
      today: base.today,
      nowMinute: 0,
    );
    final e = ScheduleEngine(
      withPeople(const [
        Person(
          id: 'mom',
          name: 'أمي',
          addedAt: Day(2026, 11, 1),
          freq: ContactEvery.daily(),
        ),
        Person(
          id: 'dad',
          name: 'أبوي',
          addedAt: Day(2026, 11, 1),
          freq: ContactEvery(2, EveryUnit.day),
        ),
      ]),
    );
    final week = e.contactWeek(sat);
    int count(String id) =>
        week.values.where((l) => l.any((p) => p.id == id)).length;
    expect(count('mom'), 7);
    expect(count('dad'), 4); // السبت، الاثنين، الأربعاء، الجمعة
    // كل 10 أيام: تواصلت قبل 4 أيام من بداية الأسبوع ← يحين يوم 7 من الأسبوع (الجمعة).
    final logs = {
      recordKey(sat.add(-4), 'contact:x'): ItemLog(
        date: sat.add(-4),
        itemKey: 'contact:x',
        status: ItemStatus.done,
      ),
    };
    final e2 = ScheduleEngine(
      withPeople(const [
        Person(
          id: 'x',
          name: 'سحر',
          addedAt: Day(2026, 10, 1),
          freq: ContactEvery(10, EveryUnit.day),
        ),
      ], logs: logs),
    );
    final w2 = e2.contactWeek(sat);
    expect(w2.length, 1);
    expect(w2.keys.single, sat.add(6));
  });

  test('التكرار: النصوص والصيغة القديمة', () {
    expect(const ContactEvery.daily().label, 'كل يوم');
    expect(const ContactEvery(2, EveryUnit.day).label, 'كل يومين');
    expect(const ContactEvery(3, EveryUnit.week).label, 'كل 3 أسابيع');
    expect(const ContactEvery(12, EveryUnit.day).label, 'كل 12 يوم');
    expect(ContactEvery.fromJson('weekly'), const ContactEvery.weekly());
    expect(ContactEvery.fromJson('monthly').days, 30);
    final p = Person.fromJson({
      'id': 'a',
      'name': 'سعد',
      'freq': 'biweekly',
      'addedAt': '2026-11-01',
    });
    expect(p.freq, const ContactEvery.biweekly());
    expect(
      Person.fromJson(
        p.copyWith(freq: const ContactEvery(5, EveryUnit.day)).toJson(),
      ).freq.days,
      5,
    );
  });

  test('من تواصلت معه قريب ما يُقترح قبل موعده', () {
    final logs = {
      for (final id in ['p0', 'p1', 'p2'])
        recordKey(const Day(2026, 11, 19), 'contact:$id'): ItemLog(
          date: const Day(2026, 11, 19),
          itemKey: 'contact:$id',
          status: ItemStatus.done,
        ),
    };
    final week = ScheduleEngine(withContacts(logs: logs)).contactWeek(sat);
    // تواصلت معهم الخميس، فأقرب موعد لهم الخميس الجاي.
    for (final e in week.entries) {
      for (final p in e.value.where((p) => ['p0', 'p1', 'p2'].contains(p.id))) {
        expect(e.key.isBefore(const Day(2026, 11, 26)), isFalse, reason: p.id);
      }
    }
    final ids = week.values.expand((l) => l).map((p) => p.id).toSet();
    expect(ids, containsAll(['p3', 'p4', 'p5', 'pin']));
  });

  test('المناسبة تظهر في يومها مع فكرة هدية', () {
    final base = input();
    final e = ScheduleEngine(
      EngineInput(
        profile: base.profile,
        rules: base.rules,
        people: [
          const Person(
            id: 's',
            name: 'سعد',
            addedAt: Day(2026, 1, 1),
            giftBudget: 200,
            occasions: [
              Occasion(kind: OccasionKind.wedding, month: 11, day: 26),
            ],
          ),
        ],
        contacts: cfg,
        prayers: base.prayers,
        today: base.today,
        nowMinute: 0,
      ),
    );
    final item = e.day(const Day(2026, 11, 26)).byKey('occasion:s:wedding')!;
    expect(item.title, 'هنّئ سعد بالزواج');
    expect(item.subtitle, contains('200'));
  });

  test('صيغة الوقت: الفترة تُكتب مرة واحدة، والأرقام حسب الإعداد', () {
    expect(fmtRange(5 * 60 + 19, 5 * 60 + 39), '5:19\u00A0–\u00A05:39\u00A0ص');
    expect(
      fmtRange(11 * 60 + 48, 12 * 60 + 33),
      '11:48\u00A0ص –\u00A012:33\u00A0م',
    );
    useArabicDigits = true;
    expect(fmtRange(5 * 60 + 19, 5 * 60 + 39), '٥:١٩\u00A0–\u00A0٥:٣٩\u00A0ص');
    expect(fmtCount(2, 8), '٢ من ٨');
    useArabicDigits = false;
  });

  EngineInput withCfg(ContactsConfig c) {
    final base = withContacts();
    return EngineInput(
      profile: base.profile,
      settings: base.settings,
      rules: base.rules,
      logs: const {},
      people: people,
      contacts: c,
      prayers: base.prayers,
      today: base.today,
      nowMinute: 0,
    );
  }

  test('أيام بدون اقتراحات ما ينحط فيها تواصل', () {
    final e = ScheduleEngine(
      withCfg(
        const ContactsConfig(
          enabled: true,
          excludedDays: {DateTime.thursday, DateTime.friday},
        ),
      ),
    );
    final week = e.contactWeek(sat);
    expect(week, isNotEmpty);
    for (final d in week.keys) {
      expect(d.weekday, isNot(anyOf(DateTime.thursday, DateTime.friday)));
    }
  });

  test('طلعة العائلة تنحجز يوم الجمعة داخل فترتها', () {
    final c = cfg.withOuting(
      cfg.outing(OutingKind.family).copyWith(enabled: true, everyWeeks: 1),
    );
    final e = ScheduleEngine(withCfg(c));
    for (var k = 0; k < 7; k++) {
      final d = sat.add(k);
      final item = e.day(d).byKey('outing:family');
      if (d.weekday == DateTime.friday) {
        expect(item, isNotNull);
        expect(item!.start, greaterThanOrEqualTo(16 * 60 + 30));
        expect(item.end, lessThanOrEqualTo(21 * 60 + 30));
      } else {
        expect(item, isNull);
      }
    }
  });

  test('نزحزح اللي بعده: العناصر المرنة اللاحقة تنزاح بدون تداخل', () {
    final e = ScheduleEngine(withContacts());
    final plan = e.day(const Day(2026, 11, 27));
    final movable = plan.items.where(isMovable).toList();
    expect(movable, isNotEmpty);
    final first = movable.first;
    final to = first.start + 45;
    final r = reflowAfter(plan, first, to);
    for (final entry in r.moves.entries) {
      final it = plan.byKey(entry.key)!;
      expect(entry.value, greaterThanOrEqualTo(it.start));
      // ما يتداخل مع العنصر بعد نقله.
      final end = entry.value + it.duration;
      expect(end <= to || entry.value >= to + first.duration, isTrue);
    }
  });

  test('الوالدين نفس اليوم بطاقة وحدة، والحد اليومي يشملهم', () {
    Person parent(String id, String name) => Person(
      id: id,
      name: name,
      relation: Relation.parent,
      addedAt: const Day(2026, 11, 1),
      freq: const ContactEvery.weekly(),
      times: 4,
      ways: const {ContactWay.call, ContactWay.message, ContactWay.visit},
      visitDay: DateTime.friday,
    );
    final ps = [
      parent('m', 'أمي'),
      parent('d', 'أبوي'),
      for (var i = 0; i < 5; i++)
        Person(
          id: 'f$i',
          name: 'صديق $i',
          relation: Relation.friend,
          addedAt: const Day(2026, 11, 1),
          freq: const ContactEvery.weekly(),
        ),
    ];
    final base = withContacts();
    final e = ScheduleEngine(
      EngineInput(
        profile: base.profile,
        settings: base.settings,
        rules: base.rules,
        people: ps,
        contacts: cfg,
        prayers: base.prayers,
        today: base.today,
        nowMinute: 0,
      ),
    );
    for (var i = 0; i < 7; i++) {
      final d = sat.add(i);
      final items = e
          .day(d)
          .items
          .where((x) => x.kind == ItemKind.contact)
          .toList();
      // الوالدين ما يجون بطاقتين اتصال أو زيارة بنفس اليوم.
      final calls = items.where(
        (x) => x.key == 'contact:m' || x.key == 'contact:d',
      );
      expect(
        calls.where((x) => x.icon != 'message').length,
        lessThan(2),
        reason: d.key,
      );
      final cards = {
        for (final x in items)
          x.key == 'contact:m' || x.key == 'contact:d' ? 'parents' : x.key,
      };
      expect(cards.length, lessThanOrEqualTo(cfg.maxPerDay + 1), reason: d.key);
    }
    final fri = e.day(sat.add(6));
    expect(fri.byKey('contact:m+d')?.title, 'زُر أمي وأبوي');
  });
}
