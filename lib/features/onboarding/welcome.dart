import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/art/logo.dart';
import '../../core/theme.dart';
import '../../state/providers.dart';

/// علامة «ترحيب بعد التهيئة»: تنحط مع نهاية التهيئة وتنمسح بعد ما يشوفها.
const welcomePendingKey = 'welcome.pending';

/// خلفية هادية تتحرك: دوائر ناعمة بألوان الهوية تسبح ببطء.
class AmbientBackground extends StatefulWidget {
  const AmbientBackground({super.key});
  @override
  State<AmbientBackground> createState() => _AmbientBackgroundState();
}

class _AmbientBackgroundState extends State<AmbientBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 9),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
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
    final c = context.c;
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _a,
        builder: (_, _) => CustomPaint(
          size: Size.infinite,
          painter: _BlobPainter(_a.value, [
            c.accentSoft,
            c.coralSoft,
            c.waterSoft,
            c.amberSoft,
          ]),
        ),
      ),
    );
  }
}

class _BlobPainter extends CustomPainter {
  _BlobPainter(this.t, this.colors);
  final double t;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    for (var i = 0; i < colors.length; i++) {
      final p = (t + i / colors.length) * 2 * math.pi;
      final center = Offset(
        w * (.5 + .32 * math.cos(p + i)),
        h * (.35 + .25 * math.sin(p * (i.isEven ? 1 : -1))),
      );
      final r = w * (.38 + .06 * math.sin(p * 2));
      final paint = Paint()
        ..color = colors[i].withValues(alpha: .7)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 60);
      canvas.drawCircle(center, r, paint);
    }
  }

  @override
  bool shouldRepaint(_BlobPainter old) => old.t != t;
}

/// ترحيب مرة وحدة بعد التهيئة: «يومك جاهز» بشكل لطيف.
Future<void> showWelcomeOnce(BuildContext context, WidgetRef ref) async {
  final ctrl = ref.read(appDataProvider.notifier);
  if (ref.read(appDataProvider).meta[welcomePendingKey] != '1') return;
  await ctrl.setMeta(welcomePendingKey, '');
  if (!context.mounted) return;
  ref.read(celebrateProvider.notifier).fire();
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'إغلاق',
    transitionDuration: const Duration(milliseconds: 380),
    pageBuilder: (ctx, _, _) => const _WelcomeCard(),
    transitionBuilder: (ctx, a, _, child) {
      final curve = CurvedAnimation(parent: a, curve: Curves.easeOutBack);
      return FadeTransition(
        opacity: a,
        child: ScaleTransition(
          scale: Tween(begin: .85, end: 1.0).animate(curve),
          child: child,
        ),
      );
    },
  );
}

class _WelcomeCard extends StatelessWidget {
  const _WelcomeCard();

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget point(IconData icon, String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(icon, size: 20, color: c.accent),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: T.body)),
        ],
      ),
    );
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Material(
          color: c.card,
          borderRadius: BorderRadius.circular(28),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              const Positioned.fill(child: AmbientBackground()),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 28, 22, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const LogoMark(size: 72, motion: LogoMotion.intro),
                    const SizedBox(height: 16),
                    const Text(
                      'أهلًا فيك في مُتَّسَع',
                      textAlign: TextAlign.center,
                      style: T.onboardTitle,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'جهّزنا يومك من اختياراتك، وكل شي فيه يتعدّل.',
                      textAlign: TextAlign.center,
                      style: T.body.copyWith(color: c.ink2),
                    ),
                    const SizedBox(height: 16),
                    point(
                      Icons.touch_app_outlined,
                      'اضغط أي بطاقة عشان تسجّلها أو تأجلها',
                    ),
                    point(Icons.bolt, '«صار شي» لأي شي صار فجأة'),
                    point(Icons.add, '«+» تضيف موعد أو مهمة'),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('يلا نبدأ'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
