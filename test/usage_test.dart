import 'package:flutter_test/flutter_test.dart';
import 'package:muttasa/core/usage.dart';
import 'package:muttasa/features/search/search_page.dart';
import 'package:muttasa/services/review.dart';

void main() {
  const items = ['a', 'b', 'c', 'd'];
  test('قبل 3 استعمالات يبقى الترتيب الأصلي', () {
    final meta = {'use.x': '{"d":2}'};
    expect(byUsage(meta, 'x', items, (s) => s), items);
  });
  test('الأكثر استعمالًا أول، والتعادل بالترتيب الأصلي', () {
    final meta = {'use.x': '{"d":3,"c":1,"b":1}'};
    expect(byUsage(meta, 'x', items, (s) => s), ['d', 'b', 'c', 'a']);
  });
  test('الكبار: المستعمل أول ثم الأساسي', () {
    final meta = {'use.x': '{"d":5}'};
    expect(topUsed(meta, 'x', items, 3, {'a', 'b', 'c'}), {'d', 'a', 'b'});
    expect(topUsed(const {}, 'x', items, 3, {'a', 'b'}), {'a', 'b'});
  });
  test('بيانات خربانة ما تكسر', () {
    expect(byUsage({'use.x': 'oops'}, 'x', items, (s) => s), items);
  });
  test('طلب التقييم: بعد أسبوع، أسبوع قوي، ومرة كل 120 يوم', () {
    expect(
      ReviewAsk.due(daysSinceJoin: 3, daysSinceAsked: null, strongWeek: true),
      isFalse,
    );
    expect(
      ReviewAsk.due(daysSinceJoin: 9, daysSinceAsked: null, strongWeek: false),
      isFalse,
    );
    expect(
      ReviewAsk.due(daysSinceJoin: 9, daysSinceAsked: null, strongWeek: true),
      isTrue,
    );
    expect(
      ReviewAsk.due(daysSinceJoin: 90, daysSinceAsked: 60, strongWeek: true),
      isFalse,
    );
    expect(
      ReviewAsk.due(daysSinceJoin: 200, daysSinceAsked: 130, strongWeek: true),
      isTrue,
    );
  });
  test('البحث يتجاهل الهمزات والتشكيل والتاء المربوطة', () {
    expect(matchesQuery('أسامة', 'اسامه'), isTrue);
    expect(matchesQuery('المشيّ بعد العصر', 'مشي عصر'), isTrue);
    expect(matchesQuery('قراءة', 'مشي'), isFalse);
    expect(matchesQuery('أي شي', '  '), isFalse);
  });
}
