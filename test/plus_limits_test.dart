import 'package:flutter_test/flutter_test.dart';
import 'package:muttasa/features/routine/preview.dart' show countsAsHabit;
import 'package:muttasa/features/settings/plus_page.dart';

void main() {
  test('حدود المجاني', () {
    expect(FreeLimit.habits.max, 5);
    expect(FreeLimit.goals.max, 1);
    expect(FreeLimit.shopLists.max, 1);
    expect(FreeLimit.people.max, 5);
    expect(freeLogDays, 30);
  });

  test('مهام البيت والعناية ما تنحسب عادات', () {
    expect(countsAsHabit('habit:walk'), isTrue);
    expect(countsAsHabit('habit:x1'), isTrue);
    expect(countsAsHabit('habit:laundry'), isFalse);
    expect(countsAsHabit('care:barber'), isFalse);
    expect(countsAsHabit('car:wash'), isFalse);
  });
}
