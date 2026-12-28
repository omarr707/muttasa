@Tags(['screens'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:muttasa/services/cloud/cloud.dart';
import 'package:muttasa/features/progress/analyst.dart';
import 'package:muttasa/core/form_sheet.dart' show SaveBar;
import 'package:muttasa/features/routine/rule_editors.dart' show editRuleConfig;
import 'package:muttasa/core/widgets.dart' show WeekdayPicker;
import 'package:muttasa/features/day/hours.dart' show FoldGap, SleepBlock;
import 'package:muttasa/app.dart';
import 'package:muttasa/features/day/notification_open.dart';
import 'package:muttasa/features/settings/people_bulk.dart';
import 'package:muttasa/data/database.dart';
import 'package:muttasa/data/defaults.dart';
import 'package:muttasa/data/library.dart';
import 'package:muttasa/data/repository.dart';
import 'package:muttasa/features/challenges/challenges.dart';
import 'package:muttasa/features/challenges/challenges_page.dart';
import 'package:muttasa/features/challenges/day_log.dart';
import 'package:muttasa/features/home/sharing_page.dart'
    show GroupPage, unreadOf;
import 'package:muttasa/features/home/groups.dart';
import 'package:muttasa/features/routine/study.dart';
import 'package:muttasa/features/day/occasion.dart' show occOf;
import 'package:muttasa/features/day/series.dart' show Repeat, seriesOf;
import 'package:muttasa/features/shop/shop_model.dart' show shopListsOf;
import 'package:muttasa/features/day/item_card.dart' show SwipeCard;
import 'package:muttasa/router.dart';
import 'package:muttasa/state/providers.dart';
import 'package:schedule_core/schedule_core.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;

class FixedClock extends Clock {
  @override
  DateTime build() => DateTime(2026, 11, 26, 9, 40);

  @override
  void refresh() {}
}

class LateClock extends FixedClock {
  @override
  DateTime build() => DateTime(2026, 11, 26, 23, 30);
}

class EveningClock extends FixedClock {
  @override
  DateTime build() => DateTime(2026, 11, 26, 22, 10);
}

class FridayClock extends FixedClock {
  @override
  DateTime build() => DateTime(2026, 11, 27, 9, 48);
}

class SaturdayClock extends FixedClock {
  @override
  DateTime build() => DateTime(2026, 11, 28, 6, 0);
}

class AfterMidnightClock extends FixedClock {
  @override
  DateTime build() => DateTime(2026, 11, 26, 0, 58);
}

class GapClock extends FixedClock {
  @override
  DateTime build() => DateTime(2026, 11, 26, 3, 20);
}

class DaySleepClock extends FixedClock {
  @override
  DateTime build() => DateTime(2026, 11, 26, 9, 40);
}

class AfternoonClock extends FixedClock {
  @override
  DateTime build() => DateTime(2026, 11, 26, 15, 5);
}

class NightClock extends FixedClock {
  @override
  DateTime build() => DateTime(2026, 11, 26, 21, 10);
}

AppData withQuit(AppData d) {
  const start = Day(2026, 10, 7);
  const q = QuitPlan(
    id: 'q1',
    kind: QuitKind.smoking,
    startDay: start,
    perDay: 20,
    packPrice: 25,
    cravings: [
      Craving(when: CravingTime.lunch),
      Craving(when: CravingTime.afterWork),
      Craving(when: CravingTime.bed),
    ],
  );
  final logs = {...d.logs};
  for (var x = start; x.isBefore(const Day(2026, 11, 26)); x = x.next) {
    final slip = x.month == 11 && {3, 12, 20}.contains(x.day);
    logs[recordKey(x, q.checkKey)] = ItemLog(
      date: x,
      itemKey: q.checkKey,
      status: slip ? ItemStatus.notDone : ItemStatus.done,
      value: slip ? 2 : null,
      title: slip ? 'بعد الدوام' : null,
    );
    if (x.day % 3 == 0) {
      logs[recordKey(x, q.urgeKey)] = ItemLog(
        date: x,
        itemKey: q.urgeKey,
        status: ItemStatus.done,
        value: 1,
      );
    }
  }
  return d.copyWith(quits: [q], logs: logs);
}

/// 29 شعبان 1448: بطاقة «نبدأ جدول رمضان؟».
class RamadanEveClock extends FixedClock {
  @override
  DateTime build() => DateTime(2027, 2, 6, 10, 0);
}

/// ثاني أيام رمضان قبيل الإفطار.
class RamadanClock extends FixedClock {
  @override
  DateTime build() => DateTime(2027, 2, 9, 17, 20);
}

/// أول أيام عيد الفطر 1448.
class EidClock extends FixedClock {
  @override
  DateTime build() => DateTime(2027, 3, 9, 8, 0);
}

Future<void> loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(
        Future.value(ByteData.view(File(f).readAsBytesSync().buffer)),
      );
    }
    await loader.load();
  }

  await load('IBMPlexSansArabic', [
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold'])
      'assets/fonts/IBMPlexSansArabic-$w.ttf',
  ]);
  await load('ReadexPro', ['assets/fonts/ReadexPro.ttf']);
  // أيقونات Material من حزمة Flutter.
  final sdk = File(
    Platform.resolvedExecutable,
  ).parent.parent.parent.parent.parent.parent.path;
  final icons = File(
    '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  if (icons.existsSync()) await load('MaterialIcons', [icons.path]);
}

AppData sample() {
  const from = Day(2026, 11, 1);
  Rule lib(String key) => Rule(
    id: key,
    key: key,
    validFrom: from,
    config: libraryEntries.firstWhere((e) => e.key == key).build(),
  );
  const d = Day(2026, 11, 26);
  return AppData(
    profile: UserProfile(
      name: 'عمر',
      country: 'SA',
      city: 'الرياض',
      lat: 24.7136,
      lng: 46.6753,
      timezone: 'Asia/Riyadh',
      joinedAt: DateTime(2026, 11, 1),
    ),
    rules: [
      const Rule(
        id: 'prayers',
        key: 'prayers',
        validFrom: from,
        config: PrayersConfig(sunnah: ['fajr', 'dhuhr', 'maghrib', 'isha']),
      ),
      Rule(
        id: 'quran:wird',
        key: 'quran:wird',
        validFrom: from,
        config:
            (libraryEntries.firstWhere((e) => e.key == 'quran:wird').build()
                    as FlexConfig)
                .copyWith(khatmaBy: const Day(2027, 1, 31)),
      ),
      const Rule(
        id: 'savings',
        key: 'savings',
        validFrom: from,
        config: SavingsConfig(payDay: 27, monthly: 1000, target: 12000),
      ),
      for (final k in [
        'adhkar',
        'meal:breakfast',
        'meal:dinner',
        'habit:walk',
        'habit:read',
        'reminders',
      ])
        lib(k),
      Rule(
        id: 'work',
        key: 'work',
        validFrom: from,
        config: WorkConfig(
          days: {
            for (final wd in [7, 1, 2, 3, 4])
              wd: [const WorkPeriod(450, 960, breakStart: 720, breakEnd: 750)],
          },
        ),
      ),
      const Rule(
        id: 'kid',
        key: 'kid:salma',
        validFrom: from,
        config: KidConfig(
          child: 'سلمى',
          place: 'المدرسة',
          days: {
            7: KidDay(drop: 400),
            1: KidDay(drop: 400),
            2: KidDay(drop: 400),
            3: KidDay(drop: 400),
            4: KidDay(drop: 400),
          },
        ),
      ),
    ],
    logs: {
      ...pastLogs(),
      recordKey(d, 'prayer:fajr'): const ItemLog(
        date: d,
        itemKey: 'prayer:fajr',
        status: ItemStatus.done,
        plannedStart: 293,
        doneAt: 295,
      ),
      recordKey(d, 'adhkar:morning'): const ItemLog(
        date: d,
        itemKey: 'adhkar:morning',
        status: ItemStatus.done,
        plannedStart: 315,
        doneAt: 320,
      ),
      recordKey(d, 'water'): const ItemLog(
        date: d,
        itemKey: 'water',
        status: ItemStatus.pending,
        value: 500,
      ),
    },
    meta: const {
      'lastClosed': '2026-11-25',
      'water.2026-11-26': '330:250,550:250',
    },
    people: const [
      Person(
        id: 'mom',
        name: 'أمي',
        phone: '+966500000000',
        pinned: true,
        freq: ContactEvery.weekly(),
        addedAt: Day(2026, 11, 1),
      ),
      Person(
        id: 'khalid',
        name: 'خالد',
        relation: Relation.friend,
        method: ContactMethod.whatsapp,
        addedAt: Day(2026, 11, 1),
      ),
      Person(
        id: 'saad',
        name: 'سعد',
        relation: Relation.friend,
        giftBudget: 200,
        occasions: [Occasion(kind: OccasionKind.wedding, month: 11, day: 26)],
        addedAt: Day(2026, 11, 1),
      ),
      Person(
        id: 'uncle',
        name: 'عمي أبو فهد',
        freq: ContactEvery.monthly(),
        addedAt: Day(2026, 11, 1),
      ),
    ],
    contacts: const ContactsConfig(enabled: true),
    goals: const [
      Goal(
        id: 'books',
        title: 'أقرأ 12 كتاب هالسنة',
        metric: GoalMetric.books,
        target: 12,
        start: Day(2026, 11, 1),
        due: Day(2027, 10, 31),
        linkKey: 'habit:read',
        entries: [GoalEntry(Day(2026, 11, 15), 1)],
      ),
      Goal(
        id: 'walk',
        title: 'أمشي 40 مرة',
        metric: GoalMetric.sessions,
        target: 40,
        start: Day(2026, 11, 1),
        due: Day(2027, 1, 31),
        linkKey: 'habit:walk',
      ),
    ],
  );
}

/// سجل أيام نوفمبر الماضية: صلوات بنسب متفاوتة، صفحات، مشي، وادخار.
Map<String, ItemLog> pastLogs() {
  final out = <String, ItemLog>{};
  void put(Day d, String key, {int? v, int? v2}) =>
      out[recordKey(d, key)] = ItemLog(
        date: d,
        itemKey: key,
        status: ItemStatus.done,
        value: v,
        value2: v2,
      );
  var page = 0;
  for (
    var d = const Day(2026, 11, 1);
    d.isBefore(const Day(2026, 11, 26));
    d = d.next
  ) {
    final n = d.day % 5; // تفاوت بين الأيام
    final prayers = ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha'];
    for (
      var i = 0;
      i <
          5 -
              (n == 0
                  ? 3
                  : n == 3
                  ? 1
                  : 0);
      i++
    ) {
      put(
        d,
        'prayer:${d.weekday == DateTime.friday && prayers[i] == 'dhuhr' ? 'jumuah' : prayers[i]}',
      );
    }
    if (n != 0) {
      put(d, 'adhkar:morning');
      put(d, 'quran:wird', v: page + 1, v2: page + 8);
      page += 8;
    }
    if (d.weekday == DateTime.saturday || d.weekday == DateTime.tuesday) {
      put(d, 'habit:walk');
    }
  }
  out[recordKey(const Day(2026, 11, 1), 'savings:manual:a')] = const ItemLog(
    date: Day(2026, 11, 1),
    itemKey: 'savings:manual:a',
    status: ItemStatus.done,
    value: 1500,
  );
  return out;
}

void main() {
  // نبضة «الحين» تتكرر، فنطفئ الحركة في الاختبار مثل «تقليل الحركة».
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
  });
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  setUpAll(() async {
    tzdata.initializeTimeZones();
    await loadFonts();
    if (storeShotMode != null) {
      goldenFileComparator = _StoreShotComparator(storeShotMode!);
    }
  });

  Future<void> pumpApp(
    WidgetTester tester, {
    Brightness brightness = Brightness.light,
    bool friday = false,
    AppData? data,
    FixedClock Function()? clock,
    double textScale = 1,
    GroupsRemote? groups,
    List<Override> extra = const [],
  }) async {
    final shot = storeShotSize();
    tester.view.physicalSize = shot.$1 * shot.$2;
    tester.view.devicePixelRatio = shot.$2;
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final repo = Repository(AppDatabase.memory(), 'test');
    // تلميحات أول مرة لها اختبارها؛ هنا نعتبرها مشافة.
    final d0 = data ?? sample();
    final seeded = d0.copyWith(meta: {'tips.seen': '1', ...d0.meta});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          defaultsProvider.overrideWithValue(
            Defaults.parse(
              File('assets/defaults/config.json').readAsStringSync(),
            ),
          ),
          initialDataProvider.overrideWithValue(seeded),
          clockProvider.overrideWith(
            clock ?? (friday ? FridayClock.new : FixedClock.new),
          ),
          if (groups != null) groupsRemoteProvider.overrideWithValue(groups),
          ...extra,
        ],
        child: const MuttasaApp(notifications: false),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// «صار شي» فيه بلاطات الماء والتنفّس والحركة.
  Future<void> openSudden(WidgetTester tester) async {
    await tester.tap(find.text('صار شي').last);
    await tester.pumpAndSettle();
  }

  /// يومي يفتح على «الحين»، فنرجع لأعلى الصفحة.
  Future<void> toTop(WidgetTester tester) async {
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, 3000),
    );
    await tester.pumpAndSettle();
  }

  /// «أهدافي» صارت داخل «تقدّمي».
  Future<void> openGoals(WidgetTester tester) async {
    await tester.tap(find.text('تقدّمي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('أهدافي').last);
    await tester.pumpAndSettle();
  }

  /// «تقدّمي ← عاداتي»: العادات وترك العادة.
  Future<void> openHabits(WidgetTester tester) async {
    await tester.tap(find.text('تقدّمي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('عاداتي').last);
    await tester.pumpAndSettle();
  }

  testWidgets('يومي', (tester) async {
    await pumpApp(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/day_top.png'),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -620));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/day_timeline.png'),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -700));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/day_timeline2.png'),
    );
  });

  testWidgets('الصيام والاستماع: شريط أفقي', (tester) async {
    final d = sample();
    await pumpApp(
      tester,
      data: d.copyWith(
        rules: [
          ...d.rules,
          const Rule(
            id: 'fasting',
            key: 'fasting',
            validFrom: Day(2026, 11, 1),
            config: FastingConfig(firstMeal: 13 * 60),
          ),
          const Rule(
            id: 'habit:podcast',
            key: 'habit:podcast',
            validFrom: Day(2026, 11, 1),
            config: FlexConfig(
              kind: RuleKind.habit,
              title: 'بودكاست فنجان الطويل',
              icon: 'headphones',
              duration: 40,
              windows: [Window.morning],
              preferred: 10 * 60,
              companion: true,
            ),
          ),
        ],
      ),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 400));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/rails_strip.png'),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/rails_timeline.png'),
    );
    // وقت الصيام: ما فيه «سناك»، والوجبات كلها داخل نافذة الأكل.
    expect(find.text('سناك'), findsNothing);
    final ctx = tester.element(find.byType(CustomScrollView).first);
    final container = ProviderScope.containerOf(ctx);
    final plan = container.read(dayPlanProvider(container.read(todayProvider)));
    for (final m in plan.items.where((i) => i.kind == ItemKind.meal)) {
      expect(m.start, greaterThanOrEqualTo(13 * 60), reason: m.title);
    }
    // «أكلت شي» وقت الصيام: تنبيه فوق.
    await tester.tap(find.text('صار شي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('أكلت شي'));
    await tester.pumpAndSettle();
    expect(find.textContaining('أنت صايم الحين'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/snack_fasting.png'),
    );
    // ضغطة على «صايم · باقي»: خيارات الصيام.
    Navigator.of(
      tester.element(find.textContaining('أنت صايم الحين')),
      rootNavigator: true,
    ).pop();
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 900));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('صايم · باقي'));
    await tester.pumpAndSettle();
    expect(find.text('فطرت قبل الوقت'), findsOneWidget);
    expect(find.text('بدون صيام اليوم'), findsOneWidget);
    expect(find.text('أوقف الصيام المتقطع'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/fast_sheet.png'),
    );
    await tester.tap(find.text('أجّله ساعة'));
    await tester.pumpAndSettle();
    final moved = container.read(
      dayPlanProvider(container.read(todayProvider)),
    );
    for (final m in moved.items.where((i) => i.kind == ItemKind.meal)) {
      expect(m.start, greaterThanOrEqualTo(14 * 60), reason: m.title);
    }
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('في نفس الوقت: بطاقة وحدة', (tester) async {
    final d = sample();
    await pumpApp(
      tester,
      data: d.copyWith(
        oneOffs: [
          ...d.oneOffs,
          const OneOff(
            id: 'a',
            kind: OneOffKind.event,
            title: 'اجتماع الفريق',
            date: Day(2026, 11, 26),
            start: 17 * 60,
            duration: 60,
            icon: 'work',
          ),
          const OneOff(
            id: 'b',
            kind: OneOffKind.event,
            title: 'مكالمة العميل',
            date: Day(2026, 11, 26),
            start: 17 * 60 + 30,
            duration: 30,
            icon: 'call',
          ),
        ],
      ),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -2400));
    await tester.pumpAndSettle();
    expect(find.textContaining('في نفس الوقت'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/same_time.png'),
    );
  });

  testWidgets('قائمة الدوام داخل الإطار', (tester) async {
    final d = sample();
    await pumpApp(
      tester,
      data: d.copyWith(
        meta: {
          ...d.meta,
          'lists': jsonEncode([
            {
              'id': 'w1',
              'title': 'مهام الدوام',
              'repeat': 'work',
              'last': '2026-11-26',
              'entries': [
                {
                  'id': '1',
                  't': 'رد على إيميل المورد',
                  'd': true,
                  'on': '2026-11-26',
                },
                {'id': '2', 't': 'تقرير المبيعات', 'f': '2026-11-22', 'n': 3},
                {'id': '3', 't': 'اجتماع التخطيط', 'f': '2026-11-25', 'n': 1},
                {'id': '4', 't': 'تحديث العرض'},
              ],
            },
          ]),
        },
      ),
    );
    await tester.tap(find.text('مهام الدوام'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/work_list.png'),
    );
  });

  testWidgets('سجل الماء بعرض الشاشة', (tester) async {
    await pumpApp(tester);
    await openSudden(tester);
    await tester.longPress(find.text('ماء').last);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/water_sheet_v15.png'),
    );
  });

  testWidgets('تقدّمي', (tester) async {
    await pumpApp(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/v14_day_top.png'),
    );
    await tester.tap(find.text('تقدّمي'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/progress_stats.png'),
    );
    // «حقيبتي»: التسوق ثم قوائمي وسيارتي ودفتري ومناسباتي.
    await tester.tap(find.text('حقيبتي'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/bag.png'),
    );
    await tester.tap(find.text('دفتري').first);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/progress_journal.png'),
    );
  });

  testWidgets('صفحة الليل: المساء ثم النوم', (tester) async {
    await pumpApp(tester, clock: EveningClock.new);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -6000));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/night_entry.png'),
    );
    final el = tester.element(find.byType(Scaffold).first);
    unawaited(
      ProviderScope.containerOf(el).read(routerProvider).push('/night'),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/night_evening.png'),
    );
    await tester.drag(find.byType(ListView).last, const Offset(0, -900));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/night_evening2.png'),
    );
    await tester.tap(find.text('نمت'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/night_sleeping.png'),
    );
  });

  testWidgets('تنفّس: نافذة الزهرة', (tester) async {
    await pumpApp(tester);
    await openSudden(tester);
    await tester.tap(find.text('تنفّس').last);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/breathe_ready.png'),
    );
    await tester.tap(find.text('ابدأ'));
    for (var k = 0; k < 38; k++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/breathe_inhale.png'),
    );
    // الحركة مطفأة في الاختبار، فالجلسة تخلص بسرعة.
    final stop = find.text('أنهِ الآن');
    if (stop.evaluate().isNotEmpty) await tester.tap(stop);
    await tester.pumpAndSettle();
    expect(find.text('أحسنت'), findsOneWidget);
  });

  testWidgets('«+»: الأكثر استخدامًا، و«المزيد» يكشف الباقي', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('إضافة'));
    await tester.pumpAndSettle();
    expect(find.text('مناسبة'), findsOneWidget);
    expect(find.text('هواية'), findsNothing);
    await tester.tap(find.text('المزيد'));
    await tester.pumpAndSettle();
    expect(find.text('هواية'), findsOneWidget);
    expect(find.text('المزيد'), findsNothing);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/v8_add_all.png'),
    );
  });

  testWidgets('إضافة تواصل لشخص', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('إضافة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('المزيد'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تواصل'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('أمي'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/add_contact.png'),
    );
    await tester.ensureVisible(find.text('أضف').last);
    await tester.tap(find.text('أضف').last);
    await tester.pumpAndSettle();
    final ctx = tester.element(find.byType(CustomScrollView));
    final container = ProviderScope.containerOf(ctx);
    final today = container.read(todayProvider);
    final plan = container.read(dayPlanProvider(today));
    expect(
      plan.items.where((i) => i.kind == ItemKind.contact && i.oneOffId != null),
      isNotEmpty,
    );
  });

  testWidgets('يومي داكن', (tester) async {
    await pumpApp(tester, brightness: Brightness.dark);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -620));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/day_dark.png'),
    );
  });

  testWidgets('روتيني وأهدافي والإضافة', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('إضافة'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/add_sheet.png'),
    );
    Navigator.of(tester.element(find.text('وش تبغى تضيف؟'))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('روتيني').last);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/routine.png'),
    );
    await tester.tap(find.text('الصلوات'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/routine_tap.png'),
    );
    final edit = find.text('عدّل');
    if (edit.evaluate().isNotEmpty) {
      await tester.tap(edit.first);
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/prayers_editor.png'),
      );
    }
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    await openGoals(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/goals.png'),
    );
    await tester.tap(find.text('إنجازي').last);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/stats.png'),
    );
  });

  Future<void> shot(WidgetTester tester, String name) => expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/$name.png'),
  );

  testWidgets('ترك عادة', (tester) async {
    await pumpApp(tester, data: withQuit(sample()), clock: NightClock.new);
    await shot(tester, 'quit_day_top');
    await openHabits(tester);
    await shot(tester, 'quit_goals');
    await tester.tap(find.text('التدخين'));
    await tester.pumpAndSettle();
    await shot(tester, 'quit_detail');
    await tester.scrollUntilVisible(
      find.text('سجّل زلّة'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await shot(tester, 'quit_detail2');
    await tester.tap(find.text('جاتني رغبة'));
    await tester.pumpAndSettle();
    await shot(tester, 'quit_urge');
    await tester.tap(find.text('ما قدرت، سجّل زلّة'));
    await tester.pumpAndSettle();
    await shot(tester, 'quit_slip');
  });

  testWidgets('رتّب بالسحب', (tester) async {
    await pumpApp(tester, clock: SaturdayClock.new);
    await toTop(tester);
    await tester.tap(find.byTooltip('رتّب أو خفّف يومي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('رتّب بالسحب'));
    await tester.pumpAndSettle();
    await shot(tester, 'reorder');
  });

  testWidgets('إعداد ترك عادة والترتيب', (tester) async {
    await pumpApp(tester);
    await openHabits(tester);
    await tester.tap(find.text('فيه عادة تبغى تخففها أو تتركها؟'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('التدخين'));
    await tester.pumpAndSettle();
    await shot(tester, 'quit_setup_kind');
    await tester.tap(find.text('التالي'));
    await tester.pumpAndSettle();
    await shot(tester, 'quit_setup_stage');
    await tester.tap(find.text('التالي'));
    await tester.pumpAndSettle();
    await shot(tester, 'quit_setup_details');
    await tester.tap(find.text('التالي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('بعد الغداء'));
    await tester.tap(find.text('قبل النوم'));
    await tester.pumpAndSettle();
    await shot(tester, 'quit_setup_cravings');
  });

  testWidgets('رتّب يومي', (tester) async {
    await pumpApp(tester);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 3000));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.grid_view));
    await tester.pumpAndSettle();
    await shot(tester, 'hour_grid');
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -150));
    await tester.pumpAndSettle();
    await shot(tester, 'hour_grid2');
  });

  testWidgets('رتّب يومي داكن', (tester) async {
    await pumpApp(tester, brightness: Brightness.dark);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 3000));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.grid_view));
    await tester.pumpAndSettle();
    await shot(tester, 'hour_grid_dark');
  });

  testWidgets('الطلعات والإعدادات داكن', (tester) async {
    await pumpApp(tester, brightness: Brightness.dark);
    await openSettings(tester);
    await tester.pumpAndSettle();
    await shot(tester, 'settings_dark');
    await tester.scrollUntilVisible(
      find.text('الطلعات'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('الطلعات'));
    await tester.pumpAndSettle();
    await shot(tester, 'outings_dark');
    await tester.tap(find.text('نوع الطلعة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('طلعة العائلة').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    await shot(tester, 'outings_family_dark');
  });

  testWidgets('خط كبير', (tester) async {
    await pumpApp(tester, textScale: 1.3);
    await shot(tester, 'day_large');
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -620));
    await tester.pumpAndSettle();
    await shot(tester, 'day_large2');
    await openSettings(tester);
    await tester.pumpAndSettle();
    await shot(tester, 'settings_large');
  });

  testWidgets('رسالة: القوالب', (tester) async {
    await pumpApp(tester);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -620));
    await tester.pumpAndSettle();
    final btn = find.text('هنّئ');
    await tester.ensureVisible(btn.first);
    await tester.pumpAndSettle();
    await tester.tap(btn.first);
    await tester.pumpAndSettle();
    await shot(tester, 'message_sheet');
  });

  testWidgets('جولة ٦: حركة، يوم خفيف، مراجعة، إعدادات العادات وصحتي', (
    tester,
  ) async {
    await pumpApp(tester);
    await openSudden(tester);
    await tester.tap(find.text('حركة').last);
    await tester.pumpAndSettle();
    await shot(tester, 'move_ready');
    await tester.tap(find.text('ابدأ'));
    await tester.pump(const Duration(seconds: 3));
    await shot(tester, 'move_running');
    final stop = find.text('أنهِ الآن');
    if (stop.evaluate().isNotEmpty) await tester.tap(stop);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('تمّ').last);
    await tester.pumpAndSettle();
    // نقفل «صار شي».
    await closeSheet(tester);
    await tester.pumpAndSettle();

    final review = find.text('افتحها');
    if (review.evaluate().isNotEmpty) {
      await tester.tap(review.first);
      await tester.pumpAndSettle();
      await shot(tester, 'weekly_review');
      await closeSheet(tester);
      await tester.pumpAndSettle();
    }

    await toTop(tester);
    await tester.tap(find.byTooltip('رتّب أو خفّف يومي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('يوم خفيف'));
    await tester.pumpAndSettle();
    await shot(tester, 'light_day');
    await closeSheet(tester);
    await tester.pumpAndSettle();

    await tester.tap(find.text('روتيني').last);
    await tester.pumpAndSettle();
    final rem = find.text('الماء والحركة والتنفّس');
    if (rem.evaluate().isEmpty) return;
    await tester.ensureVisible(rem.first);
    await tester.tap(rem.first);
    await tester.pumpAndSettle();
    final edit = find.text('عدّل');
    if (edit.evaluate().isNotEmpty) {
      await tester.tap(edit.first);
      await tester.pumpAndSettle();
      await shot(tester, 'reminders_editor');
      await tester.drag(find.byType(ListView).last, const Offset(0, -700));
      await tester.pumpAndSettle();
      await shot(tester, 'reminders_editor2');
      await tester.tap(find.byType(CloseButton).first);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('صحتي والالتزامات', (tester) async {
    await pumpApp(tester);
    await openSettings(tester);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('صحتي'), 200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('صحتي'));
    await tester.pumpAndSettle();
    await shot(tester, 'health_editor');
    await tester.tap(find.text('+ أضف متابعة'));
    await tester.pumpAndSettle();
    await shot(tester, 'health_check');
    await tester.tap(find.text('احفظ').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('احفظ').last);
    await tester.pumpAndSettle();
    await shot(tester, 'health_preview');
    await tester.tap(find.text('طبّق على المتبقي اليوم'));
    await tester.pumpAndSettle();
    await shot(tester, 'settings_health');
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('روتيني').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('+ أضف التزامًا'));
    await tester.tap(find.text('+ أضف التزامًا'));
    await tester.pumpAndSettle();
    await shot(tester, 'commitment_menu');
    await tester.tap(find.text('الجامعة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('نفس الوقت كل الأيام'));
    await tester.pumpAndSettle();
    await shot(tester, 'commitment_editor');
  });

  testWidgets('خطة شخص: صفوف، والعدد والتوزيع والزيارة في أوراق', (
    tester,
  ) async {
    await pumpApp(tester, brightness: Brightness.dark, textScale: 1.3);
    await tester.tap(find.text('روتيني').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('التواصل مع الناس'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('التواصل مع الناس'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('يشمل'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('يشمل'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('أفكار الهدايا حسب الميزانية'));
    await tester.pumpAndSettle();
    await shot(tester, 'v8_covers');
    await tester.tap(find.text('تمّ').last);
    await tester.pumpAndSettle();
    expect(find.text('الاتصال، الرسائل، المناسبات'), findsOneWidget);
    await tester.ensureVisible(find.text('الأشخاص'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الأشخاص'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('أمي'));
    await tester.pumpAndSettle();
    Future<void> open(String t) async {
      await tester.scrollUntilVisible(
        find.text(t),
        120,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(t));
      await tester.pumpAndSettle();
    }

    await open('كم مرة تتواصل؟');
    await tester.tap(find.byIcon(Icons.add).last);
    await tester.pumpAndSettle();
    await shot(tester, 'v8_person_times');
    await tester.tap(find.text('تمّ').last);
    await tester.pumpAndSettle();
    await open('التوزيع');
    await tester.tap(find.text('بنفسي'));
    await tester.pumpAndSettle();
    await shot(tester, 'v8_person_split');
    await tester.tap(find.text('تمّ').last);
    await tester.pumpAndSettle();
    expect(find.text('بنفسك'), findsOneWidget);
    await shot(tester, 'v8_person');
  });

  testWidgets('الأهداف والتقرير والادخار', (tester) async {
    await pumpApp(tester);
    await openGoals(tester);
    expect(find.text('ختمة القرآن'), findsOneWidget);
    expect(find.text('الادخار'), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, -420));
    await tester.pumpAndSettle();
    await shot(tester, 'goals_targets');
    await tester.tap(find.text('+ هدف جديد'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('أفكار جاهزة'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('أدّخر'));
    await tester.pumpAndSettle();
    await shot(tester, 'goal_editor');
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إنجازي').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('شهر'));
    await tester.pumpAndSettle();
    await shot(tester, 'report_month');
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -600));
    await tester.pumpAndSettle();
    await shot(tester, 'report_month2');
    await tester.drag(find.byType(Scrollable).last, const Offset(0, 900));
    await tester.pumpAndSettle();
    await tester.tap(find.text('سنة'));
    await tester.pumpAndSettle();
    await shot(tester, 'report_year');
  });

  testWidgets('بطاقة يوم الراتب', (tester) async {
    await pumpApp(tester);
    // بكرة 27: يوم الراتب.
    final ctx = tester.element(find.byType(CustomScrollView));
    final container = ProviderScope.containerOf(ctx);
    container.read(selectedDayProvider.notifier).set(const Day(2026, 11, 27));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('ادّخر من راتبك'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await shot(tester, 'savings_card');
  });

  testWidgets('فاتت، الماء، البطاقة', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.textContaining('راجع').first);
    await tester.pumpAndSettle();
    await shot(tester, 'missed_sheet');
    await closeSheet(tester);
    await tester.pumpAndSettle();
    await openSudden(tester);
    await tester.longPress(find.text('ماء').last);
    await tester.pumpAndSettle();
    await shot(tester, 'water_sheet');
  });

  testWidgets('الجمعة', (tester) async {
    await pumpApp(tester, friday: true);
    await shot(tester, 'friday_sheet');
    await tester.tap(find.text('أضفها إلى يومي'));
    await tester.pumpAndSettle();
    await shot(tester, 'friday_day');
  });

  testWidgets('الإعدادات والتواصل', (tester) async {
    await pumpApp(tester);
    await openSettings(tester);
    await tester.pumpAndSettle();
    await shot(tester, 'settings');
    await tester.scrollUntilVisible(
      find.text('المظهر'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('المظهر'));
    await tester.pumpAndSettle();
    await shot(tester, 'appearance');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    // التواصل صار في «روتيني».
    await tester.tap(find.text('روتيني').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('التواصل مع الناس'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('التواصل مع الناس'));
    await tester.pumpAndSettle();
    await shot(tester, 'contacts_settings');
    await tester.tap(find.text('الأشخاص'));
    await tester.pumpAndSettle();
    await shot(tester, 'contacts_people');
    await tester.tap(find.text('خالد'));
    await tester.pumpAndSettle();
    await shot(tester, 'contacts_edit');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('جدول الأسبوع'));
    await tester.pumpAndSettle();
    await shot(tester, 'contacts_week');
  });

  testWidgets('رمضان: البطاقة ثم الجدول', (tester) async {
    await pumpApp(tester, clock: RamadanEveClock.new);
    await toTop(tester);
    expect(find.text('رمضان بعد يومين. جهّز جدول رمضان'), findsOneWidget);
    await shot(tester, 'ramadan_prompt');
    await tester.tap(find.text('تمام كذا'));
    await tester.pumpAndSettle();
    expect(find.text('تمام كذا'), findsNothing);
  });

  testWidgets('يوم في رمضان', (tester) async {
    final d = sample();
    await pumpApp(
      tester,
      clock: RamadanClock.new,
      data: d.copyWith(
        settings: d.settings.copyWith(
          season: const SeasonSettings(ramadanYears: {1448: true}),
        ),
      ),
    );
    await toTop(tester);
    expect(find.text('رمضان · اليوم 2'), findsOneWidget);
    await shot(tester, 'ramadan_day');
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(find.text('صلاة التراويح'), findsOneWidget);
    await shot(tester, 'ramadan_evening');
  });

  testWidgets('العيد', (tester) async {
    await pumpApp(tester, clock: EidClock.new);
    // يفتح على «الحين»: سطر الموسم يذكّر بالبطاقة اللي فوق.
    expect(find.text('عيد الفطر مبارك'), findsOneWidget);
    await shot(tester, 'eid_peek');
    await tester.tap(find.text('افتح').first);
    await tester.pumpAndSettle();
    expect(find.text('عيد الفطر مبارك'), findsOneWidget);
    await shot(tester, 'eid_day');
  });

  testWidgets('الأوضاع ورمضان في الإعدادات', (tester) async {
    await pumpApp(tester);
    await openSettings(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('رمضان والعيد'));
    await tester.pumpAndSettle();
    await shot(tester, 'season_settings');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الإجازة والسفر والإيقاف'));
    await tester.pumpAndSettle();
    await shot(tester, 'modes');
    await tester.tap(find.text('سفر'));
    await tester.pumpAndSettle();
    await shot(tester, 'mode_travel');
  });

  testWidgets('وضع الإجازة في يومي', (tester) async {
    final d = sample();
    await pumpApp(
      tester,
      data: d.copyWith(
        modes: const [
          LifeMode(
            id: 'v',
            kind: ModeKind.vacation,
            from: Day(2026, 11, 25),
            to: Day(2026, 11, 30),
          ),
        ],
      ),
    );
    await toTop(tester);
    expect(find.text('إجازة حتى 30 نوفمبر'), findsOneWidget);
    await shot(tester, 'vacation_day');
  });

  testWidgets('مشاركة مشاوير الأولاد', (tester) async {
    final d = sample();
    await pumpApp(
      tester,
      data: d.copyWith(
        partner: const PartnerShare(
          name: 'أم عيسى',
          runs: {'kid:salma:drop': RunAssign(RunWho.partner)},
        ),
      ),
    );
    await tester.tap(find.text('روتيني').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('مشاركة مع الزوج/الزوجة'));
    await tester.pumpAndSettle();
    await shot(tester, 'partner');
  });

  testWidgets('التهيئة', (tester) async {
    await pumpApp(tester, data: const AppData());
    await shot(tester, 'onboard_welcome');
    await tester.tap(find.text('ابدأ من جديد'));
    await tester.pumpAndSettle();
    await shot(tester, 'onboard_city');
    await tester.tap(find.text('التالي'));
    await tester.pumpAndSettle();
    await shot(tester, 'onboard_day');
    await tester.tap(find.text('التالي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('دراسة جامعية'));
    await tester.tap(find.text('أطفال'));
    await tester.pumpAndSettle();
    await shot(tester, 'onboard_about');
    await tester.tap(find.text('التالي'));
    await tester.pumpAndSettle();
    await shot(tester, 'onboard_interests');
    await tester.tap(find.text('التالي'));
    await tester.pumpAndSettle();
    await shot(tester, 'onboard_people');
    await tester.tap(find.text('جهّز جدولي'));
    await tester.pumpAndSettle();
    await shot(tester, 'onboard_summary');
  });

  testWidgets('الجولة 17: كل الساعات وتفتح على الحين', (tester) async {
    await pumpApp(tester, clock: AfternoonClock.new);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r17_now.png'),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 900));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r17_back.png'),
    );
  });

  testWidgets('الجولة 17: بعد نص الليل', (tester) async {
    await pumpApp(tester, clock: AfterMidnightClock.new);
    await tester.pumpAndSettle();
    await tester.tap(find.text('لسّا صاحي'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r17_night.png'),
    );
  });

  testWidgets('الجولة 17: داكن', (tester) async {
    await pumpApp(
      tester,
      clock: AfternoonClock.new,
      brightness: Brightness.dark,
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r17_dark.png'),
    );
  });

  testWidgets('الجولة 17: بنام الحين', (tester) async {
    final d = sample();
    await pumpApp(
      tester,
      clock: AfternoonClock.new,
      data: d.copyWith(
        meta: {
          ...d.meta,
          'sleepnow':
              '{"s":"2026-11-26T14:37:00.000","a":"2026-11-26T15:02:00.000"}',
        },
      ),
    );
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r17_sleepnow.png'),
    );
  });

  testWidgets('نمط النوم: على فترتين، صاحي في الفجوة', (tester) async {
    final d = sample();
    await pumpApp(
      tester,
      clock: GapClock.new,
      data: d.copyWith(
        profile: d.profile!.copyWith(
          sleepPattern: SleepPattern.split,
          wake: 7 * 60,
          sleep: 23 * 60,
        ),
      ),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -150));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r17_split.png'),
    );
  });

  testWidgets('نمط النوم: نوم النهار بعد الوردية الليلية', (tester) async {
    final d = sample();
    await pumpApp(
      tester,
      clock: DaySleepClock.new,
      data: d.copyWith(
        profile: d.profile!.copyWith(sleepPattern: SleepPattern.shift),
        rules: [
          for (final r in d.rules)
            if (r.key == 'work')
              Rule(
                id: 'work',
                key: 'work',
                validFrom: r.validFrom,
                config: WorkConfig(
                  pattern: WorkPattern.night,
                  days: {
                    for (final wd in [7, 1, 2, 3, 4])
                      wd: [const WorkPeriod(22 * 60, 6 * 60)],
                  },
                ),
              )
            else if (!r.key.startsWith('kid'))
              r,
        ],
      ),
    );
    // نايم الحين: شاشة النوم. نقول «لسّا صاحي» ونرجع ليومي.
    if (find.text('لسّا صاحي').evaluate().isNotEmpty) {
      await tester.tap(find.text('لسّا صاحي'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
    }
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -700));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r17_shift.png'),
    );
  });

  AppData withMeds() {
    final d = sample();
    return d.copyWith(
      rules: [
        ...d.rules,
        const Rule(
          id: 'meds-1',
          key: 'meds',
          validFrom: Day(2026, 11, 1),
          config: MedsConfig(
            meds: [
              Med(
                id: 'bp',
                name: 'دواء الضغط',
                dose: 'حبة وحدة',
                start: Day(2026, 11, 1),
                times: [MedTime(MedAnchor.fixed, 10 * 60)],
                stock: 4,
              ),
              Med(
                id: 'd',
                name: 'فيتامين د',
                form: MedForm.capsule,
                dose: 'كبسولة',
                start: Day(2026, 11, 1),
                times: [MedTime(MedAnchor.fixed, 10 * 60)],
              ),
              Med(
                id: 'ins',
                name: 'إنسولين',
                form: MedForm.injection,
                dose: '10 وحدات',
                start: Day(2026, 11, 1),
                times: [MedTime(MedAnchor.lunch)],
                important: true,
              ),
            ],
          ),
        ),
      ],
    );
  }

  testWidgets('الجولة 18: بنام الحين', (tester) async {
    await pumpApp(tester, brightness: Brightness.dark);
    // «بنام الحين» صارت «غفوة» داخل «صار شي» بس.
    await tester.tap(find.text('صار شي').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('قيلولة').last);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r18_sleepnow.png'),
    );
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r18_sleepnow_noalarm.png'),
    );
  });

  testWidgets('الجولة 18: الدواء في يومي', (tester) async {
    await pumpApp(tester, data: withMeds());
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 250));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r18_meds_day.png'),
    );
    await tester.tap(find.text('أخذته').first);
    await tester.pumpAndSettle();
    await tester.tap(
      find.textContaining('فيتامين د', findRichText: true).first,
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r18_meds_sheet.png'),
    );
  });

  testWidgets('ضغطة إشعار الدواء تفتح «أخذته» فوق أي صفحة', (tester) async {
    await pumpApp(tester, data: withMeds());
    // المستخدم في صفحة ثانية لما يضغط الإشعار.
    await tester.tap(find.text('حقيبتي').last);
    await tester.pumpAndSettle();
    final ref = tester.element(find.byType(MuttasaApp)) as WidgetRef;
    final today = ref.read(todayProvider);
    final med = ref
        .read(dayPlanProvider(today))
        .lines
        .firstWhere((l) => l.kind == LineKind.med && !l.done);
    final router = ref.read(routerProvider);
    router.go('/day?focus=${Uri.encodeQueryComponent(med.key)}&n=1');
    await tester.pumpAndSettle();
    final nav = router.routerDelegate.navigatorKey.currentContext!;
    expect(openFromNotification(nav, ref, today, med.key), isTrue);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.widgetWithText(FilledButton, 'أخذتها كلها'),
      ),
    );
    await tester.pumpAndSettle();
    final after = ref
        .read(dayPlanProvider(today))
        .lines
        .firstWhere((l) => l.key == med.key);
    expect(after.done, isTrue);
  });

  testWidgets('ضغطة إشعار عنصر تفتح ورقته', (tester) async {
    await pumpApp(tester);
    final ref = tester.element(find.byType(MuttasaApp)) as WidgetRef;
    final today = ref.read(todayProvider);
    final item = ref.read(dayPlanProvider(today)).items.first;
    final router = ref.read(routerProvider);
    final nav = router.routerDelegate.navigatorKey.currentContext!;
    expect(openFromNotification(nav, ref, today, item.key), isTrue);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
  });

  testWidgets('الجولة 18: أدويتي وإضافة دواء', (tester) async {
    await pumpApp(tester, data: withMeds());
    await tester.tap(find.text('روتيني').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('أدويتي ومكمّلاتي'), 300);
    await tester.tap(find.text('أدويتي ومكمّلاتي'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r18_meds_list.png'),
    );
    await tester.tap(find.text('دواء').last);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r18_med_editor.png'),
    );
  });

  testWidgets('الجولة 18: تمرين الحركة', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.textContaining('حركة مكتبية').at(1));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r18_move.png'),
    );
    await tester.tap(find.text('ابدأ'));
    await tester.pump(const Duration(milliseconds: 700));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r28_move_running.png'),
    );
    await tester.tap(find.text('التالي').last);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 400));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r28_move_next.png'),
    );
    await tester.tap(find.text('أنهِ الآن'));
    await tester.pumpAndSettle();
  });

  testWidgets('الجولة 19: الإضافة والحفظ الثابت', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('إضافة'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r19_add.png'),
    );
    await tester.tap(find.text('المزيد'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('فترة'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('فترة'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r19_period.png'),
    );
    await tester.tap(find.textContaining('اكتب').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'جلسة مع عميل');
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r19_period_ready.png'),
    );
  });

  testWidgets('الجولة 19: صار شي', (tester) async {
    await pumpApp(tester, data: withMeds());
    await tester.tap(find.text('صار شي').last);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r19_sudden.png'),
    );
    await tester.tap(find.text('أخذت دواء').last);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r19_sudden_med.png'),
    );
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('صار شي').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('ضيوف').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('سجّل'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    await tester.tap(find.text('صار شي').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('اتصال مهم').last);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('15').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('سجّل'));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r19_sudden_day.png'),
    );
    await tester.tap(find.text('صار شي').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('أكلت شي').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('فاكهة'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r31_food.png'),
    );
    await tester.tap(find.byType(CloseButton).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('صار شي').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('ضيوف').last);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r31_guests.png'),
    );
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('الجولة 31: «صار شي» يعرض الإضافات المفعّلة', (tester) async {
    final base = withQuit(sample());
    await pumpApp(
      tester,
      data: base.copyWith(
        rules: [
          ...base.rules,
          const Rule(
            id: 'health',
            key: 'health',
            validFrom: Day(2026, 11, 1),
            config: HealthConfig(
              checks: [
                HealthCheck(
                  id: 'g',
                  kind: HealthCheckKind.glucose,
                  title: 'السكر',
                  times: [480],
                ),
              ],
            ),
          ),
        ],
      ),
    );
    await tester.tap(find.text('صار شي').last);
    await tester.pumpAndSettle();
    expect(find.text('جاتني رغبة'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'السكر'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r31_sudden_addons.png'),
    );
    await tester.tap(find.widgetWithText(ActionChip, 'السكر'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r31_sudden_reading.png'),
    );
  });

  testWidgets('الجولة 19: الدواء المبسّط', (tester) async {
    await pumpApp(tester, data: withMeds());
    await tester.tap(find.byTooltip('إضافة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('دواء'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/r19_med_editor.png'),
    );
  });

  // ── مراجعة شاملة: الشاشات اللي ما كان لها اختبار ──

  Future<void> back(WidgetTester tester) async {
    final b = find.byType(BackButton);
    final x = find.byType(CloseButton);
    if (b.evaluate().isNotEmpty) {
      await tester.tap(b.first);
    } else if (x.evaluate().isNotEmpty) {
      await tester.tap(x.first);
    } else {
      // ورقة من تحت: نقفلها بالضغط فوقها.
      await tester.tapAt(const Offset(200, 30));
    }
    await tester.pumpAndSettle();
  }

  Future<void> scrollTo(WidgetTester tester, String text) async {
    await tester.scrollUntilVisible(
      find.text(text),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('مراجعة: ملفي والحساب والباقات', (tester) async {
    await pumpApp(tester);
    await toTop(tester);
    await tester.tap(find.bySemanticsLabel('الملف الشخصي').first);
    await tester.pumpAndSettle();
    await shot(tester, 'rv_profile');
    await scrollTo(tester, 'مُتَّسَع بلس');
    await shot(tester, 'rv_profile2');
    await tester.tap(find.text('مُتَّسَع بلس').first);
    await tester.pumpAndSettle();
    await shot(tester, 'rv_plus');
    await scrollTo(tester, 'عرض الأوائل');
    await shot(tester, 'rv_plus_plans');
    await back(tester);
    await tester.scrollUntilVisible(
      find.text('حسابك والمزامنة'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('حسابك والمزامنة'));
    await tester.pumpAndSettle();
    await shot(tester, 'rv_account');
  });

  testWidgets('مراجعة: كل صفحات الإعدادات', (tester) async {
    await pumpApp(tester);
    await openSettings(tester);
    await tester.pumpAndSettle();
    var i = 0;
    for (final t in [
      'المدينة',
      'النوم والدوام',
      'أوقات الصلاة',
      'التقويمات',
      'التنبيهات',
      'ملفي وحسابك',
      'النسخ الاحتياطي والخصوصية',
    ]) {
      await scrollTo(tester, t);
      await tester.tap(find.text(t).first);
      await tester.pumpAndSettle();
      await shot(tester, 'rv_set_${i++}');
      await back(tester);
    }
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -500));
    await tester.pumpAndSettle();
    await shot(tester, 'rv_settings2');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
    await tester.pumpAndSettle();
    await shot(tester, 'rv_settings3');
  });

  testWidgets('مراجعة: تقدّمي (سجلّاتي، دفتري، الملخص، المحلّل)', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('تقدّمي'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -700));
    await tester.pumpAndSettle();
    await shot(tester, 'rv_progress2');
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -900));
    await tester.pumpAndSettle();
    await shot(tester, 'rv_progress3');
    await tester.tap(find.text('سجلّاتي').last);
    await tester.pumpAndSettle();
    await shot(tester, 'rv_records');
    await tester.tap(find.text('حقيبتي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('دفتري').last);
    await tester.pumpAndSettle();
    await shot(tester, 'rv_journal');
  });

  testWidgets('مراجعة اليوم: ردّ عليها ويومك بالأرقام', (tester) async {
    const d = Day(2026, 11, 26);
    final base = sample();
    await pumpApp(
      tester,
      clock: EveningClock.new,
      data: base.copyWith(
        logs: {
          ...base.logs,
          recordKey(d, 'water'): const ItemLog(
            date: d,
            itemKey: 'water',
            status: ItemStatus.done,
            value: 1750,
          ),
        },
        overrides: {
          ...base.overrides,
          recordKey(d, workArriveKey): const DayOverride(
            date: d,
            itemKey: workArriveKey,
            start: 8 * 60 + 5,
          ),
          recordKey(d, workLeaveKey): const DayOverride(
            date: d,
            itemKey: workLeaveKey,
            start: 16 * 60 + 10,
          ),
        },
      ),
    );
    final el = tester.element(find.byType(Scaffold).first);
    unawaited(
      ProviderScope.containerOf(el).read(routerProvider).push('/night'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('راجع يومي'));
    await tester.pumpAndSettle();
    expect(find.text('يومك بالأرقام'), findsOneWidget);
    await shot(tester, 'day_review');
  });

  testWidgets('مذاكرتي: الخطة والاختبار والواجب والتفاصيل', (tester) async {
    final base = sample();
    const exam = OneOff(
      id: 'x1',
      kind: OneOffKind.event,
      title: 'اختبار رياضيات',
      date: Day(2026, 11, 29),
      start: 8 * 60,
      duration: 60,
      icon: 'exam',
    );
    const hw = OneOff(
      id: 'h1',
      kind: OneOffKind.task,
      title: 'واجب علوم: تمارين صفحة 40',
      date: Day(2026, 11, 26),
      duration: 30,
      window: Window.afternoon,
      icon: 'homework',
      note: 'التسليم 27 نوفمبر',
    );
    await pumpApp(
      tester,
      data: base.copyWith(
        rules: [
          ...base.rules.where((r) => r.key != studyKey),
          const Rule(
            id: 'study',
            key: studyKey,
            validFrom: Day(2026, 1, 1),
            config: FlexConfig(
              kind: RuleKind.habit,
              title: 'المذاكرة',
              icon: 'course',
              category: 'study',
              duration: 60,
              recurrence: Weekdays({7, 1, 2, 3, 4}),
              windows: [Window.afternoon],
              asFrame: true,
              steps: [
                FrameStep('جلسة مذاكرة', 25),
                FrameStep('استراحة', 5),
                FrameStep('جلسة مذاكرة', 25),
                FrameStep('مراجعة سريعة', 5),
              ],
              extra: {
                'subjects': ['رياضيات', 'علوم', 'إنجليزي'],
                'review': 3,
              },
            ),
          ),
        ],
        oneOffs: [...base.oneOffs, exam, hw],
        meta: {
          ...base.meta,
          examMetaKey('x1'): '{"s":"رياضيات","l":"الفصل 2 و3"}',
          hwMetaKey('h1'):
              '{"s":"علوم","w":"تمارين صفحة 40","due":"2026-11-27"}',
        },
      ),
    );
    await tester.tap(find.byTooltip('إضافة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مذاكرة'));
    await tester.pumpAndSettle();
    await shot(tester, 'study_hub');
    await tester.tap(find.text('خطة المذاكرة'));
    await tester.pumpAndSettle();
    await shot(tester, 'study_setup');
    await back(tester);
    await tester.tap(find.text('أضف اختبار'));
    await tester.pumpAndSettle();
    await shot(tester, 'study_exam');
  });

  testWidgets('«+ حدث»: كل خميس وجمعة، والبداية تنتقل لأقرب خميس', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('إضافة'));
    await tester.pumpAndSettle();
    await shot(tester, 'v7_add_menu');
    await tester.tap(find.text('حدث'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'عشا الأهل');
    await tester.pumpAndSettle();
    await shot(tester, 'v7_event_once');
    expect(find.text('مرة وحدة'), findsOneWidget);
    await tester.tap(find.text('يتكرر؟'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('كل أسبوع'));
    await tester.pumpAndSettle();
    final ctx = tester.element(find.byType(WeekdayPicker));
    final container = ProviderScope.containerOf(ctx);
    final today = container.read(todayProvider);
    tester.widget<WeekdayPicker>(find.byType(WeekdayPicker)).onChanged({
      DateTime.thursday,
      DateTime.friday,
    });
    await tester.pumpAndSettle();
    await shot(tester, 'v7_event_repeat');
    await tester.tap(find.text('تمّ · كل خميس وجمعة'));
    await tester.pumpAndSettle();
    expect(find.text('كل خميس وجمعة'), findsOneWidget);
    await shot(tester, 'v7_event_weekly');
    await tester.tap(find.text('أضف').last);
    await tester.pumpAndSettle();
    if (find.text('عشا الأهل').evaluate().isEmpty) {
      await shot(tester, 'v7_event_after');
    }
    final dates = [
      for (final o in container.read(appDataProvider).oneOffs)
        if (o.title == 'عشا الأهل') o.date,
    ];
    expect(dates.length, greaterThan(8));
    expect(dates.toSet().length, dates.length);
    expect(dates.map((d) => d.weekday).toSet(), {
      DateTime.thursday,
      DateTime.friday,
    });
    expect(dates.every((d) => !d.isBefore(today)), isTrue);
  });

  testWidgets('مناسبة: النوع والتجهيز والتنبيه وصار شي', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('إضافة'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('مناسبة'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('مناسبة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('زواج'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'خالد');
    await tester.pumpAndSettle();
    // «تتكرر؟» صف يعرض القيمة، واللمسة تفتح الاختيار.
    final rep = find.text('تتكرر؟', skipOffstage: false);
    await Scrollable.ensureVisible(tester.element(rep), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(rep);
    await tester.pumpAndSettle();
    await tester.tap(find.text('كل أسبوع').last);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('تمّ · كل '));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, 900));
    await tester.pumpAndSettle();
    // الزواج لين 12: بعد موعد النوم، فنقول إن النوم يتأخّر.
    expect(find.textContaining('بعد وقت نومك المخطط'), findsOneWidget);
    await shot(tester, 'occasion_new');
    await tester.drag(find.byType(ListView).last, const Offset(0, -900));
    await tester.pumpAndSettle();
    await shot(tester, 'occasion_new2');
    await tester.tap(find.text('احفظ'));
    await tester.pumpAndSettle();
    final ctx = tester.element(find.byType(CustomScrollView).first);
    final container = ProviderScope.containerOf(ctx);
    final data = container.read(appDataProvider);
    final occ = data.oneOffs.where((o) => o.icon == 'occ.wedding').toList();
    expect(occ.map((o) => o.title), contains('زواج خالد'));
    final p = occOf(data, occ.firstWhere((o) => o.kind == OneOffKind.event).id);
    expect(p, isNotNull);
    expect(p!.prepId, isNotNull);
    expect(p.msgId, isNotNull);
    expect(occ.firstWhere((o) => o.kind == OneOffKind.event).duration, 180);
    // تتكرر كل أسبوع: مرات جاية مربوطة بسلسلتها.
    final events = occ.where((o) => o.kind == OneOffKind.event).toList();
    expect(events.length, greaterThan(3));
    expect(seriesOf(data.meta, events.first.id)?.repeat.repeat, Repeat.weekly);
    expect(
      shopListsOf(data.meta).expand((l) => l.items).map((i) => i.title),
      contains('هدية أو نقوط (زواج)'),
    );
    await tester.tap(find.text('زواج خالد').first);
    await tester.pumpAndSettle();
    await shot(tester, 'occasion_day');
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    // «صار شي › مناسبة».
    await tester.tap(find.text('صار شي'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('مناسبة'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('مناسبة'));
    await tester.pumpAndSettle();
    await shot(tester, 'occasion_sudden');
    // «مرة وحدة»: تنسجّل وما تنحفظ في «رحتها قبل».
    await tester.tap(find.text('زيارة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('سجّل'));
    await tester.pumpAndSettle();
    final after = container.read(appDataProvider);
    final visit = after.oneOffs.where((o) => o.note == 'sudden:occasion');
    expect(visit, isNotEmpty);
    expect(after.meta['sudden.once.${visit.first.id}'], '1');
  });

  testWidgets('سهرة: زواج لين 3 الفجر، النوم كما هو لين «أخّر نوم الليلة»', (
    tester,
  ) async {
    final d = sample();
    await pumpApp(
      tester,
      clock: LateClock.new,
      data: d.copyWith(
        oneOffs: [
          ...d.oneOffs,
          const OneOff(
            id: 'late1',
            kind: OneOffKind.event,
            title: 'زواج خالد',
            date: Day(2026, 11, 26),
            start: 21 * 60,
            duration: 6 * 60,
            icon: 'occ.wedding',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    final ctx = tester.element(find.byType(MaterialApp).first);
    final container = ProviderScope.containerOf(ctx);
    const thu = Day(2026, 11, 26);
    final before = container.read(dayPlanProvider(thu)).bedtime;
    // قبل الاختيار: وقت النوم المعروض ما يتغيّر، ويطلع تنبيه تعارض.
    expect(before, lessThan(minutesPerDay));
    expect(container.read(engineProvider).lateConflictOn(thu), isNotNull);
    await shot(tester, 'late_conflict');
    expect(find.text('أخّر نوم الليلة'), findsOneWidget);
    expect(find.textContaining('«زواج خالد» تنتهي'), findsOneWidget);
    await shot(tester, 'late_conflict');
    await tester.tap(find.text('أخّر نوم الليلة'));
    await tester.pumpAndSettle();
    final plan = container.read(dayPlanProvider(thu));
    expect(plan.bedtime, greaterThanOrEqualTo(minutesPerDay + 3 * 60 + 15));
    final next = container.read(dayPlanProvider(const Day(2026, 11, 27)));
    expect(next.items.any((i) => i.key == 'late#tail'), isTrue);
    // 11:30 م وهو في الزواج: ما ندخل وضع النوم.
    expect(find.text('زواج خالد'), findsWidgets);
    await tester.ensureVisible(find.text('رجّع نومي', skipOffstage: false));
    await tester.pumpAndSettle();
    expect(find.text('رجّع نومي'), findsOneWidget);
    await shot(tester, 'late_wedding');
    await tester.tap(find.text('رجّع نومي'));
    await tester.pumpAndSettle();
    expect(container.read(dayPlanProvider(thu)).bedtime, before);
    expect(find.text('أخّر نوم الليلة', skipOffstage: false), findsOneWidget);
  });

  testWidgets('فترة فارغة: «أضف» يفتح النموذج بوقتها، والساعة بساعتها', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.pumpAndSettle();
    final ctx = tester.element(find.byType(MaterialApp).first);
    final container = ProviderScope.containerOf(ctx);
    final now = container.read(nowMinuteProvider);
    final add = find.text('+ أضف هنا').hitTestable();
    await tester.scrollUntilVisible(
      add,
      200,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView).first,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    final gap = tester.widget<FoldGap>(
      find.ancestor(of: add.first, matching: find.byType(FoldGap)),
    );
    await tester.tap(add.first);
    await tester.pumpAndSettle();
    expect(find.text('أضف في هذا الوقت'), findsOneWidget);
    // فراغ بدأ قبل الحين: يبدأ من الحين (مقرّب لخمس دقايق)، مو وقت فات.
    // والمدة المقترحة تخلص قبل أقرب التزام (ساعة بالكثير).
    final from = gap.from < now ? ((now + 4) ~/ 5) * 5 : gap.from;
    final to = gap.to - from > 60 ? from + 60 : gap.to;
    expect(
      find.textContaining(
        nums(
          '${fmtDayLong(container.read(todayProvider))} · ${fmtRange(from, to % minutesPerDay)}',
        ),
      ),
      findsOneWidget,
    );
    await shot(tester, 'gap_add');
  });

  testWidgets('يومي: «العودة لليوم» ثابتة، واليوم بإطار، والطي يطوي الليل', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.pumpAndSettle();
    final ctx = tester.element(find.byType(MaterialApp).first);
    final container = ProviderScope.containerOf(ctx);
    final today = container.read(todayProvider);
    expect(find.text('يومي'), findsWidgets);
    expect(find.text('العودة لليوم'), findsNothing);
    // نتصفّح بعد يومين.
    container.read(selectedDayProvider.notifier).set(today.add(2));
    await tester.pumpAndSettle();
    expect(find.text('العودة لليوم'), findsOneWidget);
    // تنزل في الجدول: الزر يبقى ظاهر.
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -900),
    );
    await tester.pumpAndSettle();
    expect(find.text('العودة لليوم').hitTestable(), findsOneWidget);
    await shot(tester, 'day_back_today');
    // تفتح الليل بيدك، تنزل، تضغط «طي الفترات»، ترجع فوق: مطوي.
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, 900),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.expand_more).first);
    await tester.pumpAndSettle();
    expect(find.byType(SleepBlock), findsWidgets);
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();
    final foldBtn = find.text('طي الفترات', skipOffstage: false).first;
    await Scrollable.ensureVisible(tester.element(foldBtn), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(foldBtn);
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, 2000),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SleepBlock), findsNothing);
    expect(find.text('عرض كل الساعات'), findsOneWidget);
    // «العودة لليوم»: يرجع لليوم.
    await tester.tap(find.text('العودة لليوم'));
    await tester.pumpAndSettle();
    expect(container.read(selectedDayProvider), today);
    expect(find.text('العودة لليوم'), findsNothing);
  });

  testWidgets('نموذج القيلولة: صفوف تعرض القيمة، واللمسة تفتح الاختيار', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.pumpAndSettle();
    final ctx = tester.element(find.byType(MaterialApp).first);
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    RuleConfig? out;
    unawaited(
      editRuleConfig(
        nav.context,
        const FlexConfig(
          kind: RuleKind.habit,
          title: 'قيلولة',
          icon: 'bed',
          recurrence: Daily(),
          duration: 45,
          windows: [Window.afternoon],
        ),
      ).then((v) => out = v),
    );
    await tester.pumpAndSettle();
    expect(ctx.mounted, isTrue);
    expect(find.text('التكرار'), findsOneWidget);
    expect(find.text('كل يوم'), findsOneWidget);
    expect(find.text('45 دقيقة'), findsOneWidget);
    // ما فيه أيام الأسبوع ولا شبكة مدد مفتوحة.
    expect(find.byType(WeekdayPicker), findsNothing);
    await shot(tester, 'nap_rows');
    // التكرار: «أيام محددة» بس يكشف الأيام.
    await tester.tap(find.text('التكرار'));
    await tester.pumpAndSettle();
    expect(find.byType(WeekdayPicker), findsNothing);
    await tester.tap(find.text('أيام محددة'));
    await tester.pumpAndSettle();
    expect(find.byType(WeekdayPicker), findsOneWidget);
    await shot(tester, 'nap_repeat');
    await tester.tap(find.text('عدد مرات بالأسبوع'));
    await tester.pumpAndSettle();
    expect(find.byType(WeekdayPicker), findsNothing);
    expect(find.text('كم مرة بالأسبوع؟'), findsOneWidget);
    await tester.tap(find.text('تمّ'));
    await tester.pumpAndSettle();
    expect(find.text('3 مرات بالأسبوع'), findsOneWidget);
    // الوقت: فترة مفضلة أو وقت محدد.
    await tester.tap(find.text('الوقت'));
    await tester.pumpAndSettle();
    expect(find.text('فترة مفضلة'), findsOneWidget);
    expect(find.text('وقت محدد'), findsOneWidget);
    await shot(tester, 'nap_when');
    await tester.tap(find.text('وقت محدد'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تمّ'));
    await tester.pumpAndSettle();
    expect(find.text('وقت محدد تختاره أنت'), findsOneWidget);
    await tester.tap(find.text('احفظ'));
    await tester.pumpAndSettle();
    final cfg = out as FlexConfig;
    expect(cfg.recurrence, isA<TimesPerWeek>());
    expect(cfg.preferred, 17 * 60);
  });

  testWidgets('إعداد الدوام: صفوف النوع والأيام والطريق', (tester) async {
    await pumpApp(tester);
    await tester.pumpAndSettle();
    final ctx = tester.element(find.byType(MaterialApp).first);
    final container = ProviderScope.containerOf(ctx);
    final work = container
        .read(appDataProvider)
        .rules
        .map((r) => r.config)
        .whereType<WorkConfig>()
        .first;
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    unawaited(editRuleConfig(nav.context, work));
    await tester.pumpAndSettle();
    expect(find.text('نوع الدوام'), findsOneWidget);
    expect(find.text('أيام الدوام'), findsOneWidget);
    expect(find.byType(WeekdayPicker), findsNothing);
    await shot(tester, 'work_rows');
    await tester.tap(find.text('أيام الدوام'));
    await tester.pumpAndSettle();
    expect(find.byType(WeekdayPicker), findsOneWidget);
  });

  testWidgets('التحديات: المشي من سجلاتك، إنجازاتنا، وتحدي جديد', (
    tester,
  ) async {
    const today = Day(2026, 11, 26);
    ItemLog walk(Day d, int m) => ItemLog(
      date: d,
      itemKey: 'habit:walk',
      status: ItemStatus.done,
      actualSeconds: m * 60,
      category: 'sport',
      title: 'المشي',
    );
    final live = Challenge(
      id: 'c1',
      src: 'habit:walk',
      title: 'المشي',
      icon: 'walk',
      metric: ChallengeMetric.amount,
      target: 20,
      unit: ChallengeUnit.minutes,
      days: 7,
      goal: 6,
      start: today.add(-3),
    );
    final old = Challenge(
      id: 'c0',
      src: 'habit:walk',
      title: 'المشي',
      icon: 'walk',
      metric: ChallengeMetric.days,
      days: 7,
      goal: 7,
      start: today.add(-12),
    );
    final d = sample();
    await pumpApp(
      tester,
      data: d.copyWith(
        meta: {
          ...d.meta,
          challengesKey: encodeChallenges([old, live]),
        },
        logs: {
          ...d.logs,
          for (final l in [
            for (var i = 12; i >= 6; i--) walk(today.add(-i), 30),
            walk(today.add(-3), 25),
            walk(today.add(-2), 10),
          ])
            recordKey(l.date, l.itemKey): l,
        },
      ),
    );
    // شريحة التحدي في يومي.
    // (فوق «الحين»، فيمكن تكون خارج الشاشة.)
    expect(find.text(nums('المشي 1/6'), skipOffstage: false), findsOneWidget);
    await tester.tap(find.text('حقيبتي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('التحديات'));
    await tester.pumpAndSettle();
    await shot(tester, 'challenges_now');
    await tester.tap(find.text('تحدي المشي').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('يوم 4 من 7'), findsWidgets);
    await shot(tester, 'challenge_detail');
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('إنجازاتنا'));
    await tester.pumpAndSettle();
    expect(find.textContaining('فزت'), findsOneWidget);
    await shot(tester, 'challenges_done');
    await tester.tap(find.text(nums('الحالية (1)')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تحدي جديد'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الماء'));
    await tester.pumpAndSettle();
    await shot(tester, 'challenge_new');
    await tester.tap(find.text('ابدأ التحدي'));
    await tester.pumpAndSettle();
    final ctx = tester.element(find.byType(MaterialApp).first);
    final data = ProviderScope.containerOf(ctx).read(appDataProvider);
    final list = challengesOf(data.meta);
    expect(list.length, 3);
    expect(list.last.src, 'water');
    expect(list.last.unit, ChallengeUnit.liters);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('مشاركة: طلبات، مقاضي، مناسبة «بحضر»، وتحدي سوا', (tester) async {
    const today = Day(2026, 11, 26);
    final fake = FakeGroups()
      ..snap = GroupsSnapshot(
        groups: const [
          Group(
            id: 'g1',
            kind: GroupKind.home,
            name: 'بيتنا',
            members: [
              Member(userId: 'me', name: 'عمر', owner: true),
              Member(userId: 'w', name: 'أم خالد'),
              Member(userId: 'k', name: 'خالد'),
            ],
          ),
        ],
        items: [
          SharedItem(
            id: 'i1-request-0000',
            groupId: 'g1',
            kind: SharedKind.request,
            payload: const {'text': 'جيب الحليب'},
            by: 'w',
            at: DateTime(2026, 11, 26, 9),
          ),
          SharedItem(
            id: 'i2-shop-0000000',
            groupId: 'g1',
            kind: SharedKind.shop,
            payload: const {'text': 'خبز'},
            by: 'w',
            at: DateTime(2026, 11, 26, 9),
          ),
          SharedItem(
            id: 'i3-event-000000',
            groupId: 'g1',
            kind: SharedKind.event,
            payload: {
              'text': 'غدا عند الوالدة',
              'date': today.add(1).key,
              'start': 13 * 60,
              'dur': 120,
              'place': 'بيت الوالد',
            },
            by: 'w',
            at: DateTime(2026, 11, 26, 9),
          ),
          SharedItem(
            id: 'i4-chall-000000',
            groupId: 'g1',
            kind: SharedKind.challenge,
            payload: {
              'src': 'habit:walk',
              'title': 'المشي',
              'icon': 'walk',
              'd': 7,
              'g': 7,
              'start': today.add(-2).key,
              'mode': 'coop',
            },
            by: 'w',
            at: DateTime(2026, 11, 24, 9),
          ),
          SharedItem(
            id: 'i5-chall-000000',
            groupId: 'g1',
            kind: SharedKind.challenge,
            payload: {
              'src': 'water',
              'title': 'الماء',
              'icon': 'water',
              'n': 2,
              'u': 'liters',
              'd': 7,
              'g': 7,
              'start': today.add(-8).key,
              'mode': 'compete',
            },
            by: 'w',
            at: DateTime(2026, 11, 18, 9),
          ),
          SharedItem(
            id: 'i6-rota-0000000',
            groupId: 'g1',
            kind: SharedKind.rota,
            payload: {
              'title': 'غسيل الصحون',
              'days': const [1, 2, 3, 4, 5, 6, 7],
              'start': 21 * 60,
              'dur': 20,
              'who': const ['me', 'k'],
              'from': today.key,
            },
            by: 'me',
            at: DateTime(2026, 11, 25, 20),
          ),
          SharedItem(
            id: 'i7-poll-0000000',
            groupId: 'g1',
            kind: SharedKind.poll,
            payload: const {
              'q': 'وين نتعشى الخميس؟',
              'o': ['البيت', 'مطعم', 'عند الوالدة'],
            },
            by: 'k',
            at: DateTime(2026, 11, 26, 11),
          ),
          SharedItem(
            id: 'i8-comment-0000',
            groupId: 'g1',
            kind: SharedKind.comment,
            payload: const {'on': 'i3-event-000000', 'text': 'بنجي الساعة 1'},
            by: 'k',
            at: DateTime(2026, 11, 26, 9, 30),
          ),
        ],
        responses: const [
          SharedResponse(
            itemId: 'i5-chall-000000',
            userId: 'w',
            status: 'joined',
            value: {'met': 6, 'd': 'mmmmxmm'},
          ),
          SharedResponse(
            itemId: 'i5-chall-000000',
            userId: 'k',
            status: 'joined',
            value: {'met': 4, 'd': 'mxmmxxm'},
          ),
          SharedResponse(
            itemId: 'i3-event-000000',
            userId: 'w',
            status: 'going',
          ),
          SharedResponse(
            itemId: 'i4-chall-000000',
            userId: 'w',
            status: 'joined',
            value: {'met': 2, 'today': true, 'd': 'mmtffff'},
          ),
        ],
      );
    await pumpApp(tester, groups: fake);
    // «مشاركة» أيقونة فوق في «يومي»: المجموعات مثل محادثات الواتساب.
    await toTop(tester);
    await tester.tap(find.byTooltip('مشاركة'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('مجموعة جديدة'), findsOneWidget);
    expect(find.textContaining('خالد: تصويت'), findsOneWidget);
    await shot(tester, 'share_home');
    // «+» فوق: مجموعة جديدة أو كود.
    await tester.tap(find.byTooltip('مجموعة جديدة'));
    await tester.pumpAndSettle();
    expect(find.text('عندي كود: انضم لمجموعة'), findsOneWidget);
    await shot(tester, 'share_new');
    await tester.tap(find.byTooltip('سكّر'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('بيتنا'));
    await tester.pumpAndSettle();
    await shot(tester, 'share_group');
    final ctx = tester.element(find.byType(MaterialApp).first);
    var data = ProviderScope.containerOf(ctx).read(appDataProvider);
    // جدول الأدوار: دوري اليوم دخل يومي.
    expect(
      data.oneOffs.where(
        (o) => o.title == 'غسيل الصحون (دورك)' && o.date == today,
      ),
      hasLength(1),
    );
    // تفتح عند «الجديد»، و«بانتظار ردّك» اختصار فوق: المناسبة والتصويت.
    expect(find.text('الجديد'), findsOneWidget);
    expect(find.text('بانتظار ردّك · 2'), findsOneWidget);
    // التصويت: لمسة على خيار.
    Future<void> see(Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
    }

    // الخيارات ظاهرة على البطاقة: لمسة تصوّت بدون ما تفتح شي.
    await see(find.text('مطعم'));
    await tester.tap(find.text('مطعم'));
    await tester.pumpAndSettle();
    await shot(tester, 'v7_poll_voted');
    expect(fake.responses['i7-poll-0000000'], 'vote');
    expect(fake.values['i7-poll-0000000'], {'o': 1});
    // المناسبة: «بحضر» من الاختصار فوق تدخل يومي.
    await tester.tap(find.textContaining('بانتظار ردّك ·').first);
    await tester.pumpAndSettle();
    await shot(tester, 'share_waiting');
    await tester.tap(find.text('بحضر').first);
    await tester.pumpAndSettle();
    data = ProviderScope.containerOf(ctx).read(appDataProvider);
    expect(fake.responses['i3-event-000000'], 'going');
    final ev = data.oneOffs.where((o) => o.title == 'غدا عند الوالدة');
    expect(ev.single.date, today.add(1));
    expect(ev.single.start, 13 * 60);
    expect(find.textContaining('بانتظار ردّك'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    // الطلب من بطاقته: «عليّ» ثم «أنجزته».
    expect(find.text('جيب الحليب'), findsOneWidget);
    await see(find.text('عليّ'));
    await tester.tap(find.text('عليّ'));
    await tester.pumpAndSettle();
    expect(fake.responses['i1-request-0000'], 'claim');
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('أنجزته'));
    await tester.pumpAndSettle();
    expect(fake.done, contains('i1-request-0000'));
    // المقاضي: بطاقتها تفتح القائمة، والكتابة و+ يضيفون بنفس الطريقة.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await see(find.text('المقاضي'));
    await tester.tap(find.text('المقاضي'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'رز بسمتي');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'حليب بارد');
    await tester.tap(find.byTooltip('أضف الغرض'));
    await tester.pumpAndSettle();
    expect(
      [
        for (final (k, p) in fake.added)
          if (k == SharedKind.shop) p['text'],
      ],
      ['رز بسمتي', 'حليب بارد'],
    );
    expect(find.text('رز بسمتي'), findsOneWidget);
    await shot(tester, 'share_shop');
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    // آخر تعليق على بطاقة المناسبة نفسها، ولمسة عليه تفتح الكل.
    await see(find.textContaining('بنجي الساعة 1'));
    await tester.tap(find.textContaining('بنجي الساعة 1'));
    await tester.pumpAndSettle();
    expect(find.text('التعليقات'), findsOneWidget);
    await shot(tester, 'v6_event_details');
    await tester.tap(find.byTooltip('سكّر'));
    await tester.pumpAndSettle();
    // تحدي سوا: انضم من البطاقة نفسها، ثم صفحته.
    await see(find.text('انضم'));
    await tester.tap(find.text('انضم'));
    await tester.pumpAndSettle();
    data = ProviderScope.containerOf(ctx).read(appDataProvider);
    final mine = challengesOf(data.meta).single;
    expect(mine.group, 'i4-chall-000000');
    expect(mine.mode, ChallengeMode.coop);
    expect(fake.responses['i4-chall-000000'], 'joined');
    await see(find.text('تحدي المشي'));
    await tester.tap(find.text('تحدي المشي'));
    await tester.pumpAndSettle();
    expect(find.text('تقدّمك'), findsOneWidget);
    expect(find.text('تقدّم المجموعة'), findsOneWidget);
    await shot(tester, 'share_challenge');
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    await see(find.text('تحدي الماء'));
    await tester.tap(find.text('تحدي الماء'));
    await tester.pumpAndSettle();
    expect(find.text('الترتيب حسب أيام تحقيق الهدف'), findsOneWidget);
    await shot(tester, 'share_results');
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    // «+» تحت: تصويت جديد.
    await tester.tap(find.text('أضف للمجموعة').last);
    await tester.pumpAndSettle();
    await shot(tester, 'share_actions');
    await tester.tap(find.text('تصويت عام'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'نطلب عشاء؟');
    await tester.enterText(find.byType(TextField).at(1), 'إي');
    await tester.enterText(find.byType(TextField).at(2), 'لا');
    await tester.pumpAndSettle();
    await shot(tester, 'share_poll_form');
    await tester.tap(find.text('متى يقفل؟'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مخصص'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تمّ').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('شارك التصويت'));
    await tester.pumpAndSettle();
    expect(fake.added.last.$1, SharedKind.poll);
    expect(fake.added.last.$2['o'], ['إي', 'لا']);
    // مخصص: بعد ساعتين ونص.
    final until = DateTime.parse(fake.added.last.$2['until'] as String);
    expect(until.difference(DateTime.now().toUtc()).inMinutes, closeTo(150, 1));
    // وجدول أدوار.
    await tester.tap(find.text('أضف للمجموعة').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('جدول أدوار'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'توصيل المدارس');
    await tester.pumpAndSettle();
    await shot(tester, 'share_rota_form');
    await tester.tap(find.text('شارك الجدول'));
    await tester.pumpAndSettle();
    expect(fake.added.last.$1, SharedKind.rota);
    expect(fake.added.last.$2['who'], ['me', 'w', 'k']);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('مشاركة: مجموعة جاهزة وتختار أقسامها', (tester) async {
    final fake = FakeGroups();
    await pumpApp(tester, groups: fake);
    await toTop(tester);
    await tester.tap(find.byTooltip('مشاركة'));
    await tester.pumpAndSettle();
    await shot(tester, 'share_start');
    await tester.tap(find.text('بيتنا'));
    await tester.pumpAndSettle();
    await shot(tester, 'share_setup');
    // ما يبون المقاضي هنا.
    await tester.tap(find.text('المقاضي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('أنشئها وادعُ'));
    await tester.pumpAndSettle();
    expect(fake.features['g2'], {
      GroupFeature.request,
      GroupFeature.event,
      GroupFeature.rota,
    });
    expect(find.text('ادعُ أحد'), findsOneWidget);
    await tester.tapAt(const Offset(200, 100));
    await tester.pumpAndSettle();
    // داخل المجموعة: فاضية، و«+» تحت فيه أقسامها بس.
    expect(find.textContaining('ما فيه شي للحين'), findsOneWidget);
    await tester.tap(find.text('أضف للمجموعة').last);
    await tester.pumpAndSettle();
    expect(find.text('طلب'), findsOneWidget);
    expect(find.text('قائمة'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('التواصل: أضف كذا شخص مرة وحدة مثل الواتساب', (tester) async {
    await pumpApp(
      tester,
      extra: [
        contactPickerProvider.overrideWithValue(
          () async => const [
            ('أم فهد', '+966500000001'),
            ('ناصر', '+966500000002'),
            ('تركي', null),
          ],
        ),
      ],
    );
    await tester.tap(find.text('حقيبتي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('التواصل'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الأشخاص'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('أضف أشخاص'));
    await tester.pumpAndSettle();
    expect(find.text('أم فهد'), findsWidgets);
    // العلاقة للكل: أصحاب، ثم «أمي» الوالدين.
    await tester.tap(find.text('العلاقة للكل'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('صديق').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ActionChip, 'صديق').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('أمي أو أبوي'));
    await tester.pumpAndSettle();
    await shot(tester, 'people_bulk');
    await tester.tap(find.textContaining('احفظ ('));
    await tester.pumpAndSettle();
    final ctx = tester.element(find.byType(MaterialApp).first);
    final people = ProviderScope.containerOf(ctx).read(appDataProvider).people;
    final mom = people.firstWhere((p) => p.name == 'أم فهد');
    expect(mom.relation, Relation.parent);
    expect(mom.phone, '+966500000001');
    expect(
      people.firstWhere((p) => p.name == 'تركي').relation,
      Relation.friend,
    );
  });

  testWidgets('مشاركة بدون حساب: تسجيل الدخول أول', (tester) async {
    await pumpApp(tester);
    await toTop(tester);
    await tester.tap(find.byTooltip('مشاركة'));
    await tester.pumpAndSettle();
    expect(find.text('سجّل دخول عشان تبدأ'), findsOneWidget);
    await shot(tester, 'share_signin');
  });

  testWidgets('مراجعة: روتيني كاملة والمكتبة', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('روتيني').last);
    await tester.pumpAndSettle();
    for (var k = 1; k <= 4; k++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -700));
      await tester.pumpAndSettle();
      await shot(tester, 'rv_routine$k');
    }
    await scrollTo(tester, 'أدويتي ومكمّلاتي');
    await tester.tap(find.text('أدويتي ومكمّلاتي'));
    await tester.pumpAndSettle();
    await shot(tester, 'rv_meds');
    await back(tester);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 6000));
    await tester.pumpAndSettle();
    await tester.tap(find.text('المكتبة'));
    await tester.pumpAndSettle();
    await shot(tester, 'rv_library');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -700));
    await tester.pumpAndSettle();
    await shot(tester, 'rv_library2');
  });

  testWidgets('مراجعة: قوائمي، البطاقات، والإضافة', (tester) async {
    await pumpApp(tester);
    await toTop(tester);
    await shot(tester, 'rv_day_head');
    await tester.tap(find.text('قوائمي'));
    await tester.pumpAndSettle();
    await shot(tester, 'rv_lists');
    await back(tester);
    // بطاقة الدوام وورقتها.
    await tester.tap(find.text('إجراء').first);
    await tester.pumpAndSettle();
    await shot(tester, 'rv_work_action');
    await closeSheet(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('صلاة الظهر').last);
    await tester.pumpAndSettle();
    await shot(tester, 'rv_prayer_sheet');
    await closeSheet(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('اقترح').first);
    await tester.pumpAndSettle();
    await shot(tester, 'rv_free_time');
    await closeSheet(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('إضافة'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -500));
    await tester.pumpAndSettle();
    await shot(tester, 'rv_add2');
  });

  testWidgets('الجولة 28: حقيبتي والتسوق بالأسعار', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('حقيبتي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('اختر أول قائمة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مقاضي البيت').last);
    await tester.pumpAndSettle();
    for (final (t, p) in [('حليب', '12'), ('رز', '45'), ('خبز', '')]) {
      await tester.enterText(find.byType(TextField).first, t);
      await tester.enterText(find.byType(TextField).at(1), p);
      await tester.tap(find.byTooltip('أضف'));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    await shot(tester, 'r28_shop_list');
    // وضع المتجر: نشطب ثم «تسوّقت» و«كم صرفت؟».
    await tester.tap(find.text('ابدأ التسوّق'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حليب'));
    await tester.pumpAndSettle();
    await shot(tester, 'r29_store');
    await tester.tap(find.text('تسوّقت').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '10');
    await tester.pumpAndSettle();
    await shot(tester, 'r28_checkout');
    expect(find.textContaining('أقل من المتوقع'), findsWidgets);
    await tester.tap(find.textContaining('سجّل').last);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    if (find.byType(BackButton).evaluate().isNotEmpty) {
      await tester.tap(find.byType(BackButton).last);
      await tester.pumpAndSettle();
    }
    await shot(tester, 'r28_bag');
    // «تسوّقت من كذا قائمة»: يختار القائمة أو جديدة.
    await tester.scrollUntilVisible(
      find.text('تسوّقت من كذا قائمة'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('تسوّقت من كذا قائمة'));
    await tester.pumpAndSettle();
    await shot(tester, 'r28_trip_picker');
  });

  testWidgets('الترتيب حسب الاستعمال: «صار شي» و«+»', (tester) async {
    final d = sample();
    await pumpApp(
      tester,
      data: d.copyWith(
        meta: {
          ...d.meta,
          'use.sudden': '{"guests":6,"call":4,"errand":2,"med":1}',
          'use.add': '{"تذكير قصير":5,"مذاكرة":4,"هواية":3}',
        },
      ),
    );
    await openSudden(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/usage_sudden.png'),
    );
    await closeSheet(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('إضافة'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/usage_add.png'),
    );
  });

  testWidgets('سحب البطاقة: يمين «تمّ»', (tester) async {
    await pumpApp(tester);
    final swipe = find
        .descendant(
          of: find.byWidgetPredicate((w) => w is SwipeCard && w.onDone != null),
          matching: find.byType(Dismissible),
        )
        .hitTestable();
    expect(swipe, findsWidgets);
    final card = swipe.first;
    final g = await tester.startGesture(tester.getCenter(card));
    await g.moveBy(const Offset(40, 0));
    await tester.pump();
    await g.moveBy(const Offset(110, 0));
    await tester.pump(const Duration(milliseconds: 300));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/swipe_done.png'),
    );
    await g.moveBy(const Offset(100, 0));
    await g.up();
    await tester.pumpAndSettle();
    expect(find.textContaining('تمّت ✓'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  });

  testWidgets('البحث: عادة وشخص وسجل', (tester) async {
    await pumpApp(tester);
    await toTop(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/search_header.png'),
    );
    await tester.tap(find.byTooltip('بحث').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'ماء');
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/search_results.png'),
    );
    await tester.enterText(find.byType(TextField).last, 'امي');
    await tester.pumpAndSettle();
    expect(find.text('أمي'), findsWidgets);
  });

  testWidgets('سطر «بكرة» بعد العشاء', (tester) async {
    final d = sample();
    await pumpApp(
      tester,
      data: d.copyWith(
        oneOffs: [
          ...d.oneOffs,
          const OneOff(
            id: 'wed1',
            kind: OneOffKind.event,
            title: 'زواج خالد',
            date: Day(2026, 11, 27),
            start: 21 * 60,
            duration: 180,
            note: 'قاعة الريم',
            icon: 'occ.wedding',
          ),
        ],
      ),
    );
    final line = find.text('بكرة: زواج خالد');
    await tester.scrollUntilVisible(
      line,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/tomorrow_line.png'),
    );
    await tester.tap(find.byTooltip('سكّر'));
    await tester.pumpAndSettle();
    expect(line, findsNothing);
  });

  testWidgets('صيغة الأنثى في يومي', (tester) async {
    final d = sample();
    await pumpApp(
      tester,
      data: d.copyWith(profile: d.profile!.copyWith(gender: 'female')),
    );
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/female_day.png'),
    );
    expect(find.textContaining('اشربي ماء'), findsWidgets);
  });

  testWidgets('صار شي: المزيد والبحث، و✕ يسكّر النافذة', (tester) async {
    await pumpApp(tester, data: withMeds());
    await tester.tap(find.text('صار شي').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('المزيد'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('المزيد'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('ناسك'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await shot(tester, 'sudden_more');
    await tester.enterText(find.byType(TextField).last, 'نادي');
    await tester.pumpAndSettle();
    expect(find.text('رياضة'), findsOneWidget);
    await shot(tester, 'sudden_search');
    await tester.tap(find.byTooltip('سكّر').last);
    await tester.pumpAndSettle();
    expect(find.text('وش صار؟'), findsNothing);
  });

  testWidgets('صار شي: طلعة مع الأصحاب', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('صار شي').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('طلعة').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'عشاء مع الشباب');
    await tester.pumpAndSettle();
    await shot(tester, 'sudden_outing');
  });

  testWidgets('مواعيدي: كل اللي مو روتين في تقويم', (tester) async {
    final base = sample();
    const d = Day(2026, 11, 26);
    await pumpApp(
      tester,
      data: base.copyWith(
        oneOffs: [
          ...base.oneOffs,
          OneOff(
            id: 'dent',
            kind: OneOffKind.event,
            title: 'موعد الأسنان',
            date: d.add(1),
            start: 10 * 60 + 30,
            duration: 45,
            note: 'مستشفى الحبيب',
          ),
          OneOff(
            id: 'wed',
            kind: OneOffKind.event,
            title: 'زواج ناصر',
            date: d.add(4),
            start: 21 * 60,
            duration: 180,
            icon: 'occ.wedding',
            note: 'قاعة الريم',
          ),
          OneOff(
            id: 'cin',
            kind: OneOffKind.event,
            title: 'طلعة سينما',
            date: d.add(1),
            start: 21 * 60,
            duration: 150,
            icon: 'movie',
          ),
          OneOff(
            id: 'rota',
            kind: OneOffKind.event,
            title: 'غسيل الصحون (دورك)',
            date: d.add(1),
            start: 21 * 60,
            duration: 20,
          ),
        ],
      ),
    );
    await toTop(tester);
    // «الشهر» داخل يومي.
    await tester.tap(find.text('الشهر'));
    await tester.pumpAndSettle();
    expect(find.text('زواج سعد'), findsWidgets);
    expect(find.text('موعد الأسنان'), findsWidgets);
    expect(find.textContaining('(دورك)'), findsNothing);
    await shot(tester, 'calendar');
    // يوم بكرة: موعدين.
    await tester.tap(find.text('27'));
    await tester.pumpAndSettle();
    expect(find.text('طلعة سينما'), findsWidgets);
    await shot(tester, 'calendar_day');
    // «+» في الشهر: «صار شي» و«أضف لهاليوم».
    await tester.tap(find.byTooltip('إضافة'));
    await tester.pumpAndSettle();
    expect(find.text('أضف لهاليوم'), findsOneWidget);
    await shot(tester, 'calendar_add');
    await closeSheet(tester);
    // لمسة على موعد ترجعك ليومه في «يومي» على مكانه.
    await tester.ensureVisible(find.text('موعد الأسنان').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('موعد الأسنان').last);
    await tester.pumpAndSettle();
    expect(find.text('الجاي'), findsNothing);
    final ctx = tester.element(find.byType(MaterialApp).first);
    expect(ProviderScope.containerOf(ctx).read(selectedDayProvider), d.add(1));
  });
  testWidgets('مشاركة: طلعة بتصويت، تأكيد، وتغيير موعد', (tester) async {
    final today = const Day(2026, 11, 26);
    Map<String, Object?> opt(Day d, int s) => {
      'date': d.key,
      'start': s,
      'dur': 150,
    };
    final fake = FakeGroups()
      ..snap = GroupsSnapshot(
        groups: [
          const Group(
            id: 'g1',
            kind: GroupKind.friends,
            name: 'الشباب',
            members: [
              Member(userId: 'me', name: 'عمر'),
              Member(userId: 'k', name: 'خالد', owner: true),
              Member(userId: 's', name: 'سعد'),
            ],
          ),
        ],
        items: [
          SharedItem(
            id: 'e1-event-000000',
            groupId: 'g1',
            kind: SharedKind.event,
            payload: {
              'text': 'سينما',
              'opts': [opt(today.add(1), 21 * 60), opt(today.add(2), 20 * 60)],
              'place': 'الرياض بارك',
            },
            by: 'k',
            at: DateTime(2026, 11, 26, 9),
          ),
        ],
        responses: const [
          SharedResponse(
            itemId: 'e1-event-000000',
            userId: 's',
            status: 'vote',
            value: {
              'o': [0, 1],
            },
          ),
        ],
      );
    await pumpApp(tester, groups: fake);
    await toTop(tester);
    await tester.tap(find.byTooltip('مشاركة'));
    await tester.pumpAndSettle();
    // «بانتظار ردّك» فوق المجموعات.
    expect(find.textContaining('بانتظار ردّك'), findsWidgets);
    await tester.tap(find.text('الشباب').first);
    await tester.pumpAndSettle();
    // المواعيد على البطاقة نفسها.
    expect(find.textContaining('ردّ 1 من '), findsOneWidget);
    expect(find.text('ما يناسبني أي موعد'), findsOneWidget);
    // أختار الموعد الأول، والإضافة التلقائية تبدأ مقفولة.
    await tester.dragUntilVisible(
      find.text('ما يناسبني أي موعد'),
      find.byType(Scrollable).last,
      const Offset(0, -150),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.check_box_outline_blank).first);
    await tester.pumpAndSettle();
    expect(fake.values['e1-event-000000'], {
      'o': [0],
    });
    await tester.tap(find.text('أضف الموعد لي إذا تأكّد أحد اختياراتي'));
    await tester.pumpAndSettle();
    expect(fake.values['e1-event-000000'], {
      'o': [0],
      'auto': true,
    });
    expect(find.textContaining('ينتظر خالد يأكّد'), findsOneWidget);
    await shot(tester, 'share_outing_vote');
    // خالد يأكّد الموعد الأول: ينضاف ليومي لحاله لأني اخترته.
    final ctx = tester.element(find.byType(Scaffold).last);
    final ctrl = ProviderScope.containerOf(ctx).read(groupsProvider.notifier);
    final p1 = fake.snap.items.single.payload;
    fake.patches['e1-event-000000'] = {
      ...p1,
      'conf': 0,
      ...opt(today.add(1), 21 * 60),
      'rev': 1,
    };
    await ctrl.refresh();
    await tester.pumpAndSettle();
    var data = ProviderScope.containerOf(ctx).read(appDataProvider);
    var ev = data.oneOffs.where((o) => o.title == 'سينما').toList();
    expect(ev.single.date, today.add(1));
    expect(ev.single.start, 21 * 60);
    expect(fake.responses['e1-event-000000'], 'going');
    await ctrl.refresh();
    await tester.pumpAndSettle();
    expect(find.textContaining('✓ بتحضر'), findsOneWidget);
    await shot(tester, 'share_outing_confirmed');
    // تغيّر الموعد: القديم ينشال من يومي، ويطلب موافقة جديدة.
    fake.patches['e1-event-000000'] = {
      ...fake.patches['e1-event-000000']!,
      ...opt(today.add(2), 22 * 60),
      'rev': 2,
      'prev': 'الجمعة 9:00 م',
    };
    await ctrl.refresh();
    await tester.pumpAndSettle();
    data = ProviderScope.containerOf(ctx).read(appDataProvider);
    expect(data.oneOffs.where((o) => o.title == 'سينما'), isEmpty);
    expect(find.textContaining('تغيّر الموعد'), findsWidgets);
    await tester.dragUntilVisible(
      find.text('بحضر الموعد الجديد'),
      find.byType(Scrollable).last,
      const Offset(0, -150),
    );
    await tester.pumpAndSettle();
    await shot(tester, 'share_outing_changed');
    await tester.tap(find.text('بحضر الموعد الجديد'));
    await tester.pumpAndSettle();
    data = ProviderScope.containerOf(ctx).read(appDataProvider);
    ev = data.oneOffs.where((o) => o.title == 'سينما').toList();
    expect(ev.single.date, today.add(2));
    expect(ev.single.start, 22 * 60);
    expect(fake.values['e1-event-000000'], {'rev': 2});
  });

  GroupsSnapshot oneGroup({
    List<SharedItem> items = const [],
    List<SharedResponse> responses = const [],
  }) => GroupsSnapshot(
    groups: const [
      Group(
        id: 'g1',
        kind: GroupKind.home,
        name: 'بيتنا',
        members: [
          Member(userId: 'me', name: 'عمر', owner: true),
          Member(userId: 'w', name: 'أم خالد'),
        ],
      ),
    ],
    items: items,
    responses: responses,
  );

  testWidgets('مشاركة: النشر بدون نت يطلع على طول، ويوصل مرة وحدة', (
    tester,
  ) async {
    final fake = FakeGroups()
      ..snap = oneGroup()
      ..failSends = true;
    await pumpApp(tester, groups: fake);
    await tester.tap(find.text('مشاركة').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('بيتنا').first);
    await tester.pumpAndSettle();
    final ctx = tester.element(find.byType(Scaffold).last);
    final container = ProviderScope.containerOf(ctx);
    final ctrl = container.read(groupsProvider.notifier);
    // انشر: البطاقة تطلع قبل أي رد من السيرفر.
    final id = (await ctrl.add('g1', SharedKind.poll, {
      'q': 'وين نتعشى؟',
      'o': ['البيت', 'مطعم'],
    }))!;
    await tester.pump();
    expect(find.text('وين نتعشى؟'), findsOneWidget);
    // ما فيه نت: علامة ! وزر «إعادة المحاولة»، والطابور محفوظ في الجهاز.
    await tester.pumpAndSettle();
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(container.read(groupsProvider).sending[id], SendState.failed);
    expect(container.read(appDataProvider).meta[groupOutboxKey], contains(id));
    expect(fake.added, isEmpty);
    // رجع النت: لمسة وحدة توصلها.
    fake.failSends = false;
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();
    expect(fake.added.length, 1);
    expect(container.read(groupsProvider).sending, isEmpty);
    expect(container.read(appDataProvider).meta[groupOutboxKey], isNull);
    expect(find.text('وين نتعشى؟'), findsOneWidget);
    final t = ctrl.timings[id]!;
    expect(t.uiMs, isNotNull);
    expect(t.serverMs, isNotNull);
    // الرد ضاع والجهاز أعاد نفس الطلب: السيرفر ما يكررها.
    expect(
      await fake.putItems('g1', SharedKind.poll, [(id, const {})]),
      isEmpty,
    );
    expect(fake.added.length, 1);
    // ما فيه تصويت تلقائي للي نشر.
    expect(fake.responses[id], isNull);
    await tester.pump(const Duration(minutes: 6));
  });

  testWidgets('مشاركة: الطابور يكمل بعد ما ينقفل التطبيق ويرجع', (
    tester,
  ) async {
    final fake = FakeGroups()..snap = oneGroup();
    const pending =
        '[{"op":"add","i":"0b7c8a52-3a49-4d0e-9a51-6a1f3c2d4e5f",'
        '"at":"2026-11-26T07:00:00Z","g":"g1","k":"request",'
        '"p":{"text":"جيب خبز"},"f":true,"t":1}]';
    final d = sample();
    await pumpApp(
      tester,
      groups: fake,
      data: d.copyWith(meta: {...d.meta, groupOutboxKey: pending}),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).first),
    );
    await container.read(groupsProvider.notifier).refresh();
    container.read(groupsProvider.notifier).resume();
    await tester.pumpAndSettle();
    expect(fake.added.length, 1);
    expect(fake.added.single.$2['text'], 'جيب خبز');
    expect(container.read(appDataProvider).meta[groupOutboxKey], isNull);
    // فتح ثاني: ما ينرسل مرة ثانية.
    container.read(groupsProvider.notifier).resume();
    await container.read(groupsProvider.notifier).refresh();
    await tester.pumpAndSettle();
    expect(fake.added.length, 1);
  });

  testWidgets('جدول الأدوار المكرر: دورك مرة وحدة في يومي وبكرة', (
    tester,
  ) async {
    const today = Day(2026, 11, 26);
    SharedItem rota(String id, int min) => SharedItem(
      id: id,
      groupId: 'g1',
      kind: SharedKind.rota,
      payload: {
        'title': 'توصيل',
        'days': const [1, 2, 3, 4, 5, 6, 7],
        'start': 6 * 60 + 45,
        'dur': 30,
        'who': const ['me'],
        'from': today.key,
      },
      by: 'me',
      at: DateTime(2026, 11, 26, 6, min),
    );
    final fake = FakeGroups()
      ..snap = oneGroup(
        items: [
          rota('r1-rota-000000', 6),
          rota('r2-rota-000000', 6),
          rota('r3-rota-000000', 7),
        ],
      );
    await pumpApp(tester, groups: fake);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).first),
    );
    final ctrl = container.read(groupsProvider.notifier);
    await ctrl.refresh();
    await ctrl.settled();
    // تحديثين ورا بعض (مثل الإشعار الفوري): ما يتكرر.
    await ctrl.refresh();
    await ctrl.refresh();
    await ctrl.settled();
    await tester.pumpAndSettle();
    final mine = container
        .read(appDataProvider)
        .oneOffs
        .where((o) => o.title == 'توصيل (دورك)')
        .toList();
    expect(mine.length, 7);
    expect({for (final o in mine) o.date}.length, 7);
    // سطر «بكرة» مرة وحدة.
    final plan = container.read(dayPlanProvider(today));
    expect(plan.lines.where((l) => l.title == 'بكرة: توصيل (دورك)').length, 1);
    expect(rotaDuplicates(fake.snap.items).keys.toSet(), {
      'r2-rota-000000',
      'r3-rota-000000',
    });
  });

  testWidgets('جوال صغير وخط كبير وكيبورد: التصويت والجدول', (tester) async {
    final fake = FakeGroups()
      ..snap = oneGroup()
      ..features['g1'] = GroupFeature.values.toSet();
    await pumpApp(tester, groups: fake, textScale: 1.3);
    // آيفون SE: 320×568.
    tester.view.physicalSize = const Size(320, 568) * 2;
    tester.view.devicePixelRatio = 2;
    await tester.pumpAndSettle();
    await tester.tap(find.text('مشاركة').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('بيتنا').first);
    await tester.pumpAndSettle();
    for (final (pick, save, last) in [
      ('تصويت عام', 'شارك التصويت', 'كل واحد يشوف مين صوّت'),
      ('جدول أدوار', 'شارك الجدول', 'الدور يمشي بالترتيب'),
    ]) {
      await tester.tap(find.text('أضف للمجموعة').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(pick).last);
      await tester.pumpAndSettle();
      await tester.showKeyboard(find.byType(TextField).first);
      // الكيبورد ياخذ نص الشاشة تقريبًا.
      tester.view.viewInsets = const FakeViewPadding(bottom: 260 * 2);
      await tester.pumpAndSettle();
      // الزر يكتب الناقص («اكتب السؤال») لين تعبّي، فنقيس الشريط نفسه.
      expect(save, isNotEmpty);
      final bar = tester.getRect(find.byType(SaveBar).last);
      expect(bar.bottom, lessThanOrEqualTo(568 - 260 + 1));
      expect(bar.top, greaterThan(0));
      // آخر حقل يوصله التمرير وما يغطيه زر الحفظ.
      await tester.scrollUntilVisible(
        find.textContaining(last),
        120,
        scrollable: find
            .descendant(
              of: find.byType(ListView).last,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      final r = tester.getRect(find.textContaining(last));
      expect(r.bottom, lessThanOrEqualTo(bar.top));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton).last);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('«عليّ» من شخصين بنفس اللحظة: الأسبق عند السيرفر', (
    tester,
  ) async {
    final req = SharedItem(
      id: 'q1-request-0000',
      groupId: 'g1',
      kind: SharedKind.request,
      payload: const {'text': 'جيب الحليب'},
      by: 'w',
      at: DateTime(2026, 11, 26, 9),
    );
    final fake = FakeGroups()
      ..snap = oneGroup(
        items: [req],
        responses: [
          SharedResponse(
            itemId: req.id,
            userId: 'w',
            status: 'claim',
            at: DateTime.utc(2026, 11, 26, 7, 0, 0, 120),
          ),
        ],
      );
    await pumpApp(tester, groups: fake);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).first),
    );
    final ctrl = container.read(groupsProvider.notifier);
    await ctrl.refresh();
    final other = await ctrl.claim(req);
    await tester.pumpAndSettle();
    expect(other, 'أم خالد');
    expect(ctrl.claimerOf(req), 'w');
    expect(fake.responses[req.id], 'left');
  });

  /// مجموعة فيها كل شي: طلبات، قائمتين، وتحديات. الأسماء أمثلة.
  FakeGroups v5Groups() {
    const today = Day(2026, 11, 26);
    SharedItem it(
      String id,
      SharedKind k,
      Map<String, Object?> p, {
      String by = 'n',
      int h = 8,
      String? doneBy,
    }) => SharedItem(
      id: '$id-0000000000',
      groupId: 'g1',
      kind: k,
      payload: p,
      by: by,
      at: DateTime(2026, 11, 26, h),
      doneBy: doneBy,
      doneAt: doneBy == null ? null : DateTime(2026, 11, 26, 9),
    );
    const l = 'tbl-0000000000';
    return FakeGroups()
      ..snap = GroupsSnapshot(
        groups: [
          Group(
            id: 'g1',
            kind: GroupKind.home,
            name: 'بيتنا',
            features: GroupFeature.values.toSet(),
            members: const [
              Member(userId: 'me', name: 'عمر', owner: true),
              Member(userId: 'n', name: 'نورة'),
              Member(userId: 'k', name: 'خالد'),
              Member(userId: 's', name: 'سارة'),
            ],
          ),
        ],
        items: [
          it('r1', SharedKind.request, {
            'text': 'ودّ سارة النادي',
            'to': 'me',
            'date': today.key,
            'before': 17 * 60,
          }),
          it('r2', SharedKind.request, {'text': 'جيب الحليب'}, h: 9),
          it('r3', SharedKind.request, {'text': 'مرّ الصيدلية'}, by: 'k'),
          it('r4', SharedKind.request, {'text': 'اشحن الكهرباء'}, by: 'me'),
          it('r5', SharedKind.request, {'text': 'ارمِ الزبالة'}, doneBy: 'k'),
          for (final (n, t) in ['حليب', 'خبز', 'بيض', 'لحم', 'طماطم'].indexed)
            it('s$n', SharedKind.shop, {'text': t}, h: 7),
          it('sd', SharedKind.shop, {'text': 'رز'}, h: 7, doneBy: 'n'),
          it('tbl', SharedKind.shop, {
            'text': 'أغراض الرحلة',
            'list': 'own',
            'view': 'priced',
          }, h: 6),
          it('t1', SharedKind.shop, {
            'text': 'فحم',
            'l': l,
            'q': 2,
            'p': 18,
          }, h: 6),
          it('t2', SharedKind.shop, {
            'text': 'لحم مفروم',
            'l': l,
            'q': 2,
            'p': 43,
          }, h: 6),
          it('t3', SharedKind.shop, {'text': 'مناديل', 'l': l}, h: 6),
          it('t4', SharedKind.shop, {
            'text': 'ماء',
            'l': l,
            'q': 3,
            'p': 12.5,
          }, h: 6),
          it('c1', SharedKind.challenge, {
            'src': 'habit:walk',
            'title': 'المشي',
            'icon': 'walk',
            'n': 30,
            'u': 'minutes',
            'd': 7,
            'g': 7,
            'start': today.key,
            'mode': 'coop',
          }, h: 5),
          it('c2', SharedKind.challenge, {
            'src': 'habit:read',
            'title': 'القراءة',
            'icon': 'book',
            'n': 10,
            'u': 'pages',
            'd': 7,
            'g': 7,
            'start': today.key,
            'mode': 'compete',
          }, h: 4),
        ],
        responses: const [
          SharedResponse(
            itemId: 'c1-0000000000',
            userId: 'n',
            status: 'joined',
            value: {'met': 1, 'today': true, 'd': 'mffffff'},
          ),
          SharedResponse(
            itemId: 'c1-0000000000',
            userId: 'k',
            status: 'joined',
            value: {'met': 0, 'd': 'tffffff'},
          ),
          SharedResponse(
            itemId: 'c2-0000000000',
            userId: 's',
            status: 'joined',
            value: {'met': 1, 'today': true, 'd': 'mffffff'},
          ),
        ],
      );
  }

  Future<ProviderContainer> openV5(
    WidgetTester tester,
    FakeGroups fake, {
    double textScale = 1,
    bool small = false,
    Brightness brightness = Brightness.light,
  }) async {
    await pumpApp(
      tester,
      groups: fake,
      textScale: textScale,
      brightness: brightness,
    );
    if (small) {
      tester.view.physicalSize = const Size(320, 568) * 2;
      tester.view.devicePixelRatio = 2;
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('مشاركة').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('بيتنا').first);
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).last),
    );
  }

  Future<void> calm(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  }

  /// يمرّر لين العنصر ينضغط (الشريط الثابت تحت ما يغطيه).
  Future<void> reach(WidgetTester tester, Finder f, {double by = 150}) async {
    if (f.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        f,
        by,
        scrollable: find
            .descendant(
              of: find.byType(ListView).last,
              matching: find.byType(Scrollable),
            )
            .first,
      );
    }
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
  }

  testWidgets('v5: الطلبات من المجموعة لصفحتها ليومي', (tester) async {
    final fake = v5Groups();
    final c = await openV5(tester, fake);
    expect(find.text('الطلبات المفتوحة · 4'), findsOneWidget);
    await shot(tester, 'v5_group');
    // الموجّه لي من الاختصار فوق.
    await tester.tap(find.text('بانتظار ردّك · 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('عليّ').first);
    await tester.pumpAndSettle();
    expect(fake.responses['r1-0000000000'], 'claim');
    // له موعد اليوم: دخل يومي قبلها بنص ساعة.
    await calm(tester);
    final one = c
        .read(appDataProvider)
        .oneOffs
        .where((o) => o.title == 'ودّ سارة النادي');
    expect(one.length, 1);
    await tester.tap(find.textContaining('الطلبات المفتوحة'));
    await tester.pumpAndSettle();
    await shot(tester, 'v5_requests');
    await tester.tap(find.textContaining('عليّ (1)'));
    await tester.pumpAndSettle();
    expect(find.text('أرجعه للمجموعة'), findsOneWidget);
    await tester.tap(find.text('أنجزته'));
    await tester.pumpAndSettle();
    expect(fake.done, contains('r1-0000000000'));
    await calm(tester);
    // طلب جديد: «وش المطلوب؟» أول، ثم لمين.
    await tester.tap(find.text('طلب جديد'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'جيب خبز');
    await tester.tap(find.text('لمين؟'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('نورة').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('متى؟'));
    await tester.pumpAndSettle();
    await shot(tester, 'v7_request_when');
    await tester.tap(find.text('اليوم').last);
    await tester.pumpAndSettle();
    expect(find.text('قبل الساعة'), findsOneWidget);
    await shot(tester, 'v5_request_form');
    await tester.tap(find.text('انشر الطلب'));
    await tester.pumpAndSettle();
    expect(fake.added.last.$2, {
      'text': 'جيب خبز',
      'to': 'n',
      'date': const Day(2026, 11, 26).key,
    });
    // رجع للمجموعة والطلب ببطاقته.
    expect(find.text('جيب خبز'), findsOneWidget);
    await shot(tester, 'v5_request_done');
    await calm(tester);
  });

  testWidgets('v5: قائمة سريعة وجدول أسعار ومسودة وإنهاء', (tester) async {
    final fake = v5Groups();
    await openV5(tester, fake);
    await reach(tester, find.text('المقاضي'));
    expect(find.text('5 باقية من 6'), findsOneWidget);
    // التأشير والإضافة من البطاقة نفسها.
    await tester.ensureVisible(find.text('حليب').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('حليب').first);
    await tester.pumpAndSettle();
    expect(find.text('4 باقية من 6'), findsOneWidget);
    await shot(tester, 'v7_list_card');
    await tester.tap(find.text('تراجع'));
    await tester.pumpAndSettle();
    expect(find.text('5 باقية من 6'), findsOneWidget);
    await calm(tester);
    await reach(tester, find.text('أغراض الرحلة'));
    expect(find.textContaining('159.5 ر.س · غرض بلا سعر'), findsOneWidget);
    await shot(tester, 'v5_group_lists');
    await tester.tap(find.text('أغراض الرحلة'));
    await tester.pumpAndSettle();
    await shot(tester, 'v5_list_priced');
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    await reach(tester, find.text('المقاضي'), by: -150);
    await tester.tap(find.text('المقاضي'));
    await tester.pumpAndSettle();
    await shot(tester, 'v5_list_quick');
    // تأشير ثم تراجع.
    await tester.tap(find.text('حليب').first);
    await tester.pumpAndSettle();
    await shot(tester, 'v5_list_ticked');
    await calm(tester);
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    // قائمة جديدة: مسودة لين تنشرها.
    await tester.tap(find.text('أضف للمجموعة'));
    await tester.pumpAndSettle();
    await shot(tester, 'v5_add_sheet');
    await tester.tap(find.text('قائمة'));
    await tester.pumpAndSettle();
    await shot(tester, 'v5_new_list_sheet');
    await tester.tap(find.text('جدول أسعار'));
    await tester.pumpAndSettle();
    final before = fake.added.length;
    await tester.enterText(find.byType(TextField).at(1), 'تمر');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(fake.added.length, before);
    await shot(tester, 'v5_new_list');
    await tester.tap(find.textContaining('انشر القائمة ('));
    await tester.pumpAndSettle();
    expect(fake.added.length, before + 2);
    await calm(tester);
    // «حقيبتي»: قوائمي لحالها، وقوائم المجموعات بشارتها.
    await tester.tap(find.text('حقيبتي'));
    await tester.pumpAndSettle();
    await reach(tester, find.textContaining('أغراض الرحلة  بيتنا'));
    await shot(tester, 'v5_bag');
    await tester.pump(const Duration(minutes: 6));
  });

  testWidgets('v9: كل تحدي يتسجّل من صفحته، كامل أو أقل', (tester) async {
    const today = Day(2026, 11, 26);
    await pumpApp(tester);
    final c = ProviderScope.containerOf(
      tester.element(find.byType(CustomScrollView)),
    );
    final data = c.read(appDataProvider);
    final srcs = [
      for (final s in challengeSources(data, today)) s,
      if (!challengeSources(data, today).any((s) => s.id == 'fast')) fastSource,
    ];
    expect(srcs.length, greaterThan(5));
    for (final s in srcs) {
      final prayer = s.id == 'prayer';
      final ch = Challenge(
        id: 'x-${s.id}',
        src: s.id,
        title: s.title,
        icon: s.icon,
        metric: s.unit == null ? ChallengeMetric.days : ChallengeMetric.amount,
        target: prayer ? 1 : (s.unit == null ? null : s.targets.last),
        unit: s.unit,
        days: 7,
        goal: 7,
        start: today.add(-3),
      );
      await c
          .read(appDataProvider.notifier)
          .setMeta(challengesKey, encodeChallenges([ch]));
      await tester.pumpAndSettle();
      final nav = Navigator.of(tester.element(find.byType(CustomScrollView)));
      unawaited(
        nav.push<void>(
          MaterialPageRoute(builder: (_) => ChallengeDetailPage(id: ch.id)),
        ),
      );
      await tester.pumpAndSettle();
      ChallengeProgress now() => c.read(challengeProgressProvider).single;
      final day = loggableDay(ch, today)!;
      DayMark mark() => now().marks[day.difference(ch.start)];
      // أقل من المطلوب أول: يتسجّل واليوم ما يكمل.
      if (!prayer &&
          s.id != 'water' &&
          !s.id.startsWith('quit:') &&
          lessLabelOf(ch) != null) {
        if (s.id == 'fast') await shot(tester, 'v9_fast_challenge');
        await tester.tap(find.text('أقل من المطلوب'));
        await tester.pumpAndSettle();
        if (s.id == 'fast') await shot(tester, 'v9_fast_less');
        await tester.tap(find.text('سجّل').last);
        await tester.pumpAndSettle();
        expect(mark(), isNot(DayMark.met), reason: s.id);
        final v = now().amounts[day.difference(ch.start)];
        expect(v, greaterThan(0), reason: s.id);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      }
      if (prayer) {
        await c.read(appDataProvider.notifier).undo(today, 'prayer:fajr');
        await tester.pumpAndSettle();
        await tester.tap(find.text('سجّل صلواتك'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('الفجر').last);
        await tester.pumpAndSettle();
        await shot(tester, 'v9_prayers');
        await tester.tap(find.text('تمّ').last);
      } else if (mark() != DayMark.met) {
        final yes = s.id.startsWith('quit:') ? 'يوم نظيف' : 'نفّذته';
        expect(find.text(yes), findsWidgets, reason: '${s.id} ${now().marks}');
        await tester.tap(
          find.text(s.id.startsWith('quit:') ? 'يوم نظيف' : 'نفّذته'),
        );
      }
      await tester.pumpAndSettle();
      expect(mark(), DayMark.met, reason: s.id);
      expect(now().latestMet, isTrue, reason: s.id);
      if (s.id == 'habit:walk') await shot(tester, 'v9_walk_done');
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      // يوم فات: لمسة عليه ونفس الزرين.
      if (!prayer && !s.id.startsWith('quit:')) {
        await tester.ensureVisible(find.text('1').last);
        await tester.tap(find.text('1').last);
        await tester.pumpAndSettle();
        final full = find.text('نفّذته');
        if (full.evaluate().isNotEmpty) {
          await tester.tap(full.last);
          await tester.pumpAndSettle();
        } else {
          expect(find.byType(DayLogActions).evaluate().length, greaterThan(1));
          Navigator.of(tester.element(find.byType(DayLogActions).last)).pop();
          await tester.pumpAndSettle();
        }
        expect(now().marks.first, DayMark.met, reason: s.id);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      }
      nav.pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('v9: تحدي الصيام من المجموعة يتسجّل بدون صفحة خطأ', (
    tester,
  ) async {
    const today = Day(2026, 11, 26);
    final fake = v5Groups();
    fake.snap = GroupsSnapshot(
      groups: fake.snap.groups,
      items: [
        for (final (id, src, title, u, n) in const [
          ('f1', 'fast', 'الصيام المتقطع', null, null),
          ('z1', 'sleep', 'النوم', 'hours', 7),
        ])
          SharedItem(
            id: '$id-0000000000',
            groupId: 'g1',
            kind: SharedKind.challenge,
            payload: {
              'src': src,
              'title': title,
              'icon': 'period',
              'days': 7,
              'goal': 7,
              'u': ?u,
              'n': ?n,
              'm': u == null ? 'days' : 'amount',
              'start': today.add(-2).key,
              'mode': 'coop',
            },
            by: 'me',
            at: DateTime(2026, 11, 26, 8),
          ),
      ],
    );
    final c = await openV5(tester, fake);
    for (var k = 0; k < 2; k++) {
      await tester.ensureVisible(find.text('انضم').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('انضم').first);
      await tester.pumpAndSettle();
    }
    for (final t in ['الصيام المتقطع', 'النوم']) {
      await tester.ensureVisible(find.text('سجّل').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('سجّل').first);
      await tester.pumpAndSettle();
      expect(find.text('Page Not Found'), findsNothing);
      if (t != 'النوم') await shot(tester, 'v9_group_log');
      await tester.tap(find.text('نفّذته'));
      await tester.pumpAndSettle();
      await calm(tester);
    }
    expect(
      c.read(challengeProgressProvider).map((p) => p.latestMet),
      everyElement(isTrue),
    );
    expect(fake.values['f1-0000000000']?['today'], true);
    expect(fake.values['z1-0000000000']?['today'], true);
    await tester.tap(find.text('تحدي الصيام المتقطع').first);
    await tester.pumpAndSettle();
    await shot(tester, 'v9_group_challenge');
    expect(find.text('كان أقل؟ عدّله'), findsOneWidget);
  });

  testWidgets('v9: الإحصائيات صحيحة، والمحلّل يطبّق اقتراحه ويتراجع', (
    tester,
  ) async {
    const today = Day(2026, 11, 26);
    CloudController.available = true;
    addTearDown(() => CloudController.available = false);
    final base = sample();
    await pumpApp(
      tester,
      data: base.copyWith(
        oneOffs: [
          ...base.oneOffs,
          const OneOff(
            id: 'secret',
            kind: OneOffKind.task,
            title: 'موعد سرّي',
            date: Day(2026, 11, 25),
            start: 1000,
            duration: 20,
          ),
        ],
        meta: {
          ...base.meta,
          for (var k = 1; k <= 12; k++)
            'sleep.n.${today.add(-k).key}': jsonEncode({
              's': '${today.add(-k).key}T23:00:00.000',
              'e': '${today.add(1 - k).key}T0${k.isEven ? 5 : 7}:00:00.000',
            }),
          analystLastKey: jsonEncode({
            'at': DateTime.now().toIso8601String(),
            'used': 1,
            'limit': 3,
            'percent': 72,
            'prev_percent': 65,
            'result': {
              'headline': 'أسبوعك أثبت من اللي قبله، والمساء يحتاج ترتيب.',
              'observations': [
                {
                  'title': 'أذكار الصباح ثابتة',
                  'detail': 'سويتها 6 من 7 أيام، مثل الأسبوع اللي قبله.',
                  'tone': 'good',
                },
                {
                  'title': 'المشي يروح مع آخر اليوم',
                  'detail': 'مشيت 2 من 6، وأغلب اللي فات بعد 5 م.',
                  'tone': 'watch',
                },
                {
                  'title': 'نومك 7 ساعات',
                  'detail': 'زاد نص ساعة عن الأسبوع اللي قبله.',
                  'tone': 'good',
                },
              ],
              'suggestion': {
                'title': 'قدّم المشي',
                'detail': 'العصر تلتزم فيه أكثر من الليل.',
                'target': 'المشي',
                'action': 'move_earlier',
                'time': '',
                'minutes': 0,
              },
            },
          }),
        },
      ),
      groups: v5Groups(),
      extra: [cloudProvider.overrideWith(_SignedInCloud.new)],
    );
    final c = ProviderScope.containerOf(
      tester.element(find.byType(CustomScrollView)),
    );
    final engine = c.read(engineProvider);
    final now = c.read(nowMinuteProvider);

    // الدائرة: اللي ما جا وقته اليوم ما ينقص منها.
    final plan = engine.day(today);
    final later = plan.items.where(
      (i) => i.inDenominator && !i.isDoneLike && i.end > now,
    );
    expect(later, isNotEmpty);
    expect(
      progressSoFar(plan, today, now).total,
      dayProgress(plan).total - later.length,
    );
    // تقرير الشهر = جمع أيامه، وحسب النوع = نفس المجموع.
    final m = engine.monthReport(2026, 11, now: now);
    expect(m.days.values.fold(0, (a, p) => a + p.total), m.total.total);
    expect(m.byGroup.values.fold(0, (a, p) => a + p.total), m.total.total);
    expect(m.byGroup.values.fold(0, (a, p) => a + p.done), m.total.done);

    // الملخص اللي يروح للمحلّل: بدون أسماء ناس ولا مهام مكتوبة.
    final data = c.read(appDataProvider);
    final sum = analystSummary(data, engine, today, now: now);
    final text = jsonEncode(sum);
    for (final x in ['خالد', 'أمي', 'سلمى', 'سعد', 'سرّي', 'عمر']) {
      expect(text.contains(x), isFalse, reason: x);
    }
    expect(analystReady(sum), isTrue);
    var done = 0, total = 0;
    for (var d = today.add(-6); !d.isAfter(today); d = d.next) {
      for (final i in engine.day(d).items) {
        if (i.category == 'contacts' || !countsSoFar(i, d, today, now)) {
          continue;
        }
        total++;
        if (i.isDoneLike) done++;
      }
    }
    expect((sum['commitment']! as Map)['planned'], total);
    expect((sum['commitment']! as Map)['done'], done);
    final logs = (sum['logs']! as List).cast<Map<String, Object?>>();
    final sleep = logs.firstWhere((l) => l['name'] == 'النوم');
    expect(
      num.parse(sleep['avg_per_day']! as String),
      inInclusiveRange(360, 480),
    );
    for (final l in logs.where((l) => l['unit'] == 'صفحة')) {
      // كم صفحة باليوم، مو رقم الصفحة اللي وصلها.
      expect(num.parse(l['avg_per_day']! as String), lessThan(40));
    }

    await tester.tap(find.text('تقدّمي'));
    await tester.pumpAndSettle();
    await shot(tester, 'v9_stats');
    await tester.ensureVisible(find.text('المحلّل'));
    await tester.pumpAndSettle();
    await shot(tester, 'v9_analyst');
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -260));
    await tester.pumpAndSettle();
    final before = [...data.rules];
    final walk = analystChange(
      engine,
      today,
      now,
      AnalystResult.decode(data.meta[analystLastKey])!.suggestion!,
    )!;
    expect(walk.start, lessThan(walk.item.start));
    await tester.tap(find.text(walk.label));
    await tester.pumpAndSettle();
    expect(
      c.read(engineProvider).day(walk.day).byKey(walk.item.key)!.start,
      walk.start,
    );
    expect(find.textContaining('طبّقته'), findsOneWidget);
    await shot(tester, 'v9_analyst_applied');
    await tester.tap(find.text('تراجع'));
    await tester.pumpAndSettle();
    expect(c.read(appDataProvider).rules.toSet(), before.toSet());
    expect(find.text(walk.label), findsOneWidget);
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -500));
    await tester.pumpAndSettle();
    await shot(tester, 'v9_week_summary');
    await tester.tap(find.textContaining('تفاصيل الأسبوع'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -500));
    await tester.pumpAndSettle();
    await shot(tester, 'v9_week_details');
    await tester.drag(find.byType(Scrollable).last, const Offset(0, 5000));
    await tester.pumpAndSettle();
    await tester.tap(find.text('شهر'));
    await tester.pumpAndSettle();
    await shot(tester, 'v9_month');
    await tester.tap(find.text('سنة'));
    await tester.pumpAndSettle();
    await shot(tester, 'v9_year');
  });

  testWidgets('v9: رتّبها تلقائيًا، والموعدين الثابتين يبقون', (tester) async {
    const today = Day(2026, 11, 26);
    final d = sample();
    OneOff o(String id, OneOffKind k, String t, int s, int m) =>
        OneOff(id: id, kind: k, title: t, date: today, start: s, duration: m);
    await pumpApp(
      tester,
      data: d.copyWith(
        oneOffs: [
          o('w', OneOffKind.event, 'عرس', 20 * 60, 120),
          o('m', OneOffKind.event, 'موعد', 20 * 60, 60),
          o('t', OneOffKind.task, 'ترتيب المكتب', 15 * 60 + 15, 40),
        ],
      ),
    );
    final c = ProviderScope.containerOf(
      tester.element(find.byType(CustomScrollView)),
    );
    final before = c.read(dayPlanProvider(today)).conflicts.length;
    expect(before, greaterThan(1));
    await tester.scrollUntilVisible(
      find.text('رتّبها'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('رتّبها'));
    await tester.pumpAndSettle();
    await shot(tester, 'v9_conflicts');
    await tester.tap(find.text('رتّبها تلقائيًا'));
    await tester.pumpAndSettle();
    await shot(tester, 'v9_conflicts_done');
    final left = c.read(dayPlanProvider(today)).conflicts;
    expect(left.length, 1);
    expect({left.single.a.title, left.single.b.title}, {'عرس', 'موعد'});
    await tester.tap(find.text('تراجع'));
    await tester.pumpAndSettle();
    expect(c.read(dayPlanProvider(today)).conflicts.length, before);
  });

  testWidgets('v5: التحدي والعادة يتسجّلون مرة وحدة', (tester) async {
    final fake = v5Groups();
    final c = await openV5(tester, fake);
    await reach(tester, find.text('تحدي المشي'));
    // الأقدم فوق: القراءة أول، والمشي بعدها.
    await tester.ensureVisible(find.text('انضم').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('انضم').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('سجّل'));
    await tester.pumpAndSettle();
    await shot(tester, 'v5_challenge_card');
    await tester.tap(find.text('سجّل'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('10'));
    await tester.pumpAndSettle();
    await shot(tester, 'v5_log_sheet');
    await tester.tap(find.text('سجّل').last);
    await tester.pumpAndSettle();
    expect(find.text('10 من 30 دقيقة اليوم'), findsOneWidget);
    await shot(tester, 'v5_logged');
    await calm(tester);
    // الثانية تزيد على نفس السجل، وما تنشئ جلسة ثانية.
    await tester.tap(find.text('سجّل'));
    await tester.pumpAndSettle();
    expect(find.text('مسجّل لك 10 دقايق اليوم'), findsOneWidget);
    await tester.tap(find.text('سجّل').last);
    await tester.pumpAndSettle();
    final today = c.read(todayProvider);
    expect(
      amountOnDay(
        c.read(appDataProvider),
        'habit:walk',
        ChallengeUnit.minutes,
        today,
      ),
      30,
    );
    expect(fake.values['c1-0000000000']?['today'], true);
    await calm(tester);
    await tester.ensureVisible(find.text('تحدي المشي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تحدي المشي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('كفو').first);
    await tester.pumpAndSettle();
    expect(find.text('وصلت'), findsOneWidget);
    await shot(tester, 'v5_challenge_page');
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    // تحدي جديد: الشغّال ما يتكرر.
    await tester.tap(find.text('أضف للمجموعة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تحدي'));
    await tester.pumpAndSettle();
    expect(find.text('شغّال في المجموعة'), findsNWidgets(2));
    await shot(tester, 'v5_new_challenge');
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    // «عاداتي»: المشي تمّ اليوم من نفس السجل.
    await tester.tap(find.text('تقدّمي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('عاداتي'));
    await tester.pumpAndSettle();
    expect(find.text('تمّت · 30 دقيقة'), findsOneWidget);
    await shot(tester, 'v5_habits_today');
    // تصحيح: الرقم بدل المسجّل، مو زيادة عليه.
    num? walk(Day d) => amountOnDay(
      c.read(appDataProvider),
      'habit:walk',
      ChallengeUnit.minutes,
      d,
    );
    await reach(tester, find.text('عدّل').first);
    final row = find.ancestor(
      of: find.text('تمّت · 30 دقيقة'),
      matching: find.byType(Row),
    );
    await tester.tap(
      find.descendant(of: row.first, matching: find.text('عدّل')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('20'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('احفظ'));
    await tester.pumpAndSettle();
    expect(walk(today), 20);
    expect(find.text('تمّت · 20 دقيقة'), findsOneWidget);
    await calm(tester);
    await tester.tap(find.text('الأسبوع'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('المشي').first);
    await tester.pumpAndSettle();
    await shot(tester, 'v5_habits_week');
    // يوم مكتمل: يفتح سجله.
    Finder cell(String w) => find.bySemanticsLabel(RegExp('^$w: '));
    final sem = tester.ensureSemantics();
    await tester.tap(cell('اليوم').at(1));
    await tester.pumpAndSettle();
    expect(find.text('المشي · تمّت · 20 دقيقة'), findsOneWidget);
    await shot(tester, 'v6_habit_record');
    await tester.tap(find.text('احذف التسجيل'));
    await tester.pumpAndSettle();
    expect(walk(today), isNull);
    await tester.tap(find.text('تراجع').last);
    await tester.pumpAndSettle();
    expect(walk(today), 20);
    await calm(tester);
    // يوم سابق فاضي: «سجّل لهذا اليوم» بتاريخه.
    final past = today.add(-1);
    await tester.tap(cell(arabicWeekdays[past.weekday]!).at(1));
    await tester.pumpAndSettle();
    expect(find.text('سجّل لهذا اليوم'), findsOneWidget);
    await shot(tester, 'v6_habit_past');
    await tester.tap(find.text('سجّل المدة').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('سجّل').last);
    await tester.pumpAndSettle();
    expect(walk(past), 30);
    expect(walk(today), 20);
    await calm(tester);
    // «خطّط لجلسة»: وقت فاضي من يومي، وما تنحسب لين تنسجّل.
    await tester.tap(find.text('القراءة').first);
    await tester.pumpAndSettle();
    await shot(tester, 'v6_habit_open');
    await tester.tap(find.text('خطّط لجلسة'));
    await tester.pumpAndSettle();
    await shot(tester, 'v6_habit_plan');
    await tester.tap(find.textContaining('فاضي لين').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('تنحسب لما تسجّلها'), findsOneWidget);
    await shot(tester, 'v6_habit_planned');
    await calm(tester);
    await tester.tap(find.byTooltip('خيارات العادة').first);
    await tester.pumpAndSettle();
    await shot(tester, 'v6_habit_menu');
    sem.dispose();
    await calm(tester);
  });

  testWidgets('v6: جلسة مجدولة من الأسبوع، داكن وجوال صغير', (tester) async {
    final fake = v5Groups();
    final c = await openV5(
      tester,
      fake,
      small: true,
      textScale: 1.2,
      brightness: Brightness.dark,
    );
    await reach(tester, find.text('تحدي المشي'));
    await tester.tap(find.text('تحدي المشي'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('التعليقات'));
    await tester.pumpAndSettle();
    await shot(tester, 'v6_dark_comments');
    await tester.tap(find.byTooltip('سكّر'));
    await tester.pumpAndSettle();
    await openHabits(tester);
    await tester.tap(find.text('الأسبوع'));
    await tester.pumpAndSettle();
    final sem = tester.ensureSemantics();
    final planned = find.bySemanticsLabel(RegExp(r'^اليوم: مجدول'));
    await tester.ensureVisible(planned.first);
    await tester.pumpAndSettle();
    await shot(tester, 'v6_dark_week');
    final n = planned.evaluate().length;
    await tester.tap(planned.first);
    await tester.pumpAndSettle();
    await shot(tester, 'v6_dark_session');
    await tester.tap(find.text('شيلها من الجدول'));
    await tester.pumpAndSettle();
    expect(planned.evaluate().length, n - 1);
    await tester.tap(find.text('تراجع').last);
    await tester.pumpAndSettle();
    expect(planned.evaluate().length, n);
    await calm(tester);
    // تسجيل يوم سابق ما يرجّع ورد اليوم لورا.
    final before = c.read(appDataProvider).meta['quran.lastPage'];
    await tester.tap(find.bySemanticsLabel(RegExp(r'^الأربعاء: بلا')).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('سجّل الصفحات').last);
    await tester.pumpAndSettle();
    await shot(tester, 'v6_dark_past_log');
    await tester.tap(find.text('سجّل').last);
    await tester.pumpAndSettle();
    final after = c.read(appDataProvider).meta['quran.lastPage'];
    expect(
      int.parse(after ?? '0'),
      greaterThanOrEqualTo(int.parse(before ?? '0')),
    );
    sem.dispose();
    await calm(tester);
  });

  testWidgets('v6: ترتيب المجموعة والجديد والعداد', (tester) async {
    final fake = v5Groups();
    final c = await openV5(tester, fake);
    final ctrl = c.read(groupsProvider.notifier);
    int unread() => unreadOf(
      c.read(groupsProvider).snap,
      c.read(groupsProvider).snap.groups.single,
      'me',
      c.read(appDataProvider).meta,
      c.read(todayProvider),
    );
    // تفتح عند الفاصل، والأقدم فوق.
    expect(find.text('الجديد'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('تحدي القراءة')).dy,
      lessThan(tester.getTopLeft(find.text('المقاضي')).dy),
    );
    final before = unread();
    expect(before, greaterThan(0));
    await shot(tester, 'v7_open_new');
    await tester.tap(find.textContaining('جديد').last);
    await tester.pumpAndSettle();
    expect(unread(), lessThan(before));
    // آخر شي: كله مقروء، و«بانتظار ردّك» باقي.
    for (var k = 0; k < 10; k++) {
      await tester.drag(
        find.byType(SingleChildScrollView).last,
        const Offset(0, -400),
      );
      await tester.pumpAndSettle();
    }
    expect(unread(), 0);
    expect(find.text('بانتظار ردّك · 1'), findsOneWidget);

    SharedItem news(String id, String text, int m) => SharedItem(
      id: '$id-0000000000',
      groupId: 'g1',
      kind: SharedKind.poll,
      payload: {
        'q': text,
        'o': const ['إي', 'لا'],
      },
      by: 'n',
      at: DateTime(2026, 11, 26, 12, m),
    );
    // وأنا تحت: الجديد يطلع قدامي على طول وينقرأ.
    fake.snap.items.add(news('p1', 'نطلب عشاء؟', 1));
    await ctrl.refresh();
    await tester.pumpAndSettle();
    expect(find.text('نطلب عشاء؟').hitTestable(), findsOneWidget);
    expect(unread(), 0);
    // وأنا أقرأ فوق: ما يتحرك اللي قدامي، ويطلع زر الجديد.
    await tester.drag(
      find.byType(SingleChildScrollView).last,
      const Offset(0, 4000),
    );
    await tester.pumpAndSettle();
    final y = tester.getTopLeft(find.text('تحدي القراءة')).dy;
    fake.snap.items.add(news('p2', 'متى نطلع؟', 2));
    await ctrl.refresh();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('تحدي القراءة')).dy, y);
    expect(unread(), 1);
    await shot(tester, 'v6_new_button');
    await tester.tap(find.text('بطاقة جديدة'));
    await tester.pumpAndSettle();
    expect(find.text('متى نطلع؟').hitTestable(), findsOneWidget);
    expect(unread(), 0);
    // «تحديد الكل كمقروء» من صفحة المجموعات.
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    fake.snap.items.add(news('p3', 'مين يجي؟', 3));
    await ctrl.refresh();
    await tester.pumpAndSettle();
    expect(unread(), 1);
    await tester.tap(find.byTooltip('تحديد الكل كمقروء'));
    await tester.pumpAndSettle();
    expect(unread(), 0);
    expect(find.textContaining('بانتظار ردّك'), findsWidgets);
    await calm(tester);
  });

  testWidgets('v6: شارك قائمة موجودة من حقيبتي', (tester) async {
    final fake = v5Groups();
    final c = await openV5(tester, fake);
    await c
        .read(appDataProvider.notifier)
        .setMeta(
          'shop.lists',
          jsonEncode([
            {
              'id': 'm1',
              't': 'مقاضي الشهر',
              'items': [
                {'id': 'a', 't': 'رز بسمتي', 'q': 2, 'p': 45},
                {'id': 'b', 't': 'زيت', 'p': 22},
                {'id': 'c', 't': 'سكر'},
                {'id': 'd', 't': 'قهوة', 'd': true},
              ],
            },
          ]),
        );
    await tester.tap(find.text('أضف للمجموعة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('قائمة'));
    await tester.pumpAndSettle();
    await shot(tester, 'v6_list_choices');
    await tester.tap(find.text('شارك قائمة موجودة'));
    await tester.pumpAndSettle();
    await shot(tester, 'v6_my_lists');
    await tester.tap(find.text('مقاضي الشهر'));
    await tester.pumpAndSettle();
    expect(find.text('قهوة'), findsNothing);
    await shot(tester, 'v6_share_preview');
    final n = fake.added.length;
    await tester.tap(find.text('أضف للمجموعة').last);
    await tester.pumpAndSettle();
    // رجع لبطاقتها: عنوانها وثلاث أغراض بترتيبها.
    expect(fake.added.length, n + 4);
    expect(fake.added[n].$2['src'], 'm1');
    expect(find.text('مقاضي الشهر').hitTestable(), findsOneWidget);
    await shot(tester, 'v6_shared');
    await calm(tester);
    await tester.tap(find.text('مقاضي الشهر'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('رز بسمتي').last).dy,
      lessThan(tester.getTopLeft(find.text('سكر').last).dy),
    );
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    await calm(tester);
    // مرة ثانية: تفتح بطاقتها وما تتكرر.
    await tester.tap(find.text('أضف للمجموعة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('قائمة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('شارك قائمة موجودة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مقاضي الشهر').last);
    await tester.pumpAndSettle();
    expect(fake.added.length, n + 4);
    expect(find.textContaining('مشتركة مع «بيتنا» من قبل'), findsOneWidget);
    await calm(tester);
    // «ابدأ التسوّق» خطوة لحالها بعد فتحها.
    await tester.tap(find.text('مقاضي الشهر').hitTestable());
    await tester.pumpAndSettle();
    await shot(tester, 'v6_list_open');
    await tester.tap(find.text('ابدأ التسوّق'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('أضف الغرض'), findsNothing);
    await tester.tap(find.text('زيت'));
    await tester.pumpAndSettle();
    await shot(tester, 'v6_trip');
    expect(find.text('الباقي (2)'), findsOneWidget);
    expect(find.text('خلّصت التسوّق'), findsOneWidget);
    await calm(tester);
    // من القائمة نفسها في «حقيبتي»: نفس الطريق، وتوصل لبطاقتها.
    await tester.tap(find.text('حقيبتي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مقاضي الشهر').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('شاركها مع مجموعة'));
    await tester.pumpAndSettle();
    expect(find.byType(GroupPage).hitTestable(), findsOneWidget);
    expect(fake.added.length, n + 4);
    await tester.pump(const Duration(minutes: 6));
    await tester.pumpAndSettle();
  });

  testWidgets('v6: نماذج التحدي والطلعة صفوف مختصرة', (tester) async {
    final fake = v5Groups();
    await openV5(tester, fake);
    await tester.tap(find.text('أضف للمجموعة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تحدي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الماء'));
    await tester.pumpAndSettle();
    await reach(tester, find.text('المدة'));
    await tester.tap(find.text('المدة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(nums('14 يوم')));
    await tester.pumpAndSettle();
    await shot(tester, 'v6_challenge_form');
    await tester.tap(find.text('ابدأ التحدي'));
    await tester.pumpAndSettle();
    expect(fake.added.last.$2['d'], 14);
    await calm(tester);
    await tester.tap(find.text('أضف للمجموعة'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('مناسبة').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'سينما');
    await tester.tap(find.text('المكان'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'ڤوكس');
    await tester.tap(find.text('تمّ').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('المدة'));
    await tester.pumpAndSettle();
    await shot(tester, 'v6_event_duration');
    await tester.tap(find.textContaining('تمّ ·').last);
    await tester.pumpAndSettle();
    await shot(tester, 'v6_event_form');
    await tester.tap(find.text('أرسلها للمجموعة'));
    await tester.pumpAndSettle();
    expect(fake.added.last.$2['place'], 'ڤوكس');
    expect(fake.added.last.$2['dur'], 120);
    await calm(tester);
  });

  testWidgets('v5: الوضع الداكن', (tester) async {
    final fake = v5Groups();
    await openV5(tester, fake, brightness: Brightness.dark);
    await shot(tester, 'v5_dark_group');
    await reach(tester, find.text('المقاضي'));
    await tester.tap(find.text('المقاضي'));
    await tester.pumpAndSettle();
    // انشرى منها غرض: التسوّق بدأ، والزر «خلّصت».
    await tester.tap(find.text('خلّصت التسوّق'));
    await tester.pumpAndSettle();
    await shot(tester, 'v5_dark_finish');
    await tester.tap(find.byTooltip('سكّر').last);
    await tester.pumpAndSettle();
  });

  testWidgets('v5: جوال صغير وخط كبير وكيبورد', (tester) async {
    final fake = v5Groups();
    await openV5(tester, fake, textScale: 1.3, small: true);
    await shot(tester, 'v5_small_group');
    await reach(tester, find.text('أغراض الرحلة'));
    await tester.tap(find.text('أغراض الرحلة'));
    await tester.pumpAndSettle();
    await tester.showKeyboard(find.byType(TextField).first);
    tester.view.viewInsets = const FakeViewPadding(bottom: 260 * 2);
    await tester.pumpAndSettle();
    // خانة الكتابة وزر + فوق الكيبورد.
    expect(
      tester.getRect(find.byTooltip('أضف الغرض')).bottom,
      lessThanOrEqualTo(568 - 260),
    );
    await shot(tester, 'v5_small_list');
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('أضف للمجموعة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('طلب'));
    await tester.pumpAndSettle();
    await tester.showKeyboard(find.byType(TextField).first);
    tester.view.viewInsets = const FakeViewPadding(bottom: 260 * 2);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byType(SaveBar).last).bottom,
      lessThanOrEqualTo(568 - 260 + 1),
    );
    await shot(tester, 'v5_small_request');
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('تقدّمي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('عاداتي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الأسبوع'));
    await tester.pumpAndSettle();
    await shot(tester, 'v5_small_habits');
  });
}

/// الإعدادات صارت أيقونة ⚙︎ فوق: نفتحها من «روتيني» (يومي ممكن يكون نازل).
Future<void> openSettings(WidgetTester tester) async {
  await tester.tap(find.text('روتيني').last);
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('الإعدادات').first);
}

/// سيرفر «بيتنا» وهمي للاختبار.
class FakeGroups extends GroupsRemote {
  GroupsSnapshot snap = const GroupsSnapshot();
  final responses = <String, String>{};
  final values = <String, Map<String, Object?>?>{};
  final done = <String>{};

  @override
  String? get myId => 'me';

  final patches = <String, Map<String, Object?>>{};
  final notified = <(String, String)>[];
  @override
  Future<void> updateItem(String itemId, Map<String, Object?> p) async =>
      patches[itemId] = p;
  @override
  Future<void> notify(String itemId, String event) async =>
      notified.add((itemId, event));

  @override
  Future<GroupsSnapshot> fetch() async => GroupsSnapshot(
    groups: [
      for (final g in snap.groups)
        Group(
          id: g.id,
          kind: g.kind,
          name: g.name,
          members: g.members,
          features: features[g.id] ?? g.features,
          template: g.template,
        ),
    ],
    items: [
      for (final (n, (k, p)) in added.indexed)
        SharedItem(
          id: addedIds[n] ?? 'new-$n-${p['text']}-000000',
          groupId: 'g1',
          kind: k,
          payload: p,
          by: 'me',
          at: DateTime(2026, 11, 26, 10),
          doneBy: done.contains(addedIds[n]) ? 'me' : null,
          doneAt: done.contains(addedIds[n])
              ? DateTime(2026, 11, 26, 10)
              : null,
        ),
      for (final i in snap.items)
        done.contains(i.id)
            ? SharedItem(
                id: i.id,
                groupId: i.groupId,
                kind: i.kind,
                payload: i.payload,
                by: i.by,
                at: i.at,
                doneBy: 'me',
                doneAt: DateTime(2026, 11, 26, 10),
              )
            : patches[i.id] != null
            ? SharedItem(
                id: i.id,
                groupId: i.groupId,
                kind: i.kind,
                payload: patches[i.id]!,
                by: i.by,
                at: i.at,
              )
            : i,
    ],
    responses: [
      ...snap.responses,
      for (final e in responses.entries)
        SharedResponse(
          itemId: e.key,
          userId: 'me',
          status: e.value,
          value: values[e.key],
        ),
    ],
  );

  @override
  Future<String> createGroup(GroupKind kind, String name, String me) async {
    snap = GroupsSnapshot(
      groups: [
        ...snap.groups,
        Group(
          id: 'g2',
          kind: kind,
          name: name,
          members: [Member(userId: 'me', name: me, owner: true)],
        ),
      ],
      items: snap.items,
      responses: snap.responses,
    );
    return 'g2';
  }

  @override
  Future<String> invite(String groupId) async => '123456';
  @override
  Future<String> join(String code, String me) async => 'g1';
  @override
  Future<void> leave(String groupId) async {}
  @override
  Future<void> rename(String groupId, String name) async {}
  final features = <String, Set<GroupFeature>>{};
  final added = <(SharedKind, Map<String, Object?>)>[];
  @override
  Future<void> setFeatures(
    String groupId,
    Set<GroupFeature> f,
    GroupTemplate? template,
  ) async => features[groupId] = f;
  @override
  Future<String?> addItem(
    String groupId,
    SharedKind kind,
    Map<String, Object?> p,
  ) async {
    added.add((kind, p));
    return 'new-${added.length - 1}-${p['text']}-000000';
  }

  /// أرقام البطاقات من الجهاز (الطابور): نفس الرقم يرجع من السيرفر.
  final addedIds = <int, String>{};
  var failSends = false;
  @override
  Future<List<String>> putItems(
    String groupId,
    SharedKind kind,
    List<(String, Map<String, Object?>)> ps,
  ) async {
    if (failSends) throw Exception('offline');
    final out = <String>[];
    for (final (id, p) in ps) {
      if (addedIds.containsValue(id)) continue;
      addedIds[added.length] = id;
      added.add((kind, p));
      out.add(id);
    }
    return out;
  }

  @override
  Future<void> setDone(String itemId, bool d) async =>
      d ? done.add(itemId) : done.remove(itemId);
  @override
  Future<void> deleteItem(String itemId) async {}
  @override
  Future<void> respond(
    String itemId,
    String status, [
    Map<String, Object?>? value,
  ]) async {
    responses[itemId] = status;
    values[itemId] = value;
  }
}

/// صور المتجر: `STORE_SHOT=phone` (1320×2868) أو `STORE_SHOT=ipad`
/// (2064×2752) يرسم نفس الشاشات بمقاس الجهاز ويحفظها في build/store/
/// بدل مقارنتها بالصور المرجعية.
final String? storeShotMode = Platform.environment['STORE_SHOT'];

(Size, double) storeShotSize() => switch (storeShotMode) {
  'phone' => (const Size(440, 956), 3.0),
  'ipad' => (const Size(825.6, 1100.8), 2.5),
  _ => (const Size(390, 844), 2.0),
};

class _StoreShotComparator extends GoldenFileComparator {
  _StoreShotComparator(this.mode);
  final String mode;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    await update(golden, imageBytes);
    return true;
  }

  @override
  Future<void> update(Uri golden, Uint8List imageBytes) async {
    final f = File('build/store/$mode/${golden.pathSegments.last}');
    await f.create(recursive: true);
    await f.writeAsBytes(imageBytes);
  }
}

/// يسكّر الورقة من ✕ (الضغط فوق صار يوصل لأيقونات الشريط العلوي).
Future<void> closeSheet(WidgetTester tester) async {
  final x = find.byTooltip('سكّر');
  if (x.evaluate().isNotEmpty) await tester.tap(x.last);
}

class _SignedInCloud extends CloudController {
  @override
  CloudState build() => const CloudState(phase: CloudPhase.signedIn);
}
