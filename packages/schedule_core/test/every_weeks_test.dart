import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

void main() {
  test('كل 13 أسبوع يوم السبت', () {
    const from = Day(2026, 12, 3);
    const r = EveryWeeks(13, weekday: DateTime.saturday, from: from);
    final due = [
      for (var k = 0; k < 200; k++)
        if (r.dueOn(from.add(k))) from.add(k),
    ];
    expect(due.first, const Day(2026, 12, 5));
    expect(due.length, 3);
    expect(due[1].difference(due[0]), 91);
    expect(Recurrence.fromJson(r.toJson()), r);
  });
}
