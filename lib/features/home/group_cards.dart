part of 'sharing_page.dart';

// ---------------------------------------------------------------------------
// بطاقات «مشاركة» المعتمدة (umar 2026-12-25):
// • الطلعة: موعد واحد = دعوة «بحضر/أعتذر». أكثر من موعد = تصويت بمربعات
//   مع وقت إغلاق، والمنظّم يأكّد. «تأكّد الموعد» للمجموعة غير «حضورك مؤكد».
//   لو تغيّر الموعد: البطاقة نفسها تتحدّث، والكل يأكّد من جديد.
// • صورة غلاف ورابط تشويقي (اختياريين).
// • الطلب: بانتظار أحد ← عليّ ← تمّ، و«رجّعه للمجموعة».
// • إيموجي على البطاقة، وقائمة ⋯: بلّغ، احجب، ادعُ لهالبطاقة، غيّر الموعد.
// ---------------------------------------------------------------------------

/// صورة الغلاف من مخزن المجموعة.
final groupMediaProvider = FutureProvider.family<Uint8List?, String>((
  ref,
  path,
) async {
  final r = ref.read(groupsRemoteProvider);
  final b = await r?.loadMedia(path);
  return b == null ? null : Uint8List.fromList(b);
});

const reactionEmojis = ['👍', '❤️', '😂', '🔥', '🍿', '🤲'];

String _optLabel(EventOpt o, Day today) {
  final d = o.date == today
      ? 'اليوم'
      : o.date == today.add(1)
      ? 'بكرة'
      : '${arabicWeekdays[o.date.weekday]} ${o.date.day}';
  return nums('$d · ${fmtTime(o.start)}');
}

/// صورة الغلاف (أو لون هادي بالعنوان لو ما فيه صورة أو ما وصلت).
class _Cover extends ConsumerWidget {
  const _Cover({required this.path, required this.title, this.height = 120});
  final String? path;
  final String title;
  final double height;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final bytes = path == null
        ? null
        : ref.watch(groupMediaProvider(path!)).asData?.value;
    return ClipRRect(
      borderRadius: BorderRadius.circular(R.md),
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (bytes != null)
              Image.memory(bytes, fit: BoxFit.cover)
            else
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: AlignmentDirectional.topStart,
                    end: AlignmentDirectional.bottomEnd,
                    colors: [c.accent, c.now],
                  ),
                ),
              ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Color(0x99000000)],
                ),
              ),
            ),
            PositionedDirectional(
              start: 12,
              end: 12,
              bottom: 10,
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: T.cardTitle.copyWith(color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// معرّف يوتيوب من الرابط (للصورة المصغّرة).
String? youtubeId(String url) {
  final u = Uri.tryParse(url.trim());
  if (u == null) return null;
  if (u.host.contains('youtu.be')) {
    return u.pathSegments.isEmpty ? null : u.pathSegments.first;
  }
  if (u.host.contains('youtube.com')) {
    if (u.queryParameters['v'] != null) return u.queryParameters['v'];
    final i = u.pathSegments.indexOf('shorts');
    if (i >= 0 && i + 1 < u.pathSegments.length) return u.pathSegments[i + 1];
  }
  return null;
}

/// معاينة التشويقي: صورة صغيرة وزر تشغيل، واللمسة تفتح الرابط.
class _Trailer extends StatelessWidget {
  const _Trailer(this.url);
  final String url;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final id = youtubeId(url);
    final host = Uri.tryParse(url)?.host.replaceFirst('www.', '') ?? '';
    return InkWell(
      borderRadius: BorderRadius.circular(R.sm),
      onTap: () =>
          launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: c.sunk,
          borderRadius: BorderRadius.circular(R.sm),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                width: 72,
                height: 42,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: c.ink),
                    if (id != null)
                      Image.network(
                        'https://img.youtube.com/vi/$id/mqdefault.jpg',
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox(),
                      ),
                    const Center(
                      child: Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 26,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'التشويقي',
                    style: T.body.copyWith(fontWeight: FontWeight.w600),
                  ),
                  Text(host, style: T.micro.copyWith(color: c.muted)),
                ],
              ),
            ),
            Icon(Icons.open_in_new, size: 16, color: c.muted),
          ],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text, {required this.color});
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .13),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      text,
      style: T.micro.copyWith(color: color, fontWeight: FontWeight.w700),
    ),
  );
}

/// المناسبة أو الطلعة.
class _EventCard extends ConsumerWidget {
  const _EventCard({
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
    final st = ctrl.attendOf(item, snap);
    final place = item.payload['place'] as String?;
    final proposal = item.isProposal && item.confirmedOpt == null;
    final hasCover = item.cover != null;
    return MCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasCover) ...[
            _Cover(path: item.cover, title: item.text, height: 110),
            const SizedBox(height: 10),
          ],
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              if (proposal)
                _Pill(
                  item.votingClosed ? 'قفل التصويت' : 'اقتراح طلعة',
                  color: c.accent,
                )
              else if (item.isProposal)
                _Pill('تأكّد الموعد', color: c.good),
              switch (st) {
                AttendState.going => _Pill('حضورك مؤكد', color: c.water),
                AttendState.changed => _Pill('تغيّر الموعد', color: c.amber),
                AttendState.invited when item.by != me => _Pill(
                  'أكّد حضورك',
                  color: c.amber,
                ),
                AttendState.sorry => _Pill('اعتذرت', color: c.muted),
                _ => const SizedBox.shrink(),
              },
            ],
          ),
          const SizedBox(height: 6),
          if (!hasCover) Text(item.text, style: T.cardTitle),
          Text(
            nums(
              [
                if (!proposal && item.date != null)
                  '${fmtDayLong(item.date!)} · ${fmtRange(item.start, (item.start + item.duration) % minutesPerDay)}',
                if (place != null && place.isNotEmpty) place,
              ].join(' · '),
            ),
            style: T.meta.copyWith(color: c.muted),
          ),
          if (item.trailer != null) ...[
            const SizedBox(height: 8),
            _Trailer(item.trailer!),
          ],
          if (proposal)
            _TimeVote(item: item, group: group, snap: snap, me: me)
          else
            _Attend(item: item, group: group, snap: snap, me: me, st: st),
        ],
      ),
    );
  }
}

/// التصويت على مواعيد الطلعة: مربعات (أكثر من موعد)، و«ما يناسبني أي موعد»
/// يلغي الباقي. تعارضك يبان لك بس. المنظّم يأكّد.
class _TimeVote extends ConsumerStatefulWidget {
  const _TimeVote({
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
  ConsumerState<_TimeVote> createState() => _TimeVoteState();
}

class _TimeVoteState extends ConsumerState<_TimeVote> {
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final i = widget.item;
    final today = ref.watch(todayProvider);
    final opts = i.opts;
    final votes = [
      for (final r in widget.snap.answers(i.id))
        if (r.status == 'vote') r,
    ];
    List<int> picksOf(SharedResponse r) => [
      for (final x in (r.value?['o'] as List?) ?? const []) (x as num).toInt(),
    ];
    final mine = votes.where((r) => r.userId == widget.me).firstOrNull;
    final myPicks = mine == null ? <int>{} : picksOf(mine).toSet();
    final myNone = mine?.value?['none'] == true;
    final myAuto = mine?.value?['auto'] == true;
    final counts = List.filled(opts.length, 0);
    final names = List.generate(opts.length, (_) => <String>[]);
    final noneNames = <String>[];
    for (final r in votes) {
      final who = r.userId == widget.me ? 'أنت' : widget.group.nameOf(r.userId);
      if (r.value?['none'] == true) noneNames.add(who);
      for (final k in picksOf(r)) {
        if (k < 0 || k >= opts.length) continue;
        counts[k]++;
        names[k].add(who);
      }
    }
    final closed = i.votingClosed;
    final organizer = i.by == widget.me;
    final ctrl = ref.read(groupsProvider.notifier);
    var top = 0;
    for (var k = 1; k < opts.length; k++) {
      if (counts[k] > counts[top]) top = k;
    }
    Future<void> send(Set<int> picks, {bool none = false, bool? auto}) =>
        ctrl.voteTimes(i, picks, none: none, auto: auto ?? myAuto);
    final until = i.until;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        Text(
          nums(
            [
              closed ? 'قفل التصويت' : 'اختر كل اللي يناسبك',
              '${votes.length} من ${widget.group.members.length} ردّوا',
              if (until != null && !closed)
                'يقفل ${agoLabelFuture(until, today)}',
            ].join(' · '),
          ),
          style: T.micro.copyWith(color: c.muted),
        ),
        for (var k = 0; k < opts.length; k++) ...[
          const SizedBox(height: 6),
          InkWell(
            borderRadius: BorderRadius.circular(R.sm),
            onTap: closed
                ? null
                : () {
                    final p = {...myPicks};
                    p.contains(k) ? p.remove(k) : p.add(k);
                    send(p);
                  },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      myPicks.contains(k)
                          ? Icons.check_box
                          : Icons.check_box_outline_blank,
                      size: 20,
                      color: myPicks.contains(k) ? c.accent : c.muted,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _optLabel(opts[k], today),
                        style: T.body.copyWith(
                          fontWeight: closed && k == top && counts[k] > 0
                              ? FontWeight.w700
                              : null,
                        ),
                      ),
                    ),
                    Text(nums('${counts[k]}'), style: T.meta),
                  ],
                ),
                const SizedBox(height: 3),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: votes.isEmpty ? 0 : counts[k] / votes.length,
                    minHeight: 5,
                    backgroundColor: c.sunk,
                    color: c.accent,
                  ),
                ),
                if (names[k].isNotEmpty)
                  Text(
                    names[k].join('، '),
                    style: T.micro.copyWith(color: c.muted),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 6),
        InkWell(
          onTap: closed ? null : () => send({}, none: !myNone),
          child: Row(
            children: [
              Icon(
                myNone ? Icons.check_box : Icons.check_box_outline_blank,
                size: 20,
                color: myNone ? c.accent : c.muted,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'ما يناسبني أي موعد',
                  style: T.body.copyWith(color: c.ink2),
                ),
              ),
              if (noneNames.isNotEmpty)
                Text(
                  noneNames.join('، '),
                  style: T.micro.copyWith(color: c.muted),
                ),
            ],
          ),
        ),
        // تعارضك (لك بس).
        for (var k = 0; k < opts.length; k++)
          if (myPicks.contains(k) || mine == null)
            ?_conflictNote(context, ref, opts[k], today),
        if (!closed && !myNone) ...[
          const SizedBox(height: 4),
          InkWell(
            onTap: () => send(myPicks, auto: !myAuto),
            child: Row(
              children: [
                Icon(
                  myAuto ? Icons.check_box : Icons.check_box_outline_blank,
                  size: 18,
                  color: myAuto ? c.accent : c.muted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'أضف الموعد لي إذا تأكّد أحد اختياراتي',
                    style: T.meta.copyWith(color: c.ink2),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (organizer) ...[
          const SizedBox(height: 10),
          PillButton(
            label: nums('أكّد ${_optLabel(opts[top], today)}'),
            icon: Icons.check,
            expand: true,
            onPressed: () => _confirm(context, top),
          ),
          if (opts.length > 1)
            Center(
              child: TextButton(
                onPressed: () => _pickOther(context, opts, today),
                child: const Text('أكّد موعد ثاني'),
              ),
            ),
        ] else if (mine != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'ينتظر ${widget.group.nameOf(i.by)} يأكّد الموعد',
              style: T.micro.copyWith(color: c.muted),
            ),
          ),
      ],
    );
  }

  Widget? _conflictNote(
    BuildContext context,
    WidgetRef ref,
    EventOpt o,
    Day today,
  ) {
    final hit = conflictWith(ref, o.date, o.start, o.dur, widget.item.id);
    if (hit == null) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: _ConflictLine(
        text: '${_optLabel(o, today)}: عندك «$hit» (تشوفها أنت بس)',
        day: o.date,
      ),
    );
  }

  Future<void> _confirm(BuildContext context, int k) async {
    await ref.read(groupsProvider.notifier).confirmTime(widget.item, k);
  }

  Future<void> _pickOther(
    BuildContext context,
    List<EventOpt> opts,
    Day today,
  ) async {
    final k = await showAppSheet<int>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetHeader('أي موعد تأكّد؟'),
              for (var k = 0; k < opts.length; k++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: OptionTile(
                    label: _optLabel(opts[k], today),
                    selected: false,
                    onTap: () => Navigator.pop(ctx, k),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (k != null && context.mounted) await _confirm(context, k);
  }
}

/// «يقفل الليلة 11 م» / «يقفل بكرة».
String agoLabelFuture(DateTime t, Day today) {
  final l = t.toLocal();
  final d = Day.fromDateTime(l);
  final time = fmtTime(l.hour * 60 + l.minute);
  if (d == today) return 'الساعة $time';
  if (d == today.add(1)) return 'بكرة $time';
  return '${arabicWeekdays[d.weekday]} $time';
}

/// تعارض مع جدولك (لك بس)، و«راجع جدولي» يفتح يومها.
class _ConflictLine extends ConsumerWidget {
  const _ConflictLine({required this.text, required this.day});
  final String text;
  final Day day;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
      decoration: BoxDecoration(
        color: c.amberSoft,
        borderRadius: BorderRadius.circular(R.sm),
      ),
      child: Row(
        children: [
          Icon(Icons.warning_amber_rounded, size: 16, color: c.amber),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text, style: T.micro.copyWith(color: c.amber)),
          ),
          TextButton(
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              foregroundColor: c.amber,
              textStyle: T.micro.copyWith(fontWeight: FontWeight.w700),
            ),
            onPressed: () {
              ref.read(selectedDayProvider.notifier).set(day);
              Navigator.of(context).popUntil((r) => r.isFirst);
            },
            child: const Text('راجع جدولي'),
          ),
        ],
      ),
    );
  }
}

/// الموعد مؤكد: مين بيحضر، تعارضك، و«بحضر/أعتذر».
class _Attend extends ConsumerWidget {
  const _Attend({
    required this.item,
    required this.group,
    required this.snap,
    required this.me,
    required this.st,
  });
  final SharedItem item;
  final Group group;
  final GroupsSnapshot snap;
  final String? me;
  final AttendState st;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final answers = snap.answers(item.id);
    String who(String id) => id == me ? 'أنت' : group.nameOf(id);
    final going = [
      for (final a in answers)
        if (a.status == 'going' &&
            ((a.value?['rev'] as num?)?.toInt() ?? 1) == item.rev)
          who(a.userId),
    ];
    final sorry = [
      for (final a in answers)
        if (a.status == 'sorry') who(a.userId),
    ];
    final waiting = [
      for (final m in group.members)
        if (!going.contains(who(m.userId)) && !sorry.contains(who(m.userId)))
          who(m.userId),
    ];
    final conflict = st == AttendState.sorry || item.date == null
        ? null
        : conflictWith(ref, item.date!, item.start, item.duration, item.id);
    final prev = switch (item.payload['prev']) {
      final String s => s,
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (st == AttendState.changed && prev != null)
          Text(
            nums('كان: $prev'),
            style: T.micro.copyWith(
              color: c.muted,
              decoration: TextDecoration.lineThrough,
            ),
          ),
        const SizedBox(height: 6),
        Text(
          [
            if (going.isNotEmpty) 'بيحضرون: ${going.join('، ')}',
            if (sorry.isNotEmpty) 'اعتذر: ${sorry.join('، ')}',
            if (waiting.isNotEmpty) 'ما ردّوا: ${waiting.join('، ')}',
          ].join(' · '),
          style: T.meta.copyWith(color: c.ink2),
        ),
        if (st == AttendState.going &&
            ref.read(appDataProvider).meta[groupEventKey(item.id)] != null) ...[
          const SizedBox(height: 6),
          NoteLine(
            switch (item.date?.difference(ref.read(todayProvider))) {
              final d? when d <= 0 => 'في يومك اليوم.',
              1 => 'في يومك بكرة، ويذكّرك الليلة.',
              _ => 'في يومك، ويذكّرك قبلها بيوم.',
            },
            color: c.good,
            icon: Icons.check_circle_outline,
          ),
        ],
        if (conflict != null) ...[
          const SizedBox(height: 6),
          _ConflictLine(
            text: 'عندك «$conflict» بنفس الوقت (تشوفها أنت بس)',
            day: item.date!,
          ),
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: SmallButton(
                label: st == AttendState.changed
                    ? 'بحضر الموعد الجديد'
                    : 'بحضر',
                icon: Icons.check,
                selected: st == AttendState.going,
                primary: st == AttendState.invited || st == AttendState.changed,
                onTap: () => ref.read(groupsProvider.notifier).rsvp(item, true),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SmallButton(
                label: 'أعتذر',
                icon: Icons.close,
                selected: st == AttendState.sorry,
                onTap: () =>
                    ref.read(groupsProvider.notifier).rsvp(item, false),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// الطلب: بانتظار أحد ← عليّ ← تمّ، و«رجّعه للمجموعة».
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
    final claimer = ctrl.claimerOf(item, snap);
    String who(String? id) => id == me ? 'أنت' : group.nameOf(id);
    final (label, color) = item.done
        ? ('تمّ · ${who(item.doneBy)}', c.good)
        : claimer != null
        ? (claimer == me ? 'عليك' : 'على ${who(claimer)}', c.water)
        : ('بانتظار أحد', c.amber);
    return MCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _Pill(label, color: color),
              const Spacer(),
              if (item.to != null)
                Text(
                  'لـ${who(item.to)}',
                  style: T.micro.copyWith(color: c.muted),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            item.text,
            style: T.cardTitle.copyWith(
              color: item.done ? c.muted : c.ink,
              decoration: item.done ? TextDecoration.lineThrough : null,
            ),
          ),
          const SizedBox(height: 8),
          if (item.done)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => ctrl.setDone(item, false),
                icon: const Icon(Icons.undo, size: 16),
                label: const Text('تراجع'),
              ),
            )
          else if (claimer == null)
            Row(
              children: [
                Expanded(
                  child: SmallButton(
                    label: 'عليّ',
                    icon: Icons.front_hand_outlined,
                    primary: true,
                    onTap: () => ctrl.claim(item),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SmallButton(
                    label: 'تمّ',
                    icon: Icons.check,
                    onTap: () => ctrl.setDone(item, true),
                  ),
                ),
              ],
            )
          else if (claimer == me)
            Row(
              children: [
                Expanded(
                  child: SmallButton(
                    label: 'تمّ',
                    icon: Icons.check,
                    primary: true,
                    onTap: () => ctrl.setDone(item, true),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SmallButton(
                    label: 'رجّعه للمجموعة',
                    onTap: () => ctrl.release(item),
                  ),
                ),
              ],
            )
          else
            Text(
              '${who(claimer)} قال «عليّ»',
              style: T.micro.copyWith(color: c.muted),
            ),
        ],
      ),
    );
  }
}

/// الإيموجي تحت البطاقة: العدد، ولمسة تضيف أو تشيل.
class _Reactions extends ConsumerWidget {
  const _Reactions({required this.item, required this.snap, required this.me});
  final SharedItem item;
  final GroupsSnapshot snap;
  final String? me;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final rs = snap.reactionsOf(item.id);
    if (rs.isEmpty) return const SizedBox.shrink();
    final counts = <String, int>{};
    for (final r in rs) {
      counts[r.emoji] = (counts[r.emoji] ?? 0) + 1;
    }
    final mine = rs.where((r) => r.userId == me).firstOrNull?.emoji;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final e in counts.entries)
            InkWell(
              borderRadius: BorderRadius.circular(99),
              onTap: () => ref.read(groupsProvider.notifier).react(item, e.key),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: e.key == mine ? c.accentSoft : c.card,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: e.key == mine ? c.accent : c.line),
                ),
                child: Text(nums('${e.key} ${e.value}'), style: T.meta),
              ),
            ),
        ],
      ),
    );
  }
}

/// ضغطة مطوّلة أو ⋯: إيموجي، ادعُ لهالبطاقة، غيّر الموعد، بلّغ، احجب.
Future<void> showCardMenu(
  BuildContext context,
  WidgetRef ref,
  SharedItem item,
  Group group,
) async {
  final ctrl = ref.read(groupsProvider.notifier);
  final me = ctrl.myId;
  final mine = item.by == me;
  final pick = await showAppSheet<String>(
    context: context,
    useRootNavigator: true,
    builder: (ctx) {
      final c = ctx.c;
      Widget row(String v, IconData i, String t, {Color? color}) => ListTile(
        leading: Icon(i, color: color ?? c.ink2),
        title: Text(t, style: T.body.copyWith(color: color)),
        onTap: () => Navigator.pop(ctx, v),
      );
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final e in reactionEmojis)
                    InkWell(
                      borderRadius: BorderRadius.circular(99),
                      onTap: () => Navigator.pop(ctx, 'r:$e'),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(e, style: const TextStyle(fontSize: 26)),
                      ),
                    ),
                ],
              ),
              const Divider(),
              row('invite', Icons.person_add_alt, 'ادعُ أحد لهالبطاقة'),
              if (mine &&
                  item.kind == SharedKind.event &&
                  item.confirmed &&
                  item.date != null)
                row('time', Icons.edit_calendar_outlined, 'غيّر الموعد'),
              if (mine) row('delete', Icons.delete_outline, 'احذفها'),
              if (!mine) ...[
                row('report', Icons.flag_outlined, 'بلّغ عن البطاقة'),
                row(
                  'block',
                  Icons.block,
                  'احجب ${group.nameOf(item.by)}',
                  color: c.now,
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
  if (pick == null || !context.mounted) return;
  if (pick.startsWith('r:')) {
    await ctrl.react(item, pick.substring(2));
    return;
  }
  switch (pick) {
    case 'invite':
      await showInvite(context, ref, group.id, itemId: item.id);
    case 'time':
      pushPage(context, _ChangeTimeForm(item: item));
    case 'delete':
      await ctrl.delete(item);
    case 'report':
      final ok = await _confirmDialog(
        context,
        'نبلّغ عن هالبطاقة؟ نراجعها خلال 24 ساعة، ونشيلها لو تخالف.',
        'بلّغ',
      );
      if (ok) {
        await ctrl.report(item, 'user');
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('وصلنا البلاغ. شكرًا لك.')),
          );
        }
      }
    case 'block':
      final ok = await _confirmDialog(
        context,
        'تحجب ${group.nameOf(item.by)}؟ ما تطلع لك بطاقاته ولا تفاعلاته في أي مجموعة، وهو ما يدري. تقدر تلغي الحجب من إعدادات المجموعة.',
        'احجب',
      );
      if (ok) await ctrl.block(item.by);
  }
}

Future<bool> _confirmDialog(
  BuildContext context,
  String text,
  String ok,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('لا'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ok),
          ),
        ],
      ),
    ) ==
    true;

/// «يشوفها: الربع (4 أشخاص)». جدولك ما يبان لأحد.
class _VisibleTo extends StatelessWidget {
  const _VisibleTo(this.group);
  final Group group;
  @override
  Widget build(BuildContext context) => NoteLine(
    nums(
      'يشوفها: ${group.name} (${group.members.length} ${group.members.length == 1 ? 'شخص' : 'أشخاص'}). تعارضك ونومك وأكلك وصحتك ما تبان لأحد.',
    ),
    icon: Icons.visibility_outlined,
  );
}

/// طلعة أو مناسبة: موعد واحد أو أكثر، صورة غلاف، ورابط تشويقي.
class _EventForm extends ConsumerStatefulWidget {
  const _EventForm({required this.group});
  final Group group;
  @override
  ConsumerState<_EventForm> createState() => _EventFormState();
}

class _EventFormState extends ConsumerState<_EventForm> {
  final _title = TextEditingController();
  final _place = TextEditingController();
  final _trailer = TextEditingController();
  final _titleKey = GlobalKey();
  final _focus = FocusNode();
  final _opts = <EventOpt>[];
  List<int>? _cover;

  /// متى يقفل التصويت: 0 الليلة، 1 بكرة الليل، 2 بعد يومين.
  var _close = 0;
  var _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _place.dispose();
    _trailer.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    if (_opts.isEmpty) {
      _opts.add(EventOpt(date: today, start: 20 * 60, dur: 120));
    }
    final hasTitle = _title.text.trim().isNotEmpty;
    final several = _opts.length > 1;
    return FormPage(
      title: widget.group.kind == GroupKind.home
          ? 'مناسبة أو طلعة'
          : 'طلعة أو مناسبة',
      saveLabel: several ? 'شارك الاقتراح' : 'أرسلها للمجموعة',
      needs: [if (!hasTitle) Need(_titleKey, 'العنوان', focus: _focus)],
      onSave: !hasTitle || _busy ? null : _save,
      children: [
        FieldLabel('وش الطلعة؟', key: _titleKey),
        TextField(
          controller: _title,
          focusNode: _focus,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: 'سينما، طلعة بر، غدا عند الوالدة…',
          ),
        ),
        const FieldLabel('صورة الغلاف (اختيارية)'),
        InkWell(
          borderRadius: BorderRadius.circular(R.md),
          onTap: _pickCover,
          child: _cover != null
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(R.md),
                  child: Image.memory(
                    Uint8List.fromList(_cover!),
                    height: 120,
                    width: double.infinity,
                    fit: BoxFit.cover,
                  ),
                )
              : Container(
                  height: 64,
                  decoration: BoxDecoration(
                    color: c.card,
                    borderRadius: BorderRadius.circular(R.md),
                    border: Border.all(color: c.line),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.add_photo_alternate_outlined, color: c.accent),
                      const SizedBox(width: 8),
                      Text('أضف صورة', style: T.body.copyWith(color: c.accent)),
                    ],
                  ),
                ),
        ),
        const FieldLabel('رابط التشويقي (اختياري)'),
        TextField(
          controller: _trailer,
          keyboardType: TextInputType.url,
          textDirection: TextDirection.ltr,
          decoration: const InputDecoration(hintText: 'youtube.com/…'),
        ),
        FieldLabel(several ? 'المواعيد المقترحة' : 'متى؟'),
        for (var k = 0; k < _opts.length; k++) _optRow(context, k, today),
        if (_opts.length < 4)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => setState(
                () => _opts.add(
                  EventOpt(
                    date: _opts.last.date.add(1),
                    start: _opts.last.start,
                    dur: _opts.last.dur,
                  ),
                ),
              ),
              icon: const Icon(Icons.add),
              label: Text(several ? 'موعد ثاني' : 'اقترح أكثر من موعد'),
            ),
          ),
        if (several) ...[
          const FieldLabel('التصويت يقفل'),
          OptionGrid(
            columns: 3,
            children: [
              for (final (v, l) in const [
                (0, 'الليلة'),
                (1, 'بكرة الليل'),
                (2, 'بعد يومين'),
              ])
                OptionTile(
                  label: l,
                  selected: _close == v,
                  onTap: () => setState(() => _close = v),
                ),
            ],
          ),
          const SizedBox(height: 8),
          const NoteLine(
            'كل واحد يختار المواعيد اللي تناسبه، وأنت تأكّد الموعد بعدها.',
          ),
        ],
        const FieldLabel('وين؟ (اختياري)'),
        TextField(
          controller: _place,
          decoration: const InputDecoration(hintText: 'ڤوكس، الاستراحة…'),
        ),
        const SizedBox(height: 14),
        _VisibleTo(widget.group),
      ],
    );
  }

  Widget _optRow(BuildContext context, int k, Day today) {
    final c = context.c;
    final o = _opts[k];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(R.md),
          border: Border.all(color: c.line),
        ),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: () async {
                  final d = await pickDay(
                    context,
                    from: today,
                    days: 180,
                    initial: o.date,
                  );
                  if (d != null) {
                    setState(
                      () => _opts[k] = EventOpt(
                        date: d,
                        start: o.start,
                        dur: o.dur,
                      ),
                    );
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(nums(fmtDayLong(o.date)), style: T.body),
                ),
              ),
            ),
            InkWell(
              onTap: () async {
                final v = await pickTime(
                  context,
                  initial: o.start,
                  title: 'تبدأ الساعة',
                );
                if (v != null) {
                  setState(
                    () =>
                        _opts[k] = EventOpt(date: o.date, start: v, dur: o.dur),
                  );
                }
              },
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Text(
                  nums(fmtTime(o.start)),
                  style: T.body.copyWith(
                    color: c.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            if (_opts.length > 1)
              IconButton(
                tooltip: 'شيل',
                onPressed: () => setState(() => _opts.removeAt(k)),
                icon: Icon(Icons.close, size: 18, color: c.muted),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickCover() async {
    try {
      final x = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1280,
        imageQuality: 75,
      );
      if (x == null) return;
      final b = await x.readAsBytes();
      if (mounted) setState(() => _cover = b);
    } catch (_) {}
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final ctrl = ref.read(groupsProvider.notifier);
    final g = widget.group;
    String? cover;
    if (_cover != null) cover = await ctrl.upload(g.id, _cover!);
    final trailer = _trailer.text.trim();
    final now = DateTime.now();
    final until = switch (_close) {
      0 => DateTime(now.year, now.month, now.day, 23),
      1 => DateTime(now.year, now.month, now.day + 1, 23),
      _ => DateTime(now.year, now.month, now.day + 2, 23),
    };
    final o = _opts.first;
    final id = await ctrl.add(g.id, SharedKind.event, {
      'text': _title.text.trim(),
      if (_opts.length == 1) ...{
        'date': o.date.key,
        'start': o.start,
        'dur': o.dur,
      } else ...{
        'opts': [for (final x in _opts) x.toJson()],
        'until': until.toUtc().toIso8601String(),
      },
      if (_place.text.trim().isNotEmpty) 'place': _place.text.trim(),
      'cover': ?cover,
      if (trailer.isNotEmpty)
        'trailer': trailer.startsWith('http') ? trailer : 'https://$trailer',
    });
    // المنظّم حاضر في الموعد الواحد.
    if (id != null && _opts.length == 1) {
      final fresh = ref
          .read(groupsProvider)
          .snap
          .items
          .where((i) => i.id == id)
          .firstOrNull;
      if (fresh != null) await ctrl.rsvp(fresh, true);
    }
    if (mounted) Navigator.pop(context);
  }
}

/// المنظّم يغيّر موعد مؤكد: الكل يأكّد من جديد، والتذكير القديم ينشال.
class _ChangeTimeForm extends ConsumerStatefulWidget {
  const _ChangeTimeForm({required this.item});
  final SharedItem item;
  @override
  ConsumerState<_ChangeTimeForm> createState() => _ChangeTimeFormState();
}

class _ChangeTimeFormState extends ConsumerState<_ChangeTimeForm> {
  late Day _date = widget.item.date!;
  late int _start = widget.item.start;
  late int _end = (widget.item.start + widget.item.duration) % minutesPerDay;

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    return FormPage(
      title: 'غيّر الموعد',
      saveLabel: 'غيّره وبلّغهم',
      onSave: () async {
        final i = widget.item;
        final dur = ((_end - _start) % minutesPerDay).clamp(15, 14 * 60);
        // نحفظ القديم عشان يبان مشطوب.
        final prev = nums('${fmtDayLong(i.date!)} · ${fmtTime(i.start)}');
        await ref
            .read(groupsProvider.notifier)
            .changeTime(
              SharedItem(
                id: i.id,
                groupId: i.groupId,
                kind: i.kind,
                payload: {...i.payload, 'prev': prev},
                by: i.by,
                at: i.at,
              ),
              EventOpt(date: _date, start: _start, dur: dur),
            );
        if (context.mounted) Navigator.pop(context);
      },
      children: [
        const FieldLabel('اليوم'),
        SettingsGroup(
          children: [
            SettingsRow(
              icon: Icons.calendar_today_outlined,
              title: 'اليوم',
              value: fmtDayLong(_date),
              onTap: () async {
                final d = await pickDay(
                  context,
                  from: today,
                  days: 180,
                  initial: _date,
                );
                if (d != null) setState(() => _date = d);
              },
            ),
          ],
        ),
        const SizedBox(height: 10),
        TimeRangeField(
          start: _start,
          end: _end,
          onChanged: (s, e) => setState(() {
            _start = s;
            _end = e;
          }),
        ),
        const SizedBox(height: 14),
        const NoteLine(
          'يوصل إشعار للي أكّدوا حضورهم، وكل واحد يأكّد من جديد. الموعد القديم ينشال من أيامهم وتذكيره معه.',
        ),
      ],
    );
  }
}

/// «بانتظار ردّك»: سطر لكل شي يحتاج منك رد، واللمسة تفتح البطاقة.
class _PendingStrip extends ConsumerWidget {
  const _PendingStrip({required this.items, this.showGroup = false});
  final List<SharedItem> items;
  final bool showGroup;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    if (items.isEmpty) return const SizedBox.shrink();
    final snap = ref.watch(groupsProvider).snap;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 4),
      decoration: BoxDecoration(
        color: c.nowSoft,
        borderRadius: BorderRadius.circular(R.md),
        border: Border.all(color: c.now.withValues(alpha: .3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            nums('بانتظار ردّك (${items.length})'),
            style: T.meta.copyWith(color: c.now, fontWeight: FontWeight.w700),
          ),
          for (final i in items.take(4))
            InkWell(
              onTap: () => openSharedItem(context, ref, i.groupId, i.id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        pendingLine(i, snap, showGroup),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: T.body,
                      ),
                    ),
                    const EnterChevron(),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

String pendingLine(SharedItem i, GroupsSnapshot s, bool showGroup) {
  final g = s.group(i.groupId);
  final who = g?.nameOf(i.by) ?? '';
  final what = switch (i.kind) {
    SharedKind.event when i.isProposal && i.confirmedOpt == null =>
      'صوّت على موعد «${i.text}»',
    SharedKind.event => '«${i.text}»: أكّد حضورك',
    SharedKind.request => '$who يبيك: ${i.text}',
    SharedKind.poll => 'صوّت: ${i.payload['q'] ?? ''}',
    _ => i.text,
  };
  return showGroup && g != null ? '${g.name} · $what' : what;
}

/// يفتح المجموعة والبطاقة نفسها (من «بانتظار ردّك» أو الإشعار أو الرابط).
Future<void> openSharedItem(
  BuildContext context,
  WidgetRef ref,
  String groupId,
  String? itemId,
) async {
  final nav = Navigator.of(context);
  final onGroup = ModalRoute.of(context)?.settings.name == 'group:$groupId';
  if (!onGroup) {
    unawaited(
      nav.push(
        MaterialPageRoute<void>(
          settings: RouteSettings(name: 'group:$groupId'),
          builder: (_) => GroupPage(groupId: groupId),
        ),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 350));
  }
  if (itemId == null || !nav.context.mounted) return;
  final ctx = nav.context;
  await showAppSheet<void>(
    context: ctx,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (_) => _ItemSheet(groupId: groupId, itemId: itemId),
  );
}

/// البطاقة لحالها في نافذة (تتحدّث مع الحالة).
class _ItemSheet extends ConsumerWidget {
  const _ItemSheet({required this.groupId, required this.itemId});
  final String groupId;
  final String itemId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(groupsProvider);
    final g = st.snap.group(groupId);
    final i = st.snap.items.where((x) => x.id == itemId).firstOrNull;
    final me = ref.watch(groupsRemoteProvider)?.myId;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        child: g == null || i == null
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Text('البطاقة ما عادت موجودة', style: T.body),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  cardFor(i, g, st.snap, me),
                  _Reactions(item: i, snap: st.snap, me: me),
                ],
              ),
      ),
    );
  }
}

/// البطاقة حسب نوعها (في المجموعة وفي النافذة).
Widget cardFor(SharedItem i, Group g, GroupsSnapshot snap, String? me) =>
    switch (i.kind) {
      SharedKind.event => _EventCard(item: i, group: g, snap: snap, me: me),
      SharedKind.challenge => _SharedChallengeCard(
        item: i,
        group: g,
        snap: snap,
        me: me,
      ),
      SharedKind.shop => _ShopSummary(group: g, snap: snap),
      SharedKind.poll => _PollCard(item: i, group: g, snap: snap, me: me),
      SharedKind.rota => _RotaCard(item: i, group: g, me: me),
      SharedKind.request => _RequestCard(item: i, group: g, snap: snap, me: me),
      _ => MCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: _ItemRow(item: i, group: g),
      ),
    };

/// إشعارات المجموعة: كتم، ملخّص المقاضي، وإخفاء التفاصيل على القفل.
Future<void> showGroupNotifySheet(
  BuildContext context,
  WidgetRef ref,
  Group g,
) => showAppSheet<void>(
  context: context,
  useRootNavigator: true,
  builder: (ctx) => _NotifySheet(groupId: g.id),
);

class _NotifySheet extends ConsumerWidget {
  const _NotifySheet({required this.groupId});
  final String groupId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final st = ref.watch(groupsProvider);
    final g = st.snap.group(groupId);
    final me = ref.watch(groupsRemoteProvider)?.myId;
    final m = g?.member(me);
    final hide =
        ref.watch(appDataProvider.select((d) => d.meta[pushHideKey])) == '1';
    final ctrl = ref.read(groupsProvider.notifier);
    if (g == null || m == null) return const SizedBox.shrink();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetHeader(
              'إشعارات «${g.name}»',
              subtitle:
                  'يوصلك الإشعار للدعوة، والطلب اللي لك، وتأكيد الموعد أو تغييره. الإيموجي صامت.',
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('اكتم المجموعة'),
              value: m.muted,
              onChanged: (v) =>
                  ctrl.setPrefs(groupId, muted: v, shopSummary: m.shopSummary),
            ),
            if (g.has(GroupFeature.shop))
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('ملخّص المقاضي'),
                subtitle: const Text('إشعار واحد لما أحد يخلّص التسوّق'),
                value: m.shopSummary,
                onChanged: m.muted
                    ? null
                    : (v) => ctrl.setPrefs(
                        groupId,
                        muted: m.muted,
                        shopSummary: v,
                      ),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('أخفِ التفاصيل على شاشة القفل'),
              subtitle: const Text(
                'يطلع «عندك جديد في مُتَّسَع» بس (لكل المجموعات)',
              ),
              value: hide,
              onChanged: (v) => setPushHidden(ref, v),
            ),
            if (st.snap.blocked.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('المحجوبين', style: T.meta.copyWith(color: c.muted)),
              for (final b in st.snap.blocked)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    st.snap.groups
                            .expand((g) => g.members)
                            .where((m) => m.userId == b)
                            .firstOrNull
                            ?.name ??
                        'عضو',
                  ),
                  trailing: TextButton(
                    onPressed: () => ctrl.unblock(b),
                    child: const Text('ألغِ الحجب'),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
