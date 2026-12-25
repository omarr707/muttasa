import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  test('سطر «بكرة» للمناسبة بكرة بس، مو للمهام', () {
    const today = Day(2026, 12, 3);
    final e = ScheduleEngine(
      input(
        rules: basicRules,
        today: today,
        oneOffs: [
          OneOff(
            id: 'w1',
            kind: OneOffKind.event,
            title: 'زواج خالد',
            date: today.add(1),
            start: 21 * 60,
            duration: 180,
            note: 'قاعة الريم',
          ),
          OneOff(
            id: 't1',
            kind: OneOffKind.task,
            title: 'غسيل السيارة',
            date: today.add(1),
          ),
        ],
      ),
    );
    final lines = e.day(today).lines.where((l) => isTomorrowLine(l.key));
    expect(lines.map((l) => l.title), ['بكرة: زواج خالد']);
    expect(lines.first.subtitle, contains('قاعة الريم'));
    // بعد يومين ما يطلع.
    expect(
      e.day(today.add(-1)).lines.where((l) => isTomorrowLine(l.key)),
      isEmpty,
    );
  });
}
