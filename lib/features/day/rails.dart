import 'dart:math' as math;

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
    this.label = false,
  });
  final SideRail rail;
  final bool first;
  final bool last;

  /// نكتب اسم الشريط في هذا الجزء (أول جزء له ارتفاع كافي).
  final bool label;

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
        // الشريط القصير جنب إطار طويل (استماع أول الدوام) ما يختفي.
        final want = math.max(h * (s.to - s.from), math.min(30.0, h));
        final top = (h * s.from).clamp(0.0, math.max(0.0, h - want)).toDouble();
        return Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: top,
              height: want.clamp(0.0, h).toDouble(),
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
        child: s.label
            ? LayoutBuilder(
                builder: (_, box) => box.maxHeight < 44
                    ? const SizedBox.shrink()
                    : Align(
                        alignment: Alignment.topCenter,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: RotatedBox(
                            quarterTurns: 1,
                            child: Text(
                              railName(s.rail),
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.clip,
                              style: T.micro.copyWith(
                                color: fg,
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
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

/// اسم الشريط كما يشوفه المستخدم.
String railName(SideRail r) =>
    r.kind == RailKind.fast ? 'صيام متقطع' : 'استماع · ${r.title}';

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

/// رقم أول شريط من نوع [k] يغطي [s,e).
SideRail? railOver(List<SideRail> rails, RailKind k, int s, int e) {
  for (final r in rails) {
    if (r.kind == k && r.start < e && r.end > s) return r;
  }
  return null;
}
