import 'package:flutter/material.dart';

import '../../core/theme.dart';

// ---------------------------------------------------------------------------
// رسوم خطية بسيطة للتمارين: شكل الحركة (سكوات، ضغط، سحب…) بخطوط، بدون صور
// من برّا. كل تمرين ينربط بنمط حركته من اسمه.
// ---------------------------------------------------------------------------

enum MovePose {
  squat,
  hinge,
  push,
  plank,
  press,
  pull,
  row,
  lunge,
  curl,
  raise,
  stand,
  bridge,
  prone,
}

/// نمط الحركة من اسم التمرين، أو null لو ما له رسمة (إحماء، تمدد…).
MovePose? poseOf(String name) {
  bool has(List<String> w) => w.any(name.contains);
  if (has(['بلغاري', 'طعنات', 'صعود'])) return MovePose.lunge;
  if (has(['سكوات', 'ليق برس'])) return MovePose.squat;
  if (has(['رفعة'])) return MovePose.hinge;
  if (has(['ضغط أكتاف', 'بايك'])) return MovePose.press;
  if (has(['بلانك', 'تسلّق'])) return MovePose.plank;
  if (has(['بنش', 'صدر', 'ضغط', 'ديبس'])) return MovePose.push;
  if (has(['سحب', 'عقلة', 'رفع الركب'])) return MovePose.pull;
  if (has(['تجديف', 'شد'])) return MovePose.row;
  if (has(['باي'])) return MovePose.curl;
  if (has(['رفرفة'])) return MovePose.raise;
  if (has(['سمانة', 'تراي'])) return MovePose.stand;
  if (has(['جسر', 'ثني الأرجل'])) return MovePose.bridge;
  if (has(['سوبرمان', 'Y-T-W'])) return MovePose.prone;
  return null;
}

/// المفاصل: رأس، رقبة، ورك، ركبتين، قدمين، كوعين، يدين (من 0 إلى 100).
typedef _J = Map<String, Offset>;

const _stand = <String, Offset>{
  'head': Offset(50, 14),
  'neck': Offset(50, 24),
  'hip': Offset(50, 55),
  'kL': Offset(46, 75),
  'fL': Offset(45, 95),
  'kR': Offset(54, 75),
  'fR': Offset(55, 95),
  'eL': Offset(43, 40),
  'hL': Offset(42, 55),
  'eR': Offset(57, 40),
  'hR': Offset(58, 55),
};

_J _pose(MovePose p) => switch (p) {
  MovePose.stand => _stand,
  MovePose.squat => const {
    'head': Offset(40, 30),
    'neck': Offset(43, 40),
    'hip': Offset(60, 64),
    'kL': Offset(38, 70),
    'fL': Offset(44, 95),
    'kR': Offset(40, 72),
    'fR': Offset(48, 95),
    'eL': Offset(30, 48),
    'hL': Offset(18, 48),
    'eR': Offset(32, 50),
    'hR': Offset(20, 50),
  },
  MovePose.hinge => const {
    'head': Offset(24, 38),
    'neck': Offset(32, 42),
    'hip': Offset(62, 50),
    'kL': Offset(60, 72),
    'fL': Offset(60, 95),
    'kR': Offset(64, 72),
    'fR': Offset(64, 95),
    'eL': Offset(32, 58),
    'hL': Offset(32, 74),
    'eR': Offset(35, 58),
    'hR': Offset(35, 74),
  },
  MovePose.row => const {
    'head': Offset(24, 38),
    'neck': Offset(32, 42),
    'hip': Offset(62, 50),
    'kL': Offset(58, 72),
    'fL': Offset(60, 95),
    'kR': Offset(62, 72),
    'fR': Offset(64, 95),
    'eL': Offset(48, 34),
    'hL': Offset(42, 50),
    'eR': Offset(50, 36),
    'hR': Offset(44, 52),
  },
  MovePose.push => const {
    'head': Offset(14, 54),
    'neck': Offset(22, 58),
    'hip': Offset(58, 66),
    'kL': Offset(74, 72),
    'fL': Offset(92, 82),
    'kR': Offset(75, 73),
    'fR': Offset(93, 82),
    'eL': Offset(22, 71),
    'hL': Offset(22, 84),
    'eR': Offset(25, 71),
    'hR': Offset(25, 84),
  },
  MovePose.plank => const {
    'head': Offset(14, 60),
    'neck': Offset(22, 64),
    'hip': Offset(58, 68),
    'kL': Offset(74, 72),
    'fL': Offset(92, 80),
    'kR': Offset(75, 73),
    'fR': Offset(93, 80),
    'eL': Offset(22, 82),
    'hL': Offset(34, 82),
    'eR': Offset(24, 82),
    'hR': Offset(36, 82),
  },
  MovePose.press => {
    ..._stand,
    'eL': const Offset(38, 16),
    'hL': const Offset(42, 2),
    'eR': const Offset(62, 16),
    'hR': const Offset(58, 2),
  },
  MovePose.pull => {
    ..._stand,
    'eL': const Offset(34, 20),
    'hL': const Offset(36, 5),
    'eR': const Offset(66, 20),
    'hR': const Offset(64, 5),
  },
  MovePose.curl => {
    ..._stand,
    'eL': const Offset(44, 42),
    'hL': const Offset(36, 32),
    'eR': const Offset(56, 42),
    'hR': const Offset(64, 32),
  },
  MovePose.raise => {
    ..._stand,
    'eL': const Offset(35, 28),
    'hL': const Offset(20, 28),
    'eR': const Offset(65, 28),
    'hR': const Offset(80, 28),
  },
  MovePose.lunge => {
    ..._stand,
    'kL': const Offset(34, 72),
    'fL': const Offset(30, 95),
    'kR': const Offset(64, 86),
    'fR': const Offset(82, 95),
  },
  MovePose.bridge => const {
    'head': Offset(12, 82),
    'neck': Offset(20, 80),
    'hip': Offset(52, 62),
    'kL': Offset(70, 56),
    'fL': Offset(80, 88),
    'kR': Offset(72, 58),
    'fR': Offset(82, 88),
    'eL': Offset(28, 88),
    'hL': Offset(40, 88),
    'eR': Offset(30, 88),
    'hR': Offset(42, 88),
  },
  MovePose.prone => const {
    'head': Offset(22, 72),
    'neck': Offset(30, 76),
    'hip': Offset(60, 82),
    'kL': Offset(76, 82),
    'fL': Offset(92, 76),
    'kR': Offset(77, 83),
    'fR': Offset(93, 77),
    'eL': Offset(18, 70),
    'hL': Offset(6, 64),
    'eR': Offset(19, 72),
    'hR': Offset(7, 66),
  },
};

/// رسمة التمرين في مربع صغير.
class ExerciseArt extends StatelessWidget {
  const ExerciseArt(this.pose, {super.key, this.size = 40});
  final MovePose pose;
  final double size;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.accentSoft,
        borderRadius: BorderRadius.circular(R.sm),
      ),
      padding: const EdgeInsets.all(4),
      child: CustomPaint(
        painter: _PosePainter(_pose(pose), c.accent, pose == MovePose.pull),
      ),
    );
  }
}

class _PosePainter extends CustomPainter {
  _PosePainter(this.j, this.color, this.bar);
  final _J j;
  final Color color;
  final bool bar;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 100;
    Offset p(String n) => j[n]! * k;
    final line = Paint()
      ..color = color
      ..strokeWidth = 2.2 * (size.width / 32).clamp(1, 3)
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final ground = Paint()
      ..color = color.withValues(alpha: .35)
      ..strokeWidth = 1.2;
    canvas.drawLine(Offset(0, 97 * k), Offset(100 * k, 97 * k), ground);
    if (bar) {
      canvas.drawLine(Offset(20 * k, 4 * k), Offset(80 * k, 4 * k), ground);
    }
    void seg(String a, String b) => canvas.drawLine(p(a), p(b), line);
    seg('neck', 'hip');
    seg('hip', 'kL');
    seg('kL', 'fL');
    seg('hip', 'kR');
    seg('kR', 'fR');
    seg('neck', 'eL');
    seg('eL', 'hL');
    seg('neck', 'eR');
    seg('eR', 'hR');
    canvas.drawCircle(p('head'), 7 * k, line);
  }

  @override
  bool shouldRepaint(_PosePainter o) => o.j != j || o.color != color;
}
