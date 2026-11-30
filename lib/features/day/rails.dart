import 'package:flutter/material.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';

/// عرض مسار الأشرطة على طرف الجدول (بعيد عن عمود الساعات).
const railLaneWidth = 22.0;

/// جزء شريط داخل صف واحد من الجدول.
class RailSeg {
  const RailSeg(
    this.rail, {
    this.first = false,
    this.last = false,
    this.from = 0,
    this.to = 1,
  });
  final SideRail rail;
  final bool first;
  final bool last;

  /// الجزء المغطّى من ارتفاع الصف (للإطارات الطويلة مثل الدوام).
  final double from;
  final double to;
}

Color railBg(MColors c, RailKind k) =>
    k == RailKind.fast ? c.amberSoft : c.waterSoft;
Color railFg(MColors c, RailKind k) => k == RailKind.fast ? c.amber : c.water;

/// المسارين: الصيام على الطرف، والاستماع جنبه.
class RailLane extends StatelessWidget {
  const RailLane({super.key, required this.fast, required this.listen});
  final RailSeg? fast;
  final RailSeg? listen;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: railLaneWidth,
    child: Row(
      children: [
        const SizedBox(width: 3),
        Expanded(child: _seg(context, listen)),
        const SizedBox(width: 2),
        Expanded(child: _seg(context, fast)),
      ],
    ),
  );

  Widget _seg(BuildContext context, RailSeg? s) {
    if (s == null) return const SizedBox.shrink();
    final c = context.c;
    const r = Radius.circular(7);
    final bg = railBg(c, s.rail.kind);
    final fg = railFg(c, s.rail.kind);
    return LayoutBuilder(
      builder: (_, box) {
        final h = box.maxHeight;
        return Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: h * s.from,
              height: (h * (s.to - s.from)).clamp(0, h),
              child: _bar(context, s, bg, fg, r),
            ),
          ],
        );
      },
    );
  }

  Widget _bar(BuildContext context, RailSeg s, Color bg, Color fg, Radius r) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => showRailInfo(context, s.rail),
      child: Container(
        margin: EdgeInsets.only(top: s.first ? 6 : 0, bottom: s.last ? 6 : 0),
        decoration: BoxDecoration(
          color: bg,
          border: Border(
            left: BorderSide(color: fg.withValues(alpha: .45)),
            right: BorderSide(color: fg.withValues(alpha: .45)),
            top: s.first
                ? BorderSide(color: fg.withValues(alpha: .45))
                : BorderSide.none,
            bottom: s.last
                ? BorderSide(color: fg.withValues(alpha: .45))
                : BorderSide.none,
          ),
          borderRadius: BorderRadius.vertical(
            top: s.first ? r : Radius.zero,
            bottom: s.last ? r : Radius.zero,
          ),
        ),
        child: s.first
            ? LayoutBuilder(
                builder: (_, box) => box.maxHeight < 34
                    ? const SizedBox.shrink()
                    : Align(
                        alignment: Alignment.topCenter,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: RotatedBox(
                            quarterTurns: 1,
                            child: Text(
                              s.rail.kind == RailKind.fast ? 'صيام' : 'استماع',
                              maxLines: 1,
                              overflow: TextOverflow.clip,
                              style: T.micro.copyWith(
                                color: fg,
                                fontSize: 8.5,
                                height: 1,
                              ),
                            ),
                          ),
                        ),
                      ),
              )
            : null,
      ),
    );
  }
}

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
            Icon(Icons.hourglass_bottom, size: 15, color: c.amber),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                nums(rail.detail ?? rail.title),
                style: T.meta.copyWith(color: c.ink2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// رقم أول شريط من نوع [k] يغطي [s,e).
SideRail? railOver(List<SideRail> rails, RailKind k, int s, int e) {
  for (final r in rails) {
    if (r.kind == k && r.start < e && r.end > s) return r;
  }
  return null;
}
