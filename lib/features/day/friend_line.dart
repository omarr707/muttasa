import 'package:flutter/material.dart';
import 'now_tag.dart' show HereGlow;
import 'package:schedule_core/schedule_core.dart';

import 'sudden.dart' show isInstantSudden;
import '../../core/art/logo.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'free_time_sheet.dart' show freeLabel;

/// وش يعرض الإطار الثابت: الحين (عنصر أو فاضي أو نوم) والتالي.
class NowNext {
  const NowNext({
    required this.title,
    this.sub,
    this.now,
    this.next,
    this.progress,
    this.free,
    this.ended,
  });
  final String title;
  final String? sub;

  /// العنصر الحالي (أو الإطار مثل الدوام) لو فيه.
  final PlanItem? now;
  final PlanItem? next;

  /// كم مضى من الحالي (0..1).
  final double? progress;

  /// دقائق فاضية لين التالي.
  final int? free;

  /// شي كبير خلص قبل شوي (الدوام مثلًا).
  final PlanItem? ended;
}

bool _container(PlanItem i) =>
    i.kind == ItemKind.work || i.asFrame || i.end - i.start >= 120;

NowNext nowNextOf(DayPlan plan, int now) {
  final live = plan.items
      .where((i) => i.start <= now && now < i.end && !i.isDoneLike)
      .where((i) => !isInstantSudden(i))
      .toList();
  final cur = live.where((i) => !_container(i)).firstOrNull ?? live.firstOrNull;
  final next = plan.items
      .where((i) => i.start > now && !i.isDoneLike && i != cur)
      .where((i) => !isInstantSudden(i))
      .firstOrNull;
  double prog(PlanItem i) =>
      ((now - i.start) / (i.end - i.start).clamp(1, 1 << 20)).clamp(0, 1);
  final justEnded = plan.items
      .where(_container)
      .where((i) => i.end <= now && now - i.end <= 45)
      .lastOrNull;
  if (cur == null && justEnded != null) {
    return NowNext(
      title: 'خلص ${justEnded.title}',
      sub: 'الله يعطيك العافية',
      next: next,
      ended: justEnded,
    );
  }
  final asleep =
      cur == null &&
      plan.busy.any(
        (b) =>
            b.kind == BusyKind.sleep && b.span.start <= now && now < b.span.end,
      );
  if (asleep) {
    return NowNext(title: 'وقت النوم', sub: 'تصبح على خير', next: next);
  }
  if (cur != null) {
    return NowNext(
      title: cur.title,
      sub:
          'باقي ${fmtDurCompact(cur.end - now)} · لين ${fmtTime(cur.end % minutesPerDay)}',
      now: cur,
      next: next,
      progress: prog(cur),
    );
  }
  if (next != null) {
    final gap = next.start - now;
    return NowNext(
      title: gap >= 5 ? 'فاضي · ${fmtDurCompact(gap)}' : 'يبدأ الحين',
      sub: gap >= 15 ? 'تبغى اقتراح؟' : null,
      next: next,
      free: gap >= 15 ? gap : null,
    );
  }
  return const NowNext(
    title: 'خلّصت يومك تقريبًا',
    sub: 'باقي صفحة الليل قبل النوم',
  );
}

/// الإطار الثابت أعلى «يومي»: «الحين» و«التالي» جنب بعض.
/// تحت الحين: «تم» و«بعد 15 د» (أو «وش أسوي؟» لو فاضي)، والضغط يفتح العنصر.
class FriendLine extends StatelessWidget {
  const FriendLine({
    super.key,
    required this.plan,
    required this.now,
    required this.waiting,
    this.onReview,
    this.onOpen,
    this.onDone,
    this.onLater,
    this.onFree,
    this.onEnded,
  });
  final DayPlan plan;
  final int now;

  /// عدد اللي خلص وقته بدون رد.
  final int waiting;
  final VoidCallback? onReview;
  final void Function(PlanItem)? onOpen;
  final void Function(PlanItem)? onDone;
  final void Function(PlanItem)? onLater;
  final void Function(int from, int minutes)? onFree;

  /// الضغط على شي خلص (الدوام): يفتح ورقته («طلعت الحين»…).
  final void Function(PlanItem)? onEnded;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final s = nowNextOf(plan, now);
    final cur = s.now;
    final next = s.next;
    final canDone =
        cur != null &&
        cur.track != TrackMode.auto &&
        cur.kind != ItemKind.work &&
        !cur.asFrame &&
        onDone != null;
    final canLater =
        cur != null && !cur.fixed && cur.oneOffId == null && onLater != null;
    final label = T.micro.copyWith(color: c.ink2, fontWeight: FontWeight.w600);
    final buttons = <Widget>[
      if (canDone)
        SmallButton(label: 'تمّ', primary: true, onTap: () => onDone!(cur)),
      if (canLater)
        SmallButton(label: 'بعد ${nums(15)} د', onTap: () => onLater!(cur)),
      if (s.free != null && onFree != null)
        SmallButton(label: 'وش أسوي؟', onTap: () => onFree!(now, s.free!)),
      // الدوام الحين: «إجراء» (طلعت، طلعت بدري، غياب…).
      if (cur != null && cur.kind == ItemKind.work && onOpen != null)
        SmallButton(label: 'إجراء', onTap: () => onOpen!(cur)),
      if (s.ended != null && onEnded != null)
        SmallButton(
          label: s.ended!.kind == ItemKind.work ? 'لسا في الدوام؟' : 'افتح',
          onTap: () => onEnded!(s.ended!),
        ),
      if (waiting > 0 && onReview != null)
        SmallButton(label: 'راجع ${nums(waiting)}', onTap: onReview),
    ];
    final nowPart = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: cur != null && onOpen != null ? () => onOpen!(cur) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('الحين', style: label),
          Text(
            s.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: T.cardTitle.copyWith(fontSize: 15),
          ),
          if (s.progress != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: s.progress,
                  minHeight: 4,
                  color: c.now,
                  backgroundColor: c.line,
                ),
              ),
            ),
          if (s.sub != null)
            Text(s.sub!, style: T.meta.copyWith(color: c.ink2)),
          if (buttons.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: buttons),
          ],
        ],
      ),
    );
    final nextPart = next == null
        ? null
        : GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onOpen == null ? null : () => onOpen!(next),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('التالي', style: label),
                Text(
                  next.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.cardTitle.copyWith(fontSize: 14),
                ),
                Text(
                  next.start - now < 60
                      ? '${fmtTime(next.start % minutesPerDay)} · بعد ${fmtDurCompact(next.start - now)}'
                      : fmtTime(next.start % minutesPerDay),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.meta.copyWith(color: c.ink2),
                ),
                // الدوام الجاي: «إجراء» (داومت، بتأخر، غفوة، غياب أو إجازة).
                if (next.kind == ItemKind.work && onOpen != null) ...[
                  const SizedBox(height: 6),
                  SmallButton(
                    label: 'إجراء',
                    primary: true,
                    onTap: () => onOpen!(next),
                  ),
                ],
              ],
            ),
          );
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: c.accentSoft,
        borderRadius: BorderRadius.circular(R.md),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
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
          Expanded(flex: 6, child: nowPart),
          if (nextPart != null) ...[
            const SizedBox(width: 10),
            Expanded(
              flex: 4,
              child: Container(
                padding: const EdgeInsetsDirectional.only(start: 10),
                decoration: BoxDecoration(
                  border: BorderDirectional(start: BorderSide(color: c.line)),
                ),
                child: nextPart,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// «أنت هنا»: خط مرجاني بنقطة بين البطاقات الرئيسية، عليه الساعة.
class HereLine extends StatelessWidget {
  const HereLine({
    super.key,
    required this.now,
    this.free,
    this.onFree,
    this.note,
  });
  final int now;

  /// بدل «فاضي»: مثل «وقت نومك» داخل النوم المخطط.
  final String? note;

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
              child: HereGlow(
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
          ),
          Expanded(child: Container(height: 2, color: c.now)),
          GestureDetector(
            onTap: free != null && free! >= 5 ? onFree : null,
            child: HereGlow(
              rings: false,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: c.now,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  note != null
                      ? 'أنت هنا ${fmtTime(now)} · $note'
                      : free != null && free! >= 5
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
          ),
        ],
      ),
    );
  }
}
