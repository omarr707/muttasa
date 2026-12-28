import 'package:flutter_test/flutter_test.dart';
import 'package:muttasa/features/home/groups.dart';
import 'package:muttasa/features/home/sharing_page.dart';
import 'package:schedule_core/schedule_core.dart';

const g = Group(
  id: 'g',
  kind: GroupKind.home,
  name: 'بيتنا',
  members: [
    Member(userId: 'me', name: 'أنا'),
    Member(userId: 'n', name: 'نورة'),
  ],
);
const today = Day(2026, 11, 26);

SharedItem it(
  String id,
  SharedKind k,
  int minute, {
  String by = 'n',
  String? doneBy,
  Map<String, Object?> p = const {},
}) => SharedItem(
  id: id,
  groupId: 'g',
  kind: k,
  payload: {'text': id, ...p},
  by: by,
  at: DateTime.utc(2026, 11, 26, 9, minute),
  doneBy: doneBy,
  doneAt: doneBy == null ? null : DateTime.utc(2026, 11, 26, 9, 59),
);

int unread(List<SharedItem> items, Map<String, String> meta) => unreadOf(
  GroupsSnapshot(groups: const [g], items: items),
  g,
  'me',
  meta,
  today,
);

void main() {
  test('الجديد: بطاقات غيرك بس، والقائمة شي واحد مهما كثرت أغراضها', () {
    final items = [
      it('a', SharedKind.poll, 1),
      it('mine', SharedKind.poll, 2, by: 'me'),
      it('c', SharedKind.comment, 3, p: {'on': 'mine'}),
      it('r1', SharedKind.request, 4),
      it('r2', SharedKind.request, 5),
      it('r3', SharedKind.request, 6, doneBy: 'me'),
      it('s1', SharedKind.shop, 7),
      it('s2', SharedKind.shop, 8),
    ];
    // تصويت، طلبين مفتوحين، وقائمة.
    expect(unread(items, {}), 4);
  });

  test('كل اللي قبل آخر مرة مقروء، والبطاقة المقروءة لحالها ما تنحسب', () {
    final items = [
      it('a', SharedKind.poll, 1),
      it('b', SharedKind.poll, 10),
      it('s1', SharedKind.shop, 12),
    ];
    final meta = {
      groupSeenKey('g'): DateTime.utc(2026, 11, 26, 9, 5).toIso8601String(),
    };
    expect(unread(items, meta), 2);
    meta[groupReadKey('g')] = '{"b":"2026-11-26T09:10:00.000Z"}';
    expect(unread(items, meta), 1);
    // غرض جديد في قائمة مقروءة يرجّعها جديدة.
    meta[groupReadKey('g')] =
        '{"b":"2026-11-26T09:10:00.000Z","list:main":"2026-11-26T09:12:00.000Z"}';
    expect(unread(items, meta), 0);
    expect(unread([...items, it('s2', SharedKind.shop, 15)], meta), 1);
  });

  test('ترتيب البطاقات: الأقدم فوق والجديد تحت', () {
    final feed = feedOf(
      GroupsSnapshot(
        groups: const [g],
        items: [
          it('b', SharedKind.poll, 9),
          it('a', SharedKind.poll, 1),
          it('s1', SharedKind.shop, 5),
        ],
      ),
      'g',
      today,
    );
    expect([for (final e in feed) e.id], ['a', 'list:$mainListId', 'b']);
  });

  test('قائمة انتشرت دفعة وحدة تبقى بترتيب صاحبها', () {
    final snap = GroupsSnapshot(
      groups: const [g],
      items: [
        it('h', SharedKind.shop, 1, p: {'list': 'own', 'src': 'm1'}),
        for (final n in [2, 0, 1])
          it('i$n', SharedKind.shop, 1, p: {'l': 'h', 's': n}),
      ],
    );
    final l = groupListsOf(snap, 'g', today).single;
    expect([for (final i in l.left) i.id], ['i0', 'i1', 'i2']);
    expect(sharedCopyOf(snap, 'g', 'm1', today)?.id, 'h');
    expect(sharedCopyOf(snap, 'g', 'm2', today), isNull);
  });
}
