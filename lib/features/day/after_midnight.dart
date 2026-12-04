import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../state/providers.dart';
import 'item_sheet.dart' show showItemSheet;

// ---------------------------------------------------------------------------
// «بعد منتصف الليل»: تكملة اليوم تحت بطاقة النوم. الساعات تكمل 12، 1، 2…
// لين صحيانك بكرة، حتى لو فاضية. وقت النوم شريط مظلل، وبنود بكرة اللي
// قبل الصحيان (سحور، ذيل وردية…) في مكانها.
// ---------------------------------------------------------------------------

class AfterMidnight extends ConsumerWidget {
  const AfterMidnight({super.key, required this.plan});
  final DayPlan plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final date = plan.date;
    final next = ref.watch(dayPlanProvider(date.next));
    final wake = next.wake.clamp(60, 12 * 60);
    // النوم بدقائق بكرة: قبل نص الليل يبدأ من 0.
    final bedAbs = plan.bedtime < 12 * 60
        ? plan.bedtime + minutesPerDay
        : plan.bedtime;
    final sleepFrom = (bedAbs - minutesPerDay).clamp(0, wake);
    final early =
        next.items
            .where((i) => !i.partner && i.start < wake && i.end > i.start)
            .toList()
          ..sort((a, b) => a.start.compareTo(b.start));

    // الصفوف: ساعة كاملة لكل ساعة، والبنود بين الساعات.
    final rows = <(int, Widget)>[];
    for (var h = 0; h * 60 < wake; h++) {
      final m = h * 60;
      final asleep = m >= sleepFrom;
      rows.add((m, _HourRow(minute: m, asleep: asleep)));
    }
    for (final i in early) {
      rows.add((
        i.start,
        _EarlyItem(
          item: i,
          onTap: () => showItemSheet(context, ref, i, next.date),
        ),
      ));
    }
    // صاحي بعد نص الليل: «أنت هنا» في ساعته.
    final today = ref.watch(todayProvider);
    final now = ref.watch(nowMinuteProvider);
    if (today == date.next && now < wake) {
      rows.add((now, _HereRow(minute: now)));
    }
    rows.sort((a, b) => a.$1.compareTo(b.$1));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
          child: Row(
            children: [
              Icon(Icons.dark_mode_outlined, size: 16, color: c.muted),
              const SizedBox(width: 6),
              Text('بعد منتصف الليل', style: T.label.copyWith(color: c.ink2)),
              const Spacer(),
              Text(
                fmtDayLong(date.next),
                style: T.micro.copyWith(
                  color: c.muted,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (sleepFrom < wake)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    'نوم ${fmtTime(plan.bedtime)} – ${fmtTime(next.wake)}'
                    ' · ${fmtDurShort(minutesPerDay + next.wake - bedAbs)}',
                    style: T.micro.copyWith(
                      color: c.muted,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
              for (final r in rows) r.$2,
              _WakeRow(minute: next.wake),
            ],
          ),
        ),
      ],
    );
  }
}

class _HourRow extends StatelessWidget {
  const _HourRow({required this.minute, required this.asleep});
  final int minute;
  final bool asleep;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return SizedBox(
      height: 30,
      child: Row(
        children: [
          SizedBox(
            width: 64,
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
              height: asleep ? 22 : 1,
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

class _EarlyItem extends StatelessWidget {
  const _EarlyItem({required this.item, required this.onTap});
  final PlanItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Material(
        color: c.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: c.lineStrong),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.body.copyWith(color: c.ink),
                  ),
                ),
                Text(
                  fmtRange(item.start, item.end % minutesPerDay),
                  style: T.micro.copyWith(
                    color: c.muted,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WakeRow extends StatelessWidget {
  const _WakeRow({required this.minute});
  final int minute;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          SizedBox(
            width: 64,
            child: Text(
              fmtTime(minute),
              style: T.micro.copyWith(color: c.accent),
            ),
          ),
          Icon(Icons.wb_twilight, size: 16, color: c.accent),
          const SizedBox(width: 6),
          Text('تصحى', style: T.micro.copyWith(color: c.accent)),
        ],
      ),
    );
  }
}

class _HereRow extends StatelessWidget {
  const _HereRow({required this.minute});
  final int minute;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return SizedBox(
      height: 26,
      child: Row(
        children: [
          SizedBox(
            width: 64,
            child: Text(fmtTime(minute), style: T.micro.copyWith(color: c.now)),
          ),
          Expanded(child: Container(height: 2, color: c.now)),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
            decoration: BoxDecoration(
              color: c.now,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              'أنت هنا',
              style: T.micro.copyWith(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}
