import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import 'parent_frame.dart';
import '../../core/app_sheet.dart';

int _ceil5(int m) => ((m + 4) ~/ 5) * 5;

/// نافذة الترتيب: بين عنصرين ثابتين (صلاتين مثلًا) حول [around]،
/// أو حول الآن إذا ما فيه عنصر محدد.
class _Window {
  const _Window(this.lo, this.hi, this.before, this.after, this.items);
  final int lo;
  final int hi;
  final PlanItem? before;
  final PlanItem? after;
  final List<PlanItem> items;
}

_Window _windowFor(DayPlan plan, int anchor, int dayStart, int dayEnd) {
  bool fixed(PlanItem i) =>
      !isContainer(i) && (!isMovable(i) || i.isDoneLike) && !i.optional;
  final walls = plan.items.where(fixed).toList()
    ..sort((a, b) => a.start.compareTo(b.start));
  PlanItem? before, after;
  var lo = dayStart, hi = dayEnd;
  for (final w in walls) {
    if (w.end <= anchor || (w.start <= anchor && w.end > anchor)) {
      if (w.end >= lo) {
        lo = w.end;
        before = w;
      }
    }
  }
  for (final w in walls) {
    if (w.start >= lo && w.start > anchor) {
      hi = w.start;
      after = w;
      break;
    }
  }
  final items =
      plan.items
          .where((i) => isMovable(i) && !i.isDoneLike && !isContainer(i))
          .where((i) => i.start < hi && i.end > lo)
          .toList()
        ..sort((a, b) => a.start.compareTo(b.start));
  return _Window(lo, hi, before, after, items);
}

/// «رتّبها أنت، ونوزّع الأوقات بضغطة».
Future<void> showReorderSheet(
  BuildContext context,
  WidgetRef ref,
  Day date, {
  PlanItem? around,
}) async {
  final plan = ref.read(dayPlanProvider(date));
  final today = ref.read(todayProvider);
  final profile = ref.read(appDataProvider).profile;
  final engine = ref.read(engineProvider);
  final now = ref.read(nowMinuteProvider);
  final dayStart = date == today ? _ceil5(now) : (profile?.wake ?? 6 * 60);
  final dayEnd = engine.bedtimeOn(date).clamp(dayStart + 60, minutesPerDay);
  var anchor = around?.start ?? dayStart;
  var w = _windowFor(plan, anchor, dayStart, dayEnd);
  // بدون عنصر محدد: أول فترة بين ثابتين فيها عنصرين مرنين أو أكثر.
  while (around == null && w.items.length < 2 && w.after != null) {
    anchor = w.after!.end;
    w = _windowFor(plan, anchor, dayStart, dayEnd);
  }
  if (w.items.length < 2) {
    toast(context, 'ما فيه عناصر مرنة كفاية ترتّبها هنا');
    return;
  }
  final isha = plan.items.where((i) => i.key == 'prayer:isha').firstOrNull;
  await showAppSheet<void>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (_) => _ReorderSheet(
      date: date,
      window: w,
      afterIsha: isha?.end,
      dayEnd: dayEnd,
    ),
  );
}

class _ReorderSheet extends ConsumerStatefulWidget {
  const _ReorderSheet({
    required this.date,
    required this.window,
    required this.afterIsha,
    required this.dayEnd,
  });
  final Day date;
  final _Window window;
  final int? afterIsha;
  final int dayEnd;
  @override
  ConsumerState<_ReorderSheet> createState() => _ReorderSheetState();
}

class _ReorderSheetState extends ConsumerState<_ReorderSheet> {
  late final List<PlanItem> _order = [...widget.window.items];
  late final Map<String, int> _manual = {
    for (final i in widget.window.items) i.key: i.start,
  };
  bool _auto = true;
  int _gap = 5;

  /// التوزيع بالترتيب: بداية كل عنصر، و«ما كفاه الوقت» للباقي.
  (Map<String, int>, Set<String>) _distribute() {
    final w = widget.window;
    var t = _ceil5(w.lo + (w.before != null ? _gap : 0));
    final limit = w.hi - (w.after != null ? _gap : 0);
    final out = <String, int>{};
    final over = <String>{};
    // اللي ما كفاه الوقت: بعد العشاء إن أمكن، وإلا يبقى مكانه.
    var late = widget.afterIsha == null || widget.afterIsha! < w.hi
        ? null
        : _ceil5(widget.afterIsha! + _gap);
    for (final i in _order) {
      final d = i.duration;
      if (over.isEmpty && t + d <= limit) {
        out[i.key] = t;
        t = _ceil5(t + d + _gap);
      } else {
        over.add(i.key);
        if (late != null && late + d <= widget.dayEnd) {
          out[i.key] = late;
          late = _ceil5(late + d + _gap);
        } else {
          out[i.key] = i.start;
        }
      }
    }
    return (out, over);
  }

  int _overlaps(Map<String, int> starts) {
    final l = [
      for (final i in _order) (starts[i.key]!, starts[i.key]! + i.duration),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    var n = 0;
    for (var k = 1; k < l.length; k++) {
      if (l[k].$1 < l[k - 1].$2) n++;
    }
    return n;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final w = widget.window;
    final (auto, over) = _distribute();
    final starts = _auto ? auto : _manual;
    final overlaps = _overlaps(starts);
    final avail = w.hi - w.lo;

    Widget wall(PlanItem i, int time) => Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: c.sunk,
        borderRadius: BorderRadius.circular(R.sm),
      ),
      child: Row(
        children: [
          Icon(Icons.lock_outline, size: 16, color: c.muted),
          const SizedBox(width: 6),
          Icon(iconFor(i.icon), size: 16, color: c.ink2),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '${i.title} ثابتة',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: T.label.copyWith(fontSize: 13, color: c.ink2),
            ),
          ),
          Text(fmtTime(time), style: T.meta.copyWith(color: c.muted)),
        ],
      ),
    );

    Widget tile(PlanItem i, int index) {
      final s = starts[i.key]!;
      final late = _auto && over.contains(i.key);
      return Container(
        key: ValueKey(i.key),
        margin: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          color: late ? c.amberSoft : c.card,
          borderRadius: BorderRadius.circular(R.sm),
          border: Border.all(color: late ? c.amber : c.line),
        ),
        child: Row(
          children: [
            if (_auto)
              ReorderableDragStartListener(
                index: index,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 12,
                  ),
                  child: Icon(Icons.drag_indicator, color: c.lineStrong),
                ),
              )
            else
              const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      i.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.cardTitle.copyWith(fontSize: 14),
                    ),
                    Text(
                      late
                          ? (s == i.start
                                ? 'ما كفاه الوقت، انقله لبكرة'
                                : 'ما كفاه الوقت · نقترح ${fmtTime(s)} بعد العشاء')
                          : '${fmtRange(s, s + i.duration)} · ${fmtDurShort(i.duration)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.meta.copyWith(
                        color: late
                            ? c.amber
                            : (s != i.start ? c.accent : c.muted),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (!_auto) ...[
              IconButton(
                tooltip: 'أبكر ربع ساعة',
                visualDensity: VisualDensity.compact,
                onPressed: () =>
                    setState(() => _manual[i.key] = (s - 15).clamp(0, 1439)),
                icon: const Icon(Icons.remove),
              ),
              IconButton(
                tooltip: 'أأخر ربع ساعة',
                visualDensity: VisualDensity.compact,
                onPressed: () =>
                    setState(() => _manual[i.key] = (s + 15).clamp(0, 1439)),
                icon: const Icon(Icons.add),
              ),
            ],
          ],
        ),
      );
    }

    final changed = {
      for (final i in _order)
        if (starts[i.key] != i.start) i.key: starts[i.key]!,
    };

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * .88,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SheetHeader(
                    w.before != null
                        ? 'رتّب بعد ${w.before!.title}'
                        : 'رتّب يومك',
                  ),
                  Segmented<bool>(
                    values: const [true, false],
                    labels: const ['رتّب وأنا أوزّع', 'أعدّل الأوقات بنفسي'],
                    selected: _auto,
                    onChanged: (v) => setState(() {
                      if (!v) _manual.addAll(auto);
                      _auto = v;
                    }),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'الوقت المتاح ${fmtRange(w.lo, w.hi)} · ${fmtDurShort(avail)}',
                    style: T.meta.copyWith(color: c.ink2),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                children: [
                  if (w.before != null) wall(w.before!, w.before!.start),
                  ReorderableListView(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    buildDefaultDragHandles: false,
                    onReorder: (a, b) => setState(() {
                      if (b > a) b--;
                      _order.insert(b, _order.removeAt(a));
                    }),
                    children: [
                      for (var k = 0; k < _order.length; k++)
                        tile(_order[k], k),
                    ],
                  ),
                  if (w.after != null) wall(w.after!, w.after!.start),
                  if (_auto)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'فاصل بين كل عنصر والثاني',
                              style: T.label.copyWith(fontSize: 13),
                            ),
                          ),
                          IconButton(
                            tooltip: 'أقل',
                            onPressed: _gap > 0
                                ? () => setState(() => _gap -= 5)
                                : null,
                            icon: const Icon(Icons.remove),
                          ),
                          Text(
                            nums('$_gap د'),
                            style: T.section.copyWith(fontSize: 14),
                          ),
                          IconButton(
                            tooltip: 'أكثر',
                            onPressed: _gap < 30
                                ? () => setState(() => _gap += 5)
                                : null,
                            icon: const Icon(Icons.add),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        over.isNotEmpty && _auto
                            ? Icons.schedule
                            : overlaps > 0
                            ? Icons.warning_amber_rounded
                            : Icons.check_circle_outline,
                        size: 18,
                        color: over.isNotEmpty && _auto || overlaps > 0
                            ? c.amber
                            : c.good,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _auto
                              ? (over.isNotEmpty
                                    ? 'اسحب من المقبض بالترتيب اللي تبغاه. اللي بالبرتقالي ما كفاه الوقت، وما نقصّر مدد العناصر.'
                                    : 'اسحب من المقبض بالترتيب اللي تبغاه. الأوقات الزرقاء هي اللي بتصير، وبدون تداخل.')
                              : (overlaps > 0
                                    ? nums(
                                        'فيه $overlaps تداخل. حرّك العناصر بربع ساعة.',
                                      )
                                    : 'ما فيه تداخل.'),
                          style: T.meta.copyWith(color: c.ink2),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: PrimaryButton(
                label: _auto ? 'وزّع الأوقات بهذا الترتيب' : 'احفظ الأوقات',
                onPressed: changed.isEmpty
                    ? null
                    : () async {
                        await ref
                            .read(appDataProvider.notifier)
                            .applyRearrange(widget.date, changed);
                        if (!context.mounted) return;
                        Navigator.pop(context);
                        toast(
                          context,
                          nums('رتّبناها بترتيبك · ${changed.length} تغيّرت'),
                        );
                      },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
