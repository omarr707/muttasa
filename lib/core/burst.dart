import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/providers.dart';
import 'theme.dart';

/// نجوم صغيرة تطلع من دائرة الإنجاز لما يكتمل اليوم (مرة باليوم).
class Burst extends ConsumerStatefulWidget {
  const Burst({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<Burst> createState() => _BurstState();
}

class _BurstState extends ConsumerState<Burst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  );

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(celebrateProvider, (_, _) {
      final motion = ref.read(appDataProvider).settings.motion;
      final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (motion && !reduce) _a.forward(from: 0);
    });
    final c = context.c;
    return AnimatedBuilder(
      animation: _a,
      builder: (context, child) => CustomPaint(
        foregroundPainter: _a.isAnimating
            ? _BurstPainter(_a.value, [c.good, c.amber, c.accent, c.water])
            : null,
        child: child,
      ),
      child: widget.child,
    );
  }
}

class _BurstPainter extends CustomPainter {
  _BurstPainter(this.t, this.colors);
  final double t;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final ease = Curves.easeOut.transform(t);
    for (var i = 0; i < 14; i++) {
      final a = math.pi * 2 * i / 14 + (i.isOdd ? .2 : 0);
      final r = size.width * .45 + (22 + (i % 3) * 8) * ease;
      final p = center + Offset(math.cos(a), math.sin(a)) * r;
      final paint = Paint()
        ..color = colors[i % colors.length].withValues(alpha: 1 - t);
      final s = (i.isOdd ? 4.5 : 3.0) * (1 - .5 * t);
      if (i.isOdd) {
        // نجمة صغيرة بأربع رؤوس.
        final path = Path()
          ..moveTo(p.dx, p.dy - s)
          ..lineTo(p.dx + s * .3, p.dy - s * .3)
          ..lineTo(p.dx + s, p.dy)
          ..lineTo(p.dx + s * .3, p.dy + s * .3)
          ..lineTo(p.dx, p.dy + s)
          ..lineTo(p.dx - s * .3, p.dy + s * .3)
          ..lineTo(p.dx - s, p.dy)
          ..lineTo(p.dx - s * .3, p.dy - s * .3)
          ..close();
        canvas.drawPath(path, paint);
      } else {
        canvas.drawCircle(p, s, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.t != t;
}
