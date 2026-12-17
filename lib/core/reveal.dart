import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'theme.dart';

// ---------------------------------------------------------------------------
// قاعدة: بعد أي إضافة ننقلك لمكان الشي الجديد ونبرزه بحركة خفيفة.
// ---------------------------------------------------------------------------

/// آخر شي انضاف في يومي (مفتاحه + رقم يتغير كل مرة).
class RevealKey extends Notifier<(String, int)?> {
  var _n = 0;
  @override
  (String, int)? build() => null;
  void show(String key) => state = (key, ++_n);
  void clear() => state = null;
}

final revealProvider = NotifierProvider<RevealKey, (String, int)?>(
  RevealKey.new,
);

/// يلف العنصر الجديد: يمرّر له (لو [scroll]) ويومض بلون هادي ثم يختفي.
class Reveal extends StatefulWidget {
  const Reveal({
    super.key,
    required this.active,
    required this.child,
    this.scroll = true,
    this.radius = 12,
  });
  final bool active;
  final Widget child;
  final bool scroll;
  final double radius;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _go();
  }

  @override
  void didUpdateWidget(Reveal old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _go();
  }

  void _go() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.scroll) {
        Scrollable.ensureVisible(
          context,
          alignment: .35,
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
        );
      }
      if (!MediaQuery.of(context).disableAnimations) _a.forward(from: 0);
    });
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return AnimatedBuilder(
      animation: _a,
      child: widget.child,
      builder: (context, child) {
        final v = _a.isAnimating ? _a.value : 1.0;
        // يدخل بانزلاق خفيف، والخلفية تومض ثم تتلاشى.
        final glow = v < .2 ? v / .2 : (1 - (v - .2) / .8);
        final slide = Curves.easeOutBack.transform(v.clamp(0, .35) / .35);
        return Transform.translate(
          offset: Offset(0, (1 - slide) * 10),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Color.lerp(
                Colors.transparent,
                c.accentSoft,
                glow.clamp(0, 1).toDouble(),
              ),
              borderRadius: BorderRadius.circular(widget.radius),
            ),
            child: child,
          ),
        );
      },
    );
  }
}
