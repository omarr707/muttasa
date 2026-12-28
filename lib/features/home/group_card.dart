part of 'sharing_page.dart';

// ---------------------------------------------------------------------------
// بطاقة المجموعة (umar 2026-12-28): كل شي ترسله يبان محتواه في مكانه،
// وتتفاعل معه بدون ما تفتح شي: أغراض القائمة، خيارات التصويت، ردّك على
// المناسبة، تقدّم التحدي، والأدوار الجاية. كل الأنواع بنفس الهيكل:
// الرأس (الرمز والاسم والحالة)، ثم المحتوى، ثم «علّق» وآخر تعليق.
// ---------------------------------------------------------------------------

/// رأس البطاقة: ينقرأ بنظرة.
class _CardLook {
  const _CardLook(
    this.icon,
    this.title,
    this.status, {
    this.wait = false,
    this.good = false,
    this.date,
  });
  final IconData icon;
  final String title;
  final String status;

  /// ينتظر ردّك.
  final bool wait;
  final bool good;

  /// الموعد المؤكد: مربع التاريخ بدل الرمز.
  final Day? date;
}

String _shortDay(Day d, Day today) => d == today
    ? 'اليوم'
    : d == today.next
    ? 'بكرة'
    : d.difference(today) > 0 && d.difference(today) < 7
    ? arabicWeekdays[d.weekday]!
    : fmtDayShort(d);

_CardLook _lookOf(
  WidgetRef ref,
  FeedEntry e,
  Group g,
  GroupsSnapshot snap,
  String? me,
) {
  final ctrl = ref.read(groupsProvider.notifier);
  final today = ref.watch(todayProvider);
  final i = e.item;
  if (e.list case final l?) {
    return _CardLook(
      l.priced ? Icons.table_chart_outlined : Icons.shopping_cart_outlined,
      l.name,
      l.status,
      good: l.left.isEmpty && l.bought.isNotEmpty,
    );
  }
  switch (i.kind) {
    case SharedKind.request:
      final st = requestStateOf(ctrl, i, snap, me);
      final when = requestWhen(i, today);
      final claimer = ctrl.claimerOf(i, snap);
      final status = switch (st) {
        RequestState.open => 'يحتاج أحد',
        RequestState.forMe => 'لك أنت',
        RequestState.mine => 'عليك',
        RequestState.others =>
          claimer != null
              ? 'على ${g.nameOf(claimer)}'
              : 'بانتظار ${g.nameOf(i.to)}',
        RequestState.done =>
          'تمّ · ${i.doneBy == me ? 'أنت' : g.nameOf(i.doneBy)}',
      };
      return _CardLook(
        Icons.checklist_rtl,
        i.text,
        [status, if (st != RequestState.done) ?when].join(' · '),
        wait: st == RequestState.forMe,
        good: st == RequestState.done,
      );
    case SharedKind.challenge:
      final v = _ChallengeView(ref, i, snap, me);
      return _CardLook(
        challengeIcon(v.ch.icon),
        'تحدي ${v.ch.title}',
        v.over ? _resultText(v, g) : '${v.ch.goalText} · ${v.dayText}',
      );
    case SharedKind.poll:
      final p = PollResult.of(i, snap, g, me);
      final until = p.until;
      return _CardLook(
        Icons.poll_outlined,
        '${i.payload['q'] ?? ''}',
        p.closed
            ? (p.top == 0
                  ? 'قفل بدون أصوات'
                  : 'الفايز: ${[for (var k = 0; k < p.opts.length; k++)
                      if (p.counts[k] == p.top) p.opts[k]].join(' و')}')
            : [
                'صوّت ${p.voters} من ${g.members.length}',
                if (p.multi) 'أكثر من إجابة',
                if (until != null) 'يقفل ${_untilLabel(until, today)}',
              ].join(' · '),
        good: p.closed && p.top > 0,
      );
    case SharedKind.event:
      final place = '${i.payload['place'] ?? ''}'.trim();
      if (i.isProposal && i.confirmedOpt == null) {
        final n = snap.answers(i.id).where((r) => r.status == 'vote').length;
        final until = i.until;
        return _CardLook(
          Icons.event_outlined,
          i.text,
          [
            if (place.isNotEmpty) place,
            'ردّ $n من ${g.members.length}',
            if (i.votingClosed)
              'قفل التصويت'
            else if (until != null)
              'يقفل ${_untilLabel(until, today)}',
          ].join(' · '),
        );
      }
      final changed =
          ctrl.attendOf(i, snap) == AttendState.changed && i.date != null;
      return _CardLook(
        Icons.event_outlined,
        i.text,
        [
          if (changed) 'تغيّر الموعد',
          if (i.date != null)
            fmtRange(i.start, (i.start + i.duration) % minutesPerDay),
          if (place.isNotEmpty) place,
        ].join(' · '),
        wait: changed,
        date: i.date,
      );
    case SharedKind.rota:
      final days = {
        for (final x in (i.payload['days'] as List?) ?? const [])
          (x as num).toInt(),
      };
      return _CardLook(
        Icons.repeat_rounded,
        '${i.payload['title'] ?? ''}',
        '${weekdaysLabel(days)} · ${fmtTime((i.payload['start'] as num?)?.toInt() ?? 7 * 60)}',
      );
    default:
      return _CardLook(Icons.article_outlined, i.text, '');
  }
}

/// «نورة · 9:12 ص»، ومعها علامة الإرسال لبطاقاتك.
class _ByLine extends StatelessWidget {
  const _ByLine({
    required this.who,
    required this.at,
    required this.mine,
    required this.today,
    required this.send,
    required this.itemId,
  });
  final String who;
  final DateTime at;
  final bool mine;
  final Day today;
  final SendState? send;
  final String itemId;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          Text(
            '${mine ? 'أنت' : who} · ${agoLabel(at, today)}',
            style: T.micro.copyWith(
              color: mine ? c.muted : c.accent,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (mine) ...[
            const SizedBox(width: 6),
            SendMark(state: send, itemId: itemId),
          ],
        ],
      ),
    );
  }
}

/// «ما وصلت للمجموعة · إعادة المحاولة».
class _FailedLine extends ConsumerWidget {
  const _FailedLine(this.ids);
  final List<String> ids;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        spacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('ما وصلت للمجموعة', style: T.micro.copyWith(color: c.coral)),
          TextButton.icon(
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              foregroundColor: c.accent,
            ),
            onPressed: () {
              for (final id in ids) {
                unawaited(ref.read(groupsProvider.notifier).retry(id));
              }
            },
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('إعادة المحاولة'),
          ),
        ],
      ),
    );
  }
}

/// حالة إرسال البطاقة (القائمة بطاقة وحدة لكل أغراضها)، واللي ما وصل منها.
(SendState?, List<String>) _sendOf(GroupsState st, Set<String> ids) {
  final failed = [
    for (final i in ids)
      if (st.sending[i] == SendState.failed) i,
  ];
  return (
    failed.isNotEmpty
        ? SendState.failed
        : ids.any((i) => st.sending[i] != null)
        ? SendState.pending
        : null,
    failed,
  );
}

/// البطاقة في المحادثة: مين ومتى، والمحتوى كامل، و«علّق» تحته.
class _FeedCard extends ConsumerWidget {
  const _FeedCard({
    super.key,
    required this.entry,
    required this.group,
    required this.snap,
    required this.me,
    required this.fresh,
    required this.flash,
  });
  final FeedEntry entry;
  final Group group;
  final GroupsSnapshot snap;
  final String? me;

  /// جديدة عليك (أو نشرتها الحين): إطار يميّزها.
  final bool fresh;
  final bool flash;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = entry;
    final by = e.last ?? e.item;
    final (send, failed) = _sendOf(ref.watch(groupsProvider), e.ids);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ByLine(
            who: group.nameOf(by.by),
            at: by.at,
            mine: by.by == me,
            today: ref.watch(todayProvider),
            send: send,
            itemId: failed.firstOrNull ?? e.item.id,
          ),
          const SizedBox(height: 4),
          GestureDetector(
            onLongPress: () => showCardMenu(context, ref, e.item, group),
            child: _Glow(
              on: flash,
              child: _FullCard(
                entry: e,
                group: group,
                snap: snap,
                me: me,
                fresh: fresh,
                footer: true,
              ),
            ),
          ),
          if (failed.isNotEmpty) _FailedLine(failed),
        ],
      ),
    );
  }
}

/// الهيكل الموحّد: الرأس والمحتوى والتذييل.
class _FullCard extends ConsumerWidget {
  const _FullCard({
    required this.entry,
    required this.group,
    required this.snap,
    required this.me,
    this.fresh = false,
    this.footer = false,
  });
  final FeedEntry entry;
  final Group group;
  final GroupsSnapshot snap;
  final String? me;
  final bool fresh;
  final bool footer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final i = entry.item;
    final k = _lookOf(ref, entry, group, snap, me);
    final list = entry.list;
    // القائمة والتحدي لهم صفحة كاملة، والتصويت له «مين اختار وش».
    final open = list != null
        ? () => openGroupList(context, group.id, list.id)
        : switch (i.kind) {
            SharedKind.challenge => () => openGroupChallenge(
              context,
              group.id,
              i.id,
            ),
            SharedKind.poll => () => _showVotes(context, i, group, snap, me),
            _ => null,
          };
    final act = i.kind == SharedKind.challenge && !_tight(context)
        ? _challengeAct(context, ref, _ChallengeView(ref, i, snap, me))
        : null;
    final body = list != null
        ? _ListBody(key: ValueKey(list.id), list: list, group: group)
        : switch (i.kind) {
            SharedKind.challenge => _ChallengeBody(
              item: i,
              group: group,
              snap: snap,
              me: me,
            ),
            SharedKind.poll => _PollBody(
              item: i,
              group: group,
              snap: snap,
              me: me,
            ),
            SharedKind.event => _EventBody(
              item: i,
              group: group,
              snap: snap,
              me: me,
            ),
            SharedKind.request => _RequestActions(item: i, snap: snap, me: me),
            SharedKind.rota => _RotaBody(item: i, group: group, me: me),
            _ => null,
          };
    return MCard(
      padding: EdgeInsets.zero,
      border: fresh ? c.accent.withValues(alpha: .55) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: open,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 10, 8),
              child: Row(
                children: [
                  if (k.date case final d?)
                    _DateSquare(d)
                  else
                    IconSquare(k.icon, bg: c.accentSoft, fg: c.accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          k.title,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: T.cardTitle,
                        ),
                        if (k.status.isNotEmpty)
                          Text(
                            nums(k.status),
                            style: T.meta.copyWith(
                              color: k.wait
                                  ? c.now
                                  : k.good
                                  ? c.good
                                  : c.ink2,
                              fontWeight: k.wait ? FontWeight.w700 : null,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (list != null)
                    Semantics(
                      label: 'افتح القائمة كاملة',
                      child: Icon(Icons.open_in_full, size: 18, color: c.ink2),
                    )
                  else if (act != null)
                    _RowButton(
                      act.label,
                      onTap: act.onTap,
                      primary: act.primary,
                    )
                  else if (i.kind == SharedKind.challenge)
                    const EnterChevron(),
                ],
              ),
            ),
          ),
          if (body != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: body,
            ),
          if (footer)
            _CardFooter(entry: entry, group: group, snap: snap, me: me),
        ],
      ),
    );
  }
}

/// «السبت · 2 · يناير».
class _DateSquare extends StatelessWidget {
  const _DateSquare(this.day);
  final Day day;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      constraints: const BoxConstraints(minWidth: 52),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      decoration: BoxDecoration(
        color: c.accentSoft,
        borderRadius: BorderRadius.circular(R.sm + 2),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            arabicWeekdays[day.weekday]!,
            style: T.micro.copyWith(color: c.accent),
          ),
          Text(
            nums('${day.day}'),
            style: T.stat.copyWith(fontSize: 19, height: 1.2, color: c.accent),
          ),
          Text(
            fmtDayShort(day).split(' ').last,
            style: T.micro.copyWith(color: c.accent),
          ),
        ],
      ),
    );
  }
}

/// «علّق»، آخر تعليق، والتفاعل. لمسة على التعليق تفتح الكل.
class _CardFooter extends ConsumerWidget {
  const _CardFooter({
    required this.entry,
    required this.group,
    required this.snap,
    required this.me,
  });
  final FeedEntry entry;
  final Group group;
  final GroupsSnapshot snap;
  final String? me;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final i = entry.item;
    final comments = _commentsOn(snap, entry.ids);
    final last = comments.lastOrNull;
    final counts = <String, int>{};
    for (final r in snap.reactionsOf(i.id)) {
      counts[r.emoji] = (counts[r.emoji] ?? 0) + 1;
    }
    final emoji = [for (final r in counts.entries) '${r.key} ${r.value}'];
    void details() => showCardDetails(context, group.id, entry.id);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Row(
        children: [
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: c.ink2,
              textStyle: T.meta,
              padding: const EdgeInsetsDirectional.only(start: 14, end: 8),
              minimumSize: const Size(0, 44),
            ),
            onPressed: () => _askComment(context, ref, i),
            icon: const Icon(Icons.mode_comment_outlined, size: 16),
            label: const Text('علّق'),
          ),
          Expanded(
            child: last == null && emoji.isEmpty
                ? const SizedBox(height: 44)
                : InkWell(
                    onTap: details,
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 44),
                      alignment: AlignmentDirectional.centerStart,
                      child: Text.rich(
                        TextSpan(
                          children: [
                            if (emoji.isNotEmpty)
                              TextSpan(
                                text: nums(
                                  '${emoji.join(' ')}${last == null ? '' : '  '}',
                                ),
                              ),
                            if (last != null) ...[
                              TextSpan(
                                text:
                                    '${last.by == me ? 'أنت' : group.nameOf(last.by)}: ',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              TextSpan(text: last.text),
                              if (comments.length > 1)
                                TextSpan(text: nums(' (${comments.length})')),
                            ],
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: T.meta.copyWith(color: c.ink2),
                      ),
                    ),
                  ),
          ),
          IconButton(
            tooltip: 'خيارات البطاقة',
            onPressed: () => showCardMenu(context, ref, i, group),
            icon: Icon(Icons.more_horiz, size: 18, color: c.muted),
          ),
        ],
      ),
    );
  }
}

// -- القائمة ------------------------------------------------------------------

/// أغراض القائمة: تأشّر وتضيف من البطاقة. أول 5، والباقي بلمسة.
class _ListBody extends ConsumerStatefulWidget {
  const _ListBody({super.key, required this.list, required this.group});
  final GroupList list;
  final Group group;
  @override
  ConsumerState<_ListBody> createState() => _ListBodyState();
}

class _ListBodyState extends ConsumerState<_ListBody> {
  static const _first = 5;
  var _all = false;

  /// ترتيبها وهي ظاهرة: المؤشّر يبقى مكانه وما ينط لتحت.
  var _order = <String>[];

  List<SharedItem> _rows() {
    final by = {for (final i in widget.list.all) i.id: i};
    final fresh = [
      for (final i in widget.list.all)
        if (!_order.contains(i.id)) i.id,
    ];
    _order = [
      ...fresh,
      for (final id in _order)
        if (by.containsKey(id)) id,
    ];
    return [for (final id in _order) by[id]!];
  }

  Future<void> _add(String t) async {
    final l = widget.list;
    if (l.left.any((i) => i.text == t)) {
      toast(context, '«$t» موجود في القائمة.');
      return;
    }
    await ref.read(groupsProvider.notifier).add(
      widget.group.id,
      SharedKind.shop,
      {'text': t, if (l.id != mainListId) 'l': l.id},
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final l = widget.list;
    final me = ref.watch(groupsRemoteProvider)?.myId;
    final rows = _rows();
    final more = rows.length - _first;
    // غرض واحد زايد: نعرضه بدل ما نخفيه ورا زر.
    final shown = _all || more <= 1 ? rows : rows.take(_first).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final i in shown)
          InkWell(
            key: ValueKey('card:${i.id}'),
            onTap: () => tickShopItem(context, ref, i),
            child: Container(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.line)),
              ),
              constraints: const BoxConstraints(minHeight: 44),
              child: Semantics(
                checked: i.done,
                child: Row(
                  children: [
                    Icon(
                      i.done ? Icons.check_box : Icons.check_box_outline_blank,
                      size: 22,
                      color: i.done ? c.good : c.muted,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        i.text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: T.body.copyWith(
                          color: i.done ? c.muted : c.ink,
                          decoration: i.done
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                    ),
                    if (l.priced) ...[
                      const SizedBox(width: 8),
                      Text(
                        nums('× ${i.qty}'),
                        style: T.meta.copyWith(color: c.muted),
                      ),
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 52),
                        child: Text(
                          i.lineTotal == null ? '—' : nums(_n(i.lineTotal!)),
                          textAlign: TextAlign.end,
                          style: T.label.copyWith(fontSize: 13),
                        ),
                      ),
                    ] else if (i.done)
                      Text(
                        i.doneBy == me ? 'أنت' : widget.group.nameOf(i.doneBy),
                        style: T.meta.copyWith(color: c.muted),
                      )
                    else if (i.qty > 1)
                      Text(
                        nums('× ${i.qty}'),
                        style: T.meta.copyWith(color: c.muted),
                      ),
                  ],
                ),
              ),
            ),
          ),
        if (more > 1)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                foregroundColor: c.accent,
              ),
              onPressed: () => setState(() => _all = !_all),
              child: Text(
                nums(
                  _all
                      ? 'اعرض أقل'
                      : 'اعرض ${countOf(more, 'غرض', 'أغراض', two: 'غرضين')} ثانية',
                ),
              ),
            ),
          ),
        if (l.priced && rows.isNotEmpty) ...[
          const SizedBox(height: 10),
          _TotalLine(rows: _rowsOf(l.all)),
        ],
        if (!l.priced) ...[
          const SizedBox(height: 10),
          _AddLine(hint: 'أضف غرض…', onAdd: _add),
        ],
      ],
    );
  }
}

// -- التحدي -------------------------------------------------------------------

class _ChallengeBody extends ConsumerWidget {
  const _ChallengeBody({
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
    final people = [...v.joined];
    if (!v.coop || v.over) {
      people.sort((a, b) => v.metOf(b).compareTo(v.metOf(a)));
    }
    String name(SharedResponse a) =>
        a.userId == me ? 'أنت' : group.nameOf(a.userId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (v.mine && v.started && !v.over) ...[
          Text(
            nums(v.todayText),
            style: T.meta.copyWith(
              color: v.todayMet ? c.good : c.ink2,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 5),
          _ThinBar(v.todayRatio, done: v.todayMet),
          const SizedBox(height: 10),
        ],
        if (people.isEmpty)
          Text('ما انضم أحد للحين', style: T.meta.copyWith(color: c.muted))
        else
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final a in people)
                v.over || !v.coop
                    ? _Pill(
                        nums('${name(a)} · ${daysCount(v.metOf(a))}'),
                        color: v.todayOf(a) && !v.over ? c.good : c.ink2,
                      )
                    : v.todayOf(a)
                    ? _Pill('✓ ${name(a)}', color: c.good)
                    : _Pill('${name(a)}، لسا', color: c.ink2),
            ],
          ),
        if (_tight(context))
          if (_challengeAct(context, ref, v) case final a?) ...[
            const SizedBox(height: 12),
            _ActionRow([a]),
          ],
      ],
    );
  }
}

/// خط كبير أو جوال صغير: زر الرأس ينزل تحت بدل ما يضيّق الاسم.
bool _tight(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(14) >= 18 ||
    MediaQuery.sizeOf(context).width < 340;

/// «انضم» أو «سجّل» (أو «زِد» بعد ما كمّلت).
_Act? _challengeAct(BuildContext context, WidgetRef ref, _ChallengeView v) =>
    v.over
    ? null
    : !v.mine
    ? _Act(
        'انضم',
        () =>
            unawaited(ref.read(groupsProvider.notifier).joinChallenge(v.item)),
        primary: true,
      )
    : v.canLog
    ? _Act(
        v.todayMet
            ? 'زِد'
            : v.hasAmount
            ? 'سجّل'
            : v.action,
        () => unawaited(v.log(context, ref)),
        primary: !v.todayMet,
      )
    : null;

// -- أفعال البطاقة ------------------------------------------------------------

class _Act {
  const _Act(this.label, this.onTap, {this.primary = false});
  final String label;
  final VoidCallback onTap;
  final bool primary;
}

/// زر أو زرين بعرض البطاقة. الخط الكبير ينزّلهم تحت بعض.
class _ActionRow extends StatelessWidget {
  const _ActionRow(this.acts);
  final List<_Act> acts;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget btn(_Act a) => TextButton(
      style: TextButton.styleFrom(
        backgroundColor: a.primary ? c.accent : c.card,
        foregroundColor: a.primary ? c.onAccent : c.ink,
        side: a.primary ? null : BorderSide(color: c.lineStrong),
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        textStyle: T.label.copyWith(fontSize: 14),
        shape: const StadiumBorder(),
      ),
      onPressed: a.onTap,
      child: Text(a.label, textAlign: TextAlign.center),
    );
    if (MediaQuery.textScalerOf(context).scale(14) >= 20) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (k, a) in acts.indexed) ...[
            if (k > 0) const SizedBox(height: 8),
            btn(a),
          ],
        ],
      );
    }
    return Row(
      children: [
        for (final (k, a) in acts.indexed) ...[
          if (k > 0) const SizedBox(width: 8),
          Expanded(child: btn(a)),
        ],
      ],
    );
  }
}

/// الطلب: «عليّ» / «ما أقدر»، وبعدها «أنجزته» / «أرجعه للمجموعة».
class _RequestActions extends ConsumerWidget {
  const _RequestActions({
    required this.item,
    required this.snap,
    required this.me,
  });
  final SharedItem item;
  final GroupsSnapshot snap;
  final String? me;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctrl = ref.read(groupsProvider.notifier);
    final take = _Act(
      'عليّ',
      () => unawaited(takeRequest(context, ref, item)),
      primary: true,
    );
    return switch (requestStateOf(ctrl, item, snap, me)) {
      RequestState.open => _ActionRow([take]),
      RequestState.forMe => _ActionRow([
        take,
        _Act('ما أقدر', () => passRequest(context, ref, item)),
      ]),
      RequestState.mine => _ActionRow([
        _Act('أنجزته', () => finishRequest(context, ref, item), primary: true),
        _Act('أرجعه للمجموعة', () => passRequest(context, ref, item)),
      ]),
      RequestState.done => Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          style: TextButton.styleFrom(padding: EdgeInsets.zero),
          onPressed: () => ctrl.setDone(item, false),
          child: const Text('رجّعه مفتوح'),
        ),
      ),
      RequestState.others => const SizedBox.shrink(),
    };
  }
}

// -- الأدوار ------------------------------------------------------------------

/// الأدوار الأربعة الجاية، ودورك بارز.
class _RotaBody extends ConsumerWidget {
  const _RotaBody({required this.item, required this.group, required this.me});
  final SharedItem item;
  final Group group;
  final String? me;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final next = <(Day, String)>[];
    for (var k = 0; k < 28 && next.length < 4; k++) {
      final d = today.add(k);
      final who = rotaTurn(item, d);
      if (who != null) next.add((d, who));
    }
    final copy = rotaDuplicates(
      ref.watch(groupsProvider).snap.items,
    ).containsKey(item.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (copy) ...[
          NoteLine(
            'نسخة مكررة من جدول قبله. ما تدخل يومك مرة ثانية.',
            color: c.amber,
          ),
          if (item.by == me)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => ref.read(groupsProvider.notifier).delete(item),
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('احذف النسخة المكررة'),
              ),
            ),
          const SizedBox(height: 6),
        ],
        Row(
          children: [
            for (final (k, (d, who)) in next.indexed) ...[
              if (k > 0) const SizedBox(width: 6),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: 8,
                    horizontal: 4,
                  ),
                  decoration: BoxDecoration(
                    color: who == me ? c.accent : c.sunk,
                    borderRadius: BorderRadius.circular(R.sm + 2),
                  ),
                  child: Column(
                    children: [
                      FittedBox(
                        child: Text(
                          _shortDay(d, today),
                          style: T.micro.copyWith(
                            color: who == me ? c.onAccent : c.ink2,
                          ),
                        ),
                      ),
                      Text(
                        who == me ? 'أنت' : group.nameOf(who),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: T.label.copyWith(
                          fontSize: 13,
                          color: who == me ? c.onAccent : c.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// كل التعليقات والتفاعل، والبطاقة نفسها فوقها.
Future<void> showCardDetails(
  BuildContext context,
  String groupId,
  String entryId,
) => showAppSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (ctx) => Consumer(
    builder: (ctx, ref, _) {
      final snap = ref.watch(groupsProvider).snap;
      final me = ref.watch(groupsRemoteProvider)?.myId;
      final g = snap.group(groupId);
      final e = feedOf(
        snap,
        groupId,
        ref.watch(todayProvider),
      ).where((e) => e.id == entryId).firstOrNull;
      if (g == null || e == null) {
        // انحذفت وهي مفتوحة.
        return const Padding(
          padding: EdgeInsets.fromLTRB(16, 24, 16, 40),
          child: Text(
            'البطاقة ما عادت موجودة',
            textAlign: TextAlign.center,
            style: T.body,
          ),
        );
      }
      // القائمة والتحدي لهم صفحة: هنا تعليقاتهم بس.
      final page = e.list != null || e.item.kind == SharedKind.challenge;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(
                'التعليقات',
                subtitle: page
                    ? e.list?.name ?? 'تحدي ${e.item.payload['title'] ?? ''}'
                    : null,
              ),
              _Bubble(
                item: e.item,
                ids: e.ids,
                by: e.last?.by,
                at: e.last?.at,
                group: g,
                mine: (e.last ?? e.item).by == me,
                comments: _commentsOn(snap, e.ids),
                child: page
                    ? const SizedBox(width: double.infinity)
                    : _FullCard(entry: e, group: g, snap: snap, me: me),
              ),
            ],
          ),
        ),
      );
    },
  ),
);
