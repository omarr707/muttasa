// يشتغل فعليًا بـ: flutter test test/plus_offer_test.dart --dart-define=TESTERS_FREE=false
import 'package:flutter_test/flutter_test.dart';
import 'package:muttasa/features/progress/plus_offer.dart';
import 'package:muttasa/services/plus.dart';
import 'package:schedule_core/schedule_core.dart';

void main() {
  final since = DateTime(2026, 12, 1, 9);
  final meta = {
    plusProductKey: plusMonthly,
    plusSinceKey: since.toIso8601String(),
  };

  test('تذكير نهاية التجربة قبلها بيومين', () {
    final n = plusNotifications(meta, const Day(2026, 12, 2));
    if (testersFree) {
      expect(n, isEmpty);
      return;
    }
    expect(n.single.date, const Day(2026, 12, 6));
    expect(plusNotifications(meta, const Day(2026, 12, 7)), isEmpty);
  });

  test('كم باقي على التجربة', () {
    final left = plusTrialDaysLeft(meta, DateTime(2026, 12, 6, 12));
    expect(left, testersFree ? isNull : 2);
    expect(plusTrialDaysLeft(meta, DateTime(2026, 12, 20)), isNull);
  });
}
