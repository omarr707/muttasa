import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../state/providers.dart';
import 'friend_line.dart' show HereLine;
import 'item_card.dart' show ItemCard;
import '../night/night_page.dart' show awakeKey;
import 'sleep_log.dart' show sleepLogOf;

// ---------------------------------------------------------------------------
// كل ساعات اليوم: بين البطاقات تظهر الساعات الفاضية كسطور خفيفة، وأي فراغ
// أطول من ساعتين ينطوي في سطر واحد «فاضي 1:00 – 3:00 م · افتح»
// (إلا لو اخترت «كل الساعات»). واليوم يبدأ بقسم «الليل» من 12 لين صحيانك.
// ---------------------------------------------------------------------------

/// فراغ أطول من هذا ينطوي.
const foldAfterMinutes = 120;

/// مفتاح الإعداد: 'all' يعني كل الساعات، غيره يعني اطوِ الفاضي.
const hoursMetaKey = 'day.hours';

bool foldEmptyOf(Map<String, String> meta) => meta[hoursMetaKey] != 'all';

/// سطور الفراغ بين [from] و[to]: ساعات فاضية، أو سطر مطوي.
List<Widget> gapRows({
  required int from,
  required int to,
  required bool fold,
  required bool open,
  required VoidCallback onOpen,
  void Function(int from, int to)? onSuggest,
  void Function(int from, int to)? onAdd,
  Span? free,
}) {
  final hours = <int>[for (var m = ((from ~/ 60) + 1) * 60; m < to; m += 60) m];
  // الفراغ نفسه يتلمس: «+ أضف هنا» حتى لو قصير بين نشاطين. [free] هو
  // الفراغ الحقيقي من الجدول (سطور التذكير ما تقسمه)، ويطلع مرة وحدة.
  final add = onAdd == null || free == null
      ? null
      : GapAdd(
          from: free.start,
          to: free.end,
          onTap: () => onAdd(free.start, free.end),
        );
  if (to - from < 15) return [?add];
  if (hours.isEmpty || to - from < 30) return [?add];
  if (fold && !open && to - from > foldAfterMinutes) {
    return [
      FoldGap(
        from: from,
        to: to,
        onTap: onOpen,
        onSuggest: onSuggest == null ? null : () => onSuggest(from, to),
        onAdd: onAdd == null ? null : () => onAdd(from, to),
      ),
    ];
  }
  // لمسة على ساعة فاضية: «أضف في هذا الوقت» بالساعة نفسها.
  return [
    ?add,
    for (final m in hours)
      HourTick(
        minute: m,
        onTap: onAdd == null ? null : () => onAdd(m, m + 60 < to ? m + 60 : to),
      ),
  ];
}

/// سطر الفراغ المفتوح: «فاضي 9:00 – 10:10 م · + أضف هنا».
class GapAdd extends StatelessWidget {
  const GapAdd({
    super.key,
    required this.from,
    required this.to,
    required this.onTap,
  });
  final int from;
  final int to;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: nums('أضف هنا، فاضي ${fmtRange(from, to % minutesPerDay)}'),
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(18, 6, 0, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  nums(
                    'فاضي ${fmtRange(from, to % minutesPerDay)} · ${fmtDurShort(to - from)}',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.micro.copyWith(
                    color: c.muted,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ),
              Icon(Icons.add, size: 15, color: c.accent),
              const SizedBox(width: 2),
              Text(
                'أضف هنا',
                style: T.micro.copyWith(
                  color: c.accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 6),
            ],
          ),
        ),
      ),
    );
  }
}

/// النوم المخطط (أو الفعلي) بطاقة وحدة: من وقت النوم للصحيان. اللمسة
/// تطوي القسم، و«أضف هنا» يضيف داخل النوم بعد ما يبيّن التعارض.
class SleepBlock extends StatelessWidget {
  const SleepBlock({
    super.key,
    required this.from,
    required this.to,
    required this.minutes,
    required this.onTap,
    this.onAdd,
  });
  final int from;
  final int to;
  final int minutes;
  final VoidCallback onTap;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(18, 4, 0, 4),
      child: Material(
        color: c.sunk,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
            child: Row(
              children: [
                Icon(Icons.bedtime_outlined, size: 18, color: c.ink2),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        nums('نوم ${fmtTime(from)} – ${fmtTime(to)}'),
                        style: T.label.copyWith(color: c.ink),
                      ),
                      Text(
                        nums(
                          '${fmtDurShort(minutes)} · تصحى ${fmtTime(to % minutesPerDay)}',
                        ),
                        style: T.micro.copyWith(
                          color: c.muted,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onAdd != null)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: c.accent,
                      visualDensity: VisualDensity.compact,
                      textStyle: T.micro.copyWith(fontWeight: FontWeight.w700),
                    ),
                    onPressed: onAdd,
                    icon: const Icon(Icons.add, size: 15),
                    label: const Text('أضف هنا'),
                  ),
                Icon(Icons.expand_less, size: 18, color: c.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// ساعة فاضية: الوقت وخط رفيع (أو شريط مظلل وقت النوم).
class HourTick extends StatelessWidget {
  const HourTick({
    super.key,
    required this.minute,
    this.asleep = false,
    this.onTap,
  });
  final int minute;
  final bool asleep;

  /// الفراغ الحقيقي يتلمس (النوم لا).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final row = _row(context);
    if (onTap == null || asleep) return row;
    return Semantics(
      button: true,
      label: 'أضف في ${fmtTime(minute)}',
      child: InkWell(onTap: onTap, child: row),
    );
  }

  Widget _row(BuildContext context) {
    final c = context.c;
    return SizedBox(
      height: 28,
      child: Row(
        children: [
          SizedBox(
            width: 18,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Container(
                width: 8,
                height: 8,
                margin: const EdgeInsetsDirectional.only(start: 1),
                decoration: BoxDecoration(
                  color: c.page,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.line, width: 1.5),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 58,
            child: Text(
              fmtTime(minute),
              style: T.micro.copyWith(
                color: c.muted,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
          Expanded(
            child: Container(
              height: asleep ? 20 : 1,
              decoration: BoxDecoration(
                color: asleep ? c.sunk : c.line,
                borderRadius: BorderRadius.circular(asleep ? 6 : 0),
              ),
              alignment: AlignmentDirectional.centerStart,
              padding: const EdgeInsetsDirectional.only(start: 8),
              child: asleep
                  ? Icon(Icons.bedtime_outlined, size: 13, color: c.muted)
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// فراغ طويل مطوي في سطر واحد.
class FoldGap extends StatelessWidget {
  const FoldGap({
    super.key,
    required this.from,
    required this.to,
    required this.onTap,
    this.onSuggest,
    this.onAdd,
  });
  final int from;
  final int to;
  final VoidCallback onTap;

  /// «أضف»: يفتح «أضف في هذا الوقت» بهالفراغ.
  final VoidCallback? onAdd;

  /// «اقترح»: يفتح «وقت متاح» لهالفراغ.
  final VoidCallback? onSuggest;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(18, 4, 0, 4),
      child: Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: c.lineStrong.withValues(alpha: .5)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              children: [
                Icon(Icons.unfold_more, size: 16, color: c.muted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'فاضي ${fmtRange(from, to)} · ${fmtDurShort(to - from)}',
                    style: T.meta.copyWith(color: c.ink2),
                  ),
                ),
                if (onSuggest != null) ...[
                  InkWell(
                    onTap: onSuggest,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Text(
                        'اقترح',
                        style: T.micro.copyWith(
                          color: c.accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                if (onAdd != null) ...[
                  InkWell(
                    onTap: onAdd,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Text(
                        '+ أضف هنا',
                        style: T.micro.copyWith(
                          color: c.accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Text('افتح', style: T.micro.copyWith(color: c.accent)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// عنوان قسم صغير: «الليل» بقمر، «النهار» بشمس.
class DayPart extends StatelessWidget {
  const DayPart({super.key, required this.night, this.trailing, this.label});
  final bool night;
  final String? label;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(4, 10, 4, 4),
      child: Row(
        children: [
          Icon(
            night ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
            size: 16,
            color: night ? c.muted : c.amber,
          ),
          const SizedBox(width: 6),
          Text(
            label ?? (night ? 'الليل' : 'النهار'),
            style: T.label.copyWith(color: c.ink2),
          ),
          if (trailing != null) ...[
            const Spacer(),
            Text(
              trailing!,
              style: T.micro.copyWith(
                color: c.muted,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// بنود قبل صحيانك (سحور، صلاة قبل الصحيان، ذيل وردية…): مكانها في «الليل».
bool isNightItem(DayPlan plan, PlanItem i) =>
    !i.partner && plan.wake > 60 && i.start < plan.wake && i.end > i.start;

/// قسم «الليل» أول اليوم: من 12 لين صحيانك. وأنت صاحي بعد نص الليل تلقى
/// «أنت هنا» فيه. بعد ما تصحى ينطوي في سطر واحد (تفتحه بضغطة).
class NightSection extends ConsumerWidget {
  const NightSection({
    super.key,
    required this.plan,
    required this.open,
    required this.onToggle,
    this.hereKey,
    this.onAdd,
  });
  final DayPlan plan;
  final bool? open;
  final VoidCallback onToggle;
  final GlobalKey? hereKey;

  /// «أضف هنا»: [sleep] = داخل وقت النوم المخطط (يسأل قبل).
  final void Function(int from, int to, {bool sleep})? onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final date = plan.date;
    final today = ref.watch(todayProvider);
    final now = ref.watch(nowMinuteProvider);
    final isToday = date == today;
    final prev = ref.watch(dayPlanProvider(date.prev));
    final log = ref.watch(
      appDataProvider.select((d) => sleepLogOf(d.meta, date.prev)),
    );
    final midnight = date.at(0);

    // المخطط من المحرك: نوم الليل، أو نوم النهار بعد الوردية، أو فترتين.
    final lateBed = (prev.bedtime - minutesPerDay).clamp(0, minutesPerDay);
    final spans = [
      for (final b in plan.busy)
        if (b.kind == BusyKind.sleep && b.span.start < plan.wake)
          Span(b.span.start == 0 ? lateBed : b.span.start, b.span.end),
    ]..sort((a, b) => a.start.compareTo(b.start));
    String from(Span sp) => fmtTime(
      sp.start == lateBed && spans.first == sp
          ? prev.bedtime % minutesPerDay
          : sp.start,
    );
    final planned = spans.isEmpty
        ? null
        : 'مخطط: ${spans.map((sp) => '${from(sp)} – ${fmtTime(sp.end)}').join('، ')}';

    // الفعلي إن سجّلته.
    int? actualFrom;
    int? actualTo;
    var wake = plan.wake;
    var woke = false;
    if (log?.start != null) {
      final st = log!.start!.difference(midnight).inMinutes;
      actualFrom = st.clamp(0, minutesPerDay);
      if (log.end != null) {
        final e = log.end!.difference(midnight).inMinutes;
        if (e > 0 && e < 20 * 60) {
          actualTo = e;
          wake = e;
          woke = true;
        }
      } else if (isToday && log.sleeping) {
        actualTo = now;
        if (now > wake) wake = now;
      }
    }
    final actual = log == null || log.start == null
        ? null
        : log.complete
        ? 'فعلي: ${fmtTime(((log.start!.difference(midnight).inMinutes % minutesPerDay) + minutesPerDay) % minutesPerDay)} – ${fmtTime(wake)} · ${fmtDurShort(log.minutes)}'
        : 'نايم من ${fmtTime(((log.start!.difference(midnight).inMinutes % minutesPerDay) + minutesPerDay) % minutesPerDay)}';
    // «لسّا صاحي»: الساعات اللي فاتت مو نوم.
    final stillUp = ref.watch(
      appDataProvider.select((d) => d.meta[awakeKey(date.prev)] != null),
    );
    final upTo = isToday && stillUp && log?.start == null
        ? ((now ~/ 60) + 1) * 60
        : 0;
    bool asleepAt(int m) {
      if (actualFrom != null) {
        return m >= actualFrom && m < (actualTo ?? wake);
      }
      if (m < upTo) return false;
      return spans.any((sp) => m >= sp.start && m < sp.end);
    }

    if (wake < 60) return const SizedBox.shrink();
    final summary = actual ?? planned ?? 'نومك';
    // نوم النهار بعد الوردية: القسم اسمه «قبل صحيانك».
    final label = plan.wake > 12 * 60 ? 'قبل صحيانك' : null;

    final awakeNow = isToday && now < wake;
    final isOpen = open ?? awakeNow;

    final early = plan.items.where((i) => isNightItem(plan, i)).toList()
      ..sort((a, b) => a.start.compareTo(b.start));

    if (!isOpen) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DayPart(night: true, label: label, trailing: fmtDayLong(date)),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 18),
            child: Material(
              color: c.sunk,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onToggle,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 9,
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.bedtime_outlined, size: 17, color: c.ink2),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          summary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: T.meta.copyWith(color: c.ink2),
                        ),
                      ),
                      if (early.isNotEmpty)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 6),
                          child: Text(
                            '+${nums(early.length)}',
                            style: T.micro.copyWith(color: c.muted),
                          ),
                        ),
                      Icon(Icons.expand_more, size: 18, color: c.muted),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    // النوم بطاقة وحدة (وقت النوم والصحيان)، والساعات الصاحية تتلمس.
    final rows = <(int, Widget)>[];
    int? run;
    void closeRun(int end) {
      final a = run!;
      run = null;
      int from;
      int to;
      if (actualFrom != null) {
        from = actualFrom;
        to = actualTo ?? wake;
      } else {
        final sp =
            spans.where((sp) => sp.end > a && sp.start < end).firstOrNull ??
            Span(a, end);
        // «لسّا صاحي»: النوم يبدأ من أول ساعة ما سهرتها.
        from = a > sp.start ? a : sp.start;
        to = sp.end;
      }
      final shown = spans.isNotEmpty && actualFrom == null && from == lateBed
          ? prev.bedtime % minutesPerDay
          : from;
      rows.add((
        a,
        SleepBlock(
          from: shown,
          to: to,
          minutes: to - from + (shown > from ? minutesPerDay - shown : 0),
          onTap: onToggle,
          onAdd: onAdd == null ? null : () => onAdd!(from, to, sleep: true),
        ),
      ));
    }

    for (var m = 0; m < wake; m += 60) {
      if (asleepAt(m)) {
        run ??= m;
        continue;
      }
      if (run != null) closeRun(m);
      final end = m + 60 < wake ? m + 60 : wake;
      rows.add((
        m,
        HourTick(
          minute: m,
          onTap: onAdd == null || (isToday && end <= now)
              ? null
              : () => onAdd!(isToday && m < now ? now : m, end),
        ),
      ));
    }
    if (run != null) closeRun(wake);
    for (final i in early) {
      rows.add((
        i.start,
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(18, 3, 0, 3),
          child: ItemCard(item: i, date: date),
        ),
      ));
    }
    if (awakeNow) {
      final nextStart = early
          .where((i) => i.start > now)
          .map((i) => i.start)
          .fold<int?>(null, (a, b) => a == null || b < a ? b : a);
      rows.add((
        now,
        KeyedSubtree(
          key: hereKey,
          // داخل النوم المخطط ما هو «فاضي»: النوم مو فراغ للاقتراحات.
          child: spans.any((sp) => now >= sp.start && now < sp.end)
              ? HereLine(
                  now: now,
                  note: nums(
                    'وقت نومك · تصحى ${fmtTime(wake % minutesPerDay)}',
                  ),
                )
              : HereLine(
                  now: now,
                  free: nextStart == null ? null : nextStart - now,
                ),
        ),
      ));
    }
    rows.sort((a, b) => a.$1.compareTo(b.$1));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: awakeNow ? null : onToggle,
          child: DayPart(night: true, label: label, trailing: fmtDayLong(date)),
        ),
        if (actual != null && planned != null)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(18, 0, 0, 2),
            child: Text(
              planned,
              style: T.micro.copyWith(
                color: c.muted,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(18, 0, 0, 4),
          child: Text(
            summary,
            style: T.micro.copyWith(
              color: c.muted,
              fontWeight: FontWeight.w400,
            ),
          ),
        ),
        for (final r in rows) r.$2,
        SizedBox(
          height: 28,
          child: Row(
            children: [
              const SizedBox(width: 18),
              SizedBox(
                width: 58,
                child: Text(
                  fmtTime(wake),
                  style: T.micro.copyWith(color: c.accent),
                ),
              ),
              Icon(Icons.wb_twilight, size: 16, color: c.accent),
              const SizedBox(width: 6),
              Text(
                woke ? 'صحيت ✓' : 'تصحى',
                style: T.micro.copyWith(color: c.accent),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
