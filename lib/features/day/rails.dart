import 'package:flutter/material.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';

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

/// سطر بداية الصيام داخل الجدول (عشان الشريط يكون له مكان).
class RailMarkTile extends StatelessWidget {
  const RailMarkTile({super.key, required this.rail});
  final SideRail rail;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return InkWell(
      onTap: () => showRailInfo(context, rail),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          children: [
            Icon(
              rail.kind == RailKind.fast
                  ? Icons.hourglass_bottom
                  : Icons.headphones_outlined,
              size: 15,
              color: railFg(c, rail.kind),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                nums(
                  rail.kind == RailKind.fast
                      ? (rail.detail ?? 'صيام متقطع')
                      : 'استماع: ${rail.title} · ${fmtRange(rail.start, rail.end)}',
                ),
                style: T.meta.copyWith(color: c.ink2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// شريط أفقي فوق الجدول: الصيام والاستماع بنصهم الكامل، بدل الأعمدة
/// الجانبية اللي كانت تقص الكلام. اللي شغّال الحين يبان معه كم باقي.
class RailStrip extends StatelessWidget {
  const RailStrip({super.key, required this.rails, this.now});
  final List<SideRail> rails;

  /// null = مو اليوم.
  final int? now;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final n = now;
    final shown = [
      for (final r in rails)
        if (n == null || r.end > n) r,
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
        ? (live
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
        onTap: () => showRailInfo(context, r),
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
