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
    return Semantics(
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
                opacity: Tween(
                  begin: 1.0,
                  end: .25,
                ).animate(CurvedAnimation(parent: _a, curve: Curves.easeInOut)),
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
                ),
              ),
              const SizedBox(width: 5),
            ],
            Text(text, maxLines: 1, style: T.micro.copyWith(color: fg)),
          ],
        ),
      ),
    );
  }
}
