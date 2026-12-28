part of 'sharing_page.dart';

// ---------------------------------------------------------------------------
// تحديات المجموعة (umar 2026-12-28): البطاقة فيها الهدف وتقدّمك اليوم وفعل
// واحد. «تقدّمك» و«تقدّم المجموعة» والمشاركين في صفحة التحدي. التسجيل هو
// نفسه سجل «يومي»، فينحسب مرة وحدة.
// ---------------------------------------------------------------------------

/// كل اللي تحتاجه البطاقة والصفحة عن التحدي.
class _ChallengeView {
  _ChallengeView(WidgetRef ref, this.item, GroupsSnapshot snap, this.me)
    : today = ref.watch(todayProvider),
      ch = sharedChallengeOf(item, ref.watch(todayProvider))!,
      joined = [
        for (final a in snap.answers(item.id))
          if (a.status == 'joined') a,
      ],
      // عدّي أنا من جهازي (أحدث من اللي على السيرفر).
      local = ref
          .watch(challengeProgressProvider)
          .where((p) => p.challenge.group == item.id)
          .firstOrNull,
      logged = amountOnDay(
        ref.watch(appDataProvider),
        item.payload['src'] as String? ?? '',
        ChallengeUnit.values.asNameMap()[item.payload['u']],
        ref.watch(todayProvider),
      );

  final SharedItem item;
  final String? me;
  final Day today;
  final Challenge ch;
  final List<SharedResponse> joined;
  final ChallengeProgress? local;
  final num? logged;

  bool get mine => local != null || joined.any((a) => a.userId == me);
  bool get coop => ch.mode != ChallengeMode.compete;
  bool get over => ch.overOn(today);
  bool get started => !today.isBefore(ch.start);
  bool get todayMet => local?.todayMet ?? false;
  bool get hasAmount => ch.unit != null && ch.target != null;

  /// كمية اليوم للعرض. «تمّ» بدون رقم = الهدف كامل.
  num get amount {
    if (!hasAmount) return todayMet ? 1 : 0;
    final v = logged ?? 0;
    return v == 0 && todayMet ? ch.target! : v;
  }

  double get todayRatio =>
      todayMet ? 1 : (hasAmount ? (amount / ch.target!).clamp(0, 1) : 0) * 1.0;

  String get dayText => today.isAfter(ch.end)
      ? 'انتهى'
      : !started
      ? 'يبدأ ${fmtDayShort(ch.start)}'
      : nums('يوم ${today.difference(ch.start) + 1} من ${ch.days}');

  String get todayText => hasAmount
      ? todayAmountText(amount, ch.target, ch.unit!)
      : todayMet
      ? 'تمّ اليوم'
      : 'لسا اليوم';

  int metOf(SharedResponse a) => a.userId == me && local != null
      ? local!.met
      : ((a.value?['met'] as num?)?.toInt() ?? 0);
  bool todayOf(SharedResponse a) => a.userId == me && local != null
      ? local!.todayMet
      : a.value?['today'] == true;

  int get total => joined.fold(0, (s, a) => s + metOf(a));
  int get need => ch.goal * (joined.isEmpty ? 1 : joined.length);

  /// انتهى يومه ولا بقي شي ينسجّل («تمّ» مرة وحدة تكفي).
  bool get canLog =>
      mine &&
      started &&
      !over &&
      !(todayMet && logWayOf(ch.src, ch.unit) == LogWay.done);

  Future<void> log(BuildContext context, WidgetRef ref) => logSession(
    context,
    ref,
    src: ch.src,
    title: ch.title,
    icon: ch.icon,
    unit: ch.unit,
    target: ch.target,
  );

  String get action => logActionOf(ch.src, ch.unit, met: todayMet);
}

/// شريط تقدّم رفيع.
class _ThinBar extends StatelessWidget {
  const _ThinBar(this.value, {this.done = false});
  final double value;
  final bool done;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(
        value: value.clamp(0, 1),
        minHeight: 6,
        backgroundColor: c.sunk,
        color: done ? c.good : c.accent,
      ),
    );
  }
}

class _ChallengeCard extends ConsumerWidget {
  const _ChallengeCard({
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
    final v = _ChallengeView(ref, item, snap, me);
    return MCard(
      onTap: () => openGroupChallenge(context, group.id, item.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconSquare(
                challengeIcon(v.ch.icon),
                bg: c.accentSoft,
                fg: c.accent,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'تحدي ${v.ch.title}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: T.cardTitle,
                    ),
                    Text(
                      '${v.ch.goalText} · ${v.coop ? 'نتشجّع سوا' : 'نتنافس'}',
                      style: T.meta.copyWith(color: c.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Text(v.dayText, style: T.meta.copyWith(color: c.muted)),
              const EnterChevron(),
            ],
          ),
          const SizedBox(height: 12),
          if (v.over)
            Text(_resultText(v, group), style: T.body.copyWith(color: c.ink2))
          else if (!v.mine)
            PillButton(
              label: 'انضم للتحدي',
              icon: Icons.emoji_events_outlined,
              expand: true,
              onPressed: () =>
                  ref.read(groupsProvider.notifier).joinChallenge(item),
            )
          else ...[
            _ThinBar(v.todayRatio, done: v.todayMet),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text(
                    v.todayText,
                    style: T.body.copyWith(color: v.todayMet ? c.good : c.ink2),
                  ),
                ),
                if (v.canLog)
                  _RowButton(
                    v.action,
                    primary: !v.todayMet,
                    onTap: () => v.log(context, ref),
                  )
                else if (v.todayMet)
                  Icon(Icons.check, color: c.good),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

String _resultText(_ChallengeView v, Group g) {
  if (v.joined.isEmpty) return 'خلص التحدي';
  if (v.coop) {
    return v.total >= v.need
        ? 'وصلتوا الهدف سوا 🎉'
        : nums('وصلتوا ${v.total} من ${v.need}. المرة الجاية أقرب!');
  }
  final r = [...v.joined]..sort((a, b) => v.metOf(b).compareTo(v.metOf(a)));
  String name(SharedResponse a) =>
      a.userId == v.me ? 'أنت' : g.nameOf(a.userId);
  final top = [
    for (final a in r)
      if (v.metOf(a) == v.metOf(r.first)) name(a),
  ];
  return top.length > 1
      ? 'تعادل! ${top.join(' و')}'
      : 'الفايز: ${top.single} 🎉';
}

void openGroupChallenge(BuildContext context, String groupId, String itemId) =>
    pushPage(context, GroupChallengePage(groupId: groupId, itemId: itemId));

/// صفحة التحدي: «تقدّمك» لحاله، و«تقدّم المجموعة» لحاله.
class GroupChallengePage extends ConsumerStatefulWidget {
  const GroupChallengePage({
    super.key,
    required this.groupId,
    required this.itemId,
  });
  final String groupId;
  final String itemId;
  @override
  ConsumerState<GroupChallengePage> createState() => _GroupChallengePageState();
}

class _GroupChallengePageState extends ConsumerState<GroupChallengePage> {
  /// اللي أرسلت لهم «كفو» من هالصفحة (عشان ما يتكرر بالغلط).
  final _cheered = <String>{};

  Future<void> _cheer(SharedResponse a, Group g, String title) async {
    if (!_cheered.add(a.userId)) return;
    setState(() {});
    unawaited(HapticFeedback.selectionClick());
    await ref.read(groupsProvider.notifier).add(g.id, SharedKind.cheer, {
      'to': a.userId,
      'text': 'كفو',
      'title': title,
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final snap = ref.watch(groupsProvider).snap;
    final g = snap.group(widget.groupId);
    final item = snap.items.where((i) => i.id == widget.itemId).firstOrNull;
    if (g == null ||
        item == null ||
        sharedChallengeOf(item, ref.watch(todayProvider)) == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('التحدي')),
        body: const Center(child: Text('التحدي ما عاد موجود', style: T.body)),
      );
    }
    final me = ref.watch(groupsRemoteProvider)?.myId;
    final v = _ChallengeView(ref, item, snap, me);
    final ch = v.ch;
    final members = [...v.joined];
    if (!v.coop) {
      members.sort((a, b) => v.metOf(b).compareTo(v.metOf(a)));
    }
    final done = v.local?.met ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: _TitleSub('تحدي ${ch.title}', '${ch.goalText} · ${v.dayText}'),
        actions: [
          IconButton(
            tooltip: 'خيارات التحدي',
            onPressed: () => showCardMenu(context, ref, item, g),
            icon: const Icon(Icons.more_horiz),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          if (v.over)
            MCard(
              child: Text(
                _resultText(v, g),
                textAlign: TextAlign.center,
                style: T.cardTitle,
              ),
            ),
          const SectionTitle('تقدّمك'),
          MCard(
            child: v.mine
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          ProgressRing(
                            progress: v.over ? done / ch.goal : v.todayRatio,
                            size: 84,
                            stroke: 8,
                            color: v.todayMet || (v.over && done >= ch.goal)
                                ? c.good
                                : c.accent,
                            child: v.todayMet
                                ? Icon(Icons.check, color: c.good, size: 28)
                                : Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: FittedBox(
                                      child: Text(
                                        nums(
                                          v.over
                                              ? '$done'
                                              : amountPlain(v.amount),
                                        ),
                                        style: T.stat.copyWith(fontSize: 24),
                                      ),
                                    ),
                                  ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (!v.over)
                                  Text(v.todayText, style: T.cardTitle),
                                Text(
                                  nums('كمّلت $done من ${daysCount(ch.goal)}'),
                                  style: T.meta.copyWith(color: c.ink2),
                                ),
                                const SizedBox(height: 8),
                                if (v.local != null)
                                  DayDots(marks: v.local!.marks),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (v.canLog) ...[
                        const SizedBox(height: 14),
                        PillButton(
                          label: v.action,
                          icon: Icons.add,
                          expand: true,
                          onPressed: () => v.log(context, ref),
                        ),
                      ],
                    ],
                  )
                : v.over
                ? Text(
                    'ما كنت منضم لهالتحدي.',
                    style: T.body.copyWith(color: c.ink2),
                  )
                : PillButton(
                    label: 'انضم للتحدي',
                    icon: Icons.emoji_events_outlined,
                    expand: true,
                    onPressed: () =>
                        ref.read(groupsProvider.notifier).joinChallenge(item),
                  ),
          ),
          if (v.coop) ...[
            const SectionTitle('تقدّم المجموعة'),
            MCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    nums('${v.total} من ${daysCount(v.need)}'),
                    style: T.cardTitle,
                  ),
                  const SizedBox(height: 8),
                  _ThinBar(v.total / v.need, done: v.total >= v.need),
                  const SizedBox(height: 8),
                  Text(
                    'أي يوم يكمّل فيه واحد منكم الهدف ينحسب للكل.',
                    style: T.meta.copyWith(color: c.muted),
                  ),
                ],
              ),
            ),
          ],
          SectionTitle(
            v.coop ? 'المشاركين اليوم' : 'الترتيب حسب أيام تحقيق الهدف',
          ),
          MCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Column(
              children: [
                if (members.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'ما انضم أحد للحين',
                      style: T.body.copyWith(color: c.muted),
                    ),
                  ),
                for (final a in members)
                  _MemberRow(
                    name: a.userId == me ? 'أنت' : g.nameOf(a.userId),
                    isMe: a.userId == me,
                    // نفس العدد = نفس المركز.
                    rank: v.coop
                        ? null
                        : 1 +
                              members
                                  .where((b) => v.metOf(b) > v.metOf(a))
                                  .length,
                    sub: v.coop && !v.over
                        ? (v.todayOf(a) ? 'هدف اليوم تمّ' : 'هدف اليوم باقي')
                        : nums('${v.metOf(a)} من ${daysCount(ch.goal)}'),
                    done: v.todayOf(a),
                    cheered: _cheered.contains(a.userId),
                    onCheer: a.userId == me
                        ? null
                        : () => _cheer(a, g, ch.title),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          NoteLine(
            ch.src == 'habit:read'
                ? 'المجموعة تشوف إذا كمّلت هدف اليوم وكم يوم كمّلت. كم صفحة قريت ووين وصلت في الكتاب يبقى عندك.'
                : 'المجموعة تشوف إذا كمّلت هدف اليوم وكم يوم كمّلت بس. أرقامك وسجلّك يبقى عندك.',
            icon: Icons.lock_outline,
          ),
        ],
      ),
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({
    required this.name,
    required this.isMe,
    required this.sub,
    required this.done,
    required this.cheered,
    this.rank,
    this.onCheer,
  });
  final String name;
  final bool isMe;
  final String sub;
  final bool done;
  final bool cheered;
  final int? rank;
  final VoidCallback? onCheer;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          if (rank != null)
            SizedBox(
              width: 28,
              child: Text(
                nums('$rank'),
                style: T.cardTitle.copyWith(color: c.muted),
              ),
            )
          else ...[
            Icon(
              done ? Icons.check_circle : Icons.radio_button_unchecked,
              size: 20,
              color: done ? c.good : c.lineStrong,
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: T.body.copyWith(
                    fontWeight: isMe ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                Text(sub, style: T.meta.copyWith(color: c.muted)),
              ],
            ),
          ),
          if (onCheer != null)
            cheered
                ? Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text('وصلت', style: T.label.copyWith(color: c.good)),
                  )
                : _RowButton('كفو', onTap: onCheer!),
        ],
      ),
    );
  }
}

// -- تحدي جديد ---------------------------------------------------------------

class NewGroupChallengePage extends ConsumerStatefulWidget {
  const NewGroupChallengePage({super.key, required this.groupId});
  final String groupId;
  @override
  ConsumerState<NewGroupChallengePage> createState() =>
      _NewGroupChallengePageState();
}

class _NewGroupChallengePageState extends ConsumerState<NewGroupChallengePage> {
  final _srcKey = GlobalKey();
  var _compete = false;
  ChallengeSource? _src;
  num? _target;
  var _days = 7;

  void _pick(ChallengeSource s) => setState(() {
    _src = s;
    _target = s.unit == null ? null : s.targets[s.targets.length ~/ 2];
  });

  Future<void> _start(Group g) async {
    final s = _src!;
    final ch = Challenge(
      id: newId(),
      src: s.id,
      title: s.title,
      icon: s.icon,
      metric: s.unit == null ? ChallengeMetric.days : ChallengeMetric.amount,
      target: _target,
      unit: s.unit,
      days: _days,
      goal: _days,
      start: ref.read(todayProvider),
      mode: _compete ? ChallengeMode.compete : ChallengeMode.coop,
    );
    await noteUse(ref, 'challenge', s.id);
    await ref.read(groupsProvider.notifier).startChallenge(g.id, ch);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final data = ref.watch(appDataProvider);
    final today = ref.watch(todayProvider);
    final snap = ref.watch(groupsProvider).snap;
    final g = snap.group(widget.groupId);
    if (g == null) return Scaffold(appBar: AppBar());
    final running = {
      for (final i in snap.of(g.id, SharedKind.challenge))
        if (sharedChallengeOf(i, today)?.overOn(today) == false)
          i.payload['src'],
    };
    final all = byUsage(
      data.meta,
      'challenge',
      challengeSources(data, today),
      (s) => s.id,
    );
    Widget tile(ChallengeSource s) {
      final run = running.contains(s.id);
      final no = _compete && s.coopOnly;
      final off = run || no;
      return Opacity(
        opacity: off ? .5 : 1,
        child: PickTile(
          icon: challengeIcon(s.icon),
          label: s.title,
          sub: run
              ? 'شغّال في المجموعة'
              : no
              ? 'نتشجّع سوا بس'
              : s.unit == null
              ? 'كل يوم'
              : nums(
                  '${amountText(_src?.id == s.id ? _target! : s.targets[s.targets.length ~/ 2], s.unit!)} في اليوم',
                ),
          wide: true,
          selected: _src?.id == s.id,
          onTap: () {
            if (off) {
              toast(
                context,
                run
                    ? '«${s.title}» شغّال في المجموعة الحين.'
                    : '«${s.title}» بدون منافسة، نتشجّع سوا بس.',
              );
            } else {
              _pick(s);
            }
          },
        ),
      );
    }

    Widget grid(Iterable<ChallengeSource> l) => PickGrid(
      columns: 2,
      height: 58 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 1.6),
      children: [for (final s in l) tile(s)],
    );
    final own = all.where(isOwnSource);
    return FormPage(
      title: 'تحدي جديد',
      saveLabel: 'ابدأ التحدي',
      needs: [if (_src == null) Need(_srcKey, 'التحدي')],
      onSave: () => _start(g),
      children: [
        Text('ينشر في «${g.name}»', style: T.meta.copyWith(color: c.muted)),
        const SizedBox(height: 12),
        Segmented<bool>(
          values: const [false, true],
          labels: const ['نتشجّع سوا', 'نتنافس'],
          selected: _compete,
          onChanged: (v) => setState(() {
            _compete = v;
            if (v && _src?.coopOnly == true) _src = null;
          }),
        ),
        const SizedBox(height: 6),
        Text(
          _compete
              ? 'ترتيب بعدد الأيام اللي كمّل فيها كل واحد هدفه.'
              : 'هدف واحد للكل: كل يوم يكمّله واحد منكم ينحسب للمجموعة.',
          style: T.meta.copyWith(color: c.muted),
        ),
        FieldLabel('وش التحدي؟', key: _srcKey),
        grid(all.where((s) => !isOwnSource(s))),
        if (own.isNotEmpty) ...[
          const FieldLabel('من عاداتك الخاصة'),
          Text(
            'الاسم هنا مثل ما كتبته أنت في «روتيني»، وبيشوفه الكل.',
            style: T.meta.copyWith(color: c.muted),
          ),
          const SizedBox(height: 8),
          grid(own),
        ],
        SettingGroup(
          children: [
            if (_src?.unit != null)
              SettingRow(
                label: 'هدف اليوم',
                value: amountText(_target!, _src!.unit!),
                onTap: () async {
                  final v = await pickOne<num>(
                    context,
                    title: 'كم في اليوم؟',
                    values: _src!.targets,
                    label: (n) => nums(amountText(n, _src!.unit!)),
                    selected: _target,
                  );
                  if (v != null) setState(() => _target = v);
                },
              ),
            SettingRow(
              label: 'المدة',
              value: daysCount(_days),
              onTap: () async {
                final v = await pickOne<int>(
                  context,
                  title: 'كم يوم؟',
                  values: const [7, 14, 30],
                  label: daysCount,
                  selected: _days,
                );
                if (v != null) setState(() => _days = v);
              },
            ),
          ],
        ),
      ],
    );
  }
}
