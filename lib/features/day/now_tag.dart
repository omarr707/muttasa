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
/// اللي أنت داخل وقته يكسب دائمًا (حتى لو أكدته «تمّ»، مثل صلاة الجمعة
/// وأنت في المسجد)، والمغناطيس للجاي بس إذا ما أنت داخل شي.
NowTarget? nowTargetOf(DayPlan plan, int now) {
  final all = plan.items
      .where((i) => !isContainer(i) && i.end > i.start)
      .toList();
  PlanItem? inside;
  for (final i in all) {
    if (i.start <= now && now < i.end) {
      // المفتوح قبل المنجز، ثم الأحدث بدايةً.
      final better =
          inside == null ||
          (inside.isDoneLike && !i.isDoneLike) ||
          (inside.isDoneLike == i.isDoneLike && i.start >= inside.start);
      if (better) inside = i;
    }
  }
  if (inside != null) {
    return NowTarget(inside.key, NowState.inside, inside.end - now);
  }
  final next =
      (all.where((i) => i.start > now && !i.isDoneLike).toList()
            ..sort((a, b) => a.start.compareTo(b.start)))
          .firstOrNull;
  if (next != null && next.start - now <= magnetMinutes) {
    return NowTarget(next.key, NowState.magnet, next.start - now);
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
    if (!_a.isAnimating) _a.repeat(reverse: true);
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
    final inside = t.state == NowState.inside;
    final text = switch (t.state) {
      NowState.inside => 'أنت هنا · باقي ${fmtDuration(t.minutes)}',
      _ => 'بعد ${fmtDuration(t.minutes)}',
    };
    // حبة وحدة بسيطة بدون حلقات: نقطة صغيرة تخفت وتظهر بدل النبض.
    final fg = inside ? Colors.white : c.now;
    return HereGlow(
      rings: false,
      child: Semantics(
        label: text,
        excludeSemantics: true,
        child: Container(
          padding: const EdgeInsetsDirectional.fromSTEB(7, 2, 9, 2),
          decoration: BoxDecoration(
            color: inside ? c.now : c.nowSoft,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (t.state != NowState.quiet) ...[
                FadeTransition(
                  opacity: Tween(begin: 1.0, end: .25).animate(
                    CurvedAnimation(parent: _a, curve: Curves.easeInOut),
                  ),
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: fg,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
              ],
              Text(text, maxLines: 1, style: T.micro.copyWith(color: fg)),
            ],
          ),
        ),
      ),
    );
  }
}

/// «وين أنا؟»: كل ما فتحت التطبيق أو ضغطت «ارجع للحين» يزيد العدّاد،
/// ومؤشر «أنت هنا» يسوي حركة لافتة مرة وحدة (موجات ونطّة خفيفة).
class HereSpotlight extends Notifier<int> {
  @override
  int build() => 0;
  void fire() => state++;
}

final hereSpotlightProvider = NotifierProvider<HereSpotlight, int>(
  HereSpotlight.new,
);

/// يلفّ نقطة أو حبة «أنت هنا»: لما ينطلق الضوء تطلع منها موجات مرجانية
/// وتنط نطّة خفيفة، ثم ترجع لحالها. يحترم «تقليل الحركة».
class HereGlow extends ConsumerStatefulWidget {
  const HereGlow({super.key, required this.child, this.rings = true});
  final Widget child;

  /// موجات حولها (للنقطة)؛ بدونها نطّة وتوهّج بس (للحبة).
  final bool rings;
  @override
  ConsumerState<HereGlow> createState() => _HereGlowState();
}

class _HereGlowState extends ConsumerState<HereGlow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  static final _bounce = TweenSequence<double>([
    _step(1, 1.28, Curves.easeOut, 18),
    _step(1.28, .94, Curves.easeInOut, 16),
    _step(.94, 1.08, Curves.easeInOut, 14),
    _step(1.08, 1, Curves.easeOut, 12),
    TweenSequenceItem(tween: ConstantTween<double>(1), weight: 40),
  ]);

  static TweenSequenceItem<double> _step(
    double a,
    double b,
    Curve curve,
    double w,
  ) => TweenSequenceItem(
    tween: Tween<double>(begin: a, end: b).chain(CurveTween(curve: curve)),
    weight: w,
  );

  void _play() {
    if (!mounted) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return;
    _a.forward(from: 0);
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(hereSpotlightProvider, (_, _) => _play());
    final c = context.c;
    return AnimatedBuilder(
      animation: _a,
      child: widget.child,
      builder: (context, child) {
        final t = _a.value;
        final playing = _a.isAnimating;
        final scaled = Transform.scale(
          scale: playing ? _bounce.transform(t) : 1,
          child: child,
        );
        if (!playing) return scaled;
        return CustomPaint(
          painter: _RingsPainter(t, c.now, rings: widget.rings),
          child: scaled,
        );
      },
    );
  }
}

class _RingsPainter extends CustomPainter {
  _RingsPainter(this.t, this.color, {required this.rings});
  final double t;
  final Color color;
  final bool rings;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    if (!rings) {
      // توهّج حول الحبة يكبر ويختفي.
      final k = (t / .6).clamp(0.0, 1.0);
      final r = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: center,
          width: size.width + 22 * k,
          height: size.height + 16 * k,
        ),
        Radius.circular(size.height),
      );
      canvas.drawRRect(
        r,
        Paint()
          ..color = color.withValues(alpha: .45 * (1 - k))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
      return;
    }
    // ثلاث موجات متتالية تطلع من النقطة.
    final base = size.shortestSide / 2;
    for (var i = 0; i < 3; i++) {
      final k = ((t - i * .16) / .62).clamp(0.0, 1.0);
      if (k <= 0 || k >= 1) continue;
      canvas.drawCircle(
        center,
        base + 34 * Curves.easeOut.transform(k),
        Paint()
          ..color = color.withValues(alpha: .55 * (1 - k))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5 * (1 - k) + .5,
      );
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) => old.t != t;
}
