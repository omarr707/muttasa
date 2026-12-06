import 'package:flutter/material.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/art/logo.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'free_time_sheet.dart' show freeLabel;

/// سطر الرفيق أعلى «يومي»: جملة وحدة عن وين أنت والجاي،
/// وزر «راجع» إذا فيه أشياء تنتظر ردك. يحل محل بنر الحين وبنر «فاتتك».
class FriendLine extends StatelessWidget {
  const FriendLine({
    super.key,
    required this.plan,
    required this.now,
    required this.waiting,
    this.onReview,
  });
  final DayPlan plan;
  final int now;

  /// عدد اللي خلص وقته بدون رد.
  final int waiting;
  final VoidCallback? onReview;

  static bool _container(PlanItem i) =>
      i.kind == ItemKind.work || i.asFrame || i.end - i.start >= 120;

  (String, String?) _say() {
    final live = plan.items
        .where((i) => i.start <= now && now < i.end && !i.isDoneLike)
        .toList();
    final cur =
        live.where((i) => !_container(i)).firstOrNull ?? live.firstOrNull;
    final frame = live.where(_container).firstOrNull;
    final next = plan.items
        .where((i) => i.start > now && !i.isDoneLike)
        .where((i) => frame == null || i.start >= frame.end || i != frame)
        .firstOrNull;
    final nextText = next == null
        ? null
        : '${next.title} ${fmtTime(next.start % minutesPerDay)}';
    // خلص شي كبير قبل شوي (الدوام مثلًا): كلمة طيبة.
    final justEnded = plan.items
        .where(_container)
        .where((i) => i.end <= now && now - i.end <= 20)
        .firstOrNull;
    if (cur == null && justEnded != null) {
      return (
        'خلص ${justEnded.title}، الله يعطيك العافية',
        nextText == null ? null : 'الجاي: $nextText',
      );
    }
    final asleep =
        cur == null &&
        plan.busy.any(
          (b) =>
              b.kind == BusyKind.sleep &&
              b.span.start <= now &&
              now < b.span.end,
        );
    if (asleep) return ('وقت النوم الحين', 'تصبح على خير');
    if (frame != null && (cur == null || cur == frame)) {
      return (
        'باقي على ${frame.title} ${fmtDurShort(frame.end - now)}',
        next == null || next.start >= frame.end
            ? (nextText == null ? null : 'بعده $nextText')
            : 'داخله: $nextText',
      );
    }
    if (cur != null) {
      return (
        'الحين ${cur.title} · باقي ${fmtDurShort(cur.end - now)}',
        nextText == null ? null : 'بعده $nextText',
      );
    }
    if (next != null) {
      final gap = next.start - now;
      return (
        gap >= 30
            ? 'وقتك فاضي ${fmtDurShort(gap)}'
            : 'بعد ${fmtDurShort(gap)}: ${next.title}',
        gap >= 30 ? 'الجاي: $nextText' : null,
      );
    }
    return ('خلّصت يومك تقريبًا', 'باقي صفحة الليل قبل النوم');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final (title, sub) = _say();
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: c.accentSoft,
        borderRadius: BorderRadius.circular(R.md),
      ),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: c.accent,
              borderRadius: BorderRadius.circular(8),
            ),
            alignment: Alignment.center,
            child: LogoMark(size: 16, color: c.onAccent, center: c.now),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: T.cardTitle.copyWith(fontSize: 14)),
                if (sub != null)
                  Text(sub, style: T.meta.copyWith(color: c.ink2)),
              ],
            ),
          ),
          if (waiting > 0 && onReview != null) ...[
            const SizedBox(width: 8),
            SmallButton(label: 'راجع ${nums(waiting)}', onTap: onReview),
          ],
        ],
      ),
    );
  }
}

/// «أنت هنا»: خط مرجاني بنقطة بين البطاقات الرئيسية، عليه الساعة.
class HereLine extends StatelessWidget {
  const HereLine({super.key, required this.now, this.free, this.onFree});
  final int now;

  /// يفتح «وقت متاح» (أو «شي سريع» للقصير).
  final VoidCallback? onFree;

  /// دقائق فاضية لين العنصر الجاي.
  final int? free;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 18,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Container(
                width: 11,
                height: 11,
                decoration: BoxDecoration(
                  color: c.now,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: c.now.withValues(alpha: .3),
                      spreadRadius: 3,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(child: Container(height: 2, color: c.now)),
          GestureDetector(
            onTap: free != null && free! >= 5 ? onFree : null,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: c.now,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                free != null && free! >= 5
                    ? (onFree != null
                          ? 'أنت هنا ${fmtTime(now)} · ${freeLabel(free!)}'
                          : 'أنت هنا ${fmtTime(now)} · فاضي ${fmtDuration(free!)}')
                    : 'أنت هنا ${fmtTime(now)}',
                style: T.micro.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
