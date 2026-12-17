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
}
