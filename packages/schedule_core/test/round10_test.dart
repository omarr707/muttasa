import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  const tue = Day(2026, 12, 1);

  test('نشاط كإطار: خطواته داخله، ووقت هادي بدون تذكيرات خفيفة', () {
    const gym = FlexConfig(
      kind: RuleKind.habit,
      title: 'النادي',
      icon: 'sport',
      duration: 120,
      windows: [Window.afternoon],
      asFrame: true,
      quiet: true,
      steps: [FrameStep('إحماء', 10), FrameStep('تمرين', 40)],
    );
    final cfg = FlexConfig.fromJson(gym.toJson());
    expect(cfg.asFrame, isTrue);
    expect(cfg.quiet, isTrue);
    expect(cfg.steps, gym.steps);

    final e = ScheduleEngine(
      input(rules: [...basicRules, rule('gym', cfg)], today: tue),
    );
    final p = e.day(tue);
    final g = p.items.firstWhere((i) => i.key == 'gym');
    expect(g.asFrame, isTrue);
    expect(g.quiet, isTrue);
    expect(g.subs.map((s) => s.minutes), [10, 40]);
    expect(g.subs.first.key, 'gym#s0');
    for (final l in p.lines.where(
      (l) =>
          l.kind == LineKind.water ||
          l.kind == LineKind.stand ||
          l.kind == LineKind.breathe,
    )) {
      expect(l.minute >= g.start && l.minute < g.end, isFalse, reason: l.key);
    }
  });

  test('بدون «اجعله إطار» ما فيه خطوات', () {
    const cfg = FlexConfig(
      kind: RuleKind.habit,
      title: 'مشي',
      duration: 60,
      steps: [FrameStep('إحماء', 10)],
    );
    final e = ScheduleEngine(
      input(rules: [...basicRules, rule('walk', cfg)], today: tue),
    );
    final w = e.day(tue).items.firstWhere((i) => i.key == 'walk');
    expect(w.asFrame, isFalse);
    expect(w.subs, isEmpty);
  });
}
