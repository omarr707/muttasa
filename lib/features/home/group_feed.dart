part of 'sharing_page.dart';

// ---------------------------------------------------------------------------
// «مشاركة» (umar 2026-12-28): قائمة مجموعاتك بآخر شي صار وعدد الجديد.
// داخل المجموعة: الاختصارات ثابتة فوق («بانتظار ردّك»، المقاضي، الطلبات)،
// ثم البطاقات الأقدم فوق والجديد تحت، وفاصل «الجديد» عند أول شي فاتك.
// زر «أضف للمجموعة» ثابت تحت.
// ---------------------------------------------------------------------------

/// وقت البطاقة في القائمة: آخر شي صار فيها (أضافها أحد أو خلّصها).
DateTime _whenOf(SharedItem i) =>
    i.doneAt != null && i.doneAt!.isAfter(i.at) ? i.doneAt! : i.at;

SharedItem? lastActivity(GroupsSnapshot s, String groupId) {
  SharedItem? best;
  for (final i in s.items) {
    if (i.groupId != groupId || i.payload['list'] == 'main') continue;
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
    SharedKind.shop =>
      isListHeader(i) ? 'قائمة: ${i.text}' : 'المقاضي: ${i.text}',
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
        if (x == null && y == null) return a.name.compareTo(b.name);
        if (x == null || y == null) return x == null ? 1 : -1;
        return _whenOf(y).compareTo(_whenOf(x));
      });
    final unread = {
      for (final g in groups) g.id: unreadOf(st.snap, g, me, meta, today),
    };
    final shown = _q.trim().isEmpty
        ? groups
        : groups.where((g) => matchesQuery(g.name, _q.trim())).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('مشاركة'),
        actions: [
          if (unread.values.any((n) => n > 0))
            IconButton(
              tooltip: 'تحديد الكل كمقروء',
              onPressed: () => markGroupsRead(context, ref, groups),
              icon: const Icon(Icons.done_all),
            ),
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
                    unread: unread[g.id]!,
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
            '${group.members.length} ${group.members.length == 1 ? 'شخص' : 'أشخاص'} · ابدأ بـ «أضف للمجموعة»',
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

/// داخل المجموعة: الأقدم فوق والجديد تحت، والاختصارات ثابتة فوق.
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
  final _scroll = ScrollController();
  final _view = GlobalKey();
  final _divider = GlobalKey();
  final _keys = <String, GlobalKey>{};
  String? _flash;

  /// الطلب اللي نشرته أو فتحته: يطلع أول واحد في بطاقة الطلبات.
  String? _focusReq;
  Timer? _flashOff;

  /// فاصل «الجديد» قبل هالبطاقة. يبقى مكانه لين تطلع من المجموعة.
  String? _newFrom;

  /// أنت تحت عند آخر شي: الجديد يطلع قدامك على طول.
  var _atEnd = false;

  /// بعيد عن آخر شي: زر ينزّلك.
  var _far = false;

  /// أول شي ما انقرأ فوق اللي قدامك: السهم يطلع لفوق.
  var _newAbove = false;
  var _started = false;
  var _ready = false;
  var _pendingOpen = false;

  /// كم بطاقة نرسم (الأحدث). الأقدم بلمسة.
  var _limit = _page;
  static const _page = 40;
  List<FeedEntry> _feed = const [];

  String? get _me => ref.read(groupsProvider.notifier).myId;

  @override
  void initState() {
    super.initState();
    groupFocus.addListener(_onFocus);
    _scroll.addListener(_onScroll);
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

  List<FeedEntry> _entries() => feedOf(
    ref.read(groupsProvider).snap,
    widget.groupId,
    ref.read(todayProvider),
  );

  FeedEntry? _firstUnread() {
    final r = ReadState.of(ref.read(appDataProvider).meta, widget.groupId);
    return _feed.where((e) => r.unreadIn(e, _me) > 0).firstOrNull;
  }

  /// أول ما تفتح: عند فاصل «الجديد» لو فاتك شي، وإلا عند آخر بطاقة.
  Future<void> _start() async {
    if (!mounted) return;
    setState(() => _newFrom = _firstUnread()?.id);
    final f = widget.focusItem;
    if (f != null) {
      await _focus(f);
    } else {
      if (_newFrom != null) _reveal(_newFrom!);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || !_scroll.hasClients) return;
      final ctx = _divider.currentContext;
      if (ctx != null && ctx.mounted) {
        await Scrollable.ensureVisible(ctx, alignment: .02);
      } else {
        _toEnd();
      }
    }
    if (!mounted) return;
    setState(() => _ready = true);
    _onScroll();
  }

  void _toEnd() {
    if (!_scroll.hasClients) return;
    _scroll.jumpTo(_scroll.position.maxScrollExtent);
    _atEnd = true;
  }

  /// يتأكد إن البطاقة مرسومة (مو من الأقدم المخفي).
  void _reveal(String entry) {
    final k = _feed.indexWhere((e) => e.id == entry);
    final need = _feed.length - k;
    if (k >= 0 && need > _limit) setState(() => _limit = need + 5);
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final p = _scroll.position;
    final left = p.maxScrollExtent - p.pixels;
    _atEnd = left < 60;
    if ((left > 400) != _far) setState(() => _far = left > 400);
    _afterFrame();
  }

  var _checking = false;
  void _afterFrame() {
    if (_checking) return;
    _checking = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checking = false;
      if (mounted) _markVisible();
    });
  }

  RenderBox? _boxOf(GlobalKey? k) {
    final b = k?.currentContext?.findRenderObject();
    return b is RenderBox && b.attached && b.hasSize ? b : null;
  }

  /// مكان البطاقة من أعلى المعروض.
  double? _topOf(String entry) {
    final view = _boxOf(_view);
    final b = _boxOf(_keys[entry]);
    if (view == null || b == null) return null;
    return b.localToGlobal(Offset.zero, ancestor: view).dy;
  }

  /// البطاقة اللي طلعت قدامك (نصها أو 72 نقطة منها) انقرت. ما نحسبها والصفحة
  /// وراء صفحة ثانية، أو في تبويب ثاني، أو التطبيق بالخلفية.
  void _markVisible() {
    final app = WidgetsBinding.instance.lifecycleState;
    if (!_ready ||
        (app != null && app != AppLifecycleState.resumed) ||
        ModalRoute.of(context)?.isCurrent == false ||
        !TickerMode.valuesOf(context).enabled) {
      return;
    }
    final view = _boxOf(_view);
    if (view == null) return;
    final meta = ref.read(appDataProvider).meta;
    final r = ReadState.of(meta, widget.groupId);
    final read = <FeedEntry>[];
    bool? above;
    for (final e in _feed) {
      if (r.unreadIn(e, _me) == 0) continue;
      final top = _topOf(e.id);
      // ما انرسمت: من الأقدم المخفي فوق.
      above ??= top == null || top < 0;
      if (top == null) continue;
      final h = _boxOf(_keys[e.id])!.size.height;
      final shown =
          (top + h).clamp(0, view.size.height) - top.clamp(0, view.size.height);
      if (shown >= (h / 2).clamp(0, 72)) read.add(e);
    }
    if ((above ?? false) != _newAbove) {
      setState(() => _newAbove = above ?? false);
    }
    if (read.isNotEmpty) {
      unawaited(markRead(_data, meta, widget.groupId, _feed, read, _me));
    }
  }

  /// وصل شي جديد: لو أنت تحت ينزل معك، ولو تقرأ فوق ما يتحرك اللي قدامك.
  void _onSnap() {
    if (!_ready || !_scroll.hasClients) return;
    if (_atEnd) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _toEnd();
      });
      return;
    }
    (String, double)? hold;
    for (final e in _feed) {
      final top = _topOf(e.id);
      if (top != null && top > -40) {
        hold = (e.id, top);
        break;
      }
    }
    if (hold == null) return;
    final (id, was) = hold;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final now = _topOf(id);
      // البطاقة نفسها نزلت لأن فيها جديد: نبقى مكاننا.
      if (now == null || (now - was).abs() < 1 || _feed.lastOrNull?.id == id) {
        return;
      }
      final p = _scroll.position;
      _scroll.jumpTo((p.pixels + now - was).clamp(0, p.maxScrollExtent));
    });
  }

  /// «↓ 3 جديدة»: ينزل لأول شي فاتك.
  Future<void> _toNew() async {
    final e = _firstUnread();
    if (e == null) {
      if (_scroll.hasClients) {
        await _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: _move,
          curve: Curves.easeOut,
        );
      }
      return;
    }
    setState(() => _newFrom = e.id);
    _reveal(e.id);
    await WidgetsBinding.instance.endOfFrame;
    final ctx = _divider.currentContext;
    if (ctx != null && ctx.mounted) {
      await Scrollable.ensureVisible(ctx, alignment: .02, duration: _move);
    }
  }

  Duration get _move => MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 250);

  /// ينزل للبطاقة ويلمّعها. الطلب لبطاقة الطلبات، والغرض لبطاقة قائمته،
  /// والتعليق لبطاقته.
  Future<void> _focus(String id) async {
    if (!mounted) return;
    final snap = ref.read(groupsProvider).snap;
    var it = snap.items.where((x) => x.id == id).firstOrNull;
    if (snap.group(widget.groupId) == null || it == null) return;
    final comment = it.kind == SharedKind.comment;
    if (comment) {
      final on = it.payload['on'];
      it = snap.items.where((x) => x.id == on).firstOrNull ?? it;
    }
    if (it.kind == SharedKind.request) {
      // المكتمل وتعليقات الطلب مكانها صفحة الطلبات.
      if (comment || it.done) {
        pushPage(
          context,
          RequestsPage(groupId: widget.groupId, focusItem: it.id),
        );
        return;
      }
      setState(() => _focusReq = it!.id);
    }
    _feed = _entries();
    final target = _feed.where((e) => e.ids.contains(it!.id)).firstOrNull?.id;
    if (target == null) return;
    _reveal(target);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final ctx = _keys[target]?.currentContext;
    if (ctx != null && ctx.mounted) {
      await Scrollable.ensureVisible(
        ctx,
        alignment: .5,
        duration: _ready ? _move : Duration.zero,
      );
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
    ref.listen(groupsProvider, (_, _) => _onSnap());
    final read = ref.watch(
      appDataProvider.select(
        (d) => (
          d.meta[groupSeenKey(widget.groupId)],
          d.meta[groupReadKey(widget.groupId)],
        ),
      ),
    );
    // رجعت للصفحة أو للتبويب: نحسب اللي قدامك مقروء.
    ModalRoute.of(context);
    TickerMode.valuesOf(context);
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
    _feed = feedOf(snap, group.id, today);
    if (!_started) {
      _started = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _start());
    } else {
      _afterFrame();
    }
    final entries = _feed.length > _limit
        ? _feed.sublist(_feed.length - _limit)
        : _feed;
    final state = ReadState.of({
      groupSeenKey(group.id): ?read.$1,
      groupReadKey(group.id): ?read.$2,
    }, group.id);
    final unread = _feed.fold(0, (n, e) => n + state.unreadIn(e, me));
    final pending = ref.read(groupsProvider.notifier).pending(group.id);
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
              'read' => markGroupsRead(context, ref, [group]),
              'edit' => pushPage(context, GroupSetupPage(group: group)),
              'info' => pushPage(context, GroupInfoPage(groupId: group.id)),
              'notify' => showGroupNotifySheet(context, ref, group),
              'leave' => _leave(context, group),
              _ => null,
            },
            itemBuilder: (_) => [
              if (unread > 0)
                const PopupMenuItem(
                  value: 'read',
                  child: Text('تحديد الكل كمقروء'),
                ),
              const PopupMenuItem(
                value: 'info',
                child: Text('معلومات المجموعة'),
              ),
              const PopupMenuItem(
                value: 'notify',
                child: Text('الإشعارات والحجب'),
              ),
              const PopupMenuItem(value: 'edit', child: Text('وش تتشاركون؟')),
              const PopupMenuItem(
                value: 'leave',
                child: Text('اطلع من المجموعة'),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: _BottomBar(
        child: PillButton(
          label: 'أضف للمجموعة',
          icon: Icons.add,
          expand: true,
          onPressed: () => showShareActions(context, ref, group),
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (st.error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: NoteLine(st.error!, color: c.amber),
            ),
          _Shortcuts(
            group: group,
            snap: snap,
            today: today,
            pending: pending.length,
            pendingOpen: _pendingOpen,
            onPending: () => setState(() => _pendingOpen = !_pendingOpen),
          ),
          if (_pendingOpen && pending.isNotEmpty)
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .36,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: _PendingCard(
                  items: pending,
                  group: group,
                  snap: snap,
                  onOpen: (id) {
                    setState(() => _pendingOpen = false);
                    _focus(id);
                  },
                ),
              ),
            ),
          Divider(height: 1, color: c.line),
          Expanded(
            child: Stack(
              key: _view,
              children: [
                Positioned.fill(
                  child: RefreshIndicator(
                    onRefresh: () =>
                        ref.read(groupsProvider.notifier).refresh(),
                    child: NotificationListener<ScrollMetricsNotification>(
                      // صورة حمّلت أو بطاقة كبرت وأنت تحت: تبقى تحت.
                      onNotification: (n) {
                        if (_ready && _atEnd && n.metrics.extentAfter > 0) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted && _atEnd) _toEnd();
                          });
                        }
                        return false;
                      },
                      child: Opacity(
                        opacity: _ready ? 1 : 0,
                        child: SingleChildScrollView(
                          controller: _scroll,
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_feed.length > entries.length)
                                TextButton(
                                  onPressed: () =>
                                      setState(() => _limit += _page),
                                  child: const Text('عرض الأقدم'),
                                ),
                              if (entries.isEmpty) const _EmptyGroup(),
                              for (final e in entries) ...[
                                if (e.id == _newFrom)
                                  _NewDivider(key: _divider),
                                _card(e, group, snap, me),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (_ready && (unread > 0 || _far))
                  PositionedDirectional(
                    end: 16,
                    bottom: 12,
                    child: _JumpButton(
                      count: unread,
                      up: unread > 0 && _newAbove,
                      onTap: _toNew,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(FeedEntry e, Group group, GroupsSnapshot snap, String? me) {
    final key = _keys.putIfAbsent(e.id, GlobalKey.new);
    if (e.item.kind == SharedKind.request) {
      return Padding(
        key: key,
        padding: const EdgeInsets.only(bottom: 16),
        child: _Glow(
          on: _flash == e.id,
          child: _RequestsCard(
            group: group,
            snap: snap,
            me: me,
            focus: _focusReq,
          ),
        ),
      );
    }
    return _Bubble(
      key: key,
      item: e.item,
      ids: e.ids,
      by: e.last?.by,
      at: e.last?.at,
      group: group,
      mine: (e.last ?? e.item).by == me,
      highlight: _flash == e.id,
      comments: _commentsOn(snap, e.ids),
      child: e.list != null
          ? _ListCard(list: e.list!)
          : cardFor(e.item, group, snap, me),
    );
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

/// فاصل «الجديد»: تحته كل شي نزل بعد آخر مرة.
class _NewDivider extends StatelessWidget {
  const _NewDivider({super.key});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final line = Expanded(
      child: Divider(height: 1, color: c.accent.withValues(alpha: .5)),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          line,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              'الجديد',
              style: T.label.copyWith(
                color: c.accent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          line,
        ],
      ),
    );
  }
}

/// «↓ 3 جديدة»، أو سهم بس لو ما فيه جديد وأنت بعيد فوق.
class _JumpButton extends StatelessWidget {
  const _JumpButton({
    required this.count,
    required this.onTap,
    this.up = false,
  });
  final int count;
  final bool up;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final label = switch (count) {
      0 => null,
      1 => 'بطاقة جديدة',
      2 => 'بطاقتين جديدتين',
      _ => nums('$count جديدة'),
    };
    return Semantics(
      button: true,
      label: label ?? 'انزل لآخر شي',
      excludeSemantics: true,
      child: Material(
        color: count > 0 ? c.accent : c.card,
        elevation: 3,
        shape: StadiumBorder(
          side: count > 0 ? BorderSide.none : BorderSide(color: c.line),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  up ? Icons.arrow_upward : Icons.arrow_downward,
                  size: 18,
                  color: count > 0 ? c.onAccent : c.ink2,
                ),
                if (label != null) ...[
                  const SizedBox(width: 6),
                  Text(label, style: T.label.copyWith(color: c.onAccent)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// ثابتة فوق البطاقات: «بانتظار ردّك»، ثم المقاضي والطلبات المفتوحة حسب
/// أقسام المجموعة.
class _Shortcuts extends ConsumerWidget {
  const _Shortcuts({
    required this.group,
    required this.snap,
    required this.today,
    required this.pending,
    required this.pendingOpen,
    required this.onPending,
  });
  final Group group;
  final GroupsSnapshot snap;
  final Day today;
  final int pending;
  final bool pendingOpen;
  final VoidCallback onPending;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final lists = groupListsOf(snap, group.id, today);
    // «المقاضي»، ولو ما عندهم فأول قائمة فيها باقي.
    final list =
        lists
            .where((l) => l.id == mainListId && l.left.isNotEmpty)
            .firstOrNull ??
        lists.where((l) => l.left.isNotEmpty).firstOrNull;
    final open = snap
        .of(group.id, SharedKind.request)
        .where((i) => !i.done)
        .length;
    Widget chip(
      String label, {
      IconData? icon,
      required VoidCallback onTap,
      bool warn = false,
    }) => Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: Material(
        color: warn ? c.nowSoft : c.card,
        shape: StadiumBorder(
          side: BorderSide(color: warn ? c.now.withValues(alpha: .3) : c.line),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                if (icon != null && !warn) ...[
                  Icon(icon, size: 18, color: c.accent),
                  const SizedBox(width: 6),
                ],
                Text(
                  nums(label),
                  style: T.label.copyWith(
                    color: warn ? c.now : c.ink,
                    fontWeight: warn ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                if (icon != null && warn) ...[
                  const SizedBox(width: 4),
                  Icon(icon, size: 18, color: c.now),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    final chips = [
      if (pending > 0)
        chip(
          'بانتظار ردّك · $pending',
          icon: pendingOpen ? Icons.expand_less : Icons.expand_more,
          warn: true,
          onTap: onPending,
        ),
      if (group.has(GroupFeature.shop) && list != null)
        chip(
          '${list.name} · ${list.left.length}',
          icon: Icons.shopping_cart_outlined,
          onTap: () => openGroupList(context, group.id, list.id),
        ),
      if (group.has(GroupFeature.request) && open > 0)
        chip(
          'الطلبات المفتوحة · $open',
          icon: Icons.checklist_rtl,
          onTap: () => pushPage(context, RequestsPage(groupId: group.id)),
        ),
    ];
    if (chips.isEmpty) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsetsDirectional.fromSTEB(16, 2, 8, 10),
      child: Row(children: chips),
    );
  }
}

/// التعليقات على أي عنصر من [on] (القائمة: على أي غرض فيها).
List<SharedItem> _commentsOn(GroupsSnapshot snap, Set<String> on) => [
  for (final x in snap.items)
    if (x.kind == SharedKind.comment && on.contains(x.payload['on'])) x,
]..sort((a, b) => a.at.compareTo(b.at));

/// إطار يلمع لحظة حول البطاقة اللي فتحتها.
class _Glow extends StatelessWidget {
  const _Glow({required this.on, required this.child});
  final bool on;
  final Widget child;
  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 300),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(R.lg + 2),
      border: Border.all(
        color: on ? context.c.accent : Colors.transparent,
        width: 2,
      ),
    ),
    child: child,
  );
}

class _EmptyGroup extends StatelessWidget {
  const _EmptyGroup();
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Column(
        children: [
          Icon(Icons.groups_outlined, size: 44, color: c.muted),
          const SizedBox(height: 10),
          Text(
            'ما فيه شي للحين. ابدأ بطلب، قائمة مقاضي، أو تحدي.',
            textAlign: TextAlign.center,
            style: T.body.copyWith(color: c.ink2),
          ),
        ],
      ),
    );
  }
}

/// «بانتظار ردّك» داخل المجموعة: ترد من هنا على طول.
class _PendingCard extends ConsumerWidget {
  const _PendingCard({
    required this.items,
    required this.group,
    required this.snap,
    required this.onOpen,
  });
  final List<SharedItem> items;
  final Group group;
  final GroupsSnapshot snap;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final ctrl = ref.read(groupsProvider.notifier);
    final today = ref.watch(todayProvider);
    Widget row(SharedItem i) {
      final event =
          i.kind == SharedKind.event &&
          ctrl.attendOf(i, snap) != AttendState.vote;
      final conflict = event && i.date != null
          ? conflictWith(ref, i.date!, i.start, i.duration, i.id)
          : null;
      final (title, sub) = switch (i.kind) {
        SharedKind.request => (
          i.text,
          requestSub(ctrl, i, group, snap, ctrl.myId, today),
        ),
        SharedKind.event when event => (
          i.text,
          nums(
            '${i.date == null ? '' : '${fmtDayLong(i.date!)} ${fmtTime(i.start)} · '}أكّد حضورك',
          ),
        ),
        SharedKind.event => (i.text, 'صوّت على الموعد'),
        _ => ('${i.payload['q'] ?? i.text}', 'تصويت من ${group.nameOf(i.by)}'),
      };
      final buttons = switch (i.kind) {
        SharedKind.request => [
          _RowButton(
            'عليّ',
            primary: true,
            onTap: () => takeRequest(context, ref, i),
          ),
          _RowButton('ما أقدر', onTap: () => passRequest(context, ref, i)),
        ],
        SharedKind.event when event => [
          _RowButton(
            'بحضر',
            primary: true,
            onTap: () {
              unawaited(ctrl.rsvp(i, true));
              toast(context, 'تأكّد حضورك «${i.text}»، وانضاف في يومك.');
            },
          ),
          _RowButton(
            'أعتذر',
            onTap: () {
              unawaited(ctrl.rsvp(i, false));
              toast(context, 'اعتذرت عن «${i.text}».');
            },
          ),
        ],
        _ => [_RowButton('صوّت', primary: true, onTap: () => onOpen(i.id))],
      };
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // الأزرار تنزل سطر لو ما كفّى العرض (خط كبير أو جوال صغير).
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 4,
              children: [
                InkWell(
                  onTap: i.kind == SharedKind.request
                      ? () => pushPage(
                          context,
                          RequestsPage(groupId: group.id, focusItem: i.id),
                        )
                      : () => onOpen(i.id),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: T.cardTitle),
                      Text(sub, style: T.meta.copyWith(color: c.ink2)),
                    ],
                  ),
                ),
                Row(mainAxisSize: MainAxisSize.min, children: buttons),
              ],
            ),
            if (conflict != null) ...[
              const SizedBox(height: 6),
              _ConflictLine(
                text: 'عندك «$conflict» بنفس الوقت (تشوفها أنت بس)',
                day: i.date!,
              ),
            ],
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
      decoration: BoxDecoration(
        color: c.nowSoft,
        borderRadius: BorderRadius.circular(R.lg),
        border: Border.all(color: c.now.withValues(alpha: .3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (final i in items) row(i)],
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
    this.ids,
    this.by,
    this.at,
  });
  final SharedItem item;

  /// كل عناصر البطاقة (القائمة: أغراضها)، ومين آخر واحد أضاف ومتى.
  final Set<String>? ids;
  final String? by;
  final DateTime? at;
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
    // حالة الإرسال: القائمة بطاقة وحدة لكل أغراضها.
    final ids = this.ids ?? {item.id};
    final send = ids
        .map((i) => st.sending[i])
        .fold<SendState?>(
          null,
          (a, b) => a == SendState.failed || b == SendState.failed
              ? SendState.failed
              : (a ?? b),
        );
    final failedId = ids.where((i) => st.sending[i] == SendState.failed);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: [
                Text(
                  '${mine ? 'أنت' : group.nameOf(by ?? item.by)} · ${agoLabel(at ?? item.at, today)}',
                  style: T.micro.copyWith(
                    color: mine ? c.muted : c.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (mine) ...[
                  const SizedBox(width: 6),
                  SendMark(
                    state: send,
                    itemId: ids.contains(item.id) && ids.length == 1
                        ? item.id
                        : failedId.firstOrNull ?? item.id,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 4),
          GestureDetector(
            onLongPress: () => showCardMenu(context, ref, item, group),
            child: _Glow(on: highlight, child: child),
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
                        unawaited(ref.read(groupsProvider.notifier).retry(id));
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

/// «وش تضيف؟»: الأكثر استعمالًا أول، والتصويت العام وجدول الأدوار آخر شي.
Future<void> showShareActions(
  BuildContext context,
  WidgetRef ref,
  Group g,
) async {
  final event = g.kind == GroupKind.home ? 'مناسبة' : 'طلعة أو مناسبة';
  final rows = <(GroupFeature, String, String)>[
    (GroupFeature.request, 'طلب', 'لشخص محدد أو لأي أحد'),
    (GroupFeature.shop, 'قائمة', 'مقاضي سريعة أو جدول أسعار'),
    (GroupFeature.challenge, 'تحدي', 'نتشجّع سوا أو نتنافس'),
    (GroupFeature.event, event, 'موعد محدد، أو نصوّت على الوقت'),
    (GroupFeature.poll, 'تصويت عام', 'سؤال وخيارات'),
    (GroupFeature.rota, 'جدول أدوار', 'مين عليه الدور كل يوم'),
  ];
  final pick = await showAppSheet<GroupFeature?>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (ctx) {
      final c = ctx.c;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader('أضف للمجموعة', subtitle: g.name),
              for (final (f, title, sub) in rows)
                if (g.has(f)) ...[
                  if (f == GroupFeature.poll ||
                      (f == GroupFeature.rota && !g.has(GroupFeature.poll)))
                    Divider(height: 16, color: c.line),
                  _AddRow(
                    icon: featureIcon(f),
                    title: title,
                    sub: sub,
                    onTap: () => Navigator.pop(ctx, f),
                  ),
                ],
              if (g.on.length < GroupFeature.values.length)
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    pushPage(context, GroupSetupPage(group: g));
                  },
                  icon: Icon(Icons.tune, color: c.accent),
                  label: const Text('أضف أقسام ثانية للمجموعة'),
                ),
            ],
          ),
        ),
      );
    },
  );
  if (pick == null || !context.mounted) return;
  switch (pick) {
    case GroupFeature.request:
      await openRequestForm(context, ref, groupId: g.id);
    case GroupFeature.shop:
      await showNewListSheet(context, ref, g);
    case GroupFeature.event:
      pushPage(context, _EventForm(group: g));
    case GroupFeature.challenge:
      pushPage(context, NewGroupChallengePage(groupId: g.id));
    case GroupFeature.poll:
      pushPage(context, _PollForm(group: g));
    case GroupFeature.rota:
      pushPage(context, _RotaForm(group: g));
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
