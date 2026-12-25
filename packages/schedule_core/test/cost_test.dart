import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

void main() {
  test('تكلفة روتيني بالشهر من سعر المرة والتكرار', () {
    const weekly = FlexConfig(
      kind: RuleKind.habit,
      title: 'غسيل السيارة',
      duration: 30,
      recurrence: TimesPerWeek(1),
      price: 30,
    );
    expect(weekly.monthlyCost, 129);
    final barber = FlexConfig(
      kind: RuleKind.habit,
      title: 'الحلاقة',
      duration: 45,
      recurrence: EveryWeeks(2, weekday: 4, from: Day(2026, 1, 1)),
      price: 50,
    );
    expect(barber.monthlyCost, 107);
    expect(
      const FlexConfig(
        kind: RuleKind.habit,
        title: 'x',
        duration: 10,
      ).monthlyCost,
      isNull,
    );
    final back = FlexConfig.fromJson(
      barber.copyWith(extra: {'type': 'gym'}).toJson(),
    );
    expect(back.price, 50);
    expect(back.extra?['type'], 'gym');
  });
}
