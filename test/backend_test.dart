import 'package:flutter_test/flutter_test.dart';
import 'package:muttasa/data/repository.dart';
import 'package:muttasa/services/backend.dart';
import 'package:muttasa/services/plus.dart';
import 'package:muttasa/state/providers.dart';
import 'package:schedule_core/schedule_core.dart';

void main() {
  test('مقارنة الإصدارات', () {
    expect(versionLess('0.36.0', '0.37.0'), isTrue);
    expect(versionLess('0.37.0', '0.37.0'), isFalse);
    expect(versionLess('0.37.1', '0.37.0'), isFalse);
    expect(versionLess('0.9.0', '0.10.0'), isTrue);
    expect(versionLess('1.0', '1.0.1'), isTrue);
    expect(versionLess('0.37.0+50', '0.37.0'), isFalse);
  });

  test('نوع الاشتراك المرسل', () {
    // المختبرين: كل شي مفتوح.
    expect(plusKindOf(const {}, DateTime(2026, 12, 16)), 'tester');
  });

  test('القياس: أعداد ومفاتيح فقط، بدون أسماء أو نصوص', () {
    const today = Day(2026, 12, 16);
    final data = AppData(
      profile: UserProfile(
        name: 'عمر',
        country: 'SA',
        city: 'الرياض',
        lat: 24.7136,
        lng: 46.6753,
        timezone: 'Asia/Riyadh',
        joinedAt: DateTime(2026, 12, 1),
      ),
      rules: [
        const Rule(
          id: 'r1',
          key: 'habit:walk',
          validFrom: Day(2026, 1, 1),
          config: FlexConfig(
            kind: RuleKind.habit,
            title: 'مشي سري',
            duration: 20,
            recurrence: TimesPerWeek(3),
          ),
        ),
      ],
      meta: const {'car.config': '{}', 'note.secret': 'سر'},
      people: const [Person(id: 'p1', name: 'أمي', addedAt: Day(2026, 12, 1))],
    );
    final engine = ScheduleEngine(buildInput(data, null, today));
    final p = telemetryPayload(
      data,
      engine,
      today,
      account: true,
      plus: plusKindOf(data.meta, DateTime(2026, 12, 16)),
    );
    expect(p['country'], 'SA');
    expect(p['first_day'], '2026-12-01');
    expect(p['features'], containsAll(['habit', 'car', 'people']));
    expect((p['counts'] as Map)['habits'], 1);
    expect((p['counts'] as Map)['people'], 1);
    final flat = '$p';
    expect(flat.contains('مشي سري'), isFalse);
    expect(flat.contains('أمي'), isFalse);
    expect(flat.contains('عمر'), isFalse);
    expect(flat.contains('سر'), isFalse);
    expect(testersFree, isTrue);
  });
}
