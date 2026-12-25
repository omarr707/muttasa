import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../state/providers.dart';

/// حركة واحدة في جلسة «تمرين حركة قصير».
class _Move {
  const _Move(this.title, this.hint, this.pose);
  final String title;
  final String hint;
  final _Pose pose;
}

/// وضعية الشخصية المرسومة لكل حركة.
enum _Pose {
  reach,
  shoulders,
  neck,
  nod,
  march,
  sit,
  bend,
  wrists,
  fingers,
  palms,
  twist,
  side,
  heels,
  seatedLeg,
  eyes,
  cheer,
}

/// مكتبة الحركات بمواضيعها. كلها بلا أدوات ولا أرض ولا قفز، والمكتبية
/// تنسوّى وأنت جالس أو جنب مكتبك.
const _library = <MoveTheme, List<_Move>>{
  MoveTheme.neck: [
    _Move('ميّل رقبتك يمين ويسار', 'بهدوء، بدون ضغط', _Pose.neck),
    _Move('لفّ كتفيك للخلف', 'ببطء، عشر لفّات', _Pose.shoulders),
    _Move('دخّل ذقنك للخلف', 'وظهرك مستقيم، ثم ارجع', _Pose.nod),
    _Move(
      'ارفع كتفيك لأذنك ونزّلها',
      'ثلاث ثواني فوق، ثم استرخِ',
      _Pose.shoulders,
    ),
  ],
  MoveTheme.wrists: [
    _Move('لفّ رسغيك', 'دوائر صغيرة للجهتين', _Pose.wrists),
    _Move('افتح أصابعك وسكّرها', 'افردها على الآخر، ثم قبضة', _Pose.fingers),
    _Move('ضمّ كفّيك قدام صدرك', 'ونزّلها شوي لين تحس بالشد', _Pose.palms),
    _Move(
      'مدّ ذراعك واسحب أصابعك',
      'بيدك الثانية، بلطف، ثم بدّل',
      _Pose.fingers,
    ),
  ],
  MoveTheme.back: [
    _Move(
      'لفّ جذعك وأنت جالس',
      'يدك على ظهر الكرسي، يمين ثم يسار',
      _Pose.twist,
    ),
    _Move('ميّل جنبك', 'يد لفوق، ومِل للجهة الثانية', _Pose.side),
    _Move('مدّ ظهرك للأمام', 'يداك على الطاولة، وظهرك مستقيم', _Pose.bend),
    _Move('مدّ ذراعيك لفوق', 'شد جسمك للأعلى ونفَس عميق', _Pose.reach),
  ],
  MoveTheme.legs: [
    _Move('ارفع كعبيك', 'على أطراف أصابعك، ثم نزّل', _Pose.heels),
    _Move('مدّ رجلك وأنت جالس', 'ركبة مستقيمة ثواني، ثم بدّل', _Pose.seatedLeg),
    _Move('لفّ كاحلك', 'دوائر صغيرة، ثم الرجل الثانية', _Pose.seatedLeg),
    _Move('قم واجلس من الكرسي', 'عشر مرات بهدوء', _Pose.sit),
  ],
  MoveTheme.eyes: [
    _Move('طالع شي بعيد', 'عشرين ثانية على شي بعيد عن الشاشة', _Pose.eyes),
    _Move('رمّش بسرعة', 'عشر رمشات تريّح عيونك', _Pose.eyes),
    _Move('حرّك عيونك يمين ويسار', 'بدون ما تحرك راسك', _Pose.eyes),
    _Move('غمّض عيونك', 'ونفَس بهدوء', _Pose.eyes),
  ],
  MoveTheme.stand: [
    _Move('امشِ في مكانك', 'ارفع ركبتيك بخفة', _Pose.march),
    _Move('قف ومدّ ذراعيك لفوق', 'شد جسمك للأعلى ونفَس عميق', _Pose.reach),
    _Move('ارفع كعبيك', 'على أطراف أصابعك، ثم نزّل', _Pose.heels),
    _Move('قم واجلس من الكرسي', 'عشر مرات بهدوء', _Pose.sit),
  ],
};

/// موضوع الجلسة: من سطرها في الجدول، وإلا حسب وقتك (داخل الدوام = مكتبية).
(MoveTheme, bool) _themeFor(
  WidgetRef ref,
  Day date,
  String? lineKey,
  int seed,
) {
  final plan = ref.read(dayPlanProvider(date));
  final line = lineKey == null
      ? null
      : plan.lines.where((l) => l.key == lineKey).firstOrNull;
  final fromLine = MoveTheme.fromLine(line?.subtitle);
  if (fromLine != null) {
    return (fromLine, line!.subtitle!.startsWith('مكتبية'));
  }
  final now = ref.read(nowMinuteProvider);
  final atWork = plan.items.any(
    (i) => i.kind == ItemKind.work && now >= i.start && now < i.end,
  );
  // مواضيع ما انعملت اليوم أول.
  final used = {
    for (final l in plan.lines)
      if (l.kind == LineKind.stand && l.done) MoveTheme.fromLine(l.subtitle),
  };
  final pool = [
    for (final t in MoveTheme.values)
      if (!atWork || t.desk) t,
  ];
  final fresh = [
    for (final t in pool)
      if (!used.contains(t)) t,
  ];
  final from = fresh.isEmpty ? pool : fresh;
  return (from[(seed + date.day) % from.length], atWork);
}

/// «تمرين حركة قصير»: نافذة تفاعلية مثل التنفّس، أربع حركات بعدّاد.
/// عند الانتهاء يُسجّل السطر وتنحسب وقفة.
Future<void> showMoveDialog(
  BuildContext context,
  WidgetRef ref,
  Day date, {
  String? lineKey,
  int seed = 0,
}) => showGeneralDialog<void>(
  context: context,
  useRootNavigator: true,
  barrierDismissible: true,
  barrierLabel: 'إغلاق',
  barrierColor: Colors.black.withValues(alpha: .55),
  transitionDuration: const Duration(milliseconds: 260),
  transitionBuilder: (ctx, a, _, child) => FadeTransition(
    opacity: a,
    child: ScaleTransition(
      scale: Tween(
        begin: .92,
        end: 1.0,
      ).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
      child: child,
    ),
  ),
  pageBuilder: (ctx, _, _) =>
      _MoveDialog(date: date, lineKey: lineKey, seed: seed),
);

class _MoveDialog extends ConsumerStatefulWidget {
  const _MoveDialog({required this.date, this.lineKey, this.seed = 0});
  final Day date;
  final String? lineKey;
  final int seed;
  @override
  ConsumerState<_MoveDialog> createState() => _MoveDialogState();
}

enum _Phase { ready, running, done }

class _MoveDialogState extends ConsumerState<_MoveDialog>
    with SingleTickerProviderStateMixin {
  static const _seconds = 30;

  late final (MoveTheme, bool) _theme = _themeFor(
    ref,
    widget.date,
    widget.lineKey,
    widget.seed,
  );
  late final List<_Move> _set = _library[_theme.$1]!;
  late final AnimationController _bob = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  _Phase _phase = _Phase.ready;
  int _index = 0;
  int _left = _seconds;
  Timer? _timer;

  void _start() {
    HapticFeedback.mediumImpact();
    setState(() {
      _phase = _Phase.running;
      _index = 0;
      _left = _seconds;
    });
    _bob.repeat(reverse: true);
    _tick();
  }

  void _tick() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_left > 1) {
        setState(() => _left--);
      } else {
        _next();
      }
    });
  }

  void _next() {
    if (_index >= _set.length - 1) {
      _finish();
      return;
    }
    HapticFeedback.lightImpact();
    setState(() {
      _index++;
      _left = _seconds;
    });
    _tick();
  }

  Future<void> _finish() async {
    _timer?.cancel();
    _bob.stop();
    unawaited(HapticFeedback.heavyImpact());
    setState(() => _phase = _Phase.done);
    final ctrl = ref.read(appDataProvider.notifier);
    await ctrl.countLight(widget.date, 'stand', 1);
    final key = widget.lineKey;
    if (key != null) await ctrl.toggleLine(widget.date, key, true);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _bob.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final still = MediaQuery.of(context).disableAnimations;
    final m = _set[_index];
    final title = switch (_phase) {
      _Phase.ready =>
        _theme.$2
            ? 'دقيقتين على مكتبك: ${_theme.$1.label}'
            : 'دقيقتين حركة: ${_theme.$1.label}',
      _Phase.running => m.title,
      _Phase.done => 'أحسنت، جسمك يشكرك',
    };
    final sub = switch (_phase) {
      _Phase.ready =>
        '${nums(_set.length)} حركات خفيفة، كل وحدة ${nums('$_seconds')} ثانية.',
      _Phase.running => m.hint,
      _Phase.done => 'سجّلنا الحركة لليوم.',
    };
    final progress = _phase == _Phase.running
        ? (_seconds - _left) / _seconds
        : (_phase == _Phase.done ? 1.0 : 0.0);
    final pose = switch (_phase) {
      _Phase.ready => _set.first.pose,
      _Phase.running => m.pose,
      _Phase.done => _Pose.cheer,
    };
    if (!still && !_bob.isAnimating) _bob.repeat(reverse: true);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Material(
          color: c.card,
          borderRadius: BorderRadius.circular(28),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: 340,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: c.coralSoft,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.directions_walk,
                          size: 18,
                          color: c.coral,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        _theme.$2 ? 'حركة مكتبية' : 'تمرين حركة',
                        style: T.cardTitle.copyWith(color: c.ink),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'إغلاق',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(Icons.close, color: c.muted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: _Steps(
                      count: _set.length,
                      at: switch (_phase) {
                        _Phase.ready => -1,
                        _Phase.running => _index,
                        _Phase.done => _set.length,
                      },
                      progress: progress,
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: 210,
                    height: 210,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Container(
                          decoration: BoxDecoration(
                            color: c.sunk,
                            shape: BoxShape.circle,
                          ),
                        ),
                        SizedBox.expand(
                          child: CircularProgressIndicator(
                            value: progress,
                            strokeWidth: 6,
                            strokeCap: StrokeCap.round,
                            color: _phase == _Phase.done ? c.good : c.coral,
                            backgroundColor: c.line,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(30),
                          child: AnimatedBuilder(
                            animation: _bob,
                            builder: (_, _) => CustomPaint(
                              size: Size.infinite,
                              painter: _MoverPainter(
                                pose: pose,
                                t: still || _phase == _Phase.ready
                                    ? (still ? .6 : .3 + .25 * _bob.value)
                                    : Curves.easeInOut.transform(_bob.value),
                                body: c.accent,
                                head: c.coral,
                                prop: c.lineStrong,
                              ),
                            ),
                          ),
                        ),
                        if (_phase == _Phase.done)
                          Positioned(
                            top: 18,
                            right: 18,
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: c.good,
                                shape: BoxShape.circle,
                                border: Border.all(color: c.card, width: 3),
                              ),
                              child: Icon(Icons.check, size: 18, color: c.card),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 34,
                    child: _phase == _Phase.running
                        ? Text(
                            nums('$_left'),
                            style: T.brand.copyWith(
                              color: c.coral,
                              fontSize: 28,
                              height: 1.1,
                            ),
                          )
                        : null,
                  ),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    child: Text(
                      title,
                      key: ValueKey(title),
                      textAlign: TextAlign.center,
                      style: T.section.copyWith(color: c.ink, fontSize: 20),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    sub,
                    textAlign: TextAlign.center,
                    style: T.meta.copyWith(color: c.muted),
                  ),
                  if (_phase == _Phase.running) ...[
                    const SizedBox(height: 2),
                    Text(
                      '${nums(_index + 1)} من ${nums(_set.length)}',
                      style: T.micro.copyWith(color: c.muted),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Row(
                      children: [
                        if (_phase == _Phase.running) ...[
                          Expanded(
                            child: SizedBox(
                              height: 48,
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: c.ink,
                                  side: BorderSide(color: c.line),
                                  shape: const StadiumBorder(),
                                ),
                                onPressed: _next,
                                child: const Text('التالي'),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: SizedBox(
                            height: 48,
                            child: FilledButton(
                              style: FilledButton.styleFrom(
                                shape: const StadiumBorder(),
                                textStyle: T.label.copyWith(fontSize: 15),
                              ),
                              onPressed: switch (_phase) {
                                _Phase.ready => _start,
                                _Phase.running => _finish,
                                _Phase.done => () => Navigator.of(
                                  context,
                                ).pop(),
                              },
                              child: Text(switch (_phase) {
                                _Phase.ready => 'ابدأ',
                                _Phase.running => 'أنهِ الآن',
                                _Phase.done => 'تمّ',
                              }),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// شريط الخطوات المدرّج: كل حركة قطعة، والجارية تمتلي مع العدّاد.
class _Steps extends StatelessWidget {
  const _Steps({required this.count, required this.at, required this.progress});
  final int count;

  /// -1 قبل البداية، count بعد النهاية.
  final int at;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Row(
      children: [
        for (var k = 0; k < count; k++) ...[
          if (k > 0) const SizedBox(width: 6),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                minHeight: 6,
                value: k < at ? 1 : (k == at ? progress : 0),
                color: at >= count ? c.good : c.coral,
                backgroundColor: c.line,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// الشخصية: رسمة بخط واحد بلون التطبيق (جسم بنفسجي ورأس مرجاني)،
/// تتحرك بين طرفي الحركة مع [t] من 0 إلى 1.
class _MoverPainter extends CustomPainter {
  _MoverPainter({
    required this.pose,
    required this.t,
    required this.body,
    required this.head,
    required this.prop,
  });
  final _Pose pose;
  final double t;
  final Color body, head, prop;

  @override
  void paint(Canvas canvas, Size size) {
    // مصممة على 100×100.
    final s = math.min(size.width, size.height) / 100;
    canvas.translate((size.width - 100 * s) / 2, (size.height - 100 * s) / 2);
    canvas.scale(s);
    final line = Paint()
      ..color = body
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final thin = Paint()
      ..color = prop
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final fill = Paint()..color = head;

    Offset at(Offset o, double deg, double len) {
      final r = deg * math.pi / 180;
      return o + Offset(math.sin(r) * len, -math.cos(r) * len);
    }

    void limb(Offset a, Offset b, Offset c) {
      canvas.drawPath(
        Path()
          ..moveTo(a.dx, a.dy)
          ..lineTo(b.dx, b.dy)
          ..lineTo(c.dx, c.dy),
        line,
      );
    }

    // الأرضية.
    canvas.drawLine(const Offset(22, 95), const Offset(78, 95), thin);

    var hip = const Offset(50, 60);
    var lean = 0.0; // ميلان الجذع بالدرجات (موجب = للأمام يمين).
    var headTilt = 0.0;
    // زوايا الذراعين: 180 = تحت، 0 = فوق. (عضد، ساعد) لكل ذراع.
    var armL = (200.0, 190.0), armR = (160.0, 170.0);
    // الرجلين: (فخذ، ساق) بالزوايا نفسها.
    var legL = (188.0, 180.0), legR = (172.0, 180.0);
    var shoulderLift = 0.0;
    var span = 7.0; // نص عرض الكتفين (يصغر مع لف الجذع).
    var headLen = 12.0; // المسافة بين الرقبة والرأس (تقصر مع دخلة الذقن).
    Offset? lookAt; // نقطة بعيدة يطالعها (راحة العيون).
    var handDots = false; // دوائر صغيرة عند اليدين (الرسغ).
    var openHands = 0.0; // أصابع مفرودة (0..1).

    void chair() => canvas.drawPath(
      Path()
        ..moveTo(26, 95)
        ..lineTo(26, 70)
        ..lineTo(42, 70)
        ..lineTo(42, 95)
        ..moveTo(26, 70)
        ..lineTo(24, 48),
      thin,
    );

    switch (pose) {
      case _Pose.reach:
        final up = t;
        armL = (200 + 140 * up, 190 + 155 * up);
        armR = (160 - 140 * up, 170 - 155 * up);
        hip = Offset(50, 60 - 3 * up);
      case _Pose.shoulders:
        shoulderLift = -4 * math.sin(t * math.pi);
        armL = (195 + 10 * math.cos(t * math.pi), 185.0);
        armR = (165 - 10 * math.cos(t * math.pi), 175.0);
        // أقواس الحركة حول الكتفين.
        for (final x in [38.0, 62.0]) {
          canvas.drawArc(
            Rect.fromCircle(center: Offset(x, 34), radius: 7),
            math.pi * 1.1,
            math.pi * .8,
            false,
            thin,
          );
        }
      case _Pose.neck:
        headTilt = -28 + 56 * t;
        armL = (195.0, 185.0);
        armR = (165.0, 175.0);
      case _Pose.march:
        final a = t, b = 1 - t;
        legL = (185 - 85 * a, 180.0);
        legR = (175 - 75 * b, 180.0);
        armL = (200 - 30 * b, 190 - 40 * b);
        armR = (160 + 30 * a, 170 + 40 * a);
      case _Pose.sit:
        // كرسي خلفه، ينزل ويطلع.
        chair();
        final d = t;
        hip = Offset(50 - 8 * d, 60 + 8 * d);
        lean = 25 * d;
        legL = (180 - 60 * d, 180.0);
        legR = (180 - 55 * d, 180.0);
        armL = (190 - 100 * d, 185 - 95 * d);
        armR = (170 - 80 * d, 175 - 85 * d);
      case _Pose.bend:
        // طاولة قدامه، يمد ظهره ويداه عليها.
        canvas.drawPath(
          Path()
            ..moveTo(68, 62)
            ..lineTo(90, 62)
            ..moveTo(86, 62)
            ..lineTo(86, 95),
          thin,
        );
        lean = 20 + 50 * t;
        hip = const Offset(40, 60);
        legL = (185.0, 180.0);
        legR = (175.0, 180.0);
        armL = (95 + 10 * (1 - t), 100 + 15 * (1 - t));
        armR = armL;
      case _Pose.nod:
        headLen = 12 - 3 * t;
        armL = (195.0, 185.0);
        armR = (165.0, 175.0);
      case _Pose.wrists:
        armL = (250.0, 250 + 40 * math.sin(t * math.pi * 2));
        armR = (110.0, 110 - 40 * math.sin(t * math.pi * 2));
        handDots = true;
      case _Pose.fingers:
        armL = (255.0, 265.0);
        armR = (105.0, 95.0);
        openHands = t;
      case _Pose.palms:
        // كفّين مضمومة قدام الصدر، تنزل شوي وتطلع.
        armL = (215.0 + 10 * t, 70 + 25 * t);
        armR = (145.0 - 10 * t, 290 - 25 * t);
      case _Pose.twist:
        chair();
        hip = const Offset(46, 68);
        legL = (110.0, 180.0);
        legR = (105.0, 180.0);
        span = 7 * (1 - .6 * math.sin(t * math.pi));
        headTilt = -10 + 20 * t;
        armL = (215.0, 120.0);
        armR = (145.0, 240.0);
      case _Pose.side:
        lean = -24 + 48 * t;
        armL = t < .5 ? (20.0, 10.0) : (195.0, 185.0);
        armR = t < .5 ? (165.0, 175.0) : (-20.0, -10.0);
      case _Pose.heels:
        hip = Offset(50, 60 - 5 * t);
        legL = (184.0, 180.0);
        legR = (176.0, 180.0);
        armL = (195.0, 185.0);
        armR = (165.0, 175.0);
        // الكعبين فوق الأرض.
        canvas.drawLine(Offset(44, 95 - 5 * t), const Offset(44, 95), thin);
        canvas.drawLine(Offset(56, 95 - 5 * t), const Offset(56, 95), thin);
      case _Pose.seatedLeg:
        chair();
        hip = const Offset(46, 68);
        legL = (110.0, 180.0);
        legR = (100.0, 180 - 80 * t);
        armL = (200.0, 190.0);
        armR = (160.0, 170.0);
      case _Pose.eyes:
        chair();
        hip = const Offset(46, 68);
        legL = (110.0, 180.0);
        legR = (105.0, 180.0);
        armL = (200.0, 120.0);
        armR = (160.0, 120.0);
        lookAt = Offset(88, 18 + 6 * math.sin(t * math.pi));
      case _Pose.cheer:
        final w = 8 * math.sin(t * math.pi);
        armL = (-35 - w, -25 - w);
        armR = (35 + w, 25 + w);
        hip = Offset(50, 58 - 3 * t);
        legL = (195.0, 185.0);
        legR = (165.0, 175.0);
    }

    final neck = at(hip, lean, 26);
    final shoulder = neck + Offset(0, 4 + shoulderLift);
    // الجذع.
    canvas.drawLine(hip, neck, line);
    // عرض الكتفين والوركين، عمودي على الجذع.
    final r = lean * math.pi / 180;
    final side = Offset(math.cos(r), math.sin(r));
    // الرجلين.
    for (final (l, k) in [(legL, -1.0), (legR, 1.0)]) {
      final h0 = hip + side * (3 * k);
      final knee = at(h0, l.$1, 17);
      limb(h0, knee, at(knee, l.$2, 17));
    }
    // الكتفين والذراعين.
    canvas.drawLine(shoulder - side * span, shoulder + side * span, line);
    for (final (a, k) in [(armL, -1.0), (armR, 1.0)]) {
      final sh = shoulder + side * (span * k);
      final elbow = at(sh, a.$1 + lean, 13);
      final hand = at(elbow, a.$2 + lean, 12);
      limb(sh, elbow, hand);
      if (handDots) canvas.drawCircle(hand, 4, thin);
      if (openHands > 0) {
        for (final f in [-30.0, 0.0, 30.0]) {
          canvas.drawLine(
            hand,
            at(hand, a.$2 + lean + f, 3 + 4 * openHands),
            thin,
          );
        }
      }
    }
    // الرأس.
    final h = at(neck, lean + headTilt, headLen);
    canvas.drawCircle(h, 9, fill);
    if (lookAt case final p?) {
      // خط نظر منقّط لشي بعيد.
      final dir = p - h;
      for (var k = 1; k < 7; k++) {
        canvas.drawCircle(h + dir * (k / 7), 1.4, thin);
      }
      canvas.drawCircle(p, 4, thin);
    }
  }

  @override
  bool shouldRepaint(_MoverPainter o) =>
      o.t != t || o.pose != pose || o.body != body || o.head != head;
}
