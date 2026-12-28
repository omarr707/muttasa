import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/line_art.dart';
import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../settings/plus_page.dart' show FreeLimit, withinFreeLimit;
import '../routine/preview.dart';
import '../routine/rule_editors.dart';
import 'amount_sheet.dart';
import 'goal_editor.dart';
import 'habits_view.dart';

/// «أهدافي»: تبويبين فوق: الأهداف (بالنتيجة والموعد)، والعادات (وترك عادة).
class GoalsScreen extends ConsumerStatefulWidget {
  const GoalsScreen({super.key, this.embedded = false, this.only});

  /// داخل «تقدّمي»: بدون العنوان الكبير.
  final bool embedded;

  /// داخل «تقدّمي» كل وحدة بخانتها: true = «عاداتي» بس، false = «أهدافي» بس.
  /// null = الاثنين بتبويب فوق (الشاشة المستقلة).
  final bool? only;

  @override
  ConsumerState<GoalsScreen> createState() => _GoalsScreenState();
}

class _GoalsScreenState extends ConsumerState<GoalsScreen> {
  bool _habitsTab = false;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final engine = ref.watch(engineProvider);
    final today = ref.watch(todayProvider);
    final userGoals = ref.watch(appDataProvider.select((d) => d.goals));
    final targets = [...engine.derivedGoals(userGoals), ...userGoals];
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
          children: [
            if (!widget.embedded)
              const Text(
                'أهدافي',
                style: TextStyle(
                  fontFamily: fontDisplay,
                  fontWeight: FontWeight.w600,
                  fontSize: 19,
                ),
              ),
            Text(switch (widget.only) {
              true => 'سجّل اللي سويته، وشوف كم باقي هالأسبوع.',
              false =>
                'الهدف نتيجة لها موعد. نقارن وين وصلت بوين المفروض تكون اليوم.',
              null =>
                'الهدف نتيجة لها موعد، والعادات هي اللي توصلك له. نقارن وين وصلت بوين المفروض تكون اليوم.',
            }, style: TextStyle(color: c.ink2)),
            const SizedBox(height: 12),
            if (widget.only == null)
              Segmented<bool>(
                values: const [false, true],
                labels: const ['الأهداف', 'العادات'],
                selected: _habitsTab,
                onChanged: (v) => setState(() => _habitsTab = v),
              ),
            if (widget.only ?? _habitsTab) ...[
              HabitsView(
                feeds: {
                  for (final g in targets)
                    if (g.linkKey != null)
                      g.linkKey!: [
                        for (final x in targets)
                          if (x.linkKey == g.linkKey) x.title,
                      ],
                },
              ),
            ] else ...[
              if (targets.isEmpty)
                EmptyArt(
                  kind: EmptyArtKind.goals,
                  title: 'ما عندك أهداف للحين',
                  body: nums(
                    'هدف صغير يكفي تبدأ فيه. مثلًا: «أقرأ 12 كتاب هالسنة».',
                  ),
                ),
              for (final g in targets)
                _GoalCard(status: engine.goalStatus(g), today: today),
              PillButton(
                label: '+ هدف جديد',
                expand: true,
                onPressed: () async {
                  if (await withinFreeLimit(
                        context,
                        ref,
                        FreeLimit.goals,
                        userGoals.length,
                      ) &&
                      context.mounted) {
                    await openGoalEditor(context);
                  }
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// بطاقة هدف: الحالة، شريط التقدم مع علامة «المفروض»، والإجراء.
class _GoalCard extends ConsumerWidget {
  const _GoalCard({required this.status, required this.today});
  final GoalStatus status;
  final Day today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final g = status.goal;
    final ctrl = ref.read(appDataProvider.notifier);
    final engine = ref.watch(engineProvider);
    final currency = ref.watch(
      appDataProvider.select((d) => d.profile?.currency ?? 'ريال'),
    );
    final unit = g.unitLabel(currency);
    final feeds = switch (g.metric) {
      GoalMetric.khatma => 'تلاوة القرآن',
      GoalMetric.money =>
        engine
                .rulesOn(today)
                .where((r) => r.config is SavingsConfig)
                .map((r) => 'يوم الراتب ${(r.config as SavingsConfig).payDay}')
                .firstOrNull ??
            '',
      _ =>
        engine
                .rulesOn(today, includePaused: true)
                .where((r) => r.key == g.linkKey && r.config is FlexConfig)
                .map((r) => (r.config as FlexConfig).title)
                .firstOrNull ??
            '',
    };
    final sub = [
      g.due == null ? 'بدون موعد' : fmtDue(g.due!, today),
      if (feeds.isNotEmpty) 'تغذيه: $feeds',
    ].join(' · ');
    final st = status.state;
    final (chipBg, chipFg) = st.good
        ? (c.goodSoft, c.good)
        : st.late
        ? (c.amberSoft, c.amber)
        : (c.sunk, c.ink2);

    Future<void> edit() async {
      if (!g.derived) return openGoalEditor(context, goal: g);
      final rule = engine
          .rulesOn(today, includePaused: true)
          .where((r) => r.key == g.linkKey)
          .firstOrNull;
      if (rule == null) return;
      final next = await editRuleConfig(context, rule.config);
      if (next != null && context.mounted) {
        await saveWithPreview(context, ref, rule, next);
      }
    }

    Widget? action;
    if (g.metric.manual && !g.derived) {
      action = SmallButton(
        label: nums('+1 $unit'),
        primary: true,
        onTap: () async {
          await ctrl.addGoalEntry(g.id, 1);
          if (context.mounted) {
            toast(
              context,
              nums('+1 $unit في «${g.title}»'),
              actionLabel: 'تراجع',
              onAction: () => ctrl.addGoalEntry(g.id, -1),
            );
          }
        },
      );
    } else if (g.metric == GoalMetric.money) {
      action = SmallButton(
        label: 'سجّل مبلغ',
        primary: true,
        onTap: () async {
          final planned =
              engine
                  .rulesOn(today)
                  .where((r) => r.config is SavingsConfig)
                  .map((r) => (r.config as SavingsConfig).monthly)
                  .firstOrNull ??
              500;
          final amount = await showAmountSheet(
            context,
            planned: planned,
            currency: currency,
          );
          if (amount == null) return;
          await ctrl.logSaving(amount);
          if (context.mounted) {
            toast(context, nums('سجّلنا ${fmtThousands(amount)} $currency'));
          }
        },
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: MCard(
        onTap: edit,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconSquare(iconFor(g.metric.icon)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(nums(g.title), style: T.cardTitle),
                      Text(
                        nums(sub),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: T.meta.copyWith(color: c.muted),
                      ),
                    ],
                  ),
                ),
                if (st != GoalState.noDue)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: chipBg,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      st.label,
                      style: T.label.copyWith(color: chipFg, fontSize: 12),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            _ProgressBar(
              ratio: status.ratio,
              expected: status.expected == null || g.target == 0
                  ? null
                  : (status.expected! / g.target).clamp(0, 1).toDouble(),
              color: st.good ? c.good : c.accent,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: nums(fmtThousands(status.value)),
                          style: T.stat.copyWith(fontSize: 17),
                        ),
                        TextSpan(
                          text: nums(' من ${fmtThousands(g.target)} $unit'),
                          style: TextStyle(color: c.ink2, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ),
                ?action,
                IconButton(
                  tooltip: 'تعديل ${g.title}',
                  icon: Icon(Icons.edit_outlined, size: 20, color: c.muted),
                  onPressed: edit,
                ),
              ],
            ),
            Text(
              nums(status.message),
              style: T.meta.copyWith(
                color: st.late ? c.amber : c.ink2,
                fontSize: 12.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// شريط تقدم مع علامة رفيعة عند «المفروض تكون الحين».
class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.ratio, this.expected, required this.color});
  final double ratio;
  final double? expected;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return SizedBox(
      height: 12,
      child: LayoutBuilder(
        builder: (context, box) => Stack(
          alignment: AlignmentDirectional.centerStart,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 8,
                backgroundColor: c.line,
                color: color,
              ),
            ),
            if (expected != null)
              PositionedDirectional(
                start: (box.maxWidth * expected!).clamp(0, box.maxWidth - 2),
                top: 0,
                bottom: 0,
                child: Container(width: 2, color: c.ink2),
              ),
          ],
        ),
      ),
    );
  }
}
