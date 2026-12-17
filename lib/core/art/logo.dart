import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../theme.dart';
import 'scene.dart';

/// شعار «مُتَّسَع»: ساعة رملية من تسعة مربعات.
/// في الأيقونة المربع الأوسط مرجاني (= «الحين»)، والشعار نفسه بلون واحد.

const _size = 81.26;
const _vb = Rect.fromLTWH(105, 31, 313, 309);

/// (x, y, الصف) — الصف 2 هو الأوسط.
const _squares = <(double, double, int)>[
  (115.73, 41.58, 0),
  (326.16, 41.58, 0),
  (168.46, 94.31, 1),
  (273.43, 94.31, 1),
  (168.46, 195.61, 3),
  (273.43, 195.61, 3),
  (115.73, 248.34, 4),
  (326.16, 248.34, 4),
  // الأوسط آخر شي، فوق الباقي.
  (221.18, 147.04, 2),
];

enum LogoMotion {
  /// ثابت.
  none,

  /// الافتتاح: المربعات تتجمع من الزوايا، ثم «الحين»، ثم الاسم (مرة وحدة).
  intro,

  /// تحميل: الصفوف تضيء من فوق لتحت.
  loader,

  /// ساعة رملية: الرمل ينزل ثم تنقلب.
  flip,
}

class LogoMark extends StatefulWidget {
  const LogoMark({
    super.key,
    this.size = 96,
    this.color,
    this.center,
    this.motion = LogoMotion.none,
    this.onDone,
  });
  final double size;

  /// لون المربعات (الافتراضي لون التمييز).
  final Color? color;

  /// لون المربع الأوسط (مثلًا المرجاني في الأيقونة).
  final Color? center;
  final LogoMotion motion;

  /// بعد انتهاء الافتتاح.
  final VoidCallback? onDone;

  @override
  State<LogoMark> createState() => _LogoMarkState();
}

class _LogoMarkState extends State<LogoMark>
    with SingleTickerProviderStateMixin {
  final _t = ValueNotifier<double>(0);
  Ticker? _ticker;
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still =
        widget.motion == LogoMotion.none ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (_still) {
      _ticker?.dispose();
      _ticker = null;
      _t.value = widget.motion == LogoMotion.intro ? 10 : 0;
      if (widget.motion == LogoMotion.intro) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => widget.onDone?.call(),
        );
      }
    } else {
      _ticker ??= createTicker((e) {
        final s = e.inMicroseconds / 1e6;
        _t.value = s;
        if (widget.motion == LogoMotion.intro && s > 1.25) {
          _ticker?.stop();
          widget.onDone?.call();
        }
      })..start();
    }
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _LogoPainter(
          t: _t,
          motion: _still && widget.motion != LogoMotion.intro
              ? LogoMotion.none
              : widget.motion,
          color: widget.color ?? c.accent,
          center: widget.center ?? widget.color ?? c.accent,
        ),
      ),
    );
  }
}

double _ease(double x) => 1 - math.pow(1 - x.clamp(0.0, 1.0), 3).toDouble();

class _LogoPainter extends CustomPainter {
  _LogoPainter({
    required this.t,
    required this.motion,
    required this.color,
    required this.center,
  }) : super(repaint: t);
  final ValueNotifier<double> t;
  final LogoMotion motion;
  final Color color, center;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width / _vb.width, size.height / _vb.height);
    canvas.save();
    canvas.translate(
      (size.width - _vb.width * s) / 2,
      (size.height - _vb.height * s) / 2,
    );
    canvas.scale(s);
    canvas.translate(-_vb.left, -_vb.top);
    final time = t.value;
    final mid = _vb.center;

    if (motion == LogoMotion.flip) {
      final p = (time % 3.6) / 3.6;
      if (p > .72 && p < .88) {
        final r = _ease((p - .72) / .16) * math.pi;
        canvas.translate(mid.dx, mid.dy);
        canvas.rotate(r);
        canvas.translate(-mid.dx, -mid.dy);
      }
    }

    for (final (x, y, row) in _squares) {
      var op = 1.0, sc = 1.0;
      var dx = 0.0, dy = 0.0;
      final isCenter = row == 2;
      switch (motion) {
        case LogoMotion.none:
          break;
        case LogoMotion.intro:
          if (isCenter) {
            final k = ((time - .6) / .3).clamp(0.0, 1.0);
            sc = k < .7 ? k / .7 * 1.15 : 1.15 - (k - .7) / .3 * .15;
            op = k == 0 ? 0 : 1;
          } else {
            final order = row < 2 ? row : 4 - row;
            final k = _ease((time - order * .08) / .45);
            op = k;
            final from = Offset(x + _size / 2, y + _size / 2) - mid;
            dx = from.dx * .9 * (1 - k);
            dy = from.dy * .9 * (1 - k);
          }
        case LogoMotion.loader:
          final p = ((time - row * .12) % 1.8) / 1.8;
          final v = .5 - .5 * math.cos(2 * math.pi * p);
          op = .18 + .82 * v;
          sc = .62 + .38 * v;
        case LogoMotion.flip:
          final p = (time % 3.6) / 3.6;
          final k = (p / .7).clamp(0.0, 1.0);
          final done = p >= .88;
          if (row < 2) op = done ? 1 : 1 - .75 * k;
          if (row > 2) op = done ? .25 : .25 + .75 * k;
      }
      if (op <= 0 || sc <= 0) continue;
      final cx = x + _size / 2 + dx, cy = y + _size / 2 + dy;
      final r = Rect.fromCenter(
        center: Offset(cx, cy),
        width: _size * sc,
        height: _size * sc,
      );
      final col = isCenter ? center : color;
      canvas.drawRect(r, Paint()..color = col.withValues(alpha: col.a * op));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LogoPainter old) =>
      old.motion != motion || old.color != color || old.center != center;
}

/// الاسم بالخط العربي من الشعار.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.height = 40, this.color});
  final double height;
  final Color? color;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    width: height * 2570 / 1501,
    child: SceneArt(
      'wm',
      vars: {'mk': color ?? context.c.accent},
      semanticLabel: 'مُتَّسَع',
    ),
  );
}

/// ثلاث مربعات صغيرة تنط: تحميل داخل زر أو سطر.
class MiniLoader extends StatefulWidget {
  const MiniLoader({super.key, this.size = 8, this.color});
  final double size;
  final Color? color;
  @override
  State<MiniLoader> createState() => _MiniLoaderState();
}

class _MiniLoaderState extends State<MiniLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _a.stop();
    } else if (!_a.isAnimating) {
      _a.repeat();
    }
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final col = widget.color ?? context.c.accent;
    final s = widget.size;
    return Semantics(
      label: 'جاري التحميل',
      child: AnimatedBuilder(
        animation: _a,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Transform.translate(
                offset: Offset(
                  0,
                  -s *
                      .75 *
                      math.max(
                        0,
                        math.sin(2 * math.pi * ((_a.value - i * .15) % 1)),
                      ),
                ),
                child: Container(
                  width: s,
                  height: s,
                  margin: EdgeInsets.symmetric(horizontal: s * .22),
                  color: i == 1 ? context.c.coral : col,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// التحميل في كل التطبيق: الشعار نفسه، صفوفه تضيء من فوق لتحت.
class LogoLoader extends StatelessWidget {
  const LogoLoader({super.key, this.size = 22, this.color});
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'جاري التحميل',
    child: LogoMark(
      size: size,
      color: color,
      center: context.c.coral,
      motion: LogoMotion.loader,
    ),
  );
}
