import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muttasa/features/goals/goals_screen.dart';
import 'package:muttasa/app.dart';
import 'package:muttasa/core/art/logo.dart';
import 'package:muttasa/data/database.dart';
import 'package:muttasa/data/defaults.dart';
import 'package:muttasa/data/repository.dart';
import 'package:muttasa/features/night/night_page.dart';
import 'package:muttasa/state/providers.dart';
import 'package:schedule_core/schedule_core.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;

Defaults loadDefaults() =>
    Defaults.parse(File('assets/defaults/config.json').readAsStringSync());

UserProfile riyadh() => UserProfile(
  name: 'عمر',
  country: 'SA',
  city: 'الرياض',
  lat: 24.7136,
  lng: 46.6753,
  timezone: 'Asia/Riyadh',
  joinedAt: DateTime(2026, 1, 1),
);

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
  setUpAll(tzdata.initializeTimeZones);

  group('Repository', () {
    test('حفظ وتحميل، والكتابة idempotent على (date, itemKey)', () async {
      final repo = Repository(AppDatabase.memory(), 'test');
      await repo.saveProfile(riyadh());
      final r = const Rule(
        id: 'r1',
        key: 'habit:walk',
        validFrom: Day(2026, 1, 1),
        config: FlexConfig(kind: RuleKind.habit, title: 'المشي', duration: 30),
      );
      await repo.upsertRule(r);
      const d = Day(2026, 11, 26);
      await repo.upsertLog(
        const ItemLog(
          date: d,
          itemKey: 'habit:walk',
          status: ItemStatus.pending,
        ),
      );
      await repo.upsertLog(
        const ItemLog(
          date: d,
          itemKey: 'habit:walk',
          status: ItemStatus.done,
          doneAt: 600,
        ),
      );
      final data = await repo.loadAll();
      expect(data.profile!.city, 'الرياض');
      expect(data.rules.single.key, 'habit:walk');
      expect(data.logs.length, 1);
      expect(data.logs.values.single.status, ItemStatus.done);
      await repo.deleteRule('r1');
      expect((await repo.loadAll()).rules, isEmpty);
    });

    test('النسخ الاحتياطي: تصدير ثم استيراد يعيد كل شيء', () async {
      final repo = Repository(AppDatabase.memory(), 'test');
      final data = AppData(
        profile: riyadh(),
        rules: [
          const Rule(
            id: 'r1',
            key: 'prayers',
            validFrom: Day(2026, 1, 1),
            config: PrayersConfig(),
          ),
        ],
        logs: {
          recordKey(const Day(2026, 11, 25), 'prayer:fajr'): const ItemLog(
            date: Day(2026, 11, 25),
            itemKey: 'prayer:fajr',
            status: ItemStatus.done,
          ),
        },
        goals: const [
          Goal(
            id: 'g1',
            title: 'أحفظ 30 حديث',
            metric: GoalMetric.count,
            target: 30,
            unit: 'حديث',
            start: Day(2026, 11, 1),
            entries: [GoalEntry(Day(2026, 11, 2), 1)],
          ),
        ],
      );
      final json = repo.exportJson(data);
      final parsed = Repository.parseBackup(json);
      await repo.replaceAll(parsed);
      final back = await repo.loadAll();
      expect(back.profile!.name, 'عمر');
      expect(back.rules.single.config, isA<PrayersConfig>());
      expect(back.logs.length, 1);
      expect(back.goals.single.unit, 'حديث');
      expect(back.goals.single.entries.single.value, 1);
      expect(
        () => Repository.parseBackup({'app': 'other'}),
        throwsFormatException,
      );
    });
  });

  testWidgets('التهيئة ثم «يومي» يعرض الصلوات والإنجاز', (tester) async {
    final repo = Repository(AppDatabase.memory(), 'test');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          defaultsProvider.overrideWithValue(loadDefaults()),
          initialDataProvider.overrideWithValue(const AppData()),
        ],
        child: const MuttasaApp(notifications: false),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Wordmark), findsOneWidget);
    await tester.tap(find.text('ابدأ من جديد'));
    await tester.pumpAndSettle();
    expect(find.text('في أي مدينة تعيش؟'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'الرياض');
    await tester.pumpAndSettle();
    await tester.tap(find.text('الرياض').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('التالي'));
    await tester.pumpAndSettle();
    // نومك ودوامك، ومعه «كيف تروح؟».
    expect(find.text('نومك ودوامك'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('كم ياخذ الطريق؟'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('كيف تروح؟'), findsOneWidget);
    await tester.tap(find.text('التالي'));
    await tester.pumpAndSettle();
    // «وش يتكرر في أسبوعك؟»: دوام ودراسة جامعية.
    expect(find.text('وش يتكرر في أسبوعك؟'), findsOneWidget);
    await tester.tap(find.text('دوام'));
    await tester.tap(find.text('دراسة جامعية'));
    await tester.pumpAndSettle();
    // الجامعة تنضاف لالتزاماتك تلقائيًا.
    await tester.scrollUntilVisible(
      find.text('محاضرة'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('محاضرة'), findsOneWidget);
    await tester.tap(find.text('التالي'));
    await tester.pumpAndSettle();
    expect(find.text('وش تبغى يكون في يومك؟'), findsOneWidget);
    await tester.ensureVisible(find.text('الرياضة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الرياضة'));
    await tester.pumpAndSettle();
    // البطاقة تفتح إعدادها (مثل صحتي)، نحفظه كما هو.
    await tester.tap(find.text('احفظ').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('التالي'));
    await tester.pumpAndSettle();
    // التواصل من المسار، ونتخطاه بدون أحد.
    expect(find.text('مين تبغى تتواصل معه؟'), findsOneWidget);
    await tester.tap(find.text('جهّز جدولي'));
    await tester.pumpAndSettle();
    expect(find.text('جدولك جاهز'), findsOneWidget);
    // نطفئ طلب الإذن في الاختبار.
    // يوم بكرة ينعرض قبلها (الدوام إلا لو بكرة جمعة أو سبت).
    final tomorrow = DateTime.now().add(const Duration(days: 1)).weekday;
    if (tomorrow != DateTime.friday && tomorrow != DateTime.saturday) {
      expect(find.text('الدوام'), findsWidgets);
    }
    await tester.scrollUntilVisible(
      find.text('ذكّرني بالمهام'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('ذكّرني بالمهام'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('افتح يومي'));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    // يوم الجمعة تظهر ورقة أعمال الجمعة مرة واحدة.
    if (find.text('ليس الآن').evaluate().isNotEmpty) {
      await tester.tap(find.text('ليس الآن'));
      await tester.pumpAndSettle();
    }

    // ترحيب مرة وحدة بعد التهيئة.
    if (find.text('يلا نبدأ').evaluate().isNotEmpty) {
      await tester.tap(find.text('يلا نبدأ'));
      await tester.pumpAndSettle();
    }
    // بعد وقت النوم يفتح التطبيق على صفحة النوم: نرجع لـ«يومي».
    if (find.text('لسّا صاحي').evaluate().isNotEmpty) {
      await tester.tap(find.text('لسّا صاحي'));
      await tester.pumpAndSettle();
      await Navigator.of(tester.element(find.byType(NightPage))).maybePop();
      await tester.pumpAndSettle();
    }
    // «يومي» يمرّر للعنصر الحالي، فنرجع لأعلى الصفحة.
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, 4000),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('^إنجازك')), findsOneWidget);
    expect(find.text('يومي'), findsOneWidget);
    final data = await repo.loadAll();
    expect(data.profile!.city, 'الرياض');
    expect(
      data.rules.map((r) => r.key),
      containsAll([
        'prayers',
        'adhkar',
        'quran:wird',
        'reminders',
        'habit:walk',
        'habit:study',
        'work',
      ]),
    );
    expect(
      data.rules.map((r) => r.config).whereType<ClassConfig>().single.type,
      CommitmentType.university,
    );
    expect(data.profile!.roles, {'work', 'university'});
    expect(data.contacts.enabled, isTrue);
    // الناس تنضاف من «يومي» بعد التهيئة، والطريق ينحفظ مع الدوام.
    expect(data.people, isEmpty);
    expect(
      data.rules.map((r) => r.config).whereType<WorkConfig>().single.commute,
      CommuteMode.drive,
    );

    // «روتيني» فيه «ناسي» (التواصل) و«وش نتابع؟».
    await tester.tap(find.text('روتيني'));
    await tester.pumpAndSettle();
    expect(find.text('التزاماتي'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('التواصل مع الناس'), 300);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
    await tester.pumpAndSettle();
    await tester.tap(find.text('التواصل مع الناس'));
    await tester.pumpAndSettle();
    expect(find.text('أقصى عدد اقتراحات في اليوم'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('سجّل الصلوات'), findsOneWidget);

    // «تقدّمي ← عاداتي» فيها ترك العادة، و«أهدافي» لحالها.
    await tester.tap(find.text('تقدّمي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('عاداتي'));
    await tester.pumpAndSettle();
    expect(find.text('ترك عادة'), findsOneWidget);
    await tester.tap(find.text('أهدافي'));
    await tester.pumpAndSettle();
    expect(find.text('+ هدف جديد'), findsOneWidget);
    // العادات صارت خانة لحالها: «عاداتي».
    await tester.tap(find.text('عاداتي'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('المشي'),
      300,
      scrollable: find
          .descendant(
            of: find.byType(GoalsScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('المشي'), findsOneWidget);
    // القوائم صارت داخل يومي، ومعها «مهام متفرقة».
    await tester.tap(find.text('يومي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('قوائمي'));
    await tester.pumpAndSettle();
    expect(find.text('مهام متفرقة'), findsOneWidget);
  });
}
