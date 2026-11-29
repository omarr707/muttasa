import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../state/providers.dart';
import 'parent_frame.dart' show isContainer;

/// حالة مؤشر «الحين»: داخل عنصر، منجذب لعنصر قريب، أو هادي جنب الجاي.
enum NowState { inside, magnet, quiet }

class NowTarget {
  const NowTarget(this.key, this.state, this.minutes);
  final String key;
  final NowState state;

  /// للداخل: الباقي. للجاي: بعد كم دقيقة.
  final int minutes;
}

/// مسافة المغناطيس: قبل العنصر بعشر دقائق أو أقل.
const magnetMinutes = 10;

/// العنصر اللي يلتصق فيه مؤشر «الحين» اليوم.
NowTarget? nowTargetOf(DayPlan plan, int now) {
  final items = plan.items
      .where((i) => !isContainer(i) && !i.isDoneLike && i.end > i.start)
      .toList();
  PlanItem? inside;
  for (final i in items) {
    if (i.start <= now && now < i.end) {
      if (inside == null || i.start >= inside.start) inside = i;
    }
  }
  final next =
      (items.where((i) => i.start > now).toList()
            ..sort((a, b) => a.start.compareTo(b.start)))
          .firstOrNull;
  if (next != null && next.start - now <= magnetMinutes) {
    return NowTarget(next.key, NowState.magnet, next.start - now);
  }
  if (inside != null) {
    return NowTarget(inside.key, NowState.inside, inside.end - now);
  }
  if (next != null) {
    return NowTarget(next.key, NowState.quiet, next.start - now);
  }
  return null;
}

/// كل ما فتح المستخدم التطبيق (أو رجع له بعد دقيقتين) يزيد العدّاد،
/// و«يومي» يمرّر للعنصر الحالي.
class ScrollToNow extends Notifier<int> {
  @override
  int build() => 0;
  void request() => state++;
}

final scrollToNowProvider = NotifierProvider<ScrollToNow, int>(ScrollToNow.new);

/// المؤشر لليوم الحالي فقط.
final nowTargetProvider = Provider<NowTarget?>((ref) {
  final today = ref.watch(todayProvider);
  final now = ref.watch(nowMinuteProvider);
  return nowTargetOf(ref.watch(dayPlanProvider(today)), now);
});

/// المؤشر لعنصر بعينه في يوم بعينه (null إذا مو عليه).
NowTarget? nowTagFor(WidgetRef ref, Day date, String key) {
  if (date != ref.watch(todayProvider)) return null;
  final t = ref.watch(nowTargetProvider);
  return t?.key == key ? t : null;
}

/// الحبة الصغيرة في سطر العنصر: «الحين · باقي 5 د» أو «بعد 8 د»، وتنبض.
class NowTagPill extends StatefulWidget {
  const NowTagPill({super.key, required this.target});
  final NowTarget target;
  @override
  State<NowTagPill> createState() => _NowTagPillState();
}

class _NowTagPillState extends State<NowTagPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this);

  void _sync() {
    final s = widget.target.state;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (s == NowState.quiet || reduce) {
      _a.stop();
      _a.value = 0;
      return;
    }
    _a.duration = Duration(milliseconds: s == NowState.magnet ? 900 : 1800);
    if (!_a.isAnimating) _a.repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(NowTagPill old) {
    super.didUpdateWidget(old);
    if (old.target.state != widget.target.state) {
      _a.stop();
      _sync();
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
    final t = widget.target;
    final quiet = t.state == NowState.quiet;
    final text = switch (t.state) {
      NowState.inside => 'الحين · باقي ${fmtDuration(t.minutes)}',
      _ => 'بعد ${fmtDuration(t.minutes)}',
    };
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
      decoration: BoxDecoration(
        color: quiet ? c.accentSoft : c.accent,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        maxLines: 1,
        style: T.micro.copyWith(color: quiet ? c.accent : c.onAccent),
      ),
    );
    return Semantics(
      label: text,
      child: AnimatedBuilder(
        animation: _a,
        builder: (context, child) {
          final v = _a.value;
          return CustomPaint(
            painter: quiet || v == 0
                ? null
                : _PulsePainter(color: c.accent, t: v),
            child: child,
          );
        },
        child: pill,
      ),
    );
  }
}

class _PulsePainter extends CustomPainter {
  _PulsePainter({required this.color, required this.t});
  final Color color;
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final grow = 3 + 6 * t;
    final r = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        -grow,
        -grow,
        size.width + grow * 2,
        size.height + grow * 2,
      ),
      const Radius.circular(999),
    );
    canvas.drawRRect(
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color.withValues(alpha: .7 * (1 - t)),
    );
  }

  @override
  bool shouldRepaint(_PulsePainter old) => old.t != t || old.color != color;
}
