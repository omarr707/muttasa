import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import 'item_sheet.dart' show moveItemFlow;
import '../../core/app_sheet.dart';

// ---------------------------------------------------------------------------
// «عدّل» التعارض: مين أولى، أو الاثنين مع بعض، أو غيّر الوقت.
// هالمرة بس، أو كل نفس اليوم من الأسبوع.
// ---------------------------------------------------------------------------

String _id(PlanItem i) => i.ruleKey ?? i.key;
String _pair(Conflict c) => ([_id(c.a), _id(c.b)]..sort()).join('|');
String _okOnce(Day d, Conflict c) => 'conflict.ok.${d.key}.${_pair(c)}';
String _okWeekly(Day d, Conflict c) => 'conflict.okw.${d.weekday}.${_pair(c)}';

/// التعارضات اللي ما قال عنها «الاثنين مع بعض».
List<Conflict> visibleConflicts(WidgetRef ref, DayPlan plan) {
  final meta = ref.watch(appDataProvider.select((d) => d.meta));
  return [
    for (final c in plan.conflicts)
      // «صار شي» له بطاقته وخياراته، ما نعتبره تعارض.
      if (c.a.icon != 'bolt' &&
          c.b.icon != 'bolt' &&
          meta[_okOnce(plan.date, c)] == null &&
          meta[_okWeekly(plan.date, c)] == null)
        c,
  ];
}

int _nowOn(WidgetRef ref, Day date) =>
    date == ref.read(todayProvider) ? ref.read(nowMinuteProvider) : 0;

/// نتيجة «رتّبها تلقائيًا»: وش انتقل ولوين، وكيف نرجّعه.
class AutoArranged {
  const AutoArranged(this.lines, this.undo);
  final List<String> lines;
  final Future<void> Function() undo;
}

/// ينقل المرن من كل تعارض لأقرب وقت فاضي. المواعيد الثابتة ما تتحرك.
Future<AutoArranged> applyAutoArrange(
  WidgetRef ref,
  Day date,
  List<Conflict> conflicts,
) async {
  final plan = ref.read(dayPlanProvider(date));
  final ctrl = ref.read(appDataProvider.notifier);
  final before = ref.read(appDataProvider).overrides;
  final r = autoArrange(plan, conflicts, now: _nowOn(ref, date));
  await ctrl.applyRearrange(date, r.moves);
  return AutoArranged(
    [
      for (final e in r.moves.entries)
        '${plan.byKey(e.key)?.title ?? ''} صار ${fmtTime(e.value)}',
    ],
    () async {
      for (final k in r.moves.keys) {
        final old = before[recordKey(date, k)];
        await (old == null
            ? ctrl.clearOverride(date, k)
            : ctrl.setOverride(old));
      }
    },
  );
}

/// الدوام ما يتلغى: إذا الثاني أولى، يدخل داخل الدوام.
bool _skippable(PlanItem i) => i.kind != ItemKind.work;

Future<void> showConflictFix(
  BuildContext context,
  WidgetRef ref,
  Day date,
  Conflict cf,
) async {
  var weekly = false;
  final day = arabicWeekdays[date.weekday] ?? '';
  final choice = await showAppSheet<String>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final c = ctx.c;
        Widget opt(String id, IconData icon, String title, String sub) =>
            InkWell(
              onTap: () => Navigator.pop(ctx, id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Icon(icon, size: 21, color: c.accent),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: T.body.copyWith(color: c.ink)),
                          Text(
                            sub,
                            style: T.micro.copyWith(
                              color: c.muted,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
        String firstSub(PlanItem win, PlanItem lose) => _skippable(lose)
            ? '«${lose.title}» ما تنحسب ${weekly ? 'كل $day' : 'هالمرة'}'
            : '«${win.title}» تكون داخل ${lose.title}';
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SheetHeader('«${cf.a.title}» و«${cf.b.title}»'),
                Text(
                  '${fmtRange(cf.a.start, cf.a.end % minutesPerDay)} و'
                  '${fmtRange(cf.b.start, cf.b.end % minutesPerDay)}',
                  style: T.meta.copyWith(color: c.muted),
                ),
                const SizedBox(height: 10),
                SegmentedButton<bool>(
                  segments: [
                    const ButtonSegment(value: false, label: Text('هالمرة بس')),
                    ButtonSegment(value: true, label: Text('كل $day')),
                  ],
                  selected: {weekly},
                  onSelectionChanged: (v) => set(() => weekly = v.first),
                ),
                const SizedBox(height: 6),
                if (autoArrange(ref.read(dayPlanProvider(date)), [
                  cf,
                ], now: _nowOn(ref, date)).moves.isNotEmpty) ...[
                  opt(
                    'auto',
                    Icons.auto_fix_high,
                    'رتّبها تلقائيًا',
                    'ننقل المرن منهم لأقرب وقت فاضي',
                  ),
                  Divider(height: 1, color: c.line),
                ],
                opt(
                  'a',
                  Icons.looks_one_outlined,
                  '${cf.a.title} أولى',
                  firstSub(cf.a, cf.b),
                ),
                Divider(height: 1, color: c.line),
                opt(
                  'b',
                  Icons.looks_two_outlined,
                  '${cf.b.title} أولى',
                  firstSub(cf.b, cf.a),
                ),
                Divider(height: 1, color: c.line),
                opt(
                  'both',
                  Icons.layers_outlined,
                  'الاثنين مع بعض',
                  'تطلع بطاقة وحدة «في نفس الوقت» وما نعتبره تعارض',
                ),
                Divider(height: 1, color: c.line),
                opt(
                  'move',
                  Icons.schedule,
                  'غيّر الوقت',
                  'تنقل واحد منهم لوقت ثاني',
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  if (choice == null || !context.mounted) return;
  final ctrl = ref.read(appDataProvider.notifier);
  Future<void> together() =>
      ctrl.setMeta(weekly ? _okWeekly(date, cf) : _okOnce(date, cf), '1');
  Future<void> first(PlanItem win, PlanItem lose) async {
    if (!_skippable(lose)) return together();
    if (!weekly) return ctrl.skipFixedToday(date, lose);
    // كل نفس اليوم: نلغي الثاني في الأسابيع الجاية (سنة).
    final id = _id(lose);
    for (var w = 0; w < 52; w++) {
      final d = date.add(7 * w);
      final p = ref.read(dayPlanProvider(d));
      final it = p.items.where((i) => _id(i) == id).firstOrNull;
      if (it != null) await ctrl.skipFixedToday(d, it);
    }
  }

  switch (choice) {
    case 'auto':
      final r = await applyAutoArrange(ref, date, [cf]);
      if (context.mounted) {
        toast(
          context,
          r.lines.join('، '),
          actionLabel: 'تراجع',
          onAction: r.undo,
        );
      }
    case 'a':
      await first(cf.a, cf.b);
    case 'b':
      await first(cf.b, cf.a);
    case 'both':
      await together();
    case 'move':
      final target = _skippable(cf.b) ? cf.b : cf.a;
      await moveItemFlow(context, ref, target, date);
  }
}
