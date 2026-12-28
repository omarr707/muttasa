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
      onTap: () => Navigator.of(context).push(groupRoute(group.id)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            GroupAvatar(group: group, size: 50),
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
  const GroupPage({super.key, required this.groupId, this.focusItem});
  final String groupId;

  /// تفتح على هالبطاقة (من الإشعار أو الرابط أو بعد النشر).
  final String? focusItem;
  @override
  ConsumerState<GroupPage> createState() => _GroupPageState();
}

class _GroupPageState extends ConsumerState<GroupPage> {
  late final AppController _data = ref.read(appDataProvider.notifier);

  void _markSeen() => _data.setMeta(
    groupSeenKey(widget.groupId),
    DateTime.now().toUtc().toIso8601String(),
  );

  final _scroll = ScrollController();
  final _keys = <String, GlobalKey>{};
  String? _flash;
  Timer? _flashOff;

  @override
  void initState() {
    super.initState();
    Future.microtask(_markSeen);
    groupFocus.addListener(_onFocus);
    final f = widget.focusItem;
    if (f != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _focus(f));
    }
  }

  @override
  void dispose() {
    groupFocus.removeListener(_onFocus);
    _flashOff?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _onFocus() {
    final f = groupFocus.value;
    if (f == null || f.$1 != widget.groupId) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus(f.$2));
  }

  /// ينزل للبطاقة ويلمّعها. التعليق يوصلك لبطاقته، وأي غرض مقاضي
  /// لبطاقة المقاضي.
  Future<void> _focus(String id) async {
    if (!mounted) return;
    final snap = ref.read(groupsProvider).snap;
    final group = snap.group(widget.groupId);
    var it = snap.items.where((x) => x.id == id).firstOrNull;
    if (group == null || it == null) return;
    if (it.kind == SharedKind.comment) {
      final on = it.payload['on'];
      it = snap.items.where((x) => x.id == on).firstOrNull ?? it;
    }
    final entries = _feed(snap, group);
    var target = it.id;
    if (it.kind == SharedKind.shop) {
      target =
          entries
              .where((e) => e.$2.kind == SharedKind.shop)
              .firstOrNull
              ?.$2
              .id ??
          target;
    }
    if (!entries.any((e) => e.$2.id == target)) return;
    if (!_scroll.hasClients) return;
    // القائمة مقلوبة: الأحدث تحت (0)، والأقدم فوق.
    if (entries.last.$2.id == target) _scroll.jumpTo(0);
    for (var k = 0; k < 40 && mounted; k++) {
      final ctx = _keys[target]?.currentContext;
      if (ctx != null && ctx.mounted) {
        await Scrollable.ensureVisible(
          ctx,
          alignment: .3,
          duration: const Duration(milliseconds: 250),
        );
        break;
      }
      final pos = _scroll.position;
      if (pos.pixels >= pos.maxScrollExtent) break;
      _scroll.jumpTo(
        (pos.pixels + pos.viewportDimension * .8).clamp(
          0,
          pos.maxScrollExtent,
        ),
      );
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!mounted) return;
    setState(() => _flash = target);
    _flashOff?.cancel();
    _flashOff = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _flash = null);
    });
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
        title: InkWell(
          onTap: () => pushPage(context, GroupInfoPage(groupId: group.id)),
          child: Row(
            children: [
              GroupAvatar(group: group, size: 38),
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
              'info' => pushPage(context, GroupInfoPage(groupId: group.id)),
              'notify' => showGroupNotifySheet(context, ref, group),
              'leave' => _leave(context, group),
              _ => null,
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'info', child: Text('معلومات المجموعة')),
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
          _OpenRequests(group: group, snap: snap, me: me),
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
                      controller: _scroll,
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
                              key: _keys.putIfAbsent(e.$2.id, GlobalKey.new),
                              item: e.$2,
                              group: group,
                              mine: e.$2.by == me,
                              highlight: _flash == e.$2.id,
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
/// علامة الإرسال على بطاقتك: ◷ بالطريق، ✓ انحفظت في السيرفر،
/// ! ما وصلت. لمسة على العلامة تبيّن كم أخذ (الظهور والحفظ).
/// ما فيه ✓✓: ما عندنا إيصال إن جهاز الثاني استلمها.
class SendMark extends ConsumerWidget {
  const SendMark({super.key, required this.state, required this.itemId});
  final SendState? state;
  final String itemId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final (icon, color, tip) = switch (state) {
      SendState.pending => (Icons.schedule, c.muted, 'يرسل…'),
      SendState.failed => (Icons.error_outline, c.coral, 'ما وصلت'),
      null => (Icons.check, c.good, 'انحفظت عند المجموعة'),
    };
    return Semantics(
      label: tip,
      child: InkWell(
        onTap: () {
          final t = ref.read(groupsProvider.notifier).timings[itemId];
          toast(
            context,
            t == null
                ? tip
                : nums(
                    '$tip · ظهرت بعد ${t.uiMs ?? '—'} م.ث'
                    '${t.serverMs == null ? '' : ' · انحفظت بعد ${t.serverMs} م.ث'}',
                  ),
          );
        },
        child: Icon(icon, size: 13, color: color),
      ),
    );
  }
}

class _Bubble extends ConsumerWidget {
  const _Bubble({
    super.key,
    required this.item,
    required this.group,
    required this.mine,
    required this.comments,
    required this.child,
    this.highlight = false,
  });
  final SharedItem item;
  final Group group;
  final bool mine;
  final List<SharedItem> comments;
  final Widget child;

  /// البطاقة اللي فتحتها (من النشر أو الإشعار أو الرابط): تلمع لحظة.
  final bool highlight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final st = ref.watch(groupsProvider);
    // حالة الإرسال: المقاضي بطاقة وحدة لكل الأغراض.
    final ids = item.kind == SharedKind.shop
        ? [
            for (final x in st.snap.items)
              if (x.groupId == item.groupId && x.kind == SharedKind.shop) x.id,
          ]
        : [item.id];
    final send = ids.map((i) => st.sending[i]).fold<SendState?>(
      null,
      (a, b) => a == SendState.failed || b == SendState.failed
          ? SendState.failed
          : (a ?? b),
    );
    final failedId = ids.where((i) => st.sending[i] == SendState.failed);
    return Align(
      alignment: mine
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: FractionallySizedBox(
        widthFactor: 0.97,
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
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${mine ? 'أنت' : group.nameOf(item.by)} · ${agoLabel(item.at, today)}',
                      style: T.micro.copyWith(
                        color: mine ? c.muted : c.accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (mine) ...[
                      const SizedBox(width: 6),
                      SendMark(state: send, itemId: item.id),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 4),
              GestureDetector(
                onLongPress: () => showCardMenu(context, ref, item, group),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(R.lg + 2),
                    border: Border.all(
                      color: highlight ? c.accent : Colors.transparent,
                      width: 2,
                    ),
                  ),
                  child: child,
                ),
              ),
              if (send == SendState.failed)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Wrap(
                    spacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'ما وصلت للمجموعة',
                        style: T.micro.copyWith(color: c.coral),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          foregroundColor: c.accent,
                        ),
                        onPressed: () {
                          for (final id in failedId) {
                            unawaited(
                              ref.read(groupsProvider.notifier).retry(id),
                            );
                          }
                        },
                        icon: const Icon(Icons.refresh, size: 16),
                        label: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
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
                        if (st.sending[cm.id] != null)
                          TextSpan(
                            text: st.sending[cm.id] == SendState.failed
                                ? '  ! ما وصل'
                                : '  ◷',
                            style: T.micro.copyWith(
                              color: st.sending[cm.id] == SendState.failed
                                  ? c.coral
                                  : c.muted,
                            ),
                          ),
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
      id == null ? 'ما انضاف تعليقك. سجّل دخولك وجرّب.' : 'انضاف تعليقك',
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
    final all = snap.of(group.id, SharedKind.shop);
    final left = all.where((i) => !i.done).toList();
    final bought = all.length - left.length;
    return MCard(
      onTap: () => pushPage(
        context,
        SharedListPage(groupId: group.id, feature: GroupFeature.shop),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.shopping_cart_outlined, color: c.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  left.isEmpty
                      ? 'المقاضي · كله انشرى ✓'
                      : nums(
                          'المقاضي · ${countOf(left.length, 'غرض', 'أغراض', two: 'غرضين')}',
                        ),
                  style: T.cardTitle,
                ),
              ),
              const EnterChevron(),
            ],
          ),
          if (left.isNotEmpty) ...[
            const SizedBox(height: 10),
            // صفوف بلاطات متساوية (بدون GridView عشان ما يصير تمرير داخل
            // تمرير المحادثة).
            for (var r = 0; r < (left.length.clamp(0, 8) + 3) ~/ 4; r++)
              Padding(
                padding: EdgeInsets.only(top: r == 0 ? 0 : 6),
                child: Row(
                  children: [
                    for (var k = 0; k < 4; k++) ...[
                      if (k > 0) const SizedBox(width: 6),
                      Expanded(
                        child: r * 4 + k < left.length.clamp(0, 8)
                            ? _ShopTile(text: left[r * 4 + k].text)
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
          ],
          if (left.length > 8 || bought > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                nums(
                  [
                    if (left.length > 8) '+ ${left.length - 8} ثانية',
                    if (bought > 0) 'انشرى $bought',
                  ].join(' · '),
                ),
                style: T.micro.copyWith(color: c.muted),
              ),
            ),
        ],
      ),
    );
  }
}

/// بلاطة غرض ملوّنة بلون قسمه.
class _ShopTile extends StatelessWidget {
  const _ShopTile({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final (ic, col) = shopLook(text, c);
    return Container(
      height: 62,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: col,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(ic, size: 20, color: Colors.white),
          const SizedBox(height: 2),
          Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: T.micro.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// التصويت مثل واتساب: أشرطة ونسب، صور اللي صوّتوا، و«عرض الأصوات».
/// لما يقفل: الفايز فوق.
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
    final p = PollResult.of(item, snap, group, me);
    final today = ref.watch(todayProvider);
    final until = p.until;
    final head = p.closed
        ? 'تصويت · قفل'
        : until == null
        ? 'تصويت'
        : 'تصويت · يقفل ${_untilLabel(until, today)}';
    final winner = p.closed && p.top > 0
        ? [
            for (var k = 0; k < p.opts.length; k++)
              if (p.counts[k] == p.top) p.opts[k],
          ].join(' و')
        : null;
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
                  nums(head),
                  style: T.micro.copyWith(color: c.muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          // لمسة على السؤال تفتح النتائج بدون ما تغيّر صوتك. الصوت من
          // الخيارات بس، وما فيه صوت تلقائي للي نشر.
          InkWell(
            onTap: () => _showVotes(context, item, group, snap, me),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${item.payload['q'] ?? ''}',
                  style: T.cardTitle.copyWith(fontSize: 17),
                ),
                Text(
                  p.multi
                      ? 'أكثر من إجابة · اختر واحد أو أكثر'
                      : 'إجابة وحدة · اختر واحد',
                  style: T.micro.copyWith(color: c.muted),
                ),
              ],
            ),
          ),
          if (winner != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: NoteLine(
                'الفايز: $winner',
                color: c.good,
                icon: Icons.emoji_events_outlined,
              ),
            ),
          for (var k = 0; k < p.opts.length; k++)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _PollOption(
                label: p.opts[k],
                count: p.counts[k],
                share: p.voters == 0 ? 0 : p.counts[k] / p.voters,
                mine: p.mine.contains(k),
                multi: p.multi,
                lead: p.top > 0 && p.counts[k] == p.top,
                names: p.names[k],
                onTap: p.closed
                    ? null
                    : () => ref.read(groupsProvider.notifier).vote(item, k),
              ),
            ),
          const SizedBox(height: 6),
          Center(
            child: TextButton(
              onPressed: () => _showVotes(context, item, group, snap, me),
              child: Text(
                nums('عرض النتائج · ${p.voters} من ${group.members.length}'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _untilLabel(DateTime until, Day today) {
  final l = until.toLocal();
  final d = Day.fromDateTime(l);
  final t = fmtTime(l.hour * 60 + l.minute);
  if (d == today) return 'الساعة $t';
  if (d == today.add(1)) return 'بكرة $t';
  return '${arabicWeekdays[d.weekday]} $t';
}

/// حساب نتائج التصويت.
class PollResult {
  PollResult._({
    required this.opts,
    required this.counts,
    required this.names,
    required this.byOpt,
    required this.mine,
    required this.voters,
    required this.multi,
    required this.until,
  });

  factory PollResult.of(
    SharedItem item,
    GroupsSnapshot snap,
    Group group,
    String? me,
  ) {
    final opts = [
      for (final x in (item.payload['o'] as List?) ?? const []) '$x',
    ];
    final counts = List<int>.filled(opts.length, 0);
    final names = List.generate(opts.length, (_) => <String>[]);
    final byOpt = List.generate(opts.length, (_) => <SharedResponse>[]);
    var mine = <int>{};
    var voters = 0;
    for (final r in snap.answers(item.id)) {
      if (r.status != 'vote') continue;
      final ch = pollChoices(r.value);
      if (ch.isEmpty) continue;
      voters++;
      if (r.userId == me) mine = ch;
      for (final o in ch) {
        if (o < 0 || o >= opts.length) continue;
        counts[o]++;
        names[o].add(r.userId == me ? 'أنت' : group.nameOf(r.userId));
        byOpt[o].add(r);
      }
    }
    return PollResult._(
      opts: opts,
      counts: counts,
      names: names,
      byOpt: byOpt,
      mine: mine,
      voters: voters,
      multi: item.payload['multi'] == true,
      until: DateTime.tryParse('${item.payload['until'] ?? ''}'),
    );
  }

  final List<String> opts;
  final List<int> counts;
  final List<List<String>> names;
  final List<List<SharedResponse>> byOpt;
  final Set<int> mine;
  final int voters;
  final bool multi;
  final DateTime? until;

  bool get closed => until != null && DateTime.now().isAfter(until!);
  int get top => counts.isEmpty ? 0 : counts.reduce((a, b) => a > b ? a : b);
}

/// خيار في التصويت: الشريط يمتلي بالنسبة تحت النص، وحروف أول اللي صوّتوا.
class _PollOption extends StatelessWidget {
  const _PollOption({
    required this.label,
    required this.count,
    required this.share,
    required this.mine,
    required this.multi,
    required this.lead,
    required this.names,
    required this.onTap,
  });
  final String label;
  final int count;
  final double share;
  final bool mine;
  final bool multi;
  final bool lead;
  final List<String> names;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Material(
      color: c.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: mine ? c.accent : c.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            Positioned.fill(
              child: FractionallySizedBox(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: share.clamp(0, 1).toDouble(),
                child: ColoredBox(
                  color: c.accentSoft.withValues(alpha: lead ? 1 : .6),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              child: Row(
                children: [
                  Icon(
                    mine
                        ? (multi ? Icons.check_box : Icons.check_circle)
                        : (multi
                              ? Icons.check_box_outline_blank
                              : Icons.radio_button_unchecked),
                    size: 20,
                    color: mine ? c.accent : c.muted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      style: T.body.copyWith(
                        fontWeight: lead && count > 0 ? FontWeight.w600 : null,
                      ),
                    ),
                  ),
                  for (final n in names.take(3))
                    Container(
                      width: 20,
                      height: 20,
                      margin: const EdgeInsetsDirectional.only(end: 2),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: c.accent,
                        shape: BoxShape.circle,
                        border: Border.all(color: c.card, width: 1.5),
                      ),
                      child: Text(
                        n.characters.first,
                        style: TextStyle(
                          fontSize: 9,
                          color: c.onAccent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  const SizedBox(width: 6),
                  Text(nums('$count'), style: T.label.copyWith(color: c.ink2)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// «عرض الأصوات»: كل خيار ومين اختاره ومتى، ومين ما صوّت.
Future<void> _showVotes(
  BuildContext context,
  SharedItem item,
  Group group,
  GroupsSnapshot snap,
  String? me,
) => showAppSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (ctx) {
    final c = ctx.c;
    final p = PollResult.of(item, snap, group, me);
    final today = Day.fromDateTime(DateTime.now());
    final voted = {
      for (final l in p.byOpt)
        for (final r in l) r.userId,
    };
    final none = [
      for (final m in group.members)
        if (!voted.contains(m.userId)) m,
    ];
    String who(String id) => id == me ? 'أنت' : group.nameOf(id);
    Widget person(String name, [String? at]) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          CircleAvatar(
            radius: 15,
            backgroundColor: c.accentSoft,
            child: Text(
              name.characters.first,
              style: T.micro.copyWith(color: c.accent),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(name, style: T.body)),
          if (at != null) Text(at, style: T.micro.copyWith(color: c.muted)),
        ],
      ),
    );
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Text('${item.payload['q'] ?? ''}', style: T.cardTitle),
          Text(
            nums('${p.voters} من ${group.members.length} صوّتوا'),
            style: T.meta.copyWith(color: c.muted),
          ),
          for (var k = 0; k < p.opts.length; k++) ...[
            const SizedBox(height: 10),
            Text(
              nums(
                '${p.opts[k]} · ${p.counts[k]}'
                '${p.voters == 0 ? '' : ' (${(p.counts[k] * 100 / p.voters).round()}٪)'}'
                '${p.top > 0 && p.counts[k] == p.top ? ' 🏆' : ''}',
              ),
              style: T.label.copyWith(color: c.accent),
            ),
            for (final r in p.byOpt[k])
              person(
                who(r.userId),
                r.at == null ? null : agoLabel(r.at!, today),
              ),
            if (p.byOpt[k].isEmpty)
              Text('ما أحد', style: T.micro.copyWith(color: c.muted)),
          ],
          if (none.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('ما صوّت', style: T.label.copyWith(color: c.muted)),
            for (final m in none) person(who(m.userId)),
          ],
        ],
      ),
    );
  },
);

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
          if (rotaDuplicates(
            ref.watch(groupsProvider).snap.items,
          ).containsKey(item.id)) ...[
            const SizedBox(height: 6),
            NoteLine(
              'نسخة مكررة من جدول قبله. ما تدخل يومك مرة ثانية.',
              color: c.amber,
            ),
            if (item.by == me)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () =>
                      ref.read(groupsProvider.notifier).delete(item),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('احذف النسخة المكررة'),
                ),
              ),
          ],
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

  /// null = بدون، وإلا بعد كم ساعة يقفل (0 = الليلة 11 م، -1 = مخصص).
  int? _closeIn;

  /// «مخصص»: بعد كم ساعة ودقيقة (مثل ساعتين ونص).
  var _h = 2;
  var _m = 30;

  /// «أكثر من إجابة» مثل واتساب.
  var _multi = false;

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
          columns: 3,
          children: [
            for (final (v, l) in const [
              (null, 'بدون'),
              (1, 'بعد ساعة'),
              (0, 'الليلة 11 م'),
              (24, 'بعد يوم'),
              (-1, 'مخصص'),
            ])
              OptionTile(
                label: nums(l),
                selected: _closeIn == v,
                onTap: () => setState(() => _closeIn = v),
              ),
          ],
        ),
        if (_closeIn == -1) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _Stepper(
                  label: nums(countOf(_h, 'ساعة', 'ساعات', two: 'ساعتين')),
                  onMinus: _h > 0 ? () => setState(() => _h--) : null,
                  onPlus: _h < 72 ? () => setState(() => _h++) : null,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _Stepper(
                  label: nums('$_m دقيقة'),
                  onMinus: _m > 0 ? () => setState(() => _m -= 15) : null,
                  onPlus: _m < 45 ? () => setState(() => _m += 15) : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            nums('يقفل ${_untilLabel(_customUntil, ref.read(todayProvider))}'),
            textAlign: TextAlign.center,
            style: T.meta.copyWith(color: c.muted),
          ),
        ],
        const SizedBox(height: 10),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('أكثر من إجابة'),
          subtitle: const Text('كل واحد يقدر يختار كذا خيار'),
          value: _multi,
          onChanged: (v) => setState(() => _multi = v),
        ),
        const SizedBox(height: 10),
        NoteLine(
          'كل واحد يشوف مين صوّت لإيش، ويقدر يغيّر صوته قبل ما يقفل.',
          color: c.muted,
        ),
      ],
    );
  }

  DateTime get _customUntil =>
      DateTime.now().add(Duration(hours: _h, minutes: _m));

  Future<void> _save() async {
    final now = DateTime.now();
    final until = switch (_closeIn) {
      null => null,
      0 => DateTime(now.year, now.month, now.day, 23),
      -1 => _customUntil,
      final h => now.add(Duration(hours: h)),
    };
    await ref
        .read(groupsProvider.notifier)
        .add(widget.group.id, SharedKind.poll, {
          'q': _q.text.trim(),
          'o': _filled,
          if (_multi) 'multi': true,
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
    final p = <String, Object?>{
      'title': _title.text.trim(),
      'days': _days.toList()..sort(),
      'start': _start,
      'dur': _dur,
      'who': _who,
      'from': ref.read(todayProvider).key,
    };
    // نفس الجدول موجود؟ نسأل قبل ما ينحفظ مرة ثانية.
    final probe = SharedItem(
      id: '',
      groupId: widget.group.id,
      kind: SharedKind.rota,
      payload: p,
      by: '',
      at: DateTime.now(),
    );
    final same = ref
        .read(groupsProvider)
        .snap
        .of(widget.group.id, SharedKind.rota)
        .any((i) => rotaSignature(i) == rotaSignature(probe));
    if (same) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: const Text(
            'فيه جدول بنفس المهمة والأيام والوقت والترتيب. تضيفه مرة ثانية؟',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('لا، الموجود يكفي'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('أضفه'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    final id = await ref
        .read(groupsProvider.notifier)
        .add(widget.group.id, SharedKind.rota, p);
    if (mounted) Navigator.pop(context, id);
  }
}

/// صورة المجموعة بدائرة (مثل واتساب)، أو أيقونة قالبها.
class GroupAvatar extends ConsumerWidget {
  const GroupAvatar({super.key, required this.group, this.size = 40});
  final Group group;
  final double size;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final p = group.photo;
    final bytes = p == null
        ? null
        : ref.watch(groupMediaProvider(p)).asData?.value;
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: bytes == null
            ? LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: [c.accentSoft, c.nowSoft],
              )
            : null,
      ),
      child: bytes != null
          ? Image.memory(bytes, fit: BoxFit.cover)
          : Icon(groupIcon(group), size: size * .5, color: c.accent),
    );
  }
}

/// الطلبات المفتوحة مثبتة فوق المحادثة: تبان على طول، وتنطوي لو تبي.
class _OpenRequests extends ConsumerStatefulWidget {
  const _OpenRequests({
    required this.group,
    required this.snap,
    required this.me,
  });
  final Group group;
  final GroupsSnapshot snap;
  final String? me;
  @override
  ConsumerState<_OpenRequests> createState() => _OpenRequestsState();
}

class _OpenRequestsState extends ConsumerState<_OpenRequests> {
  var _folded = false;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ctrl = ref.read(groupsProvider.notifier);
    final open = widget.snap
        .of(widget.group.id, SharedKind.request)
        .where((i) => !i.done)
        .toList();
    if (open.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 2),
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 6),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(R.md),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.checklist_rounded, size: 18, color: c.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  nums('الطلبات المفتوحة (${open.length})'),
                  style: T.label,
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: c.muted,
                  textStyle: T.micro,
                ),
                onPressed: () => setState(() => _folded = !_folded),
                child: Text(_folded ? 'اعرضها' : 'إخفاء'),
              ),
            ],
          ),
          if (!_folded)
            for (final i in open.take(6))
              InkWell(
                onTap: () => openSharedItem(context, ref, i.groupId, i.id),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Checkbox(
                        value: false,
                        visualDensity: VisualDensity.compact,
                        onChanged: (_) => ctrl.setDone(i, true),
                      ),
                      Expanded(
                        child: Text(
                          i.text,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: T.body,
                        ),
                      ),
                      _whoPill(c, i),
                      const SizedBox(width: 8),
                    ],
                  ),
                ),
              ),
          if (!_folded && open.length > 6)
            Padding(
              padding: const EdgeInsets.only(right: 12, bottom: 2),
              child: Text(
                nums('و${open.length - 6} ثانية تحت'),
                style: T.micro.copyWith(color: c.muted),
              ),
            ),
        ],
      ),
    );
  }

  Widget _whoPill(MColors c, SharedItem i) {
    final ctrl = ref.read(groupsProvider.notifier);
    final who = ctrl.claimerOf(i, widget.snap) ?? i.to;
    final (label, fg, bg) = who == null
        ? ('بانتظار أحد', c.accent, c.accentSoft)
        : who == widget.me
        ? ('عليك', c.amber, c.amberSoft)
        : (widget.group.nameOf(who), c.water, c.waterSoft);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label,
        style: T.micro.copyWith(color: fg, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// معلومات المجموعة (مثل واتساب): الصورة، الاسم، الأقسام، والأعضاء بأسمائهم.
class GroupInfoPage extends ConsumerStatefulWidget {
  const GroupInfoPage({super.key, required this.groupId});
  final String groupId;
  @override
  ConsumerState<GroupInfoPage> createState() => _GroupInfoPageState();
}

class _GroupInfoPageState extends ConsumerState<GroupInfoPage> {
  var _busy = false;

  Future<void> _photo(Group g) async {
    final pick = await showAppSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('اختر صورة'),
              onTap: () => Navigator.pop(ctx, 'pick'),
            ),
            if (g.photo != null)
              ListTile(
                leading: const Icon(Icons.hide_image_outlined),
                title: const Text('شيل الصورة'),
                onTap: () => Navigator.pop(ctx, 'remove'),
              ),
          ],
        ),
      ),
    );
    if (pick == null || !mounted) return;
    List<int>? bytes;
    if (pick == 'pick') {
      try {
        final x = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 600,
          imageQuality: 80,
        );
        if (x == null) return;
        bytes = await x.readAsBytes();
      } catch (_) {
        return;
      }
    }
    setState(() => _busy = true);
    final ok = await ref.read(groupsProvider.notifier).setPhoto(g.id, bytes);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) toast(context, 'ما قدرنا نحفظ الصورة. جرّب مرة ثانية.');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final st = ref.watch(groupsProvider);
    final g = st.snap.group(widget.groupId);
    final me = ref.watch(groupsRemoteProvider)?.myId;
    if (g == null) return Scaffold(appBar: AppBar());
    final members = [...g.members]
      ..sort((a, b) {
        if (a.userId == me) return -1;
        if (b.userId == me) return 1;
        return a.name.compareTo(b.name);
      });
    final secs = [
      for (final f in GroupFeature.values)
        if (g.has(f)) f.label,
    ];
    Widget action(IconData ic, String l, VoidCallback onTap) => Expanded(
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(R.md),
          ),
        ),
        onPressed: onTap,
        child: Column(
          children: [
            Icon(ic, size: 20),
            const SizedBox(height: 2),
            Text(l, style: T.micro),
          ],
        ),
      ),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('معلومات المجموعة')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          Center(
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _busy ? null : () => _photo(g),
              child: Stack(
                children: [
                  SendingRing(
                    active: _busy,
                    radius: 60,
                    child: GroupAvatar(group: g, size: 104),
                  ),
                  PositionedDirectional(
                    bottom: 0,
                    end: 0,
                    child: Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: c.accent,
                        shape: BoxShape.circle,
                        border: Border.all(color: c.bg, width: 2),
                      ),
                      child: Icon(
                        Icons.photo_camera_outlined,
                        size: 16,
                        color: c.onAccent,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(g.name, textAlign: TextAlign.center, style: T.brand),
          Text(
            nums(
              'مجموعة · ${countOf(g.members.length, 'شخص', 'أشخاص', two: 'شخصين')}',
            ),
            textAlign: TextAlign.center,
            style: T.meta.copyWith(color: c.muted),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              action(
                Icons.person_add_alt,
                'ادعُ',
                () => showInvite(context, ref, g.id),
              ),
              const SizedBox(width: 8),
              action(
                Icons.notifications_none,
                'الإشعارات',
                () => showGroupNotifySheet(context, ref, g),
              ),
              const SizedBox(width: 8),
              action(
                Icons.tune,
                'الأقسام',
                () => pushPage(context, GroupSetupPage(group: g)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const SectionTitle('وش تتشاركون؟'),
          MCard(child: Text(secs.join(' · '), style: T.body)),
          SectionTitle(
            nums(countOf(members.length, 'شخص', 'أشخاص', two: 'شخصين')),
          ),
          MCard(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Column(
              children: [
                for (final m in members)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 17,
                          backgroundColor: c.accentSoft,
                          child: Text(
                            m.name.isEmpty ? '؟' : m.name.characters.first,
                            style: T.label.copyWith(color: c.accent),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            m.userId == me ? 'أنت' : m.name,
                            style: T.body,
                          ),
                        ),
                        if (m.owner)
                          Text(
                            'منشئ المجموعة',
                            style: T.micro.copyWith(color: c.accent),
                          ),
                      ],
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

/// زر − وزر + حول قيمة (الساعات والدقايق في «مخصص»).
class _Stepper extends StatelessWidget {
  const _Stepper({required this.label, this.onMinus, this.onPlus});
  final String label;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(R.md),
        border: Border.all(color: c.line),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'أقل',
            onPressed: onMinus,
            icon: const Icon(Icons.remove),
          ),
          Expanded(
            child: Text(label, textAlign: TextAlign.center, style: T.label),
          ),
          IconButton(
            tooltip: 'أكثر',
            onPressed: onPlus,
            icon: const Icon(Icons.add),
          ),
        ],
      ),
    );
  }
}
