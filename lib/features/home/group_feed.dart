part of 'sharing_page.dart';

// ---------------------------------------------------------------------------
// «مشاركة» بتوزيع الواتساب (umar 2026-12-25): قائمة مجموعاتك بآخر شي صار
// وعدد الجديد، و«+» فوق لمجموعة جديدة. داخل المجموعة: كل شي بطاقة لها فعل
// (طلب، مناسبة، تصويت، جدول أدوار، تحدي)، مرتبة بالوقت مثل المحادثة،
// وبطاقاتك على الطرف الثاني. وتحت «+» تشارك منه أي شي.
// ---------------------------------------------------------------------------

/// وقت البطاقة في القائمة: آخر شي صار فيها (أضافها أحد أو خلّصها).
DateTime _whenOf(SharedItem i) =>
    i.doneAt != null && i.doneAt!.isAfter(i.at) ? i.doneAt! : i.at;

SharedItem? lastActivity(GroupsSnapshot s, String groupId) {
  SharedItem? best;
  for (final i in s.items) {
    if (i.groupId != groupId) continue;
    if (best == null || _whenOf(i).isAfter(_whenOf(best))) best = i;
  }
  return best;
}

/// سطر المعاينة تحت اسم المجموعة: «سعد: جيب حليب»، «أنت: تصويت…».
String previewOf(SharedItem i, Group g, String? me) {
  final who = i.by == me ? 'أنت' : g.nameOf(i.by);
  final what = switch (i.kind) {
    SharedKind.request =>
      i.done ? '${g.nameOf(i.doneBy)} سوّى «${i.text}» ✓' : 'طلب: ${i.text}',
    SharedKind.shop => 'المقاضي: ${i.text}',
    SharedKind.event => 'مناسبة: ${i.text}',
    SharedKind.challenge => 'تحدي: ${i.payload['title'] ?? ''}',
    SharedKind.cheer => 'كفو 👏',
    SharedKind.poll => 'تصويت: ${i.payload['q'] ?? ''}',
    SharedKind.rota => 'جدول: ${i.payload['title'] ?? ''}',
    SharedKind.comment => i.text,
  };
  if (i.kind == SharedKind.request && i.done) return what;
  return '$who: $what';
}

/// عدد الجديد: اللي أضافوه غيرك بعد آخر مرة فتحت المجموعة.
int unreadOf(
  GroupsSnapshot s,
  String groupId,
  String? me,
  Map<String, String> meta,
) {
  final seen = DateTime.tryParse(meta[groupSeenKey(groupId)] ?? '');
  var n = 0;
  for (final i in s.items) {
    if (i.groupId != groupId || i.by == me) continue;
    if (seen == null || i.at.isAfter(seen)) n++;
  }
  return n;
}

/// «3:40 م»، «أمس»، «الأحد»، أو التاريخ.
String agoLabel(DateTime t, Day today) {
  final l = t.toLocal();
  final d = Day.fromDateTime(l);
  if (d == today) return fmtTime(l.hour * 60 + l.minute);
  if (d == today.add(-1)) return 'أمس';
  if (today.difference(d) < 7) return arabicWeekdays[d.weekday]!;
  return nums('${d.day}/${d.month}');
}

class SharingPage extends ConsumerStatefulWidget {
  const SharingPage({super.key});
  @override
  ConsumerState<SharingPage> createState() => _SharingPageState();
}

class _SharingPageState extends ConsumerState<SharingPage> {
  String _q = '';

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      await ref.read(groupsProvider.notifier).refresh();
      if (ref.read(groupsRemoteProvider) == null || !mounted) return;
      unawaited(PushService.instance.register());
      // رابط دعوة وصل قبل تسجيل الدخول.
      final code = ref.read(appDataProvider).meta[pendingInviteKey];
      if (code != null && mounted) {
        await joinGroupFlow(context, ref, code: code);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final remote = ref.watch(groupsRemoteProvider);
    final st = ref.watch(groupsProvider);
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final today = ref.watch(todayProvider);
    final me = remote?.myId;
    final groups = [...st.snap.groups]
      ..sort((a, b) {
        final x = lastActivity(st.snap, a.id);
        final y = lastActivity(st.snap, b.id);
        if (x == null || y == null) return x == null ? 1 : -1;
        return _whenOf(y).compareTo(_whenOf(x));
      });
    final shown = _q.trim().isEmpty
        ? groups
        : groups.where((g) => matchesQuery(g.name, _q.trim())).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('مشاركة'),
        actions: [
          if (remote != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: IconButton.filledTonal(
                tooltip: 'مجموعة جديدة',
                onPressed: () => showNewGroupSheet(context, ref),
                icon: const Icon(Icons.add_rounded),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => ref.read(groupsProvider.notifier).refresh(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(0, 4, 0, 40),
            children: [
              if (st.error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: NoteLine(st.error!, color: c.amber),
                ),
              if (remote == null)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: _SignIn(),
                )
              else if (!st.loaded && st.loading)
                const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (groups.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: _NewGroupBody(
                    intro:
                        'تشارك أهلك وأصحابك اللي تختاره بس: طلبات، مقاضي، مناسبات، تصويت، جدول أدوار، أو تحديات. يومك نفسه يبقى لك.',
                    onPick: (t) =>
                        pushPage(context, GroupSetupPage(template: t)),
                    onJoin: () => joinGroupFlow(context, ref),
                  ),
                )
              else ...[
                _PendingStrip(
                  items: ref.read(groupsProvider.notifier).pending(),
                  showGroup: true,
                ),
                if (groups.length >= 4)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                    child: TextField(
                      onChanged: (v) => setState(() => _q = v),
                      decoration: const InputDecoration(
                        hintText: 'دوّر في مجموعاتك',
                        prefixIcon: Icon(Icons.search),
                        isDense: true,
                      ),
                    ),
                  ),
                for (final g in shown)
                  _GroupRow(
                    group: g,
                    last: lastActivity(st.snap, g.id),
                    unread: unreadOf(st.snap, g.id, me, meta),
                    me: me,
                    today: today,
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// صف مجموعة مثل محادثة الواتساب.
class _GroupRow extends ConsumerWidget {
  const _GroupRow({
    required this.group,
    required this.last,
    required this.unread,
    required this.me,
    required this.today,
  });
  final Group group;
  final SharedItem? last;
  final int unread;
  final String? me;
  final Day today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final sub = last == null
        ? nums(
            '${group.members.length} ${group.members.length == 1 ? 'شخص' : 'أشخاص'} · ابدأ بـ «+»',
          )
        : nums(previewOf(last!, group, me));
    return InkWell(
      onTap: () => pushPage(context, GroupPage(groupId: group.id)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            IconSquare(
              groupIcon(group),
              bg: c.accentSoft,
              fg: c.accent,
              size: 48,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    group.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.cardTitle,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.meta.copyWith(
                      color: unread > 0 ? c.ink2 : c.muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (last != null)
                  Text(
                    agoLabel(_whenOf(last!), today),
                    style: T.micro.copyWith(
                      color: unread > 0 ? c.now : c.muted,
                    ),
                  ),
                const SizedBox(height: 6),
                if (unread > 0)
                  Container(
                    constraints: const BoxConstraints(minWidth: 22),
                    height: 22,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.now,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Text(
                      nums('$unread'),
                      style: T.micro.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  )
                else
                  const SizedBox(height: 22),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// «+»: مجموعة جديدة من قالب، أو «عندي كود».
Future<void> showNewGroupSheet(BuildContext context, WidgetRef ref) async {
  final pick = await showAppSheet<Object>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: _NewGroupBody(
          onPick: (t) => Navigator.pop(ctx, t),
          onJoin: () => Navigator.pop(ctx, 'join'),
        ),
      ),
    ),
  );
  if (!context.mounted) return;
  if (pick is GroupTemplate) {
    final me = ref.read(groupsRemoteProvider)?.myId;
    final mine = ref
        .read(groupsProvider)
        .snap
        .groups
        .where((g) => g.ownerId == me)
        .length;
    if (!await withinFreeLimit(context, ref, FreeLimit.groups, mine)) return;
    if (!context.mounted) return;
    pushPage(context, GroupSetupPage(template: pick));
  } else if (pick == 'join') {
    await joinGroupFlow(context, ref);
  }
}

class _NewGroupBody extends StatelessWidget {
  const _NewGroupBody({required this.onPick, required this.onJoin, this.intro});
  final ValueChanged<GroupTemplate> onPick;
  final VoidCallback onJoin;
  final String? intro;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetHeader(
          'مجموعة جديدة',
          subtitle: 'اختر قالب، وتقدر تغيّر أقسامه',
        ),
        if (intro != null) ...[
          Text(intro!, style: T.body.copyWith(color: c.ink2)),
          const SizedBox(height: 12),
        ],
        _Templates(onPick: onPick),
        const SizedBox(height: 12),
        MCard(
          onTap: onJoin,
          child: Row(
            children: [
              Icon(Icons.pin_outlined, color: c.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'عندي كود: انضم لمجموعة',
                  style: T.cardTitle.copyWith(color: c.accent),
                ),
              ),
              const EnterChevron(),
            ],
          ),
        ),
      ],
    );
  }
}

/// داخل المجموعة: البطاقات بالوقت مثل المحادثة، و«+» تحت.
class GroupPage extends ConsumerStatefulWidget {
  const GroupPage({super.key, required this.groupId});
  final String groupId;
  @override
  ConsumerState<GroupPage> createState() => _GroupPageState();
}

class _GroupPageState extends ConsumerState<GroupPage> {
  late final AppController _data = ref.read(appDataProvider.notifier);

  void _markSeen() => _data.setMeta(
    groupSeenKey(widget.groupId),
    DateTime.now().toUtc().toIso8601String(),
  );

  @override
  void initState() {
    super.initState();
    Future.microtask(_markSeen);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final st = ref.watch(groupsProvider);
    // وصل جديد وأنت فاتحها: انحسب مقروء.
    ref.listen(groupsProvider, (_, _) => _markSeen());
    final snap = st.snap;
    final group = snap.groups.where((g) => g.id == widget.groupId).firstOrNull;
    if (group == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: st.loading
              ? const CircularProgressIndicator()
              : const Text('المجموعة ما عادت موجودة', style: T.body),
        ),
      );
    }
    final me = ref.watch(groupsRemoteProvider)?.myId;
    final today = ref.watch(todayProvider);
    final entries = _feed(snap, group);
    final names = [
      for (final m in group.members) m.userId == me ? 'أنت' : m.name,
    ].join('، ');
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            IconSquare(
              groupIcon(group),
              bg: c.accentSoft,
              fg: c.accent,
              size: 36,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(group.name, style: T.cardTitle),
                  Text(
                    names,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.micro.copyWith(color: c.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'ادعُ',
            onPressed: () => showInvite(context, ref, group.id),
            icon: const Icon(Icons.person_add_alt),
          ),
          PopupMenuButton<String>(
            tooltip: 'خيارات',
            onSelected: (v) => switch (v) {
              'edit' => pushPage(context, GroupSetupPage(group: group)),
              'notify' => showGroupNotifySheet(context, ref, group),
              'leave' => _leave(context, group),
              _ => null,
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'notify', child: Text('الإشعارات والحجب')),
              PopupMenuItem(value: 'edit', child: Text('وش تتشاركون؟')),
              PopupMenuItem(value: 'leave', child: Text('اطلع من المجموعة')),
            ],
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(child: _Composer(group: group)),
      body: Column(
        children: [
          if (st.error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: NoteLine(st.error!, color: c.amber),
            ),
          _PendingStrip(
            items: ref.read(groupsProvider.notifier).pending(group.id),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => ref.read(groupsProvider.notifier).refresh(),
              child: entries.isEmpty
                  ? ListView(
                      padding: const EdgeInsets.all(24),
                      children: [
                        const SizedBox(height: 40),
                        Icon(Icons.forum_outlined, size: 44, color: c.muted),
                        const SizedBox(height: 10),
                        Text(
                          'ما فيه شي للحين. اضغط «+» تحت وشارك طلب، مناسبة، تصويت أو جدول أدوار.',
                          textAlign: TextAlign.center,
                          style: T.body.copyWith(color: c.ink2),
                        ),
                      ],
                    )
                  : ListView.builder(
                      reverse: true,
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                      itemCount: entries.length,
                      itemBuilder: (_, k) {
                        final e = entries[entries.length - 1 - k];
                        final prev = entries.length - 2 - k >= 0
                            ? entries[entries.length - 2 - k]
                            : null;
                        final day = Day.fromDateTime(e.$1.toLocal());
                        final newDay =
                            prev == null ||
                            Day.fromDateTime(prev.$1.toLocal()) != day;
                        return Column(
                          children: [
                            if (newDay) _DayChip(day: day, today: today),
                            _Bubble(
                              item: e.$2,
                              group: group,
                              mine: e.$2.by == me,
                              comments: _commentsOf(snap, e.$2),
                              child: cardFor(e.$2, group, snap, me),
                            ),
                          ],
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }

  /// البطاقات بالوقت. المقاضي كلها بطاقة وحدة (بوقت آخر غرض)، والتعليقات
  /// تحت بطاقتها.
  List<(DateTime, SharedItem)> _feed(GroupsSnapshot snap, Group g) {
    final out = <(DateTime, SharedItem)>[];
    SharedItem? lastShop;
    for (final i in snap.items) {
      if (i.groupId != g.id) continue;
      switch (i.kind) {
        case SharedKind.comment:
          continue;
        case SharedKind.cheer:
          continue;
        case SharedKind.shop:
          if (lastShop == null || i.at.isAfter(lastShop.at)) lastShop = i;
          continue;
        default:
          out.add((i.at, i));
      }
    }
    if (lastShop != null) out.add((lastShop.at, lastShop));
    out.sort((a, b) => a.$1.compareTo(b.$1));
    return out;
  }

  /// تعليقات البطاقة. المقاضي بطاقة وحدة لكل الأغراض، فتعليقاتها على أي
  /// غرض منها تبقى معها (قبل كانت تختفي أول ما ينضاف غرض جديد).
  List<SharedItem> _commentsOf(GroupsSnapshot snap, SharedItem i) {
    final on = i.kind == SharedKind.shop
        ? {
            for (final x in snap.items)
              if (x.groupId == i.groupId && x.kind == SharedKind.shop) x.id,
          }
        : {i.id};
    return [
      for (final x in snap.items)
        if (x.kind == SharedKind.comment && on.contains(x.payload['on'])) x,
    ]..sort((a, b) => a.at.compareTo(b.at));
  }

  Future<void> _leave(BuildContext context, Group group) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(
          'تطلع من «${group.name}»؟ تختفي من عندك، والباقين يشوفون إنك طلعت. ومواعيدها اللي في يومك تبقى. تقدر ترجع بدعوة جديدة.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('لا'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('اطلع'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(groupsProvider.notifier).leave(group.id);
      if (context.mounted) Navigator.pop(context);
    }
  }
}

class _DayChip extends StatelessWidget {
  const _DayChip({required this.day, required this.today});
  final Day day;
  final Day today;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final label = day == today
        ? 'اليوم'
        : day == today.add(-1)
        ? 'أمس'
        : fmtDayLong(day);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: c.sunk,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(label, style: T.micro.copyWith(color: c.muted)),
      ),
    );
  }
}

/// غلاف البطاقة: اسم اللي أضافها، والبطاقة، وتعليقاتها، و«علّق».
/// بطاقاتك على الطرف الثاني مثل الواتساب.
class _Bubble extends ConsumerWidget {
  const _Bubble({
    required this.item,
    required this.group,
    required this.mine,
    required this.comments,
    required this.child,
  });
  final SharedItem item;
  final Group group;
  final bool mine;
  final List<SharedItem> comments;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    return Align(
      alignment: mine
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: FractionallySizedBox(
        widthFactor: 0.9,
        alignment: mine
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(
            crossAxisAlignment: mine
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  '${mine ? 'أنت' : group.nameOf(item.by)} · ${agoLabel(item.at, today)}',
                  style: T.micro.copyWith(
                    color: mine ? c.muted : c.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              GestureDetector(
                onLongPress: () => showCardMenu(context, ref, item, group),
                child: child,
              ),
              _Reactions(
                item: item,
                snap: ref.watch(groupsProvider).snap,
                me: ref.watch(groupsRemoteProvider)?.myId,
              ),
              // آخر 3 تعليقات (الجديد يبان على طول)، والباقي بلمسة.
              for (final cm in comments.skip(
                comments.length > 3 ? comments.length - 3 : 0,
              ))
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '${group.nameOf(cm.by)}: ',
                          style: T.meta.copyWith(
                            color: c.accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        TextSpan(text: cm.text),
                      ],
                    ),
                    style: T.meta.copyWith(color: c.ink2),
                  ),
                ),
              if (comments.length > 3)
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: c.accent,
                    textStyle: T.micro,
                    minimumSize: const Size(0, 28),
                  ),
                  onPressed: () => _allComments(context, group, comments),
                  child: Text(nums('كل التعليقات (${comments.length})')),
                ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: c.muted,
                      textStyle: T.micro,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 32),
                    ),
                    onPressed: () => _askComment(context, ref, item),
                    icon: const Icon(Icons.mode_comment_outlined, size: 14),
                    label: const Text('علّق'),
                  ),
                  IconButton(
                    tooltip: 'خيارات البطاقة',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => showCardMenu(context, ref, item, group),
                    icon: Icon(Icons.more_horiz, size: 18, color: c.muted),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _askComment(
  BuildContext context,
  WidgetRef ref,
  SharedItem on,
) async {
  final res = await _askTexts(
    context,
    title: 'علّق',
    fields: const [('تعليقك', '', false)],
    ok: 'أرسل',
  );
  final t = res?.first.trim() ?? '';
  if (t.isEmpty) return;
  final id = await ref.read(groupsProvider.notifier).comment(on, t);
  if (context.mounted) {
    toast(
      context,
      id == null ? 'ما وصل تعليقك. جرّب مرة ثانية.' : 'وصل تعليقك',
    );
  }
}

Future<void> _allComments(
  BuildContext context,
  Group group,
  List<SharedItem> comments,
) => showAppSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (ctx) {
    final c = ctx.c;
    final today = Day.fromDateTime(DateTime.now());
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      children: [
        const Text('التعليقات', style: T.cardTitle),
        const SizedBox(height: 8),
        for (final cm in comments)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${group.nameOf(cm.by)} · ${agoLabel(cm.at, today)}',
                  style: T.micro.copyWith(
                    color: c.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(cm.text, style: T.body),
              ],
            ),
          ),
      ],
    );
  },
);

/// «+» تحت: كل اللي تقدر تشاركه في هالمجموعة.
class _Composer extends ConsumerWidget {
  const _Composer({required this.group});
  final Group group;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: c.page,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Row(
        children: [
          IconButton.filled(
            tooltip: 'شارك',
            onPressed: () => showShareActions(context, ref, group),
            icon: const Icon(Icons.add_rounded),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => showShareActions(context, ref, group),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: c.sunk,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  'شارك شي مع «${group.name}»…',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.meta.copyWith(color: c.muted),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// «وش تبغى تشارك؟»: الأنواع اللي فعّلتها المجموعة.
Future<void> showShareActions(
  BuildContext context,
  WidgetRef ref,
  Group g,
) async {
  final pick = await showAppSheet<GroupFeature?>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (ctx) {
      final c = ctx.c;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetHeader('وش تبغى تشارك؟'),
              OptionGrid(
                columns: 3,
                children: [
                  for (final f in GroupFeature.values)
                    if (g.has(f))
                      OptionTile(
                        label: _actionLabel(f, g),
                        icon: featureIcon(f),
                        selected: false,
                        onTap: () => Navigator.pop(ctx, f),
                      ),
                ],
              ),
              if (g.on.length < GroupFeature.values.length) ...[
                const SizedBox(height: 10),
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    pushPage(context, GroupSetupPage(group: g));
                  },
                  icon: Icon(Icons.tune, color: c.accent),
                  label: const Text('أضف أقسام ثانية للمجموعة'),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
  if (pick == null || !context.mounted) return;
  switch (pick) {
    case GroupFeature.request:
    case GroupFeature.shop:
      await showQuickAdd(context, ref, g, pick);
    case GroupFeature.event:
      pushPage(context, _EventForm(group: g));
    case GroupFeature.challenge:
      pushPage(context, _ChallengesPage(groupId: g.id));
    case GroupFeature.poll:
      pushPage(context, _PollForm(group: g));
    case GroupFeature.rota:
      pushPage(context, _RotaForm(group: g));
  }
}

String _actionLabel(GroupFeature f, Group g) => switch (f) {
  GroupFeature.request => 'طلب',
  GroupFeature.shop => 'مقاضي',
  GroupFeature.event => g.kind == GroupKind.home ? 'مناسبة' : 'طلعة أو مناسبة',
  GroupFeature.challenge => 'تحدي',
  GroupFeature.poll => 'تصويت',
  GroupFeature.rota => 'جدول أدوار',
};

/// المقاضي كلها بطاقة وحدة: كم باقي، وأول كم غرض.
class _ShopSummary extends StatelessWidget {
  const _ShopSummary({required this.group, required this.snap});
  final Group group;
  final GroupsSnapshot snap;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final left = snap
        .of(group.id, SharedKind.shop)
        .where((i) => !i.done)
        .toList();
    return MCard(
      onTap: () => pushPage(
        context,
        SharedListPage(groupId: group.id, feature: GroupFeature.shop),
      ),
      child: Row(
        children: [
          IconSquare(
            Icons.shopping_cart_outlined,
            bg: c.accentSoft,
            fg: c.accent,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('المقاضي', style: T.cardTitle),
                Text(
                  left.isEmpty
                      ? 'كله انشرى ✓'
                      : nums(
                          '${left.length} باقي: ${left.take(4).map((i) => i.text).join('، ')}',
                        ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: T.meta.copyWith(color: c.muted),
                ),
              ],
            ),
          ),
          const EnterChevron(),
        ],
      ),
    );
  }
}

/// التصويت: لمسة على خيار تصوّت (ولمسة ثانية تشيل صوتك).
class _PollCard extends ConsumerWidget {
  const _PollCard({
    required this.item,
    required this.group,
    required this.snap,
    required this.me,
  });
  final SharedItem item;
  final Group group;
  final GroupsSnapshot snap;
  final String? me;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final opts = [
      for (final x in (item.payload['o'] as List?) ?? const []) '$x',
    ];
    final until = DateTime.tryParse('${item.payload['until'] ?? ''}');
    final closed = until != null && DateTime.now().isAfter(until);
    final votes = [
      for (final r in snap.answers(item.id))
        if (r.status == 'vote') r,
    ];
    final counts = List<int>.filled(opts.length, 0);
    final voters = List.generate(opts.length, (_) => <String>[]);
    for (final v in votes) {
      final o = (v.value?['o'] as num?)?.toInt();
      if (o == null || o < 0 || o >= opts.length) continue;
      counts[o]++;
      voters[o].add(v.userId == me ? 'أنت' : group.nameOf(v.userId));
    }
    final mine = votes.where((v) => v.userId == me).firstOrNull;
    final myOpt = (mine?.value?['o'] as num?)?.toInt();
    final top = counts.isEmpty ? 0 : counts.reduce((a, b) => a > b ? a : b);
    final today = ref.watch(todayProvider);
    return MCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.poll_outlined, size: 16, color: c.muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  closed
                      ? 'تصويت · قفل'
                      : until == null
                      ? nums('تصويت · ${votes.length} صوّتوا')
                      : nums(
                          'تصويت · يقفل ${agoLabel(until, today) == fmtTime(until.toLocal().hour * 60 + until.toLocal().minute) ? 'الساعة ${agoLabel(until, today)}' : agoLabel(until, today)}',
                        ),
                  style: T.micro.copyWith(color: c.muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text('${item.payload['q'] ?? ''}', style: T.cardTitle),
          for (var k = 0; k < opts.length; k++) ...[
            const SizedBox(height: 8),
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: closed
                  ? null
                  : () => ref.read(groupsProvider.notifier).vote(item, k),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          myOpt == k
                              ? Icons.check_circle
                              : Icons.radio_button_unchecked,
                          size: 18,
                          color: myOpt == k ? c.accent : c.muted,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            opts[k],
                            style: T.body.copyWith(
                              fontWeight: closed && counts[k] == top && top > 0
                                  ? FontWeight.w700
                                  : null,
                            ),
                          ),
                        ),
                        Text(
                          nums('${counts[k]}'),
                          style: T.meta.copyWith(color: c.ink2),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: votes.isEmpty ? 0 : counts[k] / votes.length,
                        minHeight: 6,
                        backgroundColor: c.sunk,
                        color: c.accent,
                      ),
                    ),
                    if (voters[k].isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          voters[k].join('، '),
                          style: T.micro.copyWith(color: c.muted),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// جدول الأدوار: الأدوار الجاية، ودورك مميّز (ويدخل يومك).
class _RotaCard extends ConsumerWidget {
  const _RotaCard({required this.item, required this.group, required this.me});
  final SharedItem item;
  final Group group;
  final String? me;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final days = [
      for (final x in (item.payload['days'] as List?) ?? const [])
        (x as num).toInt(),
    ]..sort((a, b) => ((a + 1) % 7).compareTo((b + 1) % 7));
    final start = (item.payload['start'] as num?)?.toInt() ?? 7 * 60;
    final next = <(Day, String)>[];
    // أسبوع كامل من أيامه (كان يوقف عند 4، فيطلع الخميس فوق وما له صف).
    for (var k = 0; k < 14 && next.length < days.length; k++) {
      final d = today.add(k);
      final who = rotaTurn(item, d);
      if (who != null) next.add((d, who));
    }
    return MCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.repeat_rounded, size: 16, color: c.muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  nums(
                    'جدول أدوار · ${days.length == 7 ? 'كل يوم' : days.map((d) => arabicWeekdays[d]).join('، ')} · ${fmtTime(start)}',
                  ),
                  style: T.micro.copyWith(color: c.muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text('${item.payload['title'] ?? ''}', style: T.cardTitle),
          const SizedBox(height: 6),
          for (final (d, who) in next)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 74,
                    child: Text(
                      d == today
                          ? 'اليوم'
                          : d == today.add(1)
                          ? 'بكرة'
                          : arabicWeekdays[d.weekday]!,
                      style: T.meta.copyWith(color: c.muted),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      who == me ? 'أنت · في يومك' : group.nameOf(who),
                      style: T.body.copyWith(
                        color: who == me ? c.now : c.ink,
                        fontWeight: who == me ? FontWeight.w600 : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// تصويت جديد: السؤال، الخيارات، ومتى يقفل.
class _PollForm extends ConsumerStatefulWidget {
  const _PollForm({required this.group});
  final Group group;
  @override
  ConsumerState<_PollForm> createState() => _PollFormState();
}

class _PollFormState extends ConsumerState<_PollForm> {
  final _q = TextEditingController();
  final _qKey = GlobalKey();
  final _optKey = GlobalKey();
  final _opts = [TextEditingController(), TextEditingController()];

  /// null = بدون، وإلا بعد كم ساعة يقفل (0 = الليلة 11 م).
  int? _closeIn;

  @override
  void dispose() {
    _q.dispose();
    for (final o in _opts) {
      o.dispose();
    }
    super.dispose();
  }

  List<String> get _filled => [
    for (final o in _opts)
      if (o.text.trim().isNotEmpty) o.text.trim(),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return FormPage(
      title: 'تصويت جديد',
      saveLabel: 'شارك التصويت',
      needs: [
        if (_q.text.trim().isEmpty) Need(_qKey, 'السؤال'),
        if (_filled.length < 2) Need(_optKey, 'خيارين على الأقل'),
      ],
      onSave: _save,
      children: [
        FieldLabel('وش السؤال؟', key: _qKey),
        TextField(
          controller: _q,
          autofocus: true,
          maxLength: 80,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: 'وين نتعشى الخميس؟',
            counterText: '',
          ),
        ),
        FieldLabel('الخيارات', key: _optKey),
        for (var k = 0; k < _opts.length; k++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: TextField(
              controller: _opts[k],
              maxLength: 40,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: nums('خيار ${k + 1}'),
                counterText: '',
              ),
            ),
          ),
        if (_opts.length < 6)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () =>
                  setState(() => _opts.add(TextEditingController())),
              icon: const Icon(Icons.add),
              label: const Text('خيار ثاني'),
            ),
          ),
        const FieldLabel('يقفل؟'),
        OptionGrid(
          columns: 2,
          children: [
            for (final (v, l) in const [
              (null, 'بدون'),
              (1, 'بعد ساعة'),
              (0, 'الليلة 11 م'),
              (24, 'بعد يوم'),
            ])
              OptionTile(
                label: nums(l),
                selected: _closeIn == v,
                onTap: () => setState(() => _closeIn = v),
              ),
          ],
        ),
        const SizedBox(height: 10),
        NoteLine(
          'كل واحد يشوف مين صوّت لإيش، ويقدر يغيّر صوته قبل ما يقفل.',
          color: c.muted,
        ),
      ],
    );
  }

  Future<void> _save() async {
    final now = DateTime.now();
    final until = switch (_closeIn) {
      null => null,
      0 => DateTime(now.year, now.month, now.day, 23),
      final h => now.add(Duration(hours: h)),
    };
    await ref
        .read(groupsProvider.notifier)
        .add(widget.group.id, SharedKind.poll, {
          'q': _q.text.trim(),
          'o': _filled,
          if (until != null) 'until': until.toUtc().toIso8601String(),
        });
    if (mounted) Navigator.pop(context);
  }
}

/// جدول أدوار: وش المهمة، أي أيام، الساعة كم، ومين بالترتيب.
class _RotaForm extends ConsumerStatefulWidget {
  const _RotaForm({required this.group});
  final Group group;
  @override
  ConsumerState<_RotaForm> createState() => _RotaFormState();
}

class _RotaFormState extends ConsumerState<_RotaForm> {
  final _title = TextEditingController();
  final _titleKey = GlobalKey();
  final _daysKey = GlobalKey();
  final _whoKey = GlobalKey();
  final _days = <int>{
    DateTime.sunday,
    DateTime.monday,
    DateTime.tuesday,
    DateTime.wednesday,
    DateTime.thursday,
  };
  var _start = 6 * 60 + 45;
  var _dur = 30;
  late final _who = [for (final m in widget.group.members) m.userId];

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final g = widget.group;
    const week = [
      DateTime.saturday,
      DateTime.sunday,
      DateTime.monday,
      DateTime.tuesday,
      DateTime.wednesday,
      DateTime.thursday,
      DateTime.friday,
    ];
    return FormPage(
      title: 'جدول أدوار',
      saveLabel: 'شارك الجدول',
      needs: [
        if (_title.text.trim().isEmpty) Need(_titleKey, 'المهمة'),
        if (_days.isEmpty) Need(_daysKey, 'الأيام'),
        if (_who.isEmpty) Need(_whoKey, 'مين عليه الدور'),
      ],
      onSave: _save,
      children: [
        FieldLabel('وش المهمة؟', key: _titleKey),
        TextField(
          controller: _title,
          autofocus: true,
          maxLength: 40,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: 'توصيل المدارس، الطبخ، غسيل الصحون…',
            counterText: '',
          ),
        ),
        FieldLabel('أي أيام؟', key: _daysKey),
        OptionGrid(
          columns: 4,
          children: [
            for (final d in week)
              OptionTile(
                label: arabicWeekdays[d]!,
                selected: _days.contains(d),
                onTap: () => setState(
                  () => _days.contains(d) ? _days.remove(d) : _days.add(d),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TimeField(
          label: 'الساعة',
          value: _start,
          onChanged: (v) => setState(() => _start = v),
        ),
        const FieldLabel('كم ياخذ؟'),
        DurationPicker(
          value: _dur,
          options: const [15, 30, 60, 120],
          onChanged: (v) => setState(() => _dur = v),
        ),
        FieldLabel('مين عليه الدور؟ (بالترتيب)', key: _whoKey),
        for (final m in g.members)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _who.contains(m.userId),
            onChanged: (v) => setState(
              () => v == true ? _who.add(m.userId) : _who.remove(m.userId),
            ),
            title: Text(m.name),
            secondary: _who.contains(m.userId)
                ? Text(
                    nums('${_who.indexOf(m.userId) + 1}'),
                    style: T.cardTitle.copyWith(color: c.accent),
                  )
                : null,
          ),
        const SizedBox(height: 6),
        NoteLine(
          'الدور يمشي بالترتيب يوم بيوم، وكل واحد يطلع له دوره في «يومي».',
          color: c.muted,
        ),
      ],
    );
  }

  Future<void> _save() async {
    await ref
        .read(groupsProvider.notifier)
        .add(widget.group.id, SharedKind.rota, {
          'title': _title.text.trim(),
          'days': _days.toList()..sort(),
          'start': _start,
          'dur': _dur,
          'who': _who,
          'from': ref.read(todayProvider).key,
        });
    if (mounted) Navigator.pop(context);
  }
}
