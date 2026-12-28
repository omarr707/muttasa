part of 'sharing_page.dart';

// ---------------------------------------------------------------------------
// بطاقة المجموعة الموحّدة (umar 2026-12-28): كل نوع بنفس الشكل: رمزه، اسمه،
// حالته في سطر، وفعل واحد. لمسة عليها تفتح التفاصيل: القائمة والتحدي في
// صفحتهم، والباقي في نافذة فيها البطاقة الكاملة وتعليقاتها.
// ---------------------------------------------------------------------------

/// اللي ينقرأ من البطاقة بنظرة.
class _CardLook {
  const _CardLook(
    this.icon,
    this.title,
    this.status, {
    this.wait = false,
    this.good = false,
    this.act,
    this.primary = false,
    this.warn,
  });
  final IconData icon;
  final String title;
  final String status;

  /// ينتظر ردّك.
  final bool wait;
  final bool good;
  final (String, VoidCallback)? act;
  final bool primary;

  /// تعارض مع موعد عندك (يبان لك بس).
  final String? warn;
}

String _shortDay(Day d, Day today) => d == today
    ? 'اليوم'
    : d == today.next
    ? 'بكرة'
    : d.difference(today) > 0 && d.difference(today) < 7
    ? arabicWeekdays[d.weekday]!
    : fmtDayShort(d);

_CardLook _lookOf(
  BuildContext context,
  WidgetRef ref,
  FeedEntry e,
  Group g,
  GroupsSnapshot snap,
  String? me,
  VoidCallback details,
) {
  final ctrl = ref.read(groupsProvider.notifier);
  final today = ref.watch(todayProvider);
  final i = e.item;
  if (e.list case final l?) {
    final known = l.priced && l.total > 0;
    return _CardLook(
      l.priced ? Icons.table_chart_outlined : Icons.shopping_cart_outlined,
      l.name,
      known && l.all.any((x) => x.price != null)
          ? '${l.status} · ${totalOf(_rowsOf(l.all)).$2}'
          : l.status,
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
        RequestState.forMe => 'بانتظار ردّك',
        RequestState.mine => 'عليك',
        RequestState.others =>
          claimer != null
              ? 'على ${g.nameOf(claimer)}'
              : 'بانتظار ${g.nameOf(i.to)}',
        RequestState.done =>
          'تمّ · ${i.doneBy == me ? 'أنت' : g.nameOf(i.doneBy)}',
      };
      final take = ('عليّ', () => unawaited(takeRequest(context, ref, i)));
      return _CardLook(
        Icons.checklist_rtl,
        i.text,
        [status, if (st != RequestState.done) ?when].join(' · '),
        wait: st == RequestState.forMe,
        good: st == RequestState.done,
        primary: true,
        act: switch (st) {
          // طلبك أنت: «عليّ» في التفاصيل.
          RequestState.open => i.by == me ? null : take,
          RequestState.forMe => take,
          RequestState.mine => ('أنجزته', () => finishRequest(context, ref, i)),
          _ => null,
        },
      );
    case SharedKind.challenge:
      final v = _ChallengeView(ref, i, snap, me);
      return _CardLook(
        challengeIcon(v.ch.icon),
        'تحدي ${v.ch.title}',
        v.over
            ? _resultText(v, g)
            : !v.mine
            ? '${v.ch.goalText} · ${v.dayText}'
            : v.started
            ? v.todayText
            : v.dayText,
        good: !v.over && v.mine && v.todayMet,
        act: v.over
            ? null
            : !v.mine
            ? ('انضم', () => unawaited(ctrl.joinChallenge(i)))
            : v.canLog && !v.todayMet
            ? (
                v.hasAmount ? 'سجّل' : v.action,
                () => unawaited(v.log(context, ref)),
              )
            : null,
      );
    case SharedKind.poll:
      final p = PollResult.of(i, snap, g, me);
      final count = 'صوّت ${p.voters} من ${g.members.length}';
      final until = p.until;
      final wait = !p.closed && p.mine.isEmpty && i.by != me;
      return _CardLook(
        Icons.poll_outlined,
        '${i.payload['q'] ?? ''}',
        p.closed
            ? (p.top == 0
                  ? 'قفل بدون أصوات'
                  : 'الفايز: ${[for (var k = 0; k < p.opts.length; k++)
                      if (p.counts[k] == p.top) p.opts[k]].join(' و')}')
            : [
                wait ? 'بانتظار ردّك' : count,
                if (until != null) 'يقفل ${_untilLabel(until, today)}',
              ].join(' · '),
        wait: wait,
        primary: wait,
        act: !p.closed && p.mine.isEmpty ? ('صوّت', details) : null,
      );
    case SharedKind.event:
      final st = ctrl.attendOf(i, snap);
      if (i.isProposal && i.confirmedOpt == null) {
        final wait = st == AttendState.vote && !i.votingClosed;
        return _CardLook(
          Icons.event_outlined,
          i.text,
          i.votingClosed
              ? 'قفل التصويت · ينتظر التأكيد'
              : wait
              ? 'بانتظار ردّك · صوّت على الموعد'
              : 'صوّتت · ينتظر تأكيد الموعد',
          wait: wait,
          primary: wait,
          act: wait ? ('صوّت', details) : null,
        );
      }
      final d = i.date;
      final when = d == null
          ? ''
          : '${_shortDay(d, today)} ${fmtTime(i.start)}';
      final past = d != null && d.isBefore(today);
      final ask =
          !past &&
          (st == AttendState.changed ||
              (st == AttendState.invited && i.by != me));
      final busy = !ask || d == null
          ? null
          : conflictWith(ref, d, i.start, i.duration, i.id);
      return _CardLook(
        Icons.event_outlined,
        i.text,
        [
          if (ask) st == AttendState.changed ? 'تغيّر الموعد' : 'بانتظار ردّك',
          if (when.isNotEmpty) when,
          if (!past && st == AttendState.going) 'بتحضر',
          if (!past && st == AttendState.sorry) 'اعتذرت',
        ].join(' · '),
        wait: ask,
        primary: true,
        warn: busy == null ? null : 'عندك «$busy» بنفس الوقت',
        act: ask
            ? (
                'بحضر',
                () {
                  unawaited(ctrl.rsvp(i, true));
                  toast(context, 'تأكّد حضورك «${i.text}»، وانضاف في يومك.');
                },
              )
            : null,
      );
    case SharedKind.rota:
      String? turn;
      for (var k = 0; k < 14 && turn == null; k++) {
        final d = today.add(k);
        final who = rotaTurn(i, d);
        if (who != null) {
          turn =
              '${_shortDay(d, today)}: ${who == me ? 'دورك' : g.nameOf(who)}';
        }
      }
      return _CardLook(
        Icons.repeat_rounded,
        '${i.payload['title'] ?? ''}',
        rotaDuplicates(snap.items).containsKey(i.id)
            ? 'نسخة مكررة من جدول قبله'
            : turn ?? 'جدول أدوار',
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
    final c = context.c;
    final e = entry;
    final i = e.item;
    final by = e.last ?? i;
    final (send, failed) = _sendOf(ref.watch(groupsProvider), e.ids);
    void details() => showCardDetails(context, group.id, e.id);
    final k = _lookOf(context, ref, e, group, snap, me, details);
    final counts = <String, int>{};
    for (final r in snap.reactionsOf(i.id)) {
      counts[r.emoji] = (counts[r.emoji] ?? 0) + 1;
    }
    final comments = _commentsOn(snap, e.ids).length;
    final extra = [
      for (final r in counts.entries) '${r.key} ${r.value}',
      if (comments > 0)
        comments == 1
            ? 'تعليق واحد'
            : countOf(comments, 'تعليق', 'تعليقات', two: 'تعليقين'),
    ].join(' · ');
    final act = k.act;
    final text = Row(
      children: [
        IconSquare(k.icon, bg: c.accentSoft, fg: c.accent),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                k.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: T.cardTitle,
              ),
              Text(
                nums(k.status),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: T.meta.copyWith(
                  color: k.wait
                      ? c.now
                      : k.good
                      ? c.good
                      : c.ink2,
                  fontWeight: k.wait ? FontWeight.w700 : null,
                ),
              ),
              if (k.warn != null)
                Text(k.warn!, style: T.micro.copyWith(color: c.amber)),
            ],
          ),
        ),
      ],
    );
    final button = act == null
        ? null
        : _RowButton(act.$1, primary: k.primary, onTap: act.$2);
    // خط كبير أو جوال صغير: الزر ينزل تحت النص بدل ما يضيّقه.
    final stack =
        MediaQuery.textScalerOf(context).scale(14) >= 18 ||
        MediaQuery.sizeOf(context).width < 340;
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
            itemId: failed.firstOrNull ?? i.id,
          ),
          const SizedBox(height: 4),
          GestureDetector(
            onLongPress: () => showCardMenu(context, ref, i, group),
            child: _Glow(
              on: flash,
              child: MCard(
                padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
                border: fresh ? c.accent.withValues(alpha: .55) : null,
                onTap: () => switch (e) {
                  FeedEntry(list: final l?) => openGroupList(
                    context,
                    group.id,
                    l.id,
                  ),
                  _ when i.kind == SharedKind.challenge => openGroupChallenge(
                    context,
                    group.id,
                    i.id,
                  ),
                  _ => details(),
                },
                child: stack && button != null
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          text,
                          const SizedBox(height: 8),
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: button,
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(child: text),
                          if (button != null) button else const EnterChevron(),
                        ],
                      ),
              ),
            ),
          ),
          if (failed.isNotEmpty) _FailedLine(failed),
          if (extra.isNotEmpty)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: c.ink2,
                  textStyle: T.micro,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                onPressed: details,
                child: Text(nums(extra)),
              ),
            ),
        ],
      ),
    );
  }
}

/// تفاصيل البطاقة: الكاملة بأصواتها وحضورها، والتعليقات والتفاعل.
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
              page
                  ? SheetHeader(
                      e.list?.name ?? 'تحدي ${e.item.payload['title'] ?? ''}',
                      subtitle: 'التعليقات والتفاعل',
                    )
                  : SheetHeader(switch (e.item.kind) {
                      SharedKind.request => 'طلب',
                      SharedKind.poll => 'تصويت',
                      SharedKind.rota => 'جدول أدوار',
                      _ => e.item.isProposal ? 'طلعة' : 'مناسبة',
                    }),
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
                    : cardFor(e.item, g, snap, me),
              ),
            ],
          ),
        ),
      );
    },
  ),
);
