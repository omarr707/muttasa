part of 'sharing_page.dart';

// ---------------------------------------------------------------------------
// الجديد والمقروء (umar 2026-12-28): الجديد بطاقات من غيرك ما وصلت لها.
// البطاقة تنقرأ لما تطلع قدامك في المجموعة، أو بـ«تحديد الكل كمقروء».
// «بانتظار ردّك» شي ثاني: يبقى لين ترد، حتى لو شفت البطاقة.
//
// كله على جهازك بس: «grp.seen» = كل اللي قبله مقروء، و«grp.read» = بطاقات
// انقرت بعده. نقارن بوقت السيرفر للبطاقة نفسها، مو ساعة الجوال.
// ---------------------------------------------------------------------------

/// بطاقة في صفحة المجموعة، وكل العناصر اللي تنتمي لها.
class FeedEntry {
  const FeedEntry(
    this.id,
    this.at,
    this.item,
    this.items, {
    this.list,
    this.last,
  });
  final String id;

  /// آخر إضافة فيها (ترتيبها في المجموعة).
  final DateTime at;
  final SharedItem item;
  final List<SharedItem> items;
  final GroupList? list;

  /// آخر غرض انضاف في القائمة (مين ومتى).
  final SharedItem? last;

  Set<String> get ids => {for (final i in items) i.id};

  /// آخر شي من غيرك فيها. اللي منك وقته من ساعة جوالك لين يوصل السيرفر،
  /// فما نقيس عليه المقروء.
  DateTime? lastFromOthers(String? me) {
    DateTime? t;
    for (final i in items) {
      if (i.by != me && (t == null || i.at.isAfter(t))) t = i.at;
    }
    return t;
  }
}

/// بطاقات المجموعة، الأقدم فوق والجديد تحت. كل طلب بطاقة،
/// وكل قائمة بطاقة وحدة مهما كثرت أغراضها.
List<FeedEntry> feedOf(GroupsSnapshot snap, String groupId, Day today) {
  SharedItem latest(List<SharedItem> l) =>
      l.reduce((a, b) => b.at.isAfter(a.at) ? b : a);
  final out = <FeedEntry>[];
  final byList = <String, List<SharedItem>>{};
  for (final i in snap.of(groupId, SharedKind.shop)) {
    (byList[listIdOf(i, snap)] ??= []).add(i);
  }
  for (final l in groupListsOf(snap, groupId, today)) {
    final mine = byList[l.id];
    if (mine == null) continue;
    // قائمة ما فيها شي باقي ولا انشرى اليوم وما لها بطاقة: تاريخ بس.
    if (l.header == null && l.total == 0) continue;
    final last = latest(mine);
    out.add(
      FeedEntry(
        'list:${l.id}',
        last.at,
        l.header ?? last,
        mine,
        list: l,
        last: last,
      ),
    );
  }
  for (final i in snap.items) {
    if (i.groupId != groupId) continue;
    switch (i.kind) {
      case SharedKind.comment || SharedKind.cheer || SharedKind.shop:
        continue;
      case SharedKind.request:
        // المكتمل يبقى يومه، وبعده في «المكتملة».
        final t = i.doneAt;
        if (i.done && (t == null || Day.fromDateTime(t.toLocal()) != today)) {
          continue;
        }
        out.add(FeedEntry(i.id, i.at, i, [i]));
      case SharedKind.challenge:
        final ch = sharedChallengeOf(i, today);
        // النتيجة تبقى أسبوع بعد ما يخلص.
        if (ch == null || today.difference(ch.end) > 7) continue;
        out.add(FeedEntry(i.id, i.at, i, [i]));
      default:
        out.add(FeedEntry(i.id, i.at, i, [i]));
    }
  }
  return out..sort((a, b) {
    final t = a.at.compareTo(b.at);
    return t != 0 ? t : a.id.compareTo(b.id);
  });
}

/// وش انقرأ في مجموعة.
class ReadState {
  ReadState._(this.seen, this.cards);
  factory ReadState.of(Map<String, String> meta, String groupId) {
    final cards = <String, DateTime>{};
    try {
      final j = jsonDecode(meta[groupReadKey(groupId)] ?? '{}') as Map;
      for (final e in j.entries) {
        final t = DateTime.tryParse('${e.value}');
        if (t != null) cards['${e.key}'] = t;
      }
    } catch (_) {}
    return ReadState._(
      DateTime.tryParse(meta[groupSeenKey(groupId)] ?? ''),
      cards,
    );
  }
  final DateTime? seen;
  final Map<String, DateTime> cards;

  /// كم شي جديد في البطاقة. القائمة شي واحد مهما كثرت
  /// أغراضها. اللي خلص قبل ما تشوفه ما ينحسب.
  int unreadIn(FeedEntry e, String? me) {
    final read = cards[e.id];
    final n = e.items.where((i) {
      if (i.by == me || i.done) return false;
      if (seen != null && !i.at.isAfter(seen!)) return false;
      return read == null || i.at.isAfter(read);
    }).length;
    return e.list != null && n > 1 ? 1 : n;
  }
}

/// عدد الجديد في المجموعة.
int unreadOf(
  GroupsSnapshot s,
  Group g,
  String? me,
  Map<String, String> meta,
  Day today,
) {
  final r = ReadState.of(meta, g.id);
  return feedOf(s, g.id, today).fold(0, (n, e) => n + r.unreadIn(e, me));
}

/// يعلّم [read] مقروءة. لو ما بقى جديد يرجع كله لوقت واحد (grp.seen).
Future<void> markRead(
  AppController data,
  Map<String, String> meta,
  String groupId,
  List<FeedEntry> feed,
  Iterable<FeedEntry> read,
  String? me,
) async {
  if (feed.isEmpty) return;
  final r = ReadState.of(meta, groupId);
  for (final e in read) {
    final t = e.lastFromOthers(me);
    if (t != null) r.cards[e.id] = t;
  }
  if (feed.every((e) => r.unreadIn(e, me) == 0)) {
    var top = r.seen;
    for (final e in feed) {
      final t = e.lastFromOthers(me);
      if (t != null && (top == null || t.isAfter(top))) top = t;
    }
    if (top == null) return;
    await data.setMeta(groupSeenKey(groupId), top.toUtc().toIso8601String());
    if (meta.containsKey(groupReadKey(groupId))) {
      await data.deleteMeta(groupReadKey(groupId));
    }
    return;
  }
  final alive = {for (final e in feed) e.id};
  await data.setMeta(
    groupReadKey(groupId),
    jsonEncode({
      for (final e in r.cards.entries)
        if (alive.contains(e.key)) e.key: e.value.toUtc().toIso8601String(),
    }),
  );
}

/// «تحديد الكل كمقروء».
Future<void> markGroupsRead(
  BuildContext context,
  WidgetRef ref,
  Iterable<Group> groups,
) async {
  final ctrl = ref.read(groupsProvider.notifier);
  final data = ref.read(appDataProvider.notifier);
  final snap = ref.read(groupsProvider).snap;
  final today = ref.read(todayProvider);
  for (final g in groups) {
    final feed = feedOf(snap, g.id, today);
    final meta = ref.read(appDataProvider).meta;
    await markRead(data, meta, g.id, feed, feed, ctrl.myId);
  }
  if (!context.mounted) return;
  toast(
    context,
    ctrl.pending().isEmpty
        ? 'كله صار مقروء.'
        : 'كله صار مقروء. «بانتظار ردّك» يبقى لين ترد.',
  );
}
