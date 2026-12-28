import 'package:flutter_test/flutter_test.dart';
import 'package:muttasa/features/day/series.dart';
import 'package:schedule_core/schedule_core.dart';

void main() {
  test('التكرار: أسبوع، أسبوعين، شهر بآخر يومه، سنة', () {
    const a = Day(2026, 1, 31);
    expect(nextRepeat(a, Repeat.weekly, a), const Day(2026, 2, 7));
    expect(nextRepeat(a, Repeat.biweekly, a), const Day(2026, 2, 14));
    final feb = nextRepeat(a, Repeat.monthly, a);
    expect(feb, const Day(2026, 2, 28));
    // يرجع ليوم 31 لما الشهر يسمح.
    expect(nextRepeat(feb, Repeat.monthly, a), const Day(2026, 3, 31));
    expect(nextRepeat(a, Repeat.yearly, a), const Day(2027, 1, 31));
    const dec = Day(2026, 12, 15);
    expect(nextRepeat(dec, Repeat.monthly, dec), const Day(2027, 1, 15));
  });

  test('كل خميس وجمعة: الأيام المختارة، والاسم باليوم نفسه', () {
    const thu = Day(2026, 1, 1);
    const days = {DateTime.thursday, DateTime.friday};
    const r = RepeatChoice(Repeat.weekly, days);
    expect(nextRepeat(thu, Repeat.weekly, thu, days), const Day(2026, 1, 2));
    expect(
      nextRepeat(const Day(2026, 1, 2), Repeat.weekly, thu, days),
      const Day(2026, 1, 8),
    );
    expect(r.labelFor(thu), 'كل خميس وجمعة');
    expect(r.firstOn(const Day(2026, 1, 4)), const Day(2026, 1, 8));
    expect(
      const RepeatChoice(Repeat.weekly, {DateTime.thursday})
          .movedTo(const Day(2026, 1, 2))
          .labelFor(const Day(2026, 1, 2)),
      'كل جمعة',
    );
    expect(RepeatChoice.once.labelFor(thu), 'مرة وحدة');
  });
}
