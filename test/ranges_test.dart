import 'package:flutter_test/flutter_test.dart';
import 'package:muttasa/features/health/ranges.dart';
import 'package:schedule_core/schedule_core.dart';

void main() {
  test('وسم السكر حسب منظمة الصحة وحسب حدود الطبيب', () {
    const f = GlucoseContext.fasting;
    expect(
      levelOf(HealthCheckKind.glucose, 96, glucose: f),
      ReadingLevel.normal,
    );
    expect(
      levelOf(HealthCheckKind.glucose, 118, glucose: f),
      ReadingLevel.borderline,
    );
    expect(
      levelOf(HealthCheckKind.glucose, 132, glucose: f),
      ReadingLevel.high,
    );
    expect(levelOf(HealthCheckKind.glucose, 64), ReadingLevel.low);
    expect(
      levelOf(HealthCheckKind.glucose, 212, glucose: GlucoseContext.afterMeal),
      ReadingLevel.high,
    );
    const doc = RangeContext(limits: DoctorLimits(fastHigh: 140));
    expect(
      levelOf(HealthCheckKind.glucose, 132, glucose: f, ctx: doc),
      ReadingLevel.normal,
    );
  });

  test('الضغط والوزن والحرارة والأكسجين', () {
    expect(levelOf(HealthCheckKind.pressure, 120, v2: 80), ReadingLevel.normal);
    expect(levelOf(HealthCheckKind.pressure, 145, v2: 85), ReadingLevel.high);
    expect(
      levelOf(HealthCheckKind.pressure, 185, v2: 100),
      ReadingLevel.veryHigh,
    );
    const h = RangeContext(heightCm: 175);
    expect(
      levelOf(HealthCheckKind.weight, 78, ctx: h),
      ReadingLevel.borderline,
    );
    expect(levelOf(HealthCheckKind.weight, 78), isNull);
    const preg = RangeContext(heightCm: 175, bmiAllowed: false);
    expect(levelOf(HealthCheckKind.weight, 78, ctx: preg), isNull);
    expect(levelOf(HealthCheckKind.temperature, 38.2), ReadingLevel.high);
    expect(levelOf(HealthCheckKind.oxygen, 91), ReadingLevel.low);
  });
}
