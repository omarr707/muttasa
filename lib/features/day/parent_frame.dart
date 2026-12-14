import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';
import 'drinks.dart' show DrinkEntry, DrinkTile;

import '../../core/icons.dart';
import '../../core/line_art.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../lists/task_lists.dart' show LinkedListsBlock;
import 'sudden.dart' show isSudden;
import 'free_time_sheet.dart';
import 'item_card.dart';
import 'now_tag.dart';
import 'rails.dart' show CompanionLine, companionsOf;
import 'missed_sheet.dart' show showMissedSheet;
import 'item_sheet.dart';

/// هل العنصر «أب» يحتوي ما يقع داخل وقته؟ الدوام والتزاماتي (الجامعة والنادي)
/// والفترات الطويلة والطلعات. العنصر القصير يبقى بطاقة عادية.
bool isContainer(PlanItem i) {
  if (isVirtualFrame(i)) return true;
  if (i.partner) return false;
  if (i.asFrame) return true;
  return switch (i.kind) {
    ItemKind.work || ItemKind.klass => i.duration >= 45,
    ItemKind.period => i.duration >= 60,
    ItemKind.event => i.duration >= 90,
    _ => false,
  };
}

/// إطار يجمع عناصر قائمة بذاتها (الصباح، الجمعة): ما له ورقة تفاصيل.
bool isVirtualFrame(PlanItem i) => i.key.startsWith('frame:');

/// الإطار مكتمل: كل ما فيه (عناصر، تذكيرات، خطوات) تمّ، وفيه شي واحد على الأقل.
/// يبان باهت بعلامة «اكتمل ✓» وينطوي تلقائيًا.
bool frameComplete(PlanItem frame, List<Object> children) {
  final items = children.whereType<PlanItem>().toList();
  final lines = children.whereType<ReminderLine>().toList();
  final steps = frame.asFrame
      ? frame.subs.where((s) => s.minutes != null).toList()
      : const <SubItem>[];
  if (items.isEmpty && lines.isEmpty && steps.isEmpty) return false;
  final itemsOk =
      items.every((x) => x.isDoneLike || x.status == ItemStatus.skipped) &&
      (items.isEmpty || items.any((x) => x.isDoneLike));
  return itemsOk && lines.every((l) => l.done) && steps.every((s) => s.done);
}

/// إطارات افتراضية بفكرة الدوام: الصباح يضم الفجر وما بعده (الأذكار، القرآن،
/// الفطور)، والجمعة تضم الغسل والتبكير وصلاة الجمعة.
List<PlanItem> virtualFrames(DayPlan plan) {
  final out = <PlanItem>[];
  final work = plan.items.where((i) => i.kind == ItemKind.work).firstOrNull;
  PlanItem frame(String key, String title, String icon, int start, int end) =>
      PlanItem(
        key: key,
        kind: ItemKind.period,
        title: title,
        icon: icon,
        start: start,
        end: end,
        fixed: false,
        counted: false,
        track: TrackMode.auto,
      );

  final fajr = plan.byKey('prayer:fajr');
  if (fajr != null) {
    final limit = [
      fajr.start + 240,
      if (work != null && work.start > fajr.start) work.start,
    ].reduce((a, b) => a < b ? a : b);
    var end = fajr.end;
    var members = 0;
    final rest =
        plan.items
            .where(
              (i) =>
                  i.key != fajr.key &&
                  !isContainer(i) &&
                  !i.partner &&
                  i.start >= fajr.start &&
                  i.start < limit,
            )
            .toList()
          ..sort((a, b) => a.start.compareTo(b.start));
    for (final i in rest) {
      if (i.start - end > 45) break;
      members++;
      if (i.end > end) end = i.end;
    }
    if (members >= 2 && end > fajr.start) {
      out.add(frame('frame:morning', 'الصباح', 'sun', fajr.start, end));
    }
  }

  if (plan.date.weekday == DateTime.friday) {
    final j = plan.byKey('prayer:jumuah') ?? plan.byKey('prayer:dhuhr');
    if (j != null) {
      final deeds = plan.items.where(
        (i) =>
            (i.key.endsWith('ghusl') || i.key.endsWith('early')) &&
            i.key.startsWith('once:friday-') &&
            i.start < j.start,
      );
      final start = deeds.fold(j.start, (m, i) => i.start < m ? i.start : m);
      if (start < j.start) {
        out.add(frame('frame:friday', 'صلاة الجمعة', 'prayer', start, j.end));
      }
    }
  }
  return out;
}

bool _hasAction(PlanItem i) =>
    (i.subs.isNotEmpty && !i.asFrame) ||
    !i.isDoneLike &&
        (i.kind == ItemKind.contact ||
            i.kind == ItemKind.savings ||
            i.category == 'health' ||
            i.track == TrackMode.start);

/// سطر بديل لعادة يتركها المستخدم، داخل الجدول. اختياري ولا يُحسب.
class QuitAltEntry {
  const QuitAltEntry(this.line);
  final QuitLine line;
}

/// الإطار الأب: رأس العنصر، وتحته عناصره الأبناء بأوقاتها على خط عمودي،
/// وخط «الحين» داخلها إذا الوقت داخله. ينطوي ويعرض ملخصًا.
class ParentFrame extends ConsumerWidget {
  const ParentFrame({
    super.key,
    required this.item,
    required this.date,
    required this.children,
    required this.open,
    required this.onToggle,
    required this.hideDone,
    required this.onToggleDone,
    this.altBuilder,
    this.keyFor,
  });

  /// مفتاح لكل صف ابن، عشان نمرّر للعنصر الجاري داخل الإطار.
  final GlobalKey Function(String key)? keyFor;
  final PlanItem item;
  final Day date;

  /// PlanItem أو ReminderLine أو QuitAltEntry، مرتبة بالوقت.
  final List<Object> children;
  final bool open;
  final VoidCallback onToggle;
  final bool hideDone;
  final VoidCallback onToggleDone;
  final Widget Function(QuitAltEntry)? altBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final now = ref.watch(nowMinuteProvider);
    final i = item;
    final isToday = date == today;
    final inside = isToday && now >= i.start && now < i.end;
    final ended = isToday && now >= i.end;
    final total = (i.end - i.start).clamp(1, 24 * 60);
    final b = i.workBreak;

    // ملخص المطوي: «صلاتان · اتصال · 3 تذكيرات · استراحة».
    final items = children.whereType<PlanItem>().toList();
    final prayers = items.where((x) => x.kind == ItemKind.prayer).length;
    final contacts = items.where((x) => x.kind == ItemKind.contact).length;
    final others = items.length - prayers - contacts;
    // خطوات الإطار اللي حددها المستخدم (إحماء، تمرين…).
    final steps = i.asFrame
        ? i.subs.where((s) => s.minutes != null).toList()
        : const <SubItem>[];
    final lines =
        children.whereType<ReminderLine>().length +
        children.whereType<QuitAltEntry>().length;
    final summary = <String>[
      if (prayers == 1) 'صلاة',
      if (prayers == 2) 'صلاتان',
      if (prayers > 2) '${nums(prayers)} صلوات',
      if (contacts == 1) 'تواصل',
      if (contacts > 1) '${nums(contacts)} تواصل',
      if (others == 1) 'مهمة',
      if (others == 2) 'مهمتان',
      if (others > 2) '${nums(others)} مهام',
      if (lines == 1) 'تذكير',
      if (lines == 2) 'تذكيران',
      if (lines > 2) '${nums(lines)} تذكيرات',
      if (b != null) 'استراحة',
      if (steps.isNotEmpty)
        '${nums(steps.where((s) => s.done).length)} من ${nums(steps.length)} خطوات',
      if (i.quiet) 'وقت هادي',
    ];
    final doneCount = items.where((x) => x.isDoneLike).length;
    final complete = frameComplete(i, children);
    final missedHere = isToday && now >= i.end
        ? items
              .where(
                (x) =>
                    x.counted &&
                    x.track != TrackMode.auto &&
                    x.status == ItemStatus.pending &&
                    x.end <= now,
              )
              .toList()
        : const <PlanItem>[];

    // صفوف الجسم بالترتيب، مع الاستراحة وخط الحين والنهاية.
    final rows = <(int, Widget)>[];
    // شريط صحة واحد داخل الدوام بدل سطور الماء والحركة والتنفّس الكثيرة.
    bool isHealth(Object e) =>
        e is ReminderLine &&
        (e.kind == LineKind.water ||
            e.kind == LineKind.stand ||
            e.kind == LineKind.breathe);
    final health = i.kind == ItemKind.work
        ? children.where(isHealth).cast<ReminderLine>().toList()
        : const <ReminderLine>[];
    final strip = health.length >= 2;
    // ظاهرة كلها افتراضيًا، و«اطوِ» يخلّي التذكير الجاي بس (يتذكّر اختيارك).
    final folded =
        strip &&
        ref.watch(appDataProvider.select((d) => d.meta[healthFoldKey] == '1'));
    if (strip) {
      final pending = health.where((l) => !l.done).toList();
      final next = pending.isEmpty
          ? health.last
          : (isToday
                ? pending.where((l) => l.minute + 10 > now).firstOrNull ??
                      pending.last
                : pending.first);
      rows.add((
        folded ? next.minute : health.first.minute,
        _HealthHead(lines: health, folded: folded),
      ));
      if (folded) rows.add((next.minute, _LineRow(line: next, date: date)));
    }
    for (final e in children) {
      if (folded && isHealth(e)) continue;
      if (e is PlanItem) {
        if (hideDone && e.isDoneLike) continue;
        // العنصر اللي له زر (اتصل، أرسل، هنّئ، سجّل، مؤقت) يبقى بطاقة كاملة
        // داخل الإطار، عشان تنفّذ منه مباشرة.
        // «صار شي» يبقى بشكله الخاص حتى داخل الإطار.
        final w = isSudden(e) || _hasAction(e)
            ? _Grid(
                time: e.start,
                node: isSudden(e)
                    ? Icon(Icons.bolt, size: 14, color: c.now)
                    : _dot(c.lineStrong),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: ItemCard(item: e, date: date),
                ),
              )
            : _ChildRow(item: e, date: date);
        rows.add((
          e.start,
          keyFor == null ? w : KeyedSubtree(key: keyFor!(e.key), child: w),
        ));
      } else if (e is ReminderLine) {
        rows.add((e.minute, _LineRow(line: e, date: date)));
      } else if (e is DrinkEntry) {
        rows.add((
          e.minute,
          _Grid(
            time: e.minute,
            node: Icon(Icons.check_circle, size: 14, color: c.good),
            child: DrinkTile(entry: e, date: date),
          ),
        ));
      } else if (e is QuitAltEntry && altBuilder != null) {
        rows.add((
          e.line.minute,
          _Grid(
            time: e.line.minute,
            node: _dot(c.lineStrong, dashed: true),
            child: altBuilder!(e),
          ),
        ));
      }
    }
    var at = i.start;
    for (final s in steps) {
      final m = at;
      at += s.minutes!;
      if (m >= i.end) break;
      if (hideDone && s.done) continue;
      rows.add((
        m,
        _StepRow(
          step: s,
          minute: m,
          end: at.clamp(m, i.end),
          date: date,
          frame: i,
          allDone: steps.every((x) => x.done || x.key == s.key),
        ),
      ));
    }
    if (b != null && b.end > i.start && b.start < i.end) {
      rows.add((
        b.start,
        _Grid(
          time: b.start,
          node: _dot(c.lineStrong, dashed: true),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: GestureDetector(
              onTap: isToday && now < b.end
                  ? () {
                      final at = now > b.start ? now : b.start;
                      showFreeTimeSheet(
                        context,
                        ref,
                        date,
                        from: at,
                        minutes: b.end - at,
                      );
                    }
                  : null,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: c.card,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: c.lineStrong, width: .8),
                ),
                child: Text(
                  isToday && now < b.end
                      ? 'استراحة حتى ${fmtTime(b.end)} · ${b.end - b.start < quickFreeMinutes ? 'شي سريع' : 'اقترح'}'
                      : 'استراحة حتى ${fmtTime(b.end)} · وقت متاح',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.micro.copyWith(
                    color: c.accent,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ),
            ),
          ),
        ),
      ));
    }
    // ترتيب ثابت: المتساوي في الوقت يبقى بترتيب إضافته (العنوان قبل سطوره).
    final order = [for (final (k, r) in rows.indexed) (k, r)]
      ..sort((a, b) {
        final c = a.$2.$1.compareTo(b.$2.$1);
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
    rows
      ..clear()
      ..addAll(order.map((x) => x.$2));
    // «أنت هنا»: خط ينبض في مكان الوقت الحالي بين الأبناء.
    // إذا فيه ابن جاري، «أنت هنا» داخل بطاقته؛ الخط بين الأبناء فقط.
    final liveChild = items.any(
      (x) => x.start <= now && now < x.end && !x.isDoneLike,
    );
    if (inside && !liveChild) {
      final at = rows.indexWhere((r) => r.$1 > now);
      rows.insert(at < 0 ? rows.length : at, (now, _NowRow(minute: now)));
    }
    rows.add((
      i.end,
      _Grid(
        time: i.end,
        node: _dot(c.lineStrong, filled: true),
        child: Text(
          'نهاية ${i.title}',
          style: T.micro.copyWith(color: c.muted, fontWeight: FontWeight.w400),
        ),
      ),
    ));

    // الدوام المرن قبل «وصلت»: الإطار بخط متقطع (وقت تقديري).
    final dashed = i.estimated;
    return Semantics(
      label: '${i.title}، ${fmtRange(i.start, i.end % minutesPerDay)}',
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 250),
        // المكتمل شفاف شوي، ويرجع واضح إذا فتحته.
        opacity: complete && !open ? .5 : 1,
        child: CustomPaint(
          foregroundPainter: dashed
              ? _DashedBorder(color: inside ? c.now : c.lineStrong)
              : null,
          child: Material(
            color: c.card,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: dashed
                  ? BorderSide.none
                  : BorderSide(
                      color: inside && !complete ? c.now : c.line,
                      width: inside && !complete ? 2 : 1,
                    ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  onTap: onToggle,
                  onLongPress: isVirtualFrame(i)
                      ? null
                      : () => showItemSheet(context, ref, i, date),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(10, 10, 4, 6),
                    child: Row(
                      children: [
                        if (complete)
                          IconSquare(
                            Icons.check_rounded,
                            bg: c.good.withValues(alpha: .18),
                            fg: c.good,
                          )
                        else if (frameArtFor(i) case final art?)
                          FrameArt(art, active: inside)
                        else
                          IconSquare(
                            iconFor(i.kind == ItemKind.work ? 'work' : i.icon),
                            bg: inside ? c.accentSoft : null,
                            fg: inside ? c.accent : null,
                          ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      i.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: T.cardTitle.copyWith(
                                        color: ended || complete
                                            ? c.muted
                                            : c.ink,
                                      ),
                                    ),
                                  ),
                                  if (complete) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 1,
                                      ),
                                      decoration: BoxDecoration(
                                        color: c.good.withValues(alpha: .16),
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                      child: Text(
                                        'اكتمل ✓',
                                        style: T.micro.copyWith(color: c.good),
                                      ),
                                    ),
                                  ] else if (inside) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 1,
                                      ),
                                      decoration: BoxDecoration(
                                        color: c.accentSoft,
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                      child: Text(
                                        'الحين',
                                        style: T.micro.copyWith(
                                          color: c.accent,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              Text(
                                [
                                  fmtRange(i.start, i.end % minutesPerDay),
                                  // المدة تبان في شريط «مضى/باقي» تحت.
                                  if (!inside) fmtDurShort(i.duration),
                                  if (i.subtitle == 'ذيل وردية أمس')
                                    i.subtitle!,
                                  if (i.estimated) 'تقديري',
                                ].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: T.meta.copyWith(color: c.muted),
                              ),
                            ],
                          ),
                        ),
                        if (!isVirtualFrame(i))
                          IconButton(
                            tooltip: 'تفاصيل ${i.title}',
                            visualDensity: VisualDensity.compact,
                            onPressed: () =>
                                showItemSheet(context, ref, i, date),
                            icon: Icon(
                              Icons.more_horiz,
                              size: 18,
                              color: c.muted,
                            ),
                          ),
                        AnimatedRotation(
                          turns: open ? .5 : 0,
                          duration: const Duration(milliseconds: 200),
                          child: Icon(Icons.expand_more, color: c.muted),
                        ),
                        const SizedBox(width: 4),
                      ],
                    ),
                  ),
                ),
                // انتهى الإطار وفيه شي ما تأكد: سطر واحد يجمعها بدل ما تبقى معلّقة.
                if (missedHere.isNotEmpty)
                  InkWell(
                    onTap: () => showMissedSheet(context, ref, date),
                    child: Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        12,
                        0,
                        12,
                        8,
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.history, size: 16, color: c.amber),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              nums(
                                'فاتك ${missedHere.length} من ${i.title} · راجعها',
                              ),
                              style: T.meta.copyWith(color: c.amber),
                            ),
                          ),
                          EnterChevron(size: 18, color: c.amber),
                        ],
                      ),
                    ),
                  ),
                if (inside && !complete) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: ((now - i.start) / total).clamp(0.0, 1.0),
                        minHeight: 4,
                        backgroundColor: c.sunk,
                        color: c.accent,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                    child: Row(
                      children: [
                        Text(
                          'مضى ${fmtDuration(now - i.start)}',
                          style: T.micro.copyWith(
                            color: c.muted,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          'باقي ${fmtDuration(i.end - now)}',
                          style: T.micro.copyWith(color: c.ink2),
                        ),
                      ],
                    ),
                  ),
                ],
                if (i.kind == ItemKind.work)
                  LinkedListsBlock(date: date, work: true),
                for (final cp in companionsOf(
                  ref.watch(dayPlanProvider(date)),
                  i,
                ))
                  CompanionLine(
                    item: cp,
                    onTap: () => showItemSheet(context, ref, cp, date),
                  ),
                if (!open && summary.isNotEmpty && !complete)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        for (final s in summary)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: c.sunk,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              s,
                              style: T.micro.copyWith(color: c.ink2),
                            ),
                          ),
                      ],
                    ),
                  ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: !open
                      ? const SizedBox(width: double.infinity)
                      : Container(
                          decoration: BoxDecoration(
                            color: c.page,
                            border: Border(top: BorderSide(color: c.line)),
                          ),
                          padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
                          child: Stack(
                            children: [
                              // الخط العمودي اللي يربط الأبناء.
                              PositionedDirectional(
                                start: 40 + 8 + 10,
                                top: 14,
                                bottom: 14,
                                child: Container(width: 2, color: c.line),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (doneCount > 0)
                                    Align(
                                      alignment: AlignmentDirectional.centerEnd,
                                      child: TextButton.icon(
                                        style: TextButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          foregroundColor: c.accent,
                                          textStyle: T.micro,
                                        ),
                                        onPressed: onToggleDone,
                                        icon: Icon(
                                          hideDone
                                              ? Icons.visibility_outlined
                                              : Icons.visibility_off_outlined,
                                          size: 14,
                                        ),
                                        label: Text(
                                          hideDone
                                              ? 'عرض المنتهي (${nums(doneCount)})'
                                              : 'إخفاء المنتهي',
                                        ),
                                      ),
                                    ),
                                  for (final r in rows) r.$2,
                                ],
                              ),
                            ],
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static Widget _dot(Color color, {bool dashed = false, bool filled = false}) =>
      Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: filled ? color : null,
          border: filled
              ? null
              : Border.all(color: color, width: dashed ? 1 : 1.5),
        ),
      );
}

/// صف داخل الإطار: عمود الوقت، عقدة على الخط، والمحتوى.
class _Grid extends StatelessWidget {
  const _Grid({
    required this.time,
    required this.node,
    required this.child,
    this.timeColor,
    this.minHeight = 34,
  });
  final int time;
  final Widget node;
  final Widget child;
  final Color? timeColor;
  final double minHeight;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: minHeight),
      child: Row(
        children: [
          SizedBox(
            width: 40,
            child: Text(
              fmtTime(time % minutesPerDay).split('\u00A0').first,
              maxLines: 1,
              style: T.micro.copyWith(
                color: timeColor ?? c.muted,
                fontWeight: timeColor == null
                    ? FontWeight.w400
                    : FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(width: 22, child: Center(child: node)),
          const SizedBox(width: 8),
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// خطوة داخل إطار: وقتها، دائرة تمّ، واسمها ومدتها. لما تخلص كل الخطوات
/// ينحسب الإطار نفسه «تمّ».
class _StepRow extends ConsumerWidget {
  const _StepRow({
    required this.step,
    required this.minute,
    required this.end,
    required this.date,
    required this.frame,
    required this.allDone,
  });
  final SubItem step;
  final int minute;
  final int end;
  final Day date;
  final PlanItem frame;

  /// كل الخطوات الثانية تمّت (فهذي آخر وحدة).
  final bool allDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final now = ref.watch(nowMinuteProvider);
    final isToday = date == today;
    final done = step.done;
    final isNow = isToday && minute <= now && now < end && !done;
    final past = !done && (date.isBefore(today) || (isToday && end <= now));
    final canCheck = !date.isAfter(today);
    final ctrl = ref.read(appDataProvider.notifier);
    final node = GestureDetector(
      onTap: !canCheck
          ? null
          : () async {
              await ctrl.toggleLine(date, step.key, !done);
              if (!done && allDone && frame.status == ItemStatus.pending) {
                await ctrl.markDone(date, frame);
              }
            },
      child: Semantics(
        button: canCheck,
        label: done ? 'ألغِ ${step.title}' : 'تمّت ${step.title}',
        excludeSemantics: true,
        child: Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: done ? c.good : c.card,
            border: Border.all(
              color: done ? c.good : (isNow ? c.accent : c.lineStrong),
              width: 1.5,
            ),
          ),
          child: done ? Icon(Icons.check, size: 14, color: c.card) : null,
        ),
      ),
    );
    final row = _Grid(
      time: minute,
      timeColor: isNow ? c.accent : null,
      node: node,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            step.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: T.label.copyWith(
              fontSize: 13.5,
              color: done || past ? c.muted : c.ink,
              decoration: done ? TextDecoration.lineThrough : null,
              decorationColor: c.muted,
            ),
          ),
          Text(
            fmtDurShort(step.minutes ?? 0),
            style: T.micro.copyWith(
              color: c.muted,
              fontWeight: FontWeight.w400,
            ),
          ),
        ],
      ),
    );
    if (!isNow) return Opacity(opacity: past ? .6 : 1, child: row);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.accentSoft,
        borderRadius: BorderRadius.circular(R.sm),
      ),
      child: row,
    );
  }
}

class _ChildRow extends ConsumerWidget {
  const _ChildRow({required this.item, required this.date});
  final PlanItem item;
  final Day date;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final i = item;
    final today = ref.watch(todayProvider);
    final now = ref.watch(nowMinuteProvider);
    final isFuture = date.isAfter(today);
    final done = i.isDoneLike;
    final isToday = date == today;
    final pending = i.status == ItemStatus.pending;
    final isNow = isToday && i.start <= now && now < i.end && pending;
    final upcoming = isFuture || (isToday && i.start > now && pending);
    // اللي مضى وقته وما سجلته: رمادي. واللي سويته: عليه خط.
    final past = !done && (date.isBefore(today) || (isToday && i.end <= now));
    final ctrl = ref.read(appDataProvider.notifier);
    final tag = nowTagFor(ref, date, i.key);
    final canCheck =
        !isFuture &&
        i.track != TrackMode.auto &&
        (done || !upcoming || !i.fixed);
    Widget node;
    if (canCheck) {
      node = Semantics(
        button: true,
        label: done ? 'ألغِ إنجاز ${i.title}' : 'تمّت ${i.title}',
        excludeSemantics: true,
        child: GestureDetector(
          onTap: () async {
            if (done) return ctrl.undo(date, i.key);
            await ctrl.markDone(date, i);
            if (context.mounted) {
              toast(
                context,
                'تمّت ✓ ${i.title}',
                actionLabel: 'تراجع',
                onAction: () => ctrl.undo(date, i.key),
              );
            }
          },
          child: Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: done ? c.good : c.card,
              border: Border.all(
                color: done
                    ? c.good
                    : (isNow || tag != null ? c.accent : c.lineStrong),
                width: 1.5,
              ),
            ),
            child: done
                ? Icon(Icons.check, size: 14, color: c.card)
                : const SizedBox.shrink(),
          ),
        ),
      );
    } else {
      node = Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: c.card,
          border: Border.all(color: c.lineStrong, width: 1.5),
        ),
      );
    }
    final sub = [
      if (i.duration >= 5 && i.end > i.start)
        fmtRange(i.start, i.end % minutesPerDay),
      if (i.kind != ItemKind.prayer && i.duration >= 5) fmtDurShort(i.duration),
      if (isToday &&
          pending &&
          tag == null &&
          i.start > now &&
          i.start - now <= 60)
        'بعد ${fmtDuration(i.start - now)}',
    ].join(' · ');
    final row = InkWell(
      borderRadius: BorderRadius.circular(R.sm),
      onTap: () => showItemSheet(context, ref, i, date),
      child: _Grid(
        time: i.start,
        timeColor: isNow ? c.accent : null,
        minHeight: 42,
        node: node,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    i.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.label.copyWith(
                      fontSize: 13.5,
                      color: done || past ? c.muted : c.ink,
                      decoration: done ? TextDecoration.lineThrough : null,
                      decorationColor: c.muted,
                    ),
                  ),
                  if (sub.isNotEmpty)
                    Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.micro.copyWith(
                        color: c.muted,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  // «بعد…» تحت الوقت بدل جنبه حتى ما ينقص النص.
                  if (tag != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 3, bottom: 2),
                      child: NowTagPill(target: tag),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (!isNow) return Opacity(opacity: past ? .6 : 1, child: row);
    // العنصر اللي أنت فيه الحين: خلفية خفيفة.
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.accentSoft,
        borderRadius: BorderRadius.circular(R.sm),
      ),
      child: row,
    );
  }
}

class _LineRow extends ConsumerWidget {
  const _LineRow({required this.line, required this.date});
  final ReminderLine line;
  final Day date;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final now = ref.watch(nowMinuteProvider);
    final isToday = date == today;
    // وصل وقته (خلال 10 د): ينبض عشان تعرف إنك هنا.
    final due =
        isToday && !line.done && now >= line.minute && now < line.minute + 10;
    final past =
        !line.done &&
        !due &&
        (date.isBefore(today) || (isToday && line.minute < now));
    final color = line.kind == LineKind.water ? c.water : c.lineStrong;
    final dot = Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: line.done ? c.good : (due ? c.accent : null),
        border: line.done || due ? null : Border.all(color: color, width: 1.5),
      ),
    );
    final grid = _Grid(
      time: line.minute,
      minHeight: 30,
      timeColor: due ? c.accent : null,
      node: due ? Pulse(child: dot) : dot,
      child: ReminderLineTile(line: line, date: date, showTime: false),
    );
    if (due) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: c.accentSoft,
          borderRadius: BorderRadius.circular(R.sm),
        ),
        child: grid,
      );
    }
    return Opacity(opacity: past ? .55 : 1, child: grid);
  }
}

/// مفتاح «اطوِ» لسطور الصحة داخل الدوام.
const healthFoldKey = 'work.health.fold';

/// عنوان سطور الصحة: العدد و«اطوِ» / «الكل».
class _HealthHead extends ConsumerWidget {
  const _HealthHead({required this.lines, required this.folded});
  final List<ReminderLine> lines;
  final bool folded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final done = lines.where((l) => l.done).length;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 78, top: 2),
      child: InkWell(
        onTap: () => ref
            .read(appDataProvider.notifier)
            .setMeta(healthFoldKey, folded ? '' : '1'),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Icon(Icons.favorite_outline, size: 13, color: c.muted),
              const SizedBox(width: 6),
              Text(
                'صحتك في الدوام · ${nums(done)} من ${nums(lines.length)}',
                style: T.micro.copyWith(color: c.muted),
              ),
              const SizedBox(width: 6),
              Text(
                folded ? 'الكل' : 'اطوِ',
                style: T.micro.copyWith(color: c.accent),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// سياقات خطوط «أنت هنا» داخل الإطارات الظاهرة الحين (لـ «ارجع للحين»).
final frameNowContexts = <BuildContext>{};

/// خط «الحين» داخل الإطار: نقطة تنبض وخط مرجاني (الأخضر للمنجز فقط).
class _NowRow extends StatefulWidget {
  const _NowRow({required this.minute});
  final int minute;
  @override
  State<_NowRow> createState() => _NowRowState();
}

class _NowRowState extends State<_NowRow> {
  @override
  void initState() {
    super.initState();
    frameNowContexts.add(context);
  }

  @override
  void dispose() {
    frameNowContexts.remove(context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final minute = widget.minute;
    final c = context.c;
    return _Grid(
      time: minute,
      minHeight: 26,
      timeColor: c.now,
      node: HereGlow(
        child: Pulse(
          child: Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(shape: BoxShape.circle, color: c.now),
          ),
        ),
      ),
      child: Row(
        children: [
          HereGlow(
            rings: false,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
              decoration: BoxDecoration(
                color: c.now,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'أنت هنا',
                style: T.micro.copyWith(color: Colors.white),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(child: Container(height: 1.5, color: c.now)),
        ],
      ),
    );
  }
}

/// نبض هادي حول العنصر (يقف مع «تقليل الحركة»).
class Pulse extends StatefulWidget {
  const Pulse({super.key, required this.child});
  final Widget child;
  @override
  State<Pulse> createState() => _PulseState();
}

class _PulseState extends State<Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      _a.stop();
      _a.value = 0;
    } else if (!_a.isAnimating) {
      _a.repeat();
    }
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return AnimatedBuilder(
      animation: _a,
      builder: (context, child) {
        final t = _a.value;
        return Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            if (t > 0)
              Container(
                width: 12 + 14 * t,
                height: 12 + 14 * t,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: c.accent.withValues(alpha: (1 - t) * .7),
                    width: 2,
                  ),
                ),
              ),
            child!,
          ],
        );
      },
      child: widget.child,
    );
  }
}

class _DashedBorder extends CustomPainter {
  _DashedBorder({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(.7),
          const Radius.circular(16),
        ),
      );
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, d + 6), paint);
        d += 11;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => old.color != color;
}
