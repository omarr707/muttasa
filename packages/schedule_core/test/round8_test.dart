import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  group('توزيع طرق التواصل', () {
    test('يقسم العدد بأكبر باقٍ، والمجموع ثابت', () {
      final d = distributeWays(
        4,
        relationWeights(Relation.parent),
        ContactWay.values.toSet(),
      );
      expect(d.values.fold<int>(0, (a, b) => a + b), 4);
      expect(d[ContactWay.visit], greaterThan(0));
    });

    test('الزيارة بحد أقصى مرتين في الأسبوع', () {
      final d = distributeWays(
        7,
        {ContactWay.visit: 100},
        {ContactWay.visit, ContactWay.call},
      );
      expect(d[ContactWay.visit], 2);
      expect(d[ContactWay.call], 5);
    });

    test('الطرق المقفلة ما تاخذ شي', () {
      final d = distributeWays(5, relationWeights(Relation.parent), {
        ContactWay.call,
      });
      expect(d[ContactWay.call], 5);
      expect(d[ContactWay.message], 0);
      expect(d[ContactWay.visit], 0);
    });

    test('الدورة ما تكرر نفس الطريقة ورا بعض إذا فيه بديل', () {
      final p = wayPattern({
        ContactWay.call: 2,
        ContactWay.message: 2,
        ContactWay.visit: 1,
      });
      expect(p.length, 5);
      for (var i = 1; i < p.length; i++) {
        expect(p[i], isNot(p[i - 1]));
      }
    });
  });

  group('الشخص بأكثر من طريقة', () {
    const sat = Day(2026, 11, 21);
    const mom = Person(
      id: 'mom',
      name: 'أمي',
      relation: Relation.parent,
      addedAt: Day(2026, 11, 1),
      freq: ContactEvery.weekly(),
      times: 4,
      ways: {ContactWay.call, ContactWay.message, ContactWay.visit},
      visitDay: 5, // الجمعة
    );

    ScheduleEngine engine({Map<String, ContactWay> swaps = const {}}) {
      final base = input(
        people: [mom],
        contacts: const ContactsConfig(enabled: true),
        today: sat,
      );
      return ScheduleEngine(
        EngineInput(
          profile: base.profile,
          settings: base.settings,
          rules: base.rules,
          logs: const {},
          people: const [mom],
          contacts: const ContactsConfig(enabled: true),
          prayers: base.prayers,
          today: sat,
          nowMinute: 0,
          contactSwaps: swaps,
        ),
      );
    }

    test('الزيارة الثابتة في يومها كل أسبوع', () {
      final e = engine();
      final week = e.contactWeek(sat);
      final fridays = week.keys.where((d) => d.weekday == 5).toList();
      expect(fridays, isNotEmpty);
      expect(week[fridays.first]!.any((p) => p.id == 'mom'), isTrue);
      expect(e.contactWay(mom, fridays.first), ContactWay.visit);
    });

    test('أكثر من مرة في الأسبوع وبطرق مختلفة', () {
      final e = engine();
      final week = e.contactWeek(sat);
      final days = [
        for (final en in week.entries)
          if (en.value.any((p) => p.id == 'mom')) en.key,
      ];
      expect(days.length, greaterThanOrEqualTo(3));
      final ways = {for (final d in days) e.contactWay(mom, d)};
      expect(ways.length, greaterThan(1));
    });

    test('تبديل الطريقة من البطاقة يغيّرها لذاك اليوم بس', () {
      final week = engine().contactWeek(sat);
      final d = week.keys.firstWhere((d) => d.weekday == 5);
      final key = engine()
          .day(d)
          .items
          .firstWhere((i) => i.key.contains('mom'))
          .key;
      final e = engine(swaps: {recordKey(d, key): ContactWay.call});
      expect(e.contactWay(mom, d), ContactWay.call);
    });
  });

  group('رمضان', () {
    const ram5 = Day(2027, 2, 12);
    final rules = [...basicRules, rule('work', morningWork())];

    ScheduleEngine engine(SeasonSettings s) => ScheduleEngine(
      input(
        rules: rules,
        today: ram5,
        settings: AppSettings(season: s),
      ),
    );

    test('ورد القرآن والسحور، والسحور ما ينحسب في الالتزام', () {
      final plan = engine(const SeasonSettings()).day(ram5);
      expect(plan.byKey('ramadan:quran'), isNotNull);
      final suhoor = plan.items.where((i) => i.key.contains('suhoor'));
      expect(suhoor, isNotEmpty);
      expect(suhoor.first.counted, isFalse);
    });

    test('النوم المقسّم يضيف قيلولة، وبعد الفجر يضيف نوم الصباح', () {
      final split = engine(const SeasonSettings()).day(ram5);
      expect(split.byKey('ramadan:nap'), isNotNull);
      final fajr = engine(
        const SeasonSettings(ramadanSleepMode: RamadanSleep.fajr),
      ).day(ram5);
      expect(fajr.byKey('ramadan:morningSleep'), isNotNull);
      expect(fajr.byKey('ramadan:nap'), isNull);
    });

    test('«اليوم بدون صيام» يوقف الصيام لذاك اليوم', () {
      final e = engine(SeasonSettings(noFastDays: {ram5.key}));
      expect(e.contextFor(ram5).ramadan, isTrue);
      expect(e.contextFor(ram5).fasting, isFalse);
      expect(e.contextFor(ram5.next).fasting, isTrue);
    });

    test('القيام في العشر الأواخر فقط', () {
      final e = engine(const SeasonSettings());
      expect(e.day(ram5).byKey('ramadan:qiyam'), isNull);
      expect(e.day(const Day(2027, 3, 1)).byKey('ramadan:qiyam'), isNotNull);
    });
  });

  group('الأوسمة', () {
    test('بدون سجلات: ما فيه أوسمة، والقريب بحد أقصى اثنين', () {
      final e = ScheduleEngine(input());
      final r = badgesFor(
        e,
        people: const [],
        goals: const [],
        quits: const [],
        today: const Day(2026, 11, 26),
      );
      expect(r.earned, isEmpty);
      expect(r.next.length, lessThanOrEqualTo(2));
    });

    test('واصل: عشرة أشخاص مختلفين في شهر', () {
      const today = Day(2026, 11, 26);
      final logs = {
        for (var i = 0; i < 10; i++)
          recordKey(Day(2026, 11, 1 + i), 'contact:p$i'): ItemLog(
            date: Day(2026, 11, 1 + i),
            itemKey: 'contact:p$i',
            status: ItemStatus.done,
          ),
      };
      final e = ScheduleEngine(input(logs: logs, today: today));
      final r = badgesFor(
        e,
        people: const [],
        goals: const [],
        quits: const [],
        today: today,
      );
      final b = r.earned.where((b) => b.key == 'people10');
      expect(b, hasLength(1));
      expect(b.first.count, 1);
    });
  });
}
