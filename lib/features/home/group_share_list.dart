part of 'sharing_page.dart';

// ---------------------------------------------------------------------------
// «شارك قائمة موجودة» (umar 2026-12-28): قائمة جهّزتها في «حقيبتي» تنزل
// للمجموعة نسخة منها، بعد معاينة اللي بيشوفونه. تعديلاتك بعدها ما تنتقل.
// رقم قائمتك ينحفظ في بطاقة النسخة (src)، عشان ما ننشرها مرتين.
// ---------------------------------------------------------------------------

/// ينشر قائمة كاملة بأغراضها (الاسم، الكمية، السعر). يرجّع رقم بطاقتها.
Future<String?> publishList(
  GroupsController ctrl,
  String groupId, {
  required String name,
  required bool priced,
  required List<(String, int, num?)> items,
  String? src,
}) async {
  final id = await ctrl.add(groupId, SharedKind.shop, {
    'list': 'own',
    'text': name,
    'view': priced ? 'priced' : 'quick',
    'src': ?src,
  });
  if (id == null) return null;
  // الأحدث يطلع فوق: نرسلها بالعكس عشان تبقى بترتيبك.
  await ctrl.addMany(groupId, SharedKind.shop, [
    for (final (k, (text, qty, price)) in items.indexed.toList().reversed)
      {'text': text, 'l': id, 's': k, if (qty > 1) 'q': qty, 'p': ?price},
  ]);
  return id;
}

/// نسخة قائمتك المنشورة في المجموعة وباقي فيها أغراض. اللي خلصت ما تمنعك
/// تنشر قائمتك من جديد المرة الجاية.
GroupList? sharedCopyOf(
  GroupsSnapshot s,
  String groupId,
  String myListId,
  Day today,
) => groupListsOf(s, groupId, today)
    .where((l) => l.header?.payload['src'] == myListId && l.left.isNotEmpty)
    .firstOrNull;

/// «قوائمي الجاهزة»: تختار وحدة وتشوف معاينتها.
Future<void> pickMyListToShare(
  BuildContext context,
  WidgetRef ref,
  Group g,
) async {
  final lists = shopListsOf(ref.read(appDataProvider).meta);
  final snap = ref.read(groupsProvider).snap;
  final today = ref.read(todayProvider);
  final pick = await showAppSheet<ShopList>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHeader('قوائمي الجاهزة', subtitle: 'من «حقيبتي»'),
            if (lists.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'ما عندك قوائم جاهزة. جهّزها في «حقيبتي»، أو ابدأ بقائمة سريعة هنا.',
                  style: T.body.copyWith(color: ctx.c.ink2),
                ),
              ),
            for (final l in lists)
              _AddRow(
                icon: Icons.checklist_rtl,
                title: l.title,
                sub: [
                  l.openCount == 0
                      ? 'فاضية'
                      : nums(
                          l.openCount == 1
                              ? 'غرض واحد'
                              : countOf(
                                  l.openCount,
                                  'غرض',
                                  'أغراض',
                                  two: 'غرضين',
                                ),
                        ),
                  if (sharedCopyOf(snap, g.id, l.id, today) != null)
                    'مشتركة مع ${g.name}',
                ].join(' · '),
                onTap: () => Navigator.pop(ctx, l),
              ),
          ],
        ),
      ),
    ),
  );
  if (pick == null || !context.mounted) return;
  await _previewOrOpen(context, ref, g, pick);
}

/// من القائمة نفسها في «حقيبتي»: تختار المجموعة ثم المعاينة.
Future<void> shareMyList(
  BuildContext context,
  WidgetRef ref,
  ShopList list,
) async {
  final groups = [
    for (final g in ref.read(groupsProvider).snap.groups)
      if (g.has(GroupFeature.shop)) g,
  ];
  if (groups.isEmpty) {
    toast(
      context,
      'ما عندك مجموعة فيها مقاضي. ابدأها من «مشاركة».',
      actionLabel: 'مشاركة',
      onAction: () => openSharing(context),
    );
    return;
  }
  final g = groups.length == 1
      ? groups.single
      : await showAppSheet<Group>(
          context: context,
          useRootNavigator: true,
          isScrollControlled: true,
          builder: (ctx) => SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SheetHeader('مع مين تشاركها؟', subtitle: list.title),
                  for (final g in groups)
                    _AddRow(
                      icon: groupIcon(g),
                      title: g.name,
                      sub: [
                        for (final m in g.members.take(4)) m.name,
                      ].join('، '),
                      onTap: () => Navigator.pop(ctx, g),
                    ),
                ],
              ),
            ),
          ),
        );
  if (g == null || !context.mounted) return;
  await _previewOrOpen(context, ref, g, list);
}

Future<void> _previewOrOpen(
  BuildContext context,
  WidgetRef ref,
  Group g,
  ShopList l,
) async {
  final copy = sharedCopyOf(
    ref.read(groupsProvider).snap,
    g.id,
    l.id,
    ref.read(todayProvider),
  );
  if (copy != null) {
    toast(context, '«${l.title}» مشتركة مع «${g.name}» من قبل. هذي بطاقتها.');
    await openSharedItem(context, ref, g.id, copy.id);
    return;
  }
  if (l.open.isEmpty) {
    toast(context, '«${l.title}» فاضية. أضف لها أغراض أول.');
    return;
  }
  pushPage(context, ShareListPage(groupId: g.id, list: l));
}

/// المعاينة: نفس اللي بيشوفونه بالضبط، ثم «أضف للمجموعة».
class ShareListPage extends ConsumerStatefulWidget {
  const ShareListPage({super.key, required this.groupId, required this.list});
  final String groupId;
  final ShopList list;
  @override
  ConsumerState<ShareListPage> createState() => _ShareListPageState();
}

class _ShareListPageState extends ConsumerState<ShareListPage> {
  Future<void> _publish() async {
    final l = widget.list;
    final id = await publishList(
      ref.read(groupsProvider.notifier),
      widget.groupId,
      name: l.title,
      priced: l.open.any((i) => i.price != null),
      items: [for (final i in l.open) (i.title, i.qty, i.price)],
      src: l.id,
    );
    if (id == null || !mounted) return;
    final nav = Navigator.of(context)..pop();
    if (nav.context.mounted) {
      await openSharedItem(nav.context, ref, widget.groupId, id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final l = widget.list;
    final g = ref
        .watch(groupsProvider.select((s) => s.snap))
        .group(widget.groupId);
    if (g == null) return Scaffold(appBar: AppBar());
    final priced = l.open.any((i) => i.price != null);
    return Scaffold(
      appBar: AppBar(
        title: _TitleSub(l.title, 'معاينة قبل النشر في «${g.name}»'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                children: [
                  Text(
                    priced
                        ? 'أعضاء «${g.name}» بيشوفون هالأغراض وأسعارها'
                        : 'أعضاء «${g.name}» بيشوفون هالأغراض',
                    style: T.body.copyWith(color: c.ink2),
                  ),
                  const SizedBox(height: 10),
                  MCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Column(
                      children: [
                        for (final (k, i) in l.open.indexed)
                          Container(
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            decoration: BoxDecoration(
                              border: k == 0
                                  ? null
                                  : Border(top: BorderSide(color: c.line)),
                            ),
                            child: Row(
                              children: [
                                Expanded(child: Text(i.title, style: T.body)),
                                if (i.qty > 1 || priced)
                                  SizedBox(
                                    width: 48,
                                    child: Text(
                                      nums('× ${i.qty}'),
                                      style: T.meta.copyWith(color: c.muted),
                                    ),
                                  ),
                                if (priced)
                                  SizedBox(
                                    width: 84,
                                    child: Text(
                                      i.lineTotal == null
                                          ? 'بلا سعر'
                                          : riyals(i.lineTotal!),
                                      textAlign: TextAlign.end,
                                      style: T.label.copyWith(
                                        color: i.lineTotal == null
                                            ? c.muted
                                            : c.ink,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (priced) ...[
                    const SizedBox(height: 12),
                    _TotalLine(
                      rows: [for (final i in l.open) (i.price, i.qty)],
                    ),
                  ],
                  const SizedBox(height: 14),
                  const NoteLine(
                    'تنزل نسخة للمجموعة. قائمتك في «حقيبتي» تبقى لك، وتعديلاتك فيها بعدين ما توصلهم، ولا ميزانيتك.',
                    icon: Icons.lock_outline,
                  ),
                ],
              ),
            ),
            SaveBar(label: 'أضف للمجموعة', onSave: _publish),
          ],
        ),
      ),
    );
  }
}
