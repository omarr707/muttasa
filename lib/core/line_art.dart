import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:schedule_core/schedule_core.dart';

import 'theme.dart';

// ---------------------------------------------------------------------------
// رسومات بخط واحد بلون التطبيق: رؤوس الإطارات، كوب الماء، والصفحات الفاضية.
// كلها CustomPaint خفيفة، والحركة تسكت مع «الحركات» أو تقليل الحركة.
// ---------------------------------------------------------------------------

enum FrameArtKind { work, gym, mosque, sunrise, study, family }

/// رسمة رأس الإطار المناسبة للعنصر، أو null فتبقى الأيقونة.
FrameArtKind? frameArtFor(PlanItem i) {
  if (i.key == 'frame:morning') return FrameArtKind.sunrise;
  if (i.key == 'frame:friday') return FrameArtKind.mosque;
  if (i.kind == ItemKind.work) return FrameArtKind.work;
  if (i.kind == ItemKind.klass) return FrameArtKind.study;
  final t = i.title;
  bool has(List<String> w) => w.any(t.contains);
  if ({'sport', 'walk', 'gym'}.contains(i.icon) ||
      has(['نادي', 'رياض', 'تمرين', 'جيم'])) {
    return FrameArtKind.gym;
  }
  if ({'study', 'school', 'book'}.contains(i.icon) || has(['مذاكر', 'دراس'])) {
    return FrameArtKind.study;
  }
  if ({'family', 'friends', 'home', 'kids', 'visit'}.contains(i.icon) ||
      i.category == 'outings' ||
      has(['أهل', 'عائل'])) {
    return FrameArtKind.family;
  }
  return null;
}

/// مربع الرسمة في رأس الإطار (نفس مقاس IconSquare).
class FrameArt extends StatelessWidget {
  const FrameArt(this.kind, {super.key, this.active = false});
  final FrameArtKind kind;
  final bool active;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: active ? c.accentSoft : c.sunk,
        borderRadius: BorderRadius.circular(10),
      ),
      padding: const EdgeInsets.all(5),
      child: CustomPaint(
        painter: _FramePainter(kind, active ? c.accent : c.ink2),
      ),
    );
  }
}

class _FramePainter extends CustomPainter {
  _FramePainter(this.kind, this.color);
  final FrameArtKind kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // مصممة على 32×32.
    canvas.scale(size.width / 32);
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path();
    switch (kind) {
      case FrameArtKind.work:
        path
          ..addRRect(RRect.fromLTRBR(6, 8, 26, 21, const Radius.circular(2.5)))
          ..moveTo(3, 25)
          ..lineTo(29, 25)
          ..moveTo(12, 13)
          ..lineTo(20, 13)
          ..moveTo(12, 17)
          ..lineTo(17, 17);
      case FrameArtKind.gym:
        path
          ..moveTo(6, 12)
          ..lineTo(6, 20)
          ..moveTo(10, 9)
          ..lineTo(10, 23)
          ..moveTo(22, 9)
          ..lineTo(22, 23)
          ..moveTo(26, 12)
          ..lineTo(26, 20)
          ..moveTo(10, 16)
          ..lineTo(22, 16);
      case FrameArtKind.mosque:
        path
          ..moveTo(6, 27)
          ..lineTo(6, 15)
          ..quadraticBezierTo(6, 7, 16, 5)
          ..quadraticBezierTo(26, 7, 26, 15)
          ..lineTo(26, 27)
          ..moveTo(13, 27)
          ..lineTo(13, 21)
          ..quadraticBezierTo(16, 16, 19, 21)
          ..lineTo(19, 27)
          ..moveTo(16, 2)
          ..lineTo(16, 5);
      case FrameArtKind.sunrise:
        path
          ..moveTo(4, 23)
          ..lineTo(28, 23)
          ..addArc(
            Rect.fromCircle(center: const Offset(16, 23), radius: 7),
            math.pi,
            math.pi,
          )
          ..moveTo(16, 8)
          ..lineTo(16, 11)
          ..moveTo(7, 13)
          ..lineTo(9, 15)
          ..moveTo(25, 13)
          ..lineTo(23, 15);
      case FrameArtKind.study:
        path
          ..moveTo(16, 9)
          ..quadraticBezierTo(11, 6, 5, 8)
          ..lineTo(5, 24)
          ..quadraticBezierTo(11, 22, 16, 25)
          ..quadraticBezierTo(21, 22, 27, 24)
          ..lineTo(27, 8)
          ..quadraticBezierTo(21, 6, 16, 9)
          ..lineTo(16, 25);
      case FrameArtKind.family:
        path
          ..moveTo(4, 15)
          ..lineTo(16, 5)
          ..lineTo(28, 15)
          ..moveTo(7, 13)
          ..lineTo(7, 27)
          ..lineTo(25, 27)
          ..lineTo(25, 13)
          // قلب صغير.
          ..moveTo(16, 23)
          ..cubicTo(11, 20, 12, 15, 16, 17.5)
          ..cubicTo(20, 15, 21, 20, 16, 23);
    }
    canvas.drawPath(path, p);
  }

  @override
  bool shouldRepaint(_FramePainter o) => o.kind != kind || o.color != color;
}

/// كوب ماء يمتلي بموجة. [fill] من 0 إلى 1.
class WaterCup extends StatefulWidget {
  const WaterCup({
    super.key,
    required this.fill,
    this.width = 44,
    this.animate = true,
  });
  final double fill;
  final double width;
  final bool animate;
  @override
  State<WaterCup> createState() => _WaterCupState();
}

class _WaterCupState extends State<WaterCup>
    with SingleTickerProviderStateMixin {
  late final AnimationController _wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );

  bool get _motion =>
      widget.animate &&
      !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(WaterCup old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (_motion && !_wave.isAnimating) _wave.repeat();
    if (!_motion) _wave.stop();
  }

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return SizedBox(
      width: widget.width,
      height: widget.width * 92 / 70,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: widget.fill.clamp(0.0, 1.0)),
        duration: Duration(milliseconds: _motion ? 700 : 0),
        curve: Curves.easeOutBack,
        builder: (_, f, _) => AnimatedBuilder(
          animation: _wave,
          builder: (_, _) =>
              CustomPaint(painter: _CupPainter(f, _wave.value, c.water)),
        ),
      ),
    );
  }
}

class _CupPainter extends CustomPainter {
  _CupPainter(this.fill, this.t, this.color);
  final double fill;
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 70);
    final cup = Path()
      ..moveTo(10, 8)
      ..lineTo(60, 8)
      ..lineTo(54, 84)
      ..lineTo(16, 84)
      ..close();
    if (fill > 0) {
      canvas.save();
      canvas.clipPath(cup);
      final top = 84 - 74 * fill;
      final water = Path()..moveTo(0, top);
      for (var x = 0.0; x <= 70; x += 2) {
        final y = top + 2.5 * math.sin((x / 70 + t) * 2 * math.pi);
        water.lineTo(x, y);
      }
      water
        ..lineTo(70, 92)
        ..lineTo(0, 92)
        ..close();
      canvas.drawPath(water, Paint()..color = color.withValues(alpha: .35));
      canvas.restore();
    }
    canvas.drawPath(
      cup,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_CupPainter o) =>
      o.fill != fill || o.t != t || o.color != color;
}

enum EmptyArtKind { goals, people, journal }

/// صفحة فاضية: رسمة وعنوان وجملة تشجع.
class EmptyArt extends StatelessWidget {
  const EmptyArt({
    super.key,
    required this.kind,
    required this.title,
    required this.body,
    this.action,
  });
  final EmptyArtKind kind;
  final String title;
  final String body;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 132,
            height: 88,
            child: CustomPaint(
              painter: _EmptyPainter(kind, c.lineStrong, c.accent),
            ),
          ),
          const SizedBox(height: 10),
          Text(title, style: T.cardTitle, textAlign: TextAlign.center),
          const SizedBox(height: 2),
          Text(
            body,
            textAlign: TextAlign.center,
            style: T.meta.copyWith(color: c.muted),
          ),
          if (action != null) ...[const SizedBox(height: 10), action!],
        ],
      ),
    );
  }
}

class _EmptyPainter extends CustomPainter {
  _EmptyPainter(this.kind, this.ink, this.accent);
  final EmptyArtKind kind;
  final Color ink;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 120);
    Paint pen(Color col) => Paint()
      ..color = col
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    switch (kind) {
      case EmptyArtKind.goals:
        // جبل صغير وعلم في القمة.
        canvas.drawPath(
          Path()
            ..moveTo(20, 70)
            ..lineTo(50, 30)
            ..lineTo(64, 48)
            ..lineTo(74, 38)
            ..lineTo(100, 70)
            ..close(),
          pen(ink),
        );
        canvas.drawPath(
          Path()
            ..moveTo(50, 30)
            ..lineTo(50, 12)
            ..lineTo(62, 16)
            ..lineTo(50, 20),
          pen(accent),
        );
        canvas.drawLine(const Offset(10, 70), const Offset(110, 70), pen(ink));
      case EmptyArtKind.people:
        final p = pen(ink);
        canvas.drawCircle(const Offset(46, 30), 10, p);
        canvas.drawCircle(const Offset(76, 30), 10, p);
        canvas.drawPath(
          Path()
            ..moveTo(28, 68)
            ..cubicTo(30, 54, 40, 48, 46, 48)
            ..cubicTo(54, 48, 60, 53, 62, 60),
          p,
        );
        canvas.drawPath(
          Path()
            ..moveTo(60, 62)
            ..cubicTo(63, 55, 69, 48, 76, 48)
            ..cubicTo(84, 48, 92, 54, 94, 68),
          p,
        );
        canvas.drawPath(
          Path()
            ..moveTo(61, 20)
            ..cubicTo(57, 16, 58, 11, 61, 13)
            ..cubicTo(64, 11, 65, 16, 61, 20),
          pen(accent),
        );
      case EmptyArtKind.journal:
        final p = pen(ink);
        canvas.drawRRect(
          RRect.fromLTRBR(38, 12, 82, 72, const Radius.circular(4)),
          p,
        );
        canvas.drawLine(const Offset(46, 26), const Offset(74, 26), p);
        canvas.drawLine(const Offset(46, 36), const Offset(74, 36), p);
        canvas.drawLine(const Offset(46, 46), const Offset(62, 46), p);
        canvas.drawPath(
          Path()
            ..moveTo(84, 62)
            ..lineTo(96, 50)
            ..lineTo(100, 54)
            ..lineTo(88, 66)
            ..lineTo(84, 66)
            ..close(),
          pen(accent),
        );
    }
  }

  @override
  bool shouldRepaint(_EmptyPainter o) => o.kind != kind || o.ink != ink;
}
