import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../state/providers.dart';
import 'item_sheet.dart';
import 'parent_frame.dart' show isContainer;

/// «رتّب يومي»: قائمة بالترتيب بدل شبكة الساعات. كل بند سطر واحد بوقته،
/// الثابت عليه قفل، والفراغ خانة «فاضي» تسحب لها البند المرن.
/// تفلته على خانة فاضية ياخذ أول وقتها، وعلى بند ياخذ الوقت بعده
/// (ونفحص التعارض ونسأل عن الزحزحة مثل «انقل»).
class HourGrid extends ConsumerStatefulWidget {
  const HourGrid({super.key, required this.date, required this.plan});
  final Day date;
  final DayPlan plan;
  @override
  ConsumerState<HourGrid> createState() => _HourGridState();
}

/// سطر في القائمة: بند، أو فراغ، أو خط «الحين».
sealed class _Row {
  const _Row(this.at);
  final int at;
}

class _ItemRow extends _Row {
  _ItemRow(this.item) : super(item.start);
  final PlanItem item;
}

class _GapRow extends _Row {
  const _GapRow(super.at, this.end);
  final int end;
  int get mins => end - at;
}

class _NowRow extends _Row {
  const _NowRow(super.at);
}

class _HourGridState extends ConsumerState<HourGrid> {
  final _nowKey = GlobalKey();
  String? _dragging;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _nowKey.currentContext;
      if (ctx != null && mounted) {
        Scrollable.ensureVisible(
          ctx,
          alignment: .3,
          duration: const Duration(milliseconds: 300),
        );
      }
    });
  }

  List<_Row> _rows(int? now) {
    final plan = widget.plan;
    final items =
        plan.items
            .where((i) => !isContainer(i) || i.kind == ItemKind.work)
            .toList()
          ..sort((a, b) {
            final c = a.start.compareTo(b.start);
            return c != 0 ? c : b.duration.compareTo(a.duration);
          });
    final from = [
      plan.wake,
      if (items.isNotEmpty) items.first.start,
    ].reduce((a, b) => a < b ? a : b).clamp(0, minutesPerDay);
    final to = plan.bedtime.clamp(from + 60, minutesPerDay);
    final out = <_Row>[];
    var cursor = from;
    for (final i in items) {
      // الفراغ قبل البند (10 د وأكثر)، داخل وقت الصحيان.
      if (i.start - cursor >= 10 && cursor < to) {
        out.add(_GapRow(cursor, i.start.clamp(cursor, to)));
      }
      out.add(_ItemRow(i));
      // الدوام والإطارات تحتوي بنود: ما نقدّم المؤشر لنهايتها إلا للدوام.
      if (i.end > cursor) cursor = i.end;
    }
    if (to - cursor >= 10) out.add(_GapRow(cursor, to));
    if (now != null) {
      final k = out.indexWhere((r) => r.at > now);
      out.insert(k == -1 ? out.length : k, _NowRow(now));
    }
    return out;
  }

  Future<void> _drop(PlanItem i, int target) async {
    setState(() => _dragging = null);
    if (target == i.start) return;
    unawaited(HapticFeedback.mediumImpact());
    await moveItemTo(context, ref, i, widget.date, target);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final now = ref.watch(nowMinuteProvider);
    final canDrag = !widget.date.isBefore(today);
    final rows = _rows(widget.date == today ? now : null);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              canDrag
                  ? 'اسحب أي بند مرن من مقبضه لخانة فاضية، أو فوق بند ياخذ الوقت بعده. الثابت عليه قفل.'
                  : 'يوم مضى: للعرض فقط.',
              style: T.meta.copyWith(color: c.muted),
            ),
          ),
          for (final r in rows)
            switch (r) {
              _ItemRow(:final item) => _item(context, item, canDrag),
              _GapRow() => _gap(context, r, canDrag),
              _NowRow() => _now(context, r.at),
            },
        ],
      ),
    );
  }

  Widget _now(BuildContext context, int at) {
    final c = context.c;
    return Padding(
      key: _nowKey,
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text(
            'الحين ${fmtTime(at)}',
            style: T.micro.copyWith(
              color: c.accent,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(child: Container(height: 2, color: c.accent)),
        ],
      ),
    );
  }

  Widget _gap(BuildContext context, _GapRow g, bool canDrag) {
    final c = context.c;
    return DragTarget<PlanItem>(
      onWillAcceptWithDetails: (d) => canDrag,
      onAcceptWithDetails: (d) => _drop(d.data, g.at),
      builder: (context, cand, _) {
        final hot = cand.isNotEmpty;
        final fits = hot && cand.first!.duration <= g.mins;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          margin: const EdgeInsets.symmetric(vertical: 3),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: hot ? c.accentSoft : null,
            borderRadius: BorderRadius.circular(R.sm),
            border: Border.all(
              color: hot ? c.accent : c.line,
              width: hot ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                hot ? Icons.south : Icons.add,
                size: 16,
                color: hot ? c.accent : c.muted,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  hot
                      ? '${cand.first!.title} يبدأ ${fmtTime(g.at)}'
                            '${fits ? '' : ' · ونزحزح اللي بعده'}'
                      : 'فاضي ${fmtRange(g.at, g.end % minutesPerDay)} · ${fmtDurShort(g.mins)}',
                  style: T.meta.copyWith(
                    color: hot ? c.accent : c.muted,
                    fontWeight: hot ? FontWeight.w600 : null,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _item(BuildContext context, PlanItem i, bool canDrag) {
    final c = context.c;
    final done = i.isDoneLike;
    final movable = canDrag && isMovable(i) && !done && !isContainer(i);
    final locked = !movable && !done;
    final dragging = _dragging == i.key;
    Widget row({bool feedback = false}) => Material(
      color: feedback
          ? c.card
          : done
          ? c.sunk
          : locked
          ? c.bg
          : c.card,
      elevation: feedback ? 6 : 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(R.sm),
        side: BorderSide(color: feedback ? c.accent : c.line),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(10, 8, 4, 8),
        child: Row(
          children: [
            SizedBox(
              width: 58,
              child: Text(
                fmtTime(i.start),
                style: T.micro.copyWith(
                  color: c.ink2,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Icon(iconFor(i.icon), size: 16, color: done ? c.muted : c.ink2),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${i.title} · ${fmtDurShort(i.duration)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: T.meta.copyWith(
                  color: done ? c.muted : c.ink,
                  fontWeight: FontWeight.w500,
                  decoration: done ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
            if (movable)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Icon(Icons.drag_indicator, size: 20, color: c.accent),
              )
            else if (locked)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Icon(Icons.lock_outline, size: 14, color: c.muted),
              ),
          ],
        ),
      ),
    );

    Widget body = InkWell(
      borderRadius: BorderRadius.circular(R.sm),
      onTap: () => showItemSheet(context, ref, i, widget.date),
      child: Opacity(opacity: dragging ? .35 : 1, child: row()),
    );
    if (movable) {
      body = LongPressDraggable<PlanItem>(
        data: i,
        delay: const Duration(milliseconds: 250),
        axis: Axis.vertical,
        onDragStarted: () {
          HapticFeedback.selectionClick();
          setState(() => _dragging = i.key);
        },
        onDragEnd: (_) => setState(() => _dragging = null),
        feedback: SizedBox(
          width: MediaQuery.sizeOf(context).width - 32,
          child: row(feedback: true),
        ),
        child: body,
      );
    }
    // تفلت فوق بند: ياخذ الوقت بعده.
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: DragTarget<PlanItem>(
        onWillAcceptWithDetails: (d) => canDrag && d.data.key != i.key,
        onAcceptWithDetails: (d) => _drop(d.data, i.end),
        builder: (context, cand, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            body,
            if (cand.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '${cand.first!.title} بعده · ${fmtTime(i.end)}',
                  style: T.micro.copyWith(
                    color: c.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
