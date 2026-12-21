import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import 'fast_sheet.dart';

Color railBg(MColors c, RailKind k) =>
    k == RailKind.fast ? c.amberSoft : c.waterSoft;
Color railFg(MColors c, RailKind k) => k == RailKind.fast ? c.amber : c.water;

void showRailInfo(BuildContext context, SideRail r) {
  final m = ScaffoldMessenger.maybeOf(context);
  m?.hideCurrentSnackBar();
  m?.showSnackBar(
    SnackBar(
      content: Text(
        nums(r.detail ?? '${r.title} · ${fmtRange(r.start, r.end)}'),
      ),
      duration: const Duration(seconds: 4),
    ),
  );
}

/// علامة على الخط الزمني: «يبدأ صيامك…» أو «ينتهي صيامك… · وقت الأكل».
class FastMark {
  const FastMark(this.rail, {this.end = false});
  final SideRail rail;
  final bool end;
  int get minute => end ? rail.end : rail.start;
}

class RailMarkTile extends ConsumerWidget {
  const RailMarkTile({super.key, required this.mark, this.date});
  final FastMark mark;

  /// اليوم: الضغطة تفتح خيارات الصيام (عدّل، أجّل، ما التزمت…).
  final Day? date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final broke = date == null ? null : fastBrokeAt(ref, date!);
    final text = mark.end
        ? 'ينتهي صيامك ${fmtTime(mark.minute % minutesPerDay)} · وقت الأكل'
        : 'يبدأ صيامك ${fmtTime(mark.minute % minutesPerDay)}';
    return InkWell(
      onTap: () => date == null
          ? showRailInfo(context, mark.rail)
          : showFastSheet(context, date!),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: c.amberSoft,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: c.amber),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    mark.end ? Icons.restaurant_outlined : Icons.hourglass_top,
                    size: 14,
                    color: c.amber,
                  ),
                  const SizedBox(width: 5),
                  Text(nums(text), style: T.micro.copyWith(color: c.ink)),
                  if (broke != null && mark.end) ...[
                    const SizedBox(width: 4),
                    Text(
                      nums('· فطرت ${fmtTime(broke)}'),
                      style: T.micro.copyWith(color: c.muted),
                    ),
                  ],
                  const SizedBox(width: 2),
                  Icon(Icons.chevron_right, size: 14, color: c.muted),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Expanded(child: Container(height: 1.5, color: c.amber)),
          ],
        ),
      ),
    );
  }
}

/// شريط أفقي فوق الجدول: الصيام والاستماع بنصهم الكامل، بدل الأعمدة
/// الجانبية اللي كانت تقص الكلام. اللي شغّال الحين يبان معه كم باقي.
class RailStrip extends StatelessWidget {
  const RailStrip({
    super.key,
    required this.rails,
    this.now,
    this.date,
    this.broke,
  });
  final List<SideRail> rails;
  final Day? date;

  /// «فطرت» اليوم: بدل «صايم · باقي».
  final int? broke;

  /// null = مو اليوم.
  final int? now;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final n = now;
    // «صايم · باقي» فوق الجدول وقت الصيام فقط؛ الاستماع داخل بطاقته.
    final shown = [
      for (final r in rails)
        if (r.kind == RailKind.fast && n != null && r.start <= n && n < r.end)
          r,
    ];
    if (shown.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final r in shown) ...[
              _pill(context, c, r, n != null && r.start <= n && n < r.end),
              const SizedBox(width: 6),
            ],
          ],
        ),
      ),
    );
  }

  Widget _pill(BuildContext context, MColors c, SideRail r, bool live) {
    final fg = railFg(c, r.kind);
    final label = r.kind == RailKind.fast
        ? (broke != null
              ? 'فطرت ${fmtTime(broke!)} · خيارات الصيام'
              : live
              ? 'صايم · باقي ${fmtDurShort(r.end - now!)}'
              : 'صيام ${fmtRange(r.start, r.end)}')
        : (live
              ? '${r.title} · شغّال'
              : '${r.title} · ${fmtRange(r.start, r.end)}');
    return Material(
      color: railBg(c, r.kind),
      shape: StadiumBorder(
        side: BorderSide(color: live ? fg : Colors.transparent, width: 1.5),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () => r.kind == RailKind.fast && date != null
            ? showFastSheet(context, date!)
            : showRailInfo(context, r),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                r.kind == RailKind.fast
                    ? Icons.hourglass_bottom
                    : Icons.headphones_outlined,
                size: 16,
                color: fg,
              ),
              const SizedBox(width: 5),
              Text(nums(label), style: T.label.copyWith(color: c.ink)),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// الاستماع (المصاحب): يعيش داخل البطاقة اللي يصاحبها، مو عمود ولا بطاقة.
// ---------------------------------------------------------------------------

/// العنصر اللي يصاحبه [c]: أضيق عنصر غير مصاحب يبدأ المصاحب داخله.
PlanItem? hostOf(DayPlan plan, PlanItem c) {
  PlanItem? best;
  for (final i in plan.items) {
    if (i.companion || i.key == c.key || i.end <= i.start) continue;
    if (i.start <= c.start && c.start < i.end) {
      if (best == null || i.duration < best.duration) best = i;
    }
  }
  return best;
}

/// المصاحبات اللي مضيفها [host].
List<PlanItem> companionsOf(DayPlan plan, PlanItem host) => [
  for (final c in plan.items)
    if (c.companion && hostOf(plan, c)?.key == host.key) c,
];

/// مفاتيح المصاحبات اللي لها مضيف (ما تنعرض بطاقة لحالها).
Set<String> hostedCompanions(DayPlan plan) => {
  for (final c in plan.items)
    if (c.companion && hostOf(plan, c) != null) c.key,
};

/// هل الدقيقة داخل صيام؟
SideRail? fastAt(DayPlan plan, int m) => plan.rails
    .where((r) => r.kind == RailKind.fast && r.start <= m && m < r.end)
    .firstOrNull;

/// سطر أزرق داخل البطاقة: «معه: بودكاست …».
class CompanionLine extends StatelessWidget {
  const CompanionLine({super.key, required this.item, this.onTap});
  final PlanItem item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final done = item.isDoneLike;
    return InkWell(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsetsDirectional.fromSTEB(10, 0, 10, 8),
        padding: const EdgeInsetsDirectional.fromSTEB(8, 6, 8, 6),
        decoration: BoxDecoration(
          color: c.waterSoft,
          borderRadius: BorderRadius.circular(8),
          border: BorderDirectional(
            start: BorderSide(color: c.water, width: 3),
          ),
        ),
        child: Row(
          children: [
            Icon(Icons.headphones_outlined, size: 15, color: c.water),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                nums(
                  'معه: ${item.title} · ${fmtRange(item.start, item.end % minutesPerDay)}',
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: T.micro.copyWith(
                  color: c.ink,
                  fontWeight: FontWeight.w400,
                  decoration: done ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
            if (done) Icon(Icons.check, size: 15, color: c.good),
          ],
        ),
      ),
    );
  }
}
