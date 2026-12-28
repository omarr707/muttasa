import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/app_sheet.dart';
import '../../core/icons.dart';
import '../../core/pickers.dart';
import '../../core/theme.dart';
import '../../core/undo.dart';
import '../../core/widgets.dart';
import '../../data/repository.dart' show AppData;
import '../../state/providers.dart';
import '../challenges/challenges.dart';
import '../challenges/log_session.dart';
import '../routine/labels.dart';
import '../routine/preview.dart';
import '../routine/rule_editors.dart';
import 'quit_screens.dart';

// ---------------------------------------------------------------------------
// «عاداتي» (umar 2026-12-28): «اليوم» = العادة وفعلها على طول، و«الأسبوع» =
// كم مرة من كم، والتفاصيل بلمسة. «سجّل جلسة» لشي سويته، و«أضف جلسة للجدول»
// لشي ناوي تسويه.
// ---------------------------------------------------------------------------

/// العادة، وكيف تنحسب اليوم والأسبوع.
class _Habit {
  _Habit(this.rule, ScheduleEngine engine, AppData data, this.today)
    : cfg = rule.config as FlexConfig,
      week = habitWeek(engine, rule, today),
      unit = sourceById(data, today, rule.key)?.unit {
    amount = amountOnDay(data, rule.key, unit, today);
  }
  final Rule rule;
  final Day today;
  final FlexConfig cfg;
  final HabitWeek week;
  final ChallengeUnit? unit;
  late final num? amount;

  num? get target => switch (unit) {
    ChallengeUnit.minutes => cfg.duration,
    ChallengeUnit.pages => cfg.pages,
    _ => null,
  };
  bool get paused => rule.pausedOn(today);
  bool get done => week.doneDays.contains(today);
  bool get full => week.target > 0 && week.done >= week.target;

  /// لازم اليوم؟ في جدوله اليوم، أو باقي عليها مرات هالأسبوع.
  bool get due =>
      !done && !paused && (week.plannedDays.contains(today) || !full);

  LogWay get way => logWayOf(rule.key, unit);

  /// «12 من 30 دقيقة اليوم»، أو «2 من 3 هالأسبوع» للي بدون رقم.
  String get now {
    if (done) {
      final a = amount;
      if (way != LogWay.amount || a == null || a == 0) return 'تمّ';
      return todayAmountText(a, null, unit!);
    }
    return '${fmtCount(week.done, week.target)} هالأسبوع';
  }

  Future<void> log(BuildContext context, WidgetRef ref) => logSession(
    context,
    ref,
    src: rule.key,
    title: cfg.title,
    icon: cfg.icon,
    unit: unit,
    target: target,
  );

  String get verb => way == LogWay.amount
      ? (unit == ChallengeUnit.pages ? 'سجّل الصفحات' : 'سجّل المدة')
      : 'تمّ';
}

class HabitsView extends ConsumerStatefulWidget {
  const HabitsView({super.key, required this.feeds});

  /// الأهداف اللي تغذيها كل عادة.
  final Map<String, List<String>> feeds;
  @override
  ConsumerState<HabitsView> createState() => _HabitsViewState();
}

class _HabitsViewState extends ConsumerState<HabitsView> {
  var _week = false;
  String? _open;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final engine = ref.watch(engineProvider);
    final today = ref.watch(todayProvider);
    final data = ref.watch(appDataProvider);
    final habits = [
      for (final r in engine.rulesOn(today, includePaused: true))
        if (r.config is FlexConfig &&
            (r.kind == RuleKind.habit || r.kind == RuleKind.quran))
          _Habit(r, engine, data, today),
    ];
    final todo = [
      for (final h in habits)
        if (h.due) h,
    ];
    // اللي في جدول اليوم أول.
    int rank(_Habit h) => h.week.plannedDays.contains(today) ? 0 : 1;
    todo.sort((a, b) => rank(a).compareTo(rank(b)));
    final done = [
      for (final h in habits)
        if (h.done) h,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Segmented<bool>(
          values: const [false, true],
          labels: const ['اليوم', 'الأسبوع'],
          selected: _week,
          onChanged: (v) => setState(() => _week = v),
        ),
        const SizedBox(height: 12),
        if (habits.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              'ما عندك عادات بعد. أضفها من «روتيني» ← المكتبة.',
              style: T.body.copyWith(color: c.muted),
            ),
          )
        else if (!_week) ...[
          MCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (todo.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Text(
                      'خلّصت عاداتك اليوم',
                      style: T.body.copyWith(color: c.ink2),
                    ),
                  ),
                for (final h in todo)
                  _TodayRow(habit: h, onLog: () => h.log(context, ref)),
              ],
            ),
          ),
          if (done.isNotEmpty) ...[
            const SectionTitle('تمّت اليوم'),
            MCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: Column(
                children: [
                  for (final h in done)
                    InkWell(
                      onTap: h.way == LogWay.amount
                          ? () => h.log(context, ref)
                          : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: [
                            Icon(Icons.check_circle, color: c.good, size: 22),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(h.cfg.title, style: T.cardTitle),
                            ),
                            Flexible(
                              child: Text(
                                h.way == LogWay.amount
                                    ? '${h.now} · زِد'
                                    : h.now,
                                textAlign: TextAlign.end,
                                style: T.meta.copyWith(color: c.muted),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ] else ...[
          MCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Column(
              children: [
                for (final h in habits)
                  _WeekRow(
                    habit: h,
                    open: _open == h.rule.key,
                    feeds: widget.feeds[h.rule.key] ?? const [],
                    onTap: () => setState(
                      () => _open = _open == h.rule.key ? null : h.rule.key,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '«سجّل» لشي سويته، و«أضف للجدول» لشي ناوي تسويه.',
            style: T.meta.copyWith(color: c.muted),
          ),
        ],
        const QuitSection(),
      ],
    );
  }
}

class _TodayRow extends StatelessWidget {
  const _TodayRow({required this.habit, required this.onLog});
  final _Habit habit;
  final VoidCallback onLog;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          IconSquare(iconFor(habit.cfg.icon)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(habit.cfg.title, style: T.cardTitle),
                Text(habit.now, style: T.meta.copyWith(color: c.muted)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SmallButton(label: habit.verb, primary: true, onTap: onLog),
        ],
      ),
    );
  }
}

class _WeekRow extends ConsumerWidget {
  const _WeekRow({
    required this.habit,
    required this.open,
    required this.onTap,
    required this.feeds,
  });
  final _Habit habit;
  final bool open;
  final VoidCallback onTap;
  final List<String> feeds;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final h = habit;
    final w = h.week;
    final left = w.target - w.done;
    final canLog = !(h.done && h.way == LogWay.done);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: open,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  IconSquare(iconFor(h.cfg.icon)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(h.cfg.title, style: T.cardTitle),
                            ),
                            Text(
                              h.paused
                                  ? 'موقوفة مؤقتًا'
                                  : fmtCount(w.done, w.target),
                              style: T.label.copyWith(
                                color: h.paused ? c.amber : c.ink2,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: w.target == 0
                                ? 0
                                : (w.done / w.target).clamp(0, 1),
                            minHeight: 6,
                            backgroundColor: c.sunk,
                            color: h.full ? c.good : c.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    open ? Icons.expand_less : Icons.expand_more,
                    color: c.muted,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (open) ...[
          Row(
            children: [
              for (var k = 0; k < 7; k++)
                Expanded(
                  child: _DayCell(habit: h, d: h.today.weekStart.add(k)),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            left <= 0
                ? 'وصلت هدف الأسبوع.'
                : nums(
                    'باقي ${countOf(left, 'مرة', 'مرات', two: 'مرتين')} لهدف الأسبوع.',
                  ),
            style: T.body.copyWith(color: c.ink2),
          ),
          Text(
            [
              ruleSummary(h.cfg),
              if (feeds.isNotEmpty) 'تغذي: ${feeds.join('، ')}',
            ].join(' · '),
            style: T.meta.copyWith(color: c.muted),
          ),
          if (w.unplaced > 0)
            Text(
              '${nums(w.unplaced)} ما لقينا لها وقت',
              style: T.meta.copyWith(color: c.amber),
            ),
          const SizedBox(height: 10),
          // تحت بعض لو الخط كبير.
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (canLog)
                SmallButton(
                  label: h.way == LogWay.done ? 'تمّ اليوم' : 'سجّل جلسة',
                  primary: true,
                  onTap: () => h.log(context, ref),
                ),
              SmallButton(
                label: 'أضف جلسة للجدول',
                onTap: () => showPlanSession(context, ref, h.rule),
              ),
              SmallButton(
                label: 'الإعدادات',
                onTap: () async {
                  final next = await editRuleConfig(context, h.cfg);
                  if (next != null && context.mounted) {
                    await saveWithPreview(context, ref, h.rule, next);
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 14),
        ],
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({required this.habit, required this.d});
  final _Habit habit;
  final Day d;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final done = habit.week.doneDays.contains(d);
    final planned = habit.week.plannedDays.contains(d);
    final today = d == habit.today;
    return Semantics(
      label:
          '${arabicWeekdays[d.weekday]}: ${done
              ? 'تمّ'
              : planned
              ? 'في الجدول'
              : 'ما فيه'}',
      excludeSemantics: true,
      child: Column(
        children: [
          Text(
            arabicWeekdayLetters[d.weekday]!,
            style: T.micro.copyWith(
              color: today ? c.ink : c.muted,
              fontWeight: today ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: done ? c.good : null,
              border: Border.all(
                color: done
                    ? c.good
                    : planned
                    ? c.accent
                    : c.line,
              ),
            ),
            child: done
                ? const Icon(Icons.check, size: 15, color: Colors.white)
                : null,
          ),
        ],
      ),
    );
  }
}

// -- «أضف جلسة للجدول» --------------------------------------------------------

Future<void> showPlanSession(
  BuildContext context,
  WidgetRef ref,
  Rule rule,
) async {
  final cfg = rule.config as FlexConfig;
  final today = ref.read(todayProvider);
  final now = ref.read(nowMinuteProvider);
  final r = await showAppSheet<(Day, int)>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (_) => _PlanSheet(cfg: cfg, today: today, now: now),
  );
  if (r == null || !context.mounted) return;
  final snap = UndoSnap.take(context);
  final o = OneOff(
    id: newId(),
    kind: OneOffKind.habitSession,
    title: 'جلسة: ${cfg.title}',
    date: r.$1,
    start: r.$2,
    duration: cfg.duration,
    habitKey: rule.key,
    icon: cfg.icon,
  );
  await ref.read(appDataProvider.notifier).addOneOff(o);
  if (!context.mounted) return;
  final day = r.$1 == today
      ? 'اليوم'
      : r.$1 == today.next
      ? 'بكرة'
      : arabicWeekdays[r.$1.weekday]!;
  undoToast(
    context,
    snap,
    'انضافت جلسة ${cfg.title} للجدول: $day ${fmtTime(r.$2)}. تنحسب لما تسجّلها.',
  );
}

class _PlanSheet extends StatefulWidget {
  const _PlanSheet({required this.cfg, required this.today, required this.now});
  final FlexConfig cfg;
  final Day today;
  final int now;
  @override
  State<_PlanSheet> createState() => _PlanSheetState();
}

class _PlanSheetState extends State<_PlanSheet> {
  late Day _day;
  late int _time;

  @override
  void initState() {
    super.initState();
    _time = widget.cfg.preferred ?? 18 * 60;
    // وقتها المعتاد فات اليوم: نقترح بكرة.
    _day = _time > widget.now ? widget.today : widget.today.next;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final past = _day == widget.today && _time <= widget.now;
    return FormSheet(
      title: 'أضف جلسة ${widget.cfg.title}',
      saveLabel: 'أضفها للجدول',
      onSave: past ? null : () => Navigator.pop(context, (_day, _time)),
      children: [
        const FieldLabel('أي يوم؟'),
        OptionGrid(
          columns: 4,
          children: [
            for (var k = 0; k < 4; k++)
              OptionTile(
                label: switch (k) {
                  0 => 'اليوم',
                  1 => 'بكرة',
                  _ => arabicWeekdays[widget.today.add(k).weekday]!,
                },
                selected: _day == widget.today.add(k),
                onTap: () => setState(() => _day = widget.today.add(k)),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TimeField(
          label: 'الساعة',
          value: _time,
          onChanged: (v) => setState(() => _time = v),
        ),
        if (past) ...[
          const SizedBox(height: 8),
          Text(
            'هالوقت فات. اختر وقت جاي، أو سجّلها من «سجّل جلسة».',
            style: T.meta.copyWith(color: c.amber),
          ),
        ],
      ],
    );
  }
}
