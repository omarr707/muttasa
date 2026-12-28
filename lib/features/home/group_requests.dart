part of 'sharing_page.dart';

// ---------------------------------------------------------------------------
// الطلبات (umar 2026-12-28): بطاقة وحدة في المجموعة فيها العدد وأهم ثلاثة،
// والباقي في صفحتها: «تحتاج أحد»، «عليّ»، «المكتملة». الطلب ما يتكرر.
// نفس النموذج من المجموعة ومن «يومي».
// ---------------------------------------------------------------------------

/// موعد الطلب: «اليوم قبل 9:00 م»، «بكرة»، أو null بدون موعد.
String? requestWhen(SharedItem i, Day today) {
  final d = i.date;
  if (d == null) return null;
  final before = (i.payload['before'] as num?)?.toInt();
  final day = d == today
      ? 'اليوم'
      : d == today.next
      ? 'بكرة'
      : d == today.prev
      ? 'أمس'
      : '${arabicWeekdays[d.weekday]} ${fmtDayShort(d)}';
  return before == null ? day : '$day قبل ${fmtTime(before)}';
}

/// حالة الطلب بالنسبة لي.
enum RequestState {
  /// أقدر آخذه: لأي أحد، أو موجّه لي.
  open,

  /// موجّه لي بالاسم وينتظر ردي.
  forMe,

  /// قلت «عليّ».
  mine,

  /// عند غيري، أو ينتظر شخص ثاني.
  others,
  done,
}

RequestState requestStateOf(
  GroupsController ctrl,
  SharedItem i,
  GroupsSnapshot s,
  String? me,
) {
  if (i.done) return RequestState.done;
  final who = ctrl.claimerOf(i, s);
  if (who != null) return who == me ? RequestState.mine : RequestState.others;
  final to = ctrl.targetOf(i, s);
  if (to == null) return RequestState.open;
  return to == me ? RequestState.forMe : RequestState.others;
}

/// سطر تحت الطلب: مين طلبه ومتى، أو مين أنجزه.
String requestSub(
  GroupsController ctrl,
  SharedItem i,
  Group g,
  GroupsSnapshot s,
  String? me,
  Day today,
) {
  if (i.done) {
    final who = i.doneBy == me ? 'أنجزته أنت' : 'تمّ عند ${g.nameOf(i.doneBy)}';
    return '$who · ${agoLabel(i.doneAt ?? i.at, today)}';
  }
  final from = i.by == me
      ? 'طلبك'
      : ctrl.targetOf(i, s) == me
      ? 'من ${g.nameOf(i.by)}، لك أنت'
      : 'من ${g.nameOf(i.by)}';
  return [from, ?requestWhen(i, today)].join(' · ');
}

// -- الأفعال ----------------------------------------------------------------

Future<void> takeRequest(
  BuildContext context,
  WidgetRef ref,
  SharedItem i,
) async {
  final ctrl = ref.read(groupsProvider.notifier);
  unawaited(HapticFeedback.selectionClick());
  final wait = ctrl.claim(i);
  toast(
    context,
    i.date == null
        ? '«${i.text}» صار عليك.'
        : '«${i.text}» صار عليك، وينضاف في يومك.',
    actionLabel: 'تراجع',
    onAction: () => ctrl.release(i),
  );
  final other = await wait;
  if (other != null && context.mounted) {
    toast(context, '«${i.text}» صار على $other قبلك بلحظة.');
  }
}

void finishRequest(BuildContext context, WidgetRef ref, SharedItem i) {
  final ctrl = ref.read(groupsProvider.notifier);
  unawaited(HapticFeedback.selectionClick());
  unawaited(ctrl.setDone(i, true));
  toast(
    context,
    'أنجزت «${i.text}».',
    actionLabel: 'تراجع',
    onAction: () => ctrl.setDone(i, false),
  );
}

/// «أرجعه للمجموعة» (كان عليك)، أو «ما أقدر» (موجّه لك): يصير لأي أحد.
void passRequest(BuildContext context, WidgetRef ref, SharedItem i) {
  final ctrl = ref.read(groupsProvider.notifier);
  final claimed = ctrl.claimerOf(i) == ctrl.myId;
  unawaited(ctrl.release(i));
  toast(
    context,
    'رجع «${i.text}» للمجموعة، وأي أحد يقدر ياخذه.',
    actionLabel: 'تراجع',
    // «ما أقدر» ما كان لها رد قبل: نرجّعها تنتظر ردك.
    onAction: () => ctrl.respond(i, claimed ? 'claim' : 'sorry'),
  );
}

// -- بطاقة الملخّص في المجموعة ----------------------------------------------

/// زر صغير بمساحة لمس كاملة (44) وبعرض نصه.
class _RowButton extends StatelessWidget {
  const _RowButton(this.label, {required this.onTap, this.primary = false});
  final String label;
  final VoidCallback onTap;
  final bool primary;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 6),
      child: TextButton(
        style: TextButton.styleFrom(
          backgroundColor: primary ? c.accent : c.sunk,
          foregroundColor: primary ? c.onAccent : c.ink,
          minimumSize: const Size(52, 38),
          tapTargetSize: MaterialTapTargetSize.padded,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          textStyle: T.label.copyWith(fontSize: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(R.sm + 2),
          ),
        ),
        onPressed: onTap,
        child: Text(label),
      ),
    );
  }
}

/// صف طلب مختصر: الاسم، السطر، وفعل واحد.
class _RequestRow extends ConsumerWidget {
  const _RequestRow({
    required this.item,
    required this.group,
    required this.snap,
    required this.me,
    this.flash = false,
    this.onTap,
  });
  final SharedItem item;
  final Group group;
  final GroupsSnapshot snap;
  final String? me;
  final bool flash;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final ctrl = ref.read(groupsProvider.notifier);
    final today = ref.watch(todayProvider);
    final st = requestStateOf(ctrl, item, snap, me);
    final send = ref.watch(groupsProvider.select((s) => s.sending[item.id]));
    final claimer = ctrl.claimerOf(item, snap);
    return Reveal(
      active: flash,
      scroll: false,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: T.cardTitle,
                    ),
                    const SizedBox(height: 1),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            requestSub(ctrl, item, group, snap, me, today),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: T.meta.copyWith(color: c.muted),
                          ),
                        ),
                        // علامة الإرسال: لطلبك اللي نشرته الحين.
                        if (send != null ||
                            (item.by == me &&
                                ctrl.timings.containsKey(item.id))) ...[
                          const SizedBox(width: 6),
                          SendMark(state: send, itemId: item.id),
                        ],
                      ],
                    ),
                    if (send == SendState.failed)
                      _RetryLink(itemIds: [item.id]),
                  ],
                ),
              ),
              switch (st) {
                RequestState.open || RequestState.forMe => _RowButton(
                  'عليّ',
                  onTap: () => takeRequest(context, ref, item),
                ),
                RequestState.mine => _RowButton(
                  'أنجزته',
                  primary: true,
                  onTap: () => finishRequest(context, ref, item),
                ),
                RequestState.others => Padding(
                  padding: const EdgeInsetsDirectional.only(start: 8),
                  child: _Pill(
                    claimer != null
                        ? 'على ${group.nameOf(claimer)}'
                        : 'بانتظار ${group.nameOf(item.to)}',
                    color: c.ink2,
                  ),
                ),
                RequestState.done => Icon(Icons.check, size: 18, color: c.good),
              },
            ],
          ),
        ),
      ),
    );
  }
}

/// «ما وصلت… إعادة المحاولة» لبطاقات فيها أكثر من عنصر.
class _RetryLink extends ConsumerWidget {
  const _RetryLink({required this.itemIds});
  final List<String> itemIds;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    return TextButton.icon(
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        foregroundColor: c.coral,
        textStyle: T.micro,
      ),
      onPressed: () {
        for (final id in itemIds) {
          unawaited(ref.read(groupsProvider.notifier).retry(id));
        }
      },
      icon: const Icon(Icons.refresh, size: 16),
      label: const Text('ما وصل. إعادة المحاولة'),
    );
  }
}

/// كل الطلبات في بطاقة وحدة: كم مفتوح، وأهم ثلاثة، و«عرض كل الطلبات».
class _RequestsCard extends ConsumerWidget {
  const _RequestsCard({
    required this.group,
    required this.snap,
    required this.me,
    this.focus,
  });
  final Group group;
  final GroupsSnapshot snap;
  final String? me;

  /// الطلب اللي نشرته أو فتحته: يطلع أول واحد ويلمع.
  final String? focus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final ctrl = ref.read(groupsProvider.notifier);
    final open = [
      for (final i in snap.of(group.id, SharedKind.request))
        if (!i.done) i,
    ];
    int rank(SharedItem i) => i.id == focus
        ? 0
        : ctrl.timings.containsKey(i.id) && i.by == me
        ? 1
        : switch (requestStateOf(ctrl, i, snap, me)) {
            RequestState.open || RequestState.forMe => 2,
            RequestState.mine => 3,
            _ => 4,
          };
    // الموجّه لك يطلع فوق في «بانتظار ردّك»، فما يتكرر هنا.
    final top =
        [
          for (final i in open)
            if (i.id == focus ||
                requestStateOf(ctrl, i, snap, me) != RequestState.forMe)
              i,
        ]..sort((a, b) {
          final r = rank(a).compareTo(rank(b));
          return r != 0 ? r : b.at.compareTo(a.at);
        });
    void all([String? id]) =>
        pushPage(context, RequestsPage(groupId: group.id, focusItem: id));
    return MCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconSquare(Icons.checklist_rtl, bg: c.accentSoft, fg: c.accent),
              const SizedBox(width: 10),
              const Expanded(child: Text('الطلبات', style: T.cardTitle)),
              Text(
                open.isEmpty
                    ? 'ما فيه شي مفتوح'
                    : open.length == 1
                    ? 'طلب واحد مفتوح'
                    : nums(
                        countOf(
                          open.length,
                          'طلب مفتوح',
                          'طلبات مفتوحة',
                          two: 'طلبين مفتوحة',
                        ),
                      ),
                style: T.meta.copyWith(color: c.muted),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final i in top.take(3))
            _RequestRow(
              item: i,
              group: group,
              snap: snap,
              me: me,
              flash: i.id == focus,
              onTap: () => all(i.id),
            ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              style: TextButton.styleFrom(
                foregroundColor: c.accent,
                padding: EdgeInsets.zero,
                textStyle: T.label.copyWith(fontSize: 13),
              ),
              onPressed: all,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [Text('عرض كل الطلبات'), EnterChevron()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// -- صفحة الطلبات ------------------------------------------------------------

enum RequestTab {
  need('تحتاج أحد'),
  mine('عليّ'),
  done('المكتملة');

  const RequestTab(this.label);
  final String label;
}

class RequestsPage extends ConsumerStatefulWidget {
  const RequestsPage({super.key, required this.groupId, this.focusItem});
  final String groupId;
  final String? focusItem;
  @override
  ConsumerState<RequestsPage> createState() => _RequestsPageState();
}

class _RequestsPageState extends ConsumerState<RequestsPage> {
  late RequestTab _tab = _startTab();

  RequestTab _startTab() {
    final st = ref.read(groupsProvider);
    final i = st.snap.items.where((x) => x.id == widget.focusItem).firstOrNull;
    if (i == null) return RequestTab.need;
    final ctrl = ref.read(groupsProvider.notifier);
    return switch (requestStateOf(ctrl, i, st.snap, ctrl.myId)) {
      RequestState.done => RequestTab.done,
      RequestState.mine => RequestTab.mine,
      _ => RequestTab.need,
    };
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final st = ref.watch(groupsProvider);
    final snap = st.snap;
    final g = snap.group(widget.groupId);
    if (g == null) return Scaffold(appBar: AppBar());
    final ctrl = ref.read(groupsProvider.notifier);
    final me = ref.watch(groupsRemoteProvider)?.myId;
    final by = <RequestState, List<SharedItem>>{};
    for (final i in snap.of(g.id, SharedKind.request)) {
      (by[requestStateOf(ctrl, i, snap, me)] ??= []).add(i);
    }
    List<SharedItem> of(RequestState s) => by[s] ?? const [];
    final need = [...of(RequestState.forMe), ...of(RequestState.open)];
    final mine = of(RequestState.mine);
    final others = of(RequestState.others);
    final done = [...of(RequestState.done)]
      ..sort((a, b) => (b.doneAt ?? b.at).compareTo(a.doneAt ?? a.at));
    final rows = switch (_tab) {
      RequestTab.need => need,
      RequestTab.mine => mine,
      RequestTab.done => done.take(40).toList(),
    };
    return Scaffold(
      appBar: AppBar(title: _TitleSub('الطلبات', g.name)),
      bottomNavigationBar: _BottomBar(
        child: PillButton(
          label: 'طلب جديد',
          icon: Icons.add,
          expand: true,
          onPressed: () => openRequestForm(context, ref, groupId: g.id),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Segmented<RequestTab>(
              values: RequestTab.values,
              labels: [
                for (final t in RequestTab.values)
                  nums(
                    '${t.label} (${switch (t) {
                      RequestTab.need => need.length,
                      RequestTab.mine => mine.length,
                      RequestTab.done => done.length,
                    }})',
                  ),
              ],
              selected: _tab,
              onChanged: (t) => setState(() => _tab = t),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: ctrl.refresh,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  if (st.error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: NoteLine(st.error!, color: c.amber),
                    ),
                  if (rows.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Text(
                        switch (_tab) {
                          RequestTab.need => 'ما فيه طلب ينتظر أحد',
                          RequestTab.mine => 'ما عليك شي الحين',
                          RequestTab.done => 'ما اكتمل شي للحين',
                        },
                        textAlign: TextAlign.center,
                        style: T.body.copyWith(color: c.muted),
                      ),
                    ),
                  for (final i in rows)
                    _Bubble(
                      key: ValueKey(i.id),
                      item: i,
                      group: g,
                      mine: i.by == me,
                      highlight: i.id == widget.focusItem,
                      comments: _commentsOn(snap, {i.id}),
                      child: _RequestCard(
                        item: i,
                        group: g,
                        snap: snap,
                        me: me,
                      ),
                    ),
                  if (_tab == RequestTab.need && others.isNotEmpty) ...[
                    const SectionTitle('عند غيرك'),
                    MCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 4,
                      ),
                      child: Column(
                        children: [
                          for (final i in others)
                            _RequestRow(
                              item: i,
                              group: g,
                              snap: snap,
                              me: me,
                              onTap: () => showCardMenu(context, ref, i, g),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// بطاقة الطلب كاملة: «عليّ» / «ما أقدر»، أو «أنجزته» / «أرجعه للمجموعة».
class _RequestCard extends ConsumerWidget {
  const _RequestCard({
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
    final ctrl = ref.read(groupsProvider.notifier);
    final today = ref.watch(todayProvider);
    final st = requestStateOf(ctrl, item, snap, me);
    Widget btn(
      String label,
      IconData icon,
      VoidCallback onTap, {
      bool primary = false,
    }) => Expanded(
      child: SizedBox(
        height: 44,
        child: primary
            ? FilledButton.icon(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: onTap,
                icon: Icon(icon, size: 18),
                label: FittedBox(child: Text(label)),
              )
            : OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  foregroundColor: c.ink,
                  side: BorderSide(color: c.line),
                ),
                onPressed: onTap,
                icon: Icon(icon, size: 18),
                label: FittedBox(child: Text(label)),
              ),
      ),
    );
    final acts = switch (st) {
      RequestState.open => [
        btn(
          'عليّ',
          Icons.front_hand_outlined,
          () => takeRequest(context, ref, item),
          primary: true,
        ),
      ],
      RequestState.forMe => [
        btn(
          'عليّ',
          Icons.front_hand_outlined,
          () => takeRequest(context, ref, item),
          primary: true,
        ),
        const SizedBox(width: 8),
        btn('ما أقدر', Icons.close, () => passRequest(context, ref, item)),
      ],
      RequestState.mine => [
        btn(
          'أنجزته',
          Icons.check,
          () => finishRequest(context, ref, item),
          primary: true,
        ),
        const SizedBox(width: 8),
        btn(
          'أرجعه للمجموعة',
          Icons.undo,
          () => passRequest(context, ref, item),
        ),
      ],
      _ => const <Widget>[],
    };
    final claimer = ctrl.claimerOf(item, snap);
    return MCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            item.text,
            style: T.cardTitle.copyWith(
              color: item.done ? c.muted : c.ink,
              decoration: item.done ? TextDecoration.lineThrough : null,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            requestSub(ctrl, item, group, snap, me, today),
            style: T.meta.copyWith(color: c.muted),
          ),
          if (st == RequestState.others) ...[
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: _Pill(
                claimer != null
                    ? 'على ${group.nameOf(claimer)}'
                    : 'بانتظار ${group.nameOf(item.to)}',
                color: c.ink2,
              ),
            ),
          ],
          if (acts.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(children: acts),
          ],
          if (item.done)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: () => ctrl.setDone(item, false),
                icon: const Icon(Icons.undo, size: 16),
                label: const Text('رجّعه مفتوح'),
              ),
            ),
        ],
      ),
    );
  }
}

// -- النموذج -----------------------------------------------------------------

/// «طلب جديد»: نفسه من المجموعة ومن «يومي». بدون [groupId] يختار
/// المجموعة (أو يفتح على طول لو عنده وحدة).
Future<void> openRequestForm(
  BuildContext context,
  WidgetRef ref, {
  String? groupId,
}) async {
  final groups = [
    for (final g in ref.read(groupsProvider).snap.groups)
      if (g.has(GroupFeature.request) || g.id == groupId) g,
  ];
  if (groups.isEmpty) {
    toast(context, 'الطلبات تحتاج مجموعة. أنشئ مجموعة من «مشاركة» أول.');
    openSharing(context);
    return;
  }
  final nav = Navigator.of(context);
  await nav.push(
    MaterialPageRoute<void>(
      builder: (_) => _RequestForm(groups: groups, groupId: groupId),
    ),
  );
}

class _RequestForm extends ConsumerStatefulWidget {
  const _RequestForm({required this.groups, this.groupId});
  final List<Group> groups;
  final String? groupId;
  @override
  ConsumerState<_RequestForm> createState() => _RequestFormState();
}

class _RequestFormState extends ConsumerState<_RequestForm> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _textKey = GlobalKey();
  final _whoKey = GlobalKey();
  final _groupKey = GlobalKey();
  late String? _group =
      widget.groupId ??
      (widget.groups.length == 1 ? widget.groups.single.id : null);
  var _one = false;
  String? _to;
  Day? _day;
  int? _before;

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _publish() async {
    final gid = _group!;
    final id = await ref
        .read(groupsProvider.notifier)
        .add(gid, SharedKind.request, {
          'text': _text.text.trim(),
          if (_one && _to != null) 'to': _to,
          if (_day != null) 'date': _day!.key,
          if (_day != null && _before != null) 'before': _before,
        });
    if (!mounted || id == null) return;
    final nav = Navigator.of(context)..pop();
    if (nav.context.mounted) await openSharedItem(nav.context, ref, gid, id);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final me = ref.watch(groupsRemoteProvider)?.myId;
    final g = widget.groups.where((x) => x.id == _group).firstOrNull;
    final others = [
      for (final m in g?.members ?? const <Member>[])
        if (m.userId != me) m,
    ];
    final other = _day != null && _day != today && _day != today.next;
    return FormPage(
      title: 'طلب جديد',
      saveLabel: 'انشر الطلب',
      needs: [
        if (_text.text.trim().isEmpty)
          Need(_textKey, 'وش المطلوب', focus: _focus),
        if (g == null) Need(_groupKey, 'المجموعة'),
        if (_one && _to == null) Need(_whoKey, 'الشخص'),
      ],
      onSave: _publish,
      children: [
        if (widget.groupId != null && g != null)
          Text('ينشر في «${g.name}»', style: T.meta.copyWith(color: c.muted)),
        FieldLabel('وش المطلوب؟', key: _textKey),
        TextField(
          controller: _text,
          focusNode: _focus,
          textInputAction: TextInputAction.done,
          maxLength: 120,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: 'جيب الحليب، ودّ سارة النادي…',
            counterText: '',
          ),
        ),
        if (_text.text.trim().isEmpty) ...[
          const SizedBox(height: 8),
          OptionGrid(
            columns: 2,
            children: [
              for (final (t, ic) in byUsage(
                ref.watch(appDataProvider).meta,
                'request',
                _requestIdeas,
                (x) => x.$1,
              ).take(4))
                OptionTile(
                  label: t,
                  icon: ic,
                  selected: false,
                  onTap: () => setState(() => _text.text = t),
                ),
            ],
          ),
        ],
        if (widget.groupId == null && widget.groups.length > 1) ...[
          FieldLabel('في أي مجموعة؟', key: _groupKey),
          OptionGrid(
            columns: 2,
            children: [
              for (final x in widget.groups)
                OptionTile(
                  label: x.name,
                  icon: groupIcon(x),
                  selected: x.id == _group,
                  onTap: () => setState(() {
                    _group = x.id;
                    _to = null;
                  }),
                ),
            ],
          ),
        ],
        FieldLabel('لمين؟', key: _whoKey),
        Segmented<bool>(
          values: const [false, true],
          labels: const ['لأي أحد', 'لشخص محدد'],
          selected: _one,
          onChanged: (v) => setState(() {
            _one = v;
            if (v && others.length == 1) _to = others.single.userId;
          }),
        ),
        if (_one) ...[
          const SizedBox(height: 8),
          if (others.isEmpty)
            Text(
              g == null
                  ? 'اختر المجموعة أول.'
                  : 'ما فيه غيرك في المجموعة. ادعُ أحد أول.',
              style: T.meta.copyWith(color: c.muted),
            )
          else
            OptionGrid(
              children: [
                for (final m in others)
                  OptionTile(
                    label: m.name,
                    selected: m.userId == _to,
                    onTap: () => setState(() => _to = m.userId),
                  ),
              ],
            ),
        ],
        const FieldLabel('متى؟ (اختياري)'),
        OptionGrid(
          columns: 2,
          children: [
            OptionTile(
              label: 'بدون موعد',
              selected: _day == null,
              onTap: () => setState(() {
                _day = null;
                _before = null;
              }),
            ),
            OptionTile(
              label: 'اليوم',
              selected: _day == today,
              onTap: () => setState(() => _day = today),
            ),
            OptionTile(
              label: 'بكرة',
              selected: _day == today.next,
              onTap: () => setState(() => _day = today.next),
            ),
            OptionTile(
              label: other
                  ? '${arabicWeekdays[_day!.weekday]} ${fmtDayShort(_day!)}'
                  : 'يوم ثاني',
              icon: other ? null : Icons.calendar_month_outlined,
              selected: other,
              onTap: () async {
                final d = await pickDay(context, from: today, initial: _day);
                if (d != null) setState(() => _day = d);
              },
            ),
          ],
        ),
        if (_day != null) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _before == null
                    ? OptionTile(
                        label: 'قبل ساعة معيّنة؟ (اختياري)',
                        icon: Icons.schedule,
                        selected: false,
                        onTap: () async {
                          final v = await pickTime(
                            context,
                            initial: 20 * 60,
                            title: 'قبل الساعة',
                          );
                          if (v != null) setState(() => _before = v);
                        },
                      )
                    : TimeField(
                        label: 'قبل الساعة',
                        value: _before!,
                        onChanged: (v) => setState(() => _before = v),
                      ),
              ),
              if (_before != null)
                IconButton(
                  tooltip: 'بدون ساعة',
                  onPressed: () => setState(() => _before = null),
                  icon: Icon(Icons.close, color: c.muted),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// عنوان الصفحة وتحته سطر (المجموعة أو العدد).
class _TitleSub extends StatelessWidget {
  const _TitleSub(this.title, this.sub);
  final String title;
  final String sub;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      Text(
        sub,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: T.meta.copyWith(color: context.c.muted),
      ),
    ],
  );
}

/// شريط ثابت تحت لفعل الصفحة، فوق الكيبورد.
class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        10 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: c.page,
        border: Border(top: BorderSide(color: c.line)),
      ),
      // العمود يخلي الشريط بطول الزر بس.
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [child],
        ),
      ),
    );
  }
}
