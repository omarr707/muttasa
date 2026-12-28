import 'package:flutter_test/flutter_test.dart';
import 'package:muttasa/features/home/groups.dart';
import 'package:muttasa/features/home/sharing_page.dart';
import 'package:schedule_core/schedule_core.dart';

void main() {
  const today = Day(2026, 11, 26);
  SharedItem shop(
    String id,
    Map<String, Object?> p, {
    int h = 8,
    DateTime? doneAt,
  }) => SharedItem(
    id: id,
    groupId: 'g',
    kind: SharedKind.shop,
    payload: p,
    by: 'n',
    at: DateTime(2026, 11, 26, h),
    doneBy: doneAt == null ? null : 'n',
    doneAt: doneAt,
  );

  test('الأغراض القديمة في «المقاضي»، وكل قائمة بأغراضها', () {
    final s = GroupsSnapshot(
      items: [
        shop('a', {'text': 'خبز'}),
        shop('t', {'text': 'الرحلة', 'list': 'own', 'view': 'priced'}),
        shop('b', {'text': 'فحم', 'l': 't', 'q': 2, 'p': 18}),
        // قائمتها ما وصلت: ما تضيع.
        shop('c', {'text': 'ثلج', 'l': 'gone'}),
      ],
    );
    final ls = groupListsOf(s, 'g', today);
    expect([for (final l in ls) l.name], ['المقاضي', 'الرحلة']);
    expect({for (final i in ls[0].left) i.id}, {'a', 'c'});
    expect(ls[1].priced, isTrue);
    expect(ls[1].left.single.lineTotal, 36);
    expect(listIdOf(s.items.last, s), mainListId);
  });

  test('«اشتروها اليوم»: بعد آخر «خلّصت التسوّق» بس', () {
    final s = GroupsSnapshot(
      items: [
        shop('m', {
          'text': '',
          'list': 'main',
          'fin': DateTime(2026, 11, 26, 12).toIso8601String(),
        }),
        shop('a', {'text': 'خبز'}, doneAt: DateTime(2026, 11, 26, 11)),
        shop('b', {'text': 'بيض'}, doneAt: DateTime(2026, 11, 26, 13)),
        shop('c', {'text': 'رز'}, doneAt: DateTime(2026, 11, 25, 13)),
        shop('d', {'text': 'ماء'}),
      ],
    );
    final l = groupListsOf(s, 'g', today).single;
    expect([for (final i in l.bought) i.id], ['b']);
    expect(l.status, '1 باقية من 2');
  });

  test('المجموع: المعروف مع غرض بلا سعر', () {
    expect(totalOf([(18, 2), (43, 2)]), ('المجموع', '122 ر.س'));
    expect(totalOf([(18, 2), (43, 2), (null, 1)]), (
      'المجموع المعروف',
      '122 ر.س · غرض بلا سعر',
    ));
    expect(totalOf([(null, 1)]).$2, 'ما فيه أسعار للحين');
    expect(parsePrice('١٢٫٥'), 12.5);
    expect(parsePrice('abc'), isNull);
  });
}
