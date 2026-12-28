import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/app_sheet.dart';
import '../../core/icons.dart';
import '../../core/pickers.dart';
import '../../core/setting_row.dart';
import '../../core/theme.dart';
import '../../core/undo.dart';
import '../../core/widgets.dart';
import '../../data/repository.dart' show AppData;
import '../../state/providers.dart';
import '../challenges/challenges.dart';
import '../challenges/log_session.dart';
import '../logs/log_page.dart' show openLogPage;
import '../routine/labels.dart';
import '../routine/preview.dart';
import '../routine/rule_editors.dart';
import 'quit_screens.dart';

part 'habit_sessions.dart';

// ---------------------------------------------------------------------------
// «عاداتي» (umar 2026-12-28): «اليوم» للتسجيل بس، والنتيجة تحتها بالتعديل
// والتراجع. «الأسبوع» للمراجعة والتخطيط: كم باقي، وأي يوم اكتمل أو مجدول،
// ولمسة اليوم تفتح سجله. إعدادات العادة في ⋯.
// ---------------------------------------------------------------------------

/// حال العادة في يوم من الأسبوع.
enum _DayState { done, planned, none }

/// العادة، وكيف تنحسب اليوم والأسبوع.
class _Habit {
  _Habit(this.rule, WidgetRef ref, ScheduleEngine engine, this.data, this.today)
    : cfg = rule.config as FlexConfig,
      week = habitWeek(engine, rule, today),
      unit = sourceById(data, today, rule.key)?.unit {
    for (var k = 0; k < 7; k++) {
      final d = today.weekStart.add(k);
      days[d] = week.doneDays.contains(d)
          ? _DayState.done
          : !d.isBefore(today) &&
                sessionItemsOf(
                  ref,
                  d,
                  rule.key,
                ).any((i) => i.status == ItemStatus.pending)
          ? _DayState.planned
          : _DayState.none;
    }
  }
  final Rule rule;
  final AppData data;
  final Day today;
  final FlexConfig cfg;
  final HabitWeek week;
  final ChallengeUnit? unit;
  final days = <Day, _DayState>{};

  num? get target => switch (unit) {
    ChallengeUnit.minutes => cfg.duration,
    ChallengeUnit.pages => cfg.pages,
    _ => null,
  };
  bool get paused => rule.pausedOn(today);
  bool get done => week.doneDays.contains(today);
  int get left => (week.target - week.done).clamp(0, 999);
  bool get full => week.target > 0 && left == 0;

  /// الباقي أكثر من المجدول: نقترح جلسة.
  bool get needsPlan =>
      !paused && left > days.values.where((d) => d == _DayState.planned).length;

  /// لازم اليوم؟ في جدوله اليوم، أو باقي عليها مرات هالأسبوع.
  bool get due =>
      !done && !paused && (week.plannedDays.contains(today) || !full);

  LogWay get way => logWayOf(rule.key, unit);
  bool get hasAmount => way == LogWay.amount;

  String get goalLine => hasAmount && target != null
      ? 'الهدف ${amountWithUnit(target!, unit!)}'
      : '${fmtCount(week.done, week.target)} هالأسبوع';

  /// «تمّت · 30 دقيقة».
  String resultOn(Day d) {
    final a = hasAmount ? amountOnDay(data, rule.key, unit, d) : null;
    return a == null || a == 0 ? 'تمّت' : 'تمّت · ${amountWithUnit(a, unit!)}';
  }

  static String times(int n) =>
      n == 1 ? 'مرة' : nums(countOf(n, 'مرة', 'مرات', two: 'مرتين'));

  /// «مرة من 3 · باقي مرتين».
  String get weekLine => paused
      ? 'موقوفة مؤقتًا'
      : full
      ? 'وصلت هدف الأسبوع · ${times(week.done)}'
      : week.done == 0
      ? 'ما بدأت · باقي ${times(left)}'
      : nums('${times(week.done)} من ${week.target} · باقي ${times(left)}');

  Future<void> log(
    BuildContext context,
    WidgetRef ref, {
    Day? day,
    bool replace = false,
  }) => logSession(
    context,
    ref,
    src: rule.key,
    title: cfg.title,
    icon: cfg.icon,
    unit: unit,
    target: target,
    day: day == today ? null : day,
    replace: replace,
  );

  String get verb => hasAmount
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
          _Habit(r, ref, engine, data, today),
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
                children: [for (final h in done) _DoneRow(habit: h)],
              ),
            ),
          ],
        ] else ...[
          const _Legend(),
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
                Text(habit.goalLine, style: T.meta.copyWith(color: c.muted)),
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

/// «تمّت · 30 دقيقة» مع التعديل والتراجع.
class _DoneRow extends ConsumerWidget {
  const _DoneRow({required this.habit});
  final _Habit habit;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final h = habit;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(Icons.check_circle, color: c.good, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(h.cfg.title, style: T.cardTitle),
                Text(
                  h.resultOn(h.today),
                  style: T.meta.copyWith(color: c.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (h.hasAmount) ...[
            SmallButton(
              label: 'عدّل',
              onTap: () => _editRecord(context, ref, h, h.today),
            ),
            const SizedBox(width: 6),
          ],
          SmallButton(
            label: 'تراجع',
            onTap: () => _removeRecord(context, ref, h, h.today),
          ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend();
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Wrap(
      spacing: 16,
      runSpacing: 6,
      children: [
        for (final (s, l) in const [
          (_DayState.done, 'مكتمل'),
          (_DayState.planned, 'مجدول'),
          (_DayState.none, 'بلا جلسة'),
        ])
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Dot(s, size: 16),
              const SizedBox(width: 6),
              Text(l, style: T.meta.copyWith(color: context.c.ink2)),
            ],
          ),
      ],
    ),
  );
}

/// مكتمل: ممتلئ بعلامة. مجدول: إطار ونقطة. بلا جلسة: إطار خفيف.
class _Dot extends StatelessWidget {
  const _Dot(this.state, {this.size = 28});
  final _DayState state;
  final double size;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: state == _DayState.done ? c.good : null,
        border: Border.all(
          width: state == _DayState.planned ? 2 : 1,
          color: switch (state) {
            _DayState.done => c.good,
            _DayState.planned => c.accent,
            _DayState.none => c.muted.withValues(alpha: .4),
          },
        ),
      ),
      child: switch (state) {
        _DayState.done => Icon(Icons.check, size: size * .6, color: c.card),
        _DayState.planned => Center(
          child: Container(
            width: size * .26,
            height: size * .26,
            decoration: BoxDecoration(shape: BoxShape.circle, color: c.accent),
          ),
        ),
        _DayState.none => null,
      },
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
    final next = open && h.needsPlan
        ? _freeSlots(ref, h, count: 1).firstOrNull
        : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: open,
            child: InkWell(
              onTap: onTap,
              child: Row(
                children: [
                  IconSquare(iconFor(h.cfg.icon)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(h.cfg.title, style: T.cardTitle),
                        Text(
                          h.weekLine,
                          style: T.meta.copyWith(
                            color: h.paused
                                ? c.amber
                                : h.full
                                ? c.good
                                : c.ink2,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    open ? Icons.expand_less : Icons.expand_more,
                    color: c.muted,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              for (final d in h.days.keys)
                Expanded(
                  child: _DayCell(
                    habit: h,
                    d: d,
                    onTap: () => _tapDay(context, ref, h, d),
                  ),
                ),
            ],
          ),
          if (open) ...[
            const SizedBox(height: 10),
            if (h.needsPlan) ...[
              PillButton(
                label: 'خطّط لجلسة',
                icon: Icons.event_available_outlined,
                expand: true,
                onPressed: () => _planSession(context, ref, h),
              ),
              if (next != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'أقرب وقت فاضي في يومك: ${next.label(h.today)}',
                    textAlign: TextAlign.center,
                    style: T.meta.copyWith(color: c.muted),
                  ),
                ),
            ],
            Row(
              children: [
                Expanded(
                  child: Text(
                    [
                      ruleSummary(h.cfg),
                      if (feeds.isNotEmpty) 'تغذي: ${feeds.join('، ')}',
                    ].join(' · '),
                    style: T.meta.copyWith(color: c.muted),
                  ),
                ),
                IconButton(
                  tooltip: 'خيارات العادة',
                  icon: Icon(Icons.more_horiz, color: c.ink2),
                  onPressed: () => _habitMenu(context, ref, h),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({required this.habit, required this.d, required this.onTap});
  final _Habit habit;
  final Day d;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final today = d == habit.today;
    final state = habit.days[d]!;
    return Semantics(
      button: true,
      label:
          '${today ? 'اليوم' : arabicWeekdays[d.weekday]}: ${switch (state) {
            _DayState.done => 'مكتمل',
            _DayState.planned => 'مجدول',
            _DayState.none => 'بلا جلسة',
          }}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(R.sm),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(vertical: 4),
          decoration: today
              ? BoxDecoration(
                  color: c.sunk,
                  borderRadius: BorderRadius.circular(R.sm),
                )
              : null,
          child: Column(
            children: [
              Text(
                arabicWeekdayLetters[d.weekday]!,
                style: T.micro.copyWith(
                  color: today ? c.ink : c.muted,
                  fontWeight: today ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
              const SizedBox(height: 3),
              _Dot(state),
            ],
          ),
        ),
      ),
    );
  }
}
