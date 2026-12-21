import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  const tue = Day(2026, 12, 1);
  final flex = morningWork().copyWith(
    flexible: true,
    flexMinutes: 480,
    arriveFrom: 7 * 60,
    arriveTo: 10 * 60,
    breakMinutes: 30,
  );

  test('الدوام المرن: تقديري قبل «وصلت» ثم يتحسب من الوصول', () {
    final cfg = WorkConfig.fromJson(flex.toJson());
    expect(cfg.flexible, isTrue);
    expect(cfg.flexMinutes, 480);
    var e = ScheduleEngine(
      input(rules: [...basicRules, rule('work', cfg)], today: tue),
    );
    var w = e.day(tue).items.firstWhere((i) => i.kind == ItemKind.work);
    expect(w.estimated, isTrue);
    expect(w.start, 8 * 60 + 30);
    expect(w.end, 8 * 60 + 30 + 510);

    final arrive = DayOverride(date: tue, itemKey: workArriveKey, start: 520);
    e = ScheduleEngine(
      input(
        rules: [...basicRules, rule('work', cfg)],
        today: tue,
        overrides: {recordKey(tue, workArriveKey): arrive},
      ),
    );
    final p = e.day(tue);
    w = p.items.firstWhere((i) => i.kind == ItemKind.work);
    expect(w.estimated, isFalse);
    expect(w.start, 520);
    expect(w.end, 520 + 510);
    expect(w.workBreak, isNotNull);
    expect(p.lines.any((l) => l.key == 'work:leave'), isTrue);

    // طلعت بدري.
    e = ScheduleEngine(
      input(
        rules: [...basicRules, rule('work', cfg)],
        today: tue,
        overrides: {
          recordKey(tue, workArriveKey): arrive,
          recordKey(tue, workLeaveKey): DayOverride(
            date: tue,
            itemKey: workLeaveKey,
            start: 15 * 60,
          ),
        },
      ),
    );
    w = e.day(tue).items.firstWhere((i) => i.kind == ItemKind.work);
    expect(w.end, 15 * 60);
    expect(w.subtitle, contains('طلعت'));
  });

  test(
    'الصيام المتقطع: الوجبات داخل نافذة الأكل، وأشرطة وتنبيه قبل النهاية',
    () {
      const fast = FastingConfig(firstMeal: 12 * 60);
      expect(FastingConfig.fromJson(fast.toJson()).pattern, FastPattern.p16);
      final e = ScheduleEngine(
        input(
          rules: [
            ...basicRules,
            rule(
              'meal:dinner',
              const FlexConfig(
                kind: RuleKind.meal,
                title: 'العشاء',
                duration: 30,
                windows: [Window.night],
                preferred: 21 * 60,
                category: 'meals',
              ),
            ),
            rule('fasting', fast),
          ],
          today: tue,
        ),
      );
      final p = e.day(tue);
      for (final m in p.items.where((i) => i.kind == ItemKind.meal)) {
        expect(m.start >= 12 * 60 && m.end <= 20 * 60, isTrue, reason: '$m');
      }
      expect(p.rails.where((r) => r.kind == RailKind.fast).length, 2);
      expect(
        p.lines.firstWhere((l) => l.key == 'fast:close').minute,
        20 * 60 - 30,
      );
    },
  );

  test('المصاحب ما يحجز وقت ويطلع شريط', () {
    const pod = FlexConfig(
      kind: RuleKind.habit,
      title: 'بودكاست',
      icon: 'headphones',
      duration: 45,
      companion: true,
    );
    expect(FlexConfig.fromJson(pod.toJson()).companion, isTrue);
    final e = ScheduleEngine(
      input(
        rules: [...basicRules, rule('work', morningWork()), rule('pod', pod)],
        today: tue,
      ),
    );
    final p = e.day(tue);
    final i = p.items.firstWhere((i) => i.key == 'pod');
    expect(i.companion, isTrue);
    expect(p.busy.any((b) => b.key == 'pod'), isFalse);
    expect(p.rails.any((r) => r.itemKey == 'pod'), isTrue);
    // داخل الدوام.
    expect(i.start >= 450 && i.end <= 960, isTrue, reason: '$i');
  });

  test('الغداء في استراحة الدوام', () {
    final e = ScheduleEngine(
      input(
        rules: [
          ...basicRules,
          rule('work', morningWork()),
          rule(
            'meal:lunch',
            const FlexConfig(
              kind: RuleKind.meal,
              title: 'الغداء',
              duration: 30,
              preferred: 13 * 60 + 30,
              category: 'meals',
            ),
          ),
        ],
        today: tue,
      ),
    );
    final l = e.day(tue).items.firstWhere((i) => i.key == 'meal:lunch');
    // الاستراحة 12:00–12:30 يأخذها الظهر مع الإقامة، فالغداء بعد الدوام مباشرة.
    expect(l.start, 960);
  });

  test('الصيام يشيل الفطور، ونظام «غير»، والاستماع مع المشي', () {
    const fast = FastingConfig(
      pattern: FastPattern.custom,
      firstMeal: 13 * 60,
      customLast: 19 * 60,
    );
    expect(fast.fastHours, 18);
    expect(FastingConfig.fromJson(fast.toJson()).lastMeal, 19 * 60);
    final e = ScheduleEngine(
      input(
        rules: [
          ...basicRules,
          rule(
            'meal:dinner',
            const FlexConfig(
              kind: RuleKind.meal,
              title: 'العشاء',
              duration: 30,
              windows: [Window.night],
              category: 'meals',
            ),
          ),
          rule('fasting', fast),
          rule(
            'walk2',
            const FlexConfig(
              kind: RuleKind.habit,
              title: 'مشي',
              icon: 'walk',
              duration: 30,
              windows: [Window.afternoon],
            ),
          ),
          rule(
            'book',
            const FlexConfig(
              kind: RuleKind.habit,
              title: 'كتاب صوتي',
              duration: 20,
              companion: true,
              host: 'walk',
            ),
          ),
        ],
        today: tue,
      ),
    );
    final p = e.day(tue);
    expect(p.items.any((i) => i.key == 'meal:breakfast'), isFalse);
    expect(p.lines.any((l) => l.key == 'fast:start'), isTrue);
    final walks = p.items.where((i) => i.icon == 'walk' && !i.companion);
    final book = p.items.firstWhere((i) => i.key == 'book');
    expect(walks.map((w) => w.start), contains(book.start));
  });

  test('وجبات الصيام بنافذة ضيقة وقت الدوام: ما تطلع «ما لقينا لها وقت»', () {
    const fast = FastingConfig(pattern: FastPattern.p20, firstMeal: 12 * 60);
    final e = ScheduleEngine(
      input(
        rules: [
          ...basicRules,
          rule('work', morningWork()),
          rule(
            'meal:lunch',
            const FlexConfig(
              kind: RuleKind.meal,
              title: 'الغداء',
              duration: 30,
              category: 'meals',
            ),
          ),
          rule(
            'meal:dinner',
            const FlexConfig(
              kind: RuleKind.meal,
              title: 'العشاء',
              duration: 30,
              windows: [Window.night],
              category: 'meals',
            ),
          ),
          rule('fasting', fast),
        ],
        today: tue,
      ),
    );
    final p = e.day(tue);
    expect(p.unplaced.where((u) => u.key.startsWith('meal:')), isEmpty);
    for (final m in p.items.where((i) => i.kind == ItemKind.meal)) {
      expect(m.start >= 12 * 60 && m.end <= 16 * 60, isTrue, reason: '$m');
      // الاسم حسب مكانها في نافذة الأكل.
      if (m.key == 'meal:dinner') expect(m.title, 'آخر وجبة');
    }
  });
}
