import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../progress/plus_offer.dart';
import '../progress/analyst.dart' show AnalystCard;
import '../progress/week_summary.dart';
import 'package:schedule_core/schedule_core.dart';
import '../settings/plus_page.dart' show requirePlus;

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/fx.dart' show FxSound;
import '../../state/providers.dart';
import 'sleep_log.dart' show SleepWeekCard;
import 'report_view.dart';
import 'week_health_time.dart';
import '../../core/app_sheet.dart';

const categoryLabels = {
  'prayer': 'الصلاة والأذكار',
  'quran': 'القرآن',
  'habits': 'العادات',
  'freelance': 'العمل الحر',
  'meals': 'الوجبات',
  'fixed': 'المواعيد الثابتة',
  'tasks': 'المهام',
  'contacts': 'التواصل',
  'health': 'الصحة',
  'med': 'الصحة',
  'sport': 'الرياضة',
  'study': 'المذاكرة',
  'care': 'العناية',
  'light': 'العناية',
  'hobby': 'الهوايات',
  'fun': 'الترفيه',
  'outings': 'الطلعات',
  'money': 'الادخار',
  'quit': 'ترك العادات',
  'carwash': 'السيارة',
  'mother': 'الحمل والأمومة',
  'work': 'الدوام',
  'events': 'المواعيد',
  'calendar': 'المواعيد',
};

enum _Range { week, month, year }

/// الإحصائيات: الأسبوع، و«تقرير الالتزام» الشهري والسنوي.
class StatsView extends ConsumerStatefulWidget {
  const StatsView({super.key, required this.date});
  final Day date;
  @override
  ConsumerState<StatsView> createState() => _StatsViewState();
}

class _StatsViewState extends ConsumerState<StatsView> {
  var _range = _Range.week;
  var _more = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Segmented<_Range>(
          values: _Range.values,
          labels: const ['أسبوع', 'شهر', 'سنة'],
          selected: _range,
          // الشهر والسنة من بلس.
          onChanged: (r) {
            if (r != _Range.week && !requirePlus(context, ref)) return;
            setState(() => _range = r);
          },
          small: true,
        ),
      ),
      switch (_range) {
        _Range.week => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PlusOfferCard(),
            _WeekStats(date: widget.date),
            const AnalystCard(),
            WeekSummary(date: widget.date),
            // التفاصيل (الصحة، الوقت، النوم) مطويّة عشان الصفحة ما تطول.
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: MCard(
                onTap: () => setState(() => _more = !_more),
                child: Row(
                  children: [
                    const Icon(Icons.insights_outlined),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'تفاصيل الأسبوع: الصحة، الوقت، النوم',
                        style: T.cardTitle,
                      ),
                    ),
                    Icon(_more ? Icons.expand_less : Icons.expand_more),
                  ],
                ),
              ),
            ),
            if (_more) ...[
              HealthWeekSection(date: widget.date),
              TimeWeekSection(date: widget.date),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: SleepWeekCard(date: widget.date),
              ),
            ],
            const SizedBox(height: 120),
          ],
        ),
        _Range.month => CommitmentReport(
          key: const ValueKey('m'),
          yearly: false,
          anchor: widget.date,
        ),
        _Range.year => CommitmentReport(
          key: const ValueKey('y'),
          yearly: true,
          anchor: widget.date,
        ),
      },
    ],
  );
}

class _WeekStats extends ConsumerWidget {
  const _WeekStats({required this.date});
  final Day date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final engine = ref.watch(engineProvider);
    final today = ref.watch(todayProvider);
    final week = engine.week(date);
    final total = week.map(dayProgress).fold(Progress.zero, (a, b) => a + b);
    final now = ref.watch(nowMinuteProvider);
    final soFar = week
        .map((p) => progressSoFar(p, today, now))
        .fold(Progress.zero, (a, b) => a + b);
    // بالاسم اللي يشوفه المستخدم: فئتين بنفس الاسم تنجمع في سطر.
    final byCat = <String, Progress>{};
    for (final e in progressByCategory(
      week,
      where: (p, i) => countsSoFar(i, p.date, today, now),
    ).entries) {
      final label = categoryLabels[e.key] ?? 'أنشطة ثانية';
      byCat[label] = (byCat[label] ?? Progress.zero) + e.value;
    }
    final maxTotal = week
        .map((p) => dayProgress(p).total)
        .fold(1, (a, b) => a > b ? a : b);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: ProgressRing(
              progress: soFar.ratio,
              size: 140,
              color: c.accent2,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    soFar.total == 0 ? '—' : '${nums(soFar.percent)}٪',
                    style: const TextStyle(
                      fontFamily: fontDisplay,
                      fontWeight: FontWeight.w600,
                      fontSize: 19,
                    ),
                  ),
                  Text(
                    'لين الحين',
                    style: TextStyle(fontSize: 12, color: c.muted),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Text(
              'الأسبوع: ${fmtCount(total.done, total.total)} · لين الحين ${fmtCount(soFar.done, soFar.total)}',
              style: TextStyle(color: c.ink2),
            ),
          ),
          const SectionTitle('أيام الأسبوع'),
          SizedBox(
            height: 150,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final p in week)
                  Expanded(
                    child: Builder(
                      builder: (_) {
                        final pr = dayProgress(p);
                        final future = p.date.isAfter(today);
                        return Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              future
                                  ? ''
                                  : pr.total == 0
                                  ? '—'
                                  : '${nums(pr.percent)}٪',
                              style: TextStyle(fontSize: 11, color: c.muted),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              width: 22,
                              height: 100 * (pr.total / maxTotal).clamp(.05, 1),
                              decoration: BoxDecoration(
                                color: c.line,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              alignment: Alignment.bottomCenter,
                              child: FractionallySizedBox(
                                heightFactor: pr.ratio,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: p.date == date ? c.ink : c.accent2,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              arabicWeekdayLetters[p.date.weekday]!,
                              style: TextStyle(
                                fontSize: 12,
                                color: c.ink2,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
          const SectionTitle('حسب النوع'),
          if (byCat.isEmpty)
            Text(
              'ما فيه بيانات بعد هذا الأسبوع.',
              style: TextStyle(color: c.muted),
            ),
          for (final e in byCat.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          e.key,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      Text(
                        fmtCount(e.value.done, e.value.total),
                        style: TextStyle(color: c.ink2),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: e.value.ratio,
                      minHeight: 8,
                      backgroundColor: c.line,
                      color: c.accent2,
                    ),
                  ),
                ],
              ),
            ),
          const _BadgesSection(),
        ],
      ),
    );
  }
}

/// «أوسمتك»: أوسمة خفيفة لإنجاز حقيقي، بدون نقاط ولا ترتيب.
class _BadgesSection extends ConsumerWidget {
  const _BadgesSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final engine = ref.watch(engineProvider);
    final today = ref.watch(todayProvider);
    final data = ref.watch(appDataProvider);
    final r = badgesFor(
      engine,
      people: data.people,
      goals: data.goals,
      quits: data.quits,
      today: today,
    );
    if (r.earned.isEmpty && r.next.isEmpty) return const SizedBox.shrink();
    // وسام جديد من آخر مرة: صوت قصير مرة وحدة.
    final seen = int.tryParse(data.meta['fx.medals'] ?? '') ?? -1;
    final got = r.earned.fold(0, (a, m) => a + m.count);
    if (got != seen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctrl = ref.read(appDataProvider.notifier);
        if (seen >= 0 && got > seen) {
          ctrl.fx(FxSound.medal, strong: true);
        }
        ctrl.setMeta('fx.medals', '$got');
      });
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('أوسمتك'),
        if (r.earned.isEmpty)
          Text(
            'أول وسام قريب. كمّل يومك وبيظهر هنا.',
            style: T.meta.copyWith(color: c.muted),
          )
        else
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: .95,
            children: [
              for (final b in r.earned)
                _BadgeTile(badge: b, onTap: () => _showBadge(context, b)),
            ],
          ),
        if (r.next.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(2, 14, 2, 6),
            child: Text('قريب منك', style: T.label.copyWith(color: c.muted)),
          ),
          for (final n in r.next)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Icon(badgeIcon(n.icon), size: 18, color: c.muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                n.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: T.label.copyWith(fontSize: 13),
                              ),
                            ),
                            Text(
                              nums(n.label),
                              style: T.micro.copyWith(color: c.muted),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: n.ratio,
                            minHeight: 6,
                            backgroundColor: c.line,
                            color: c.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

IconData badgeIcon(String name) => switch (name) {
  'home' => Icons.home_outlined,
  'verified' => Icons.verified_outlined,
  'shield' => Icons.shield_outlined,
  'flag' => Icons.flag_outlined,
  'people' => Icons.people_outline,
  _ => Icons.calendar_month_outlined,
};

Color _toneColor(MColors c, String tone) => switch (tone) {
  'good' => c.good,
  'amber' => c.amber,
  _ => c.accent,
};

class _BadgeTile extends StatelessWidget {
  const _BadgeTile({required this.badge, required this.onTap});
  final Medal badge;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final b = badge;
    final tone = _toneColor(c, b.tone);
    return Semantics(
      button: true,
      label: '${b.title}${b.count > 1 ? ' ${b.count} مرات' : ''}',
      child: Material(
        color: c.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: c.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: tone.withValues(alpha: .14),
                      child: Icon(badgeIcon(b.icon), size: 20, color: tone),
                    ),
                    if (b.count > 1)
                      PositionedDirectional(
                        top: -4,
                        end: -10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: tone,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '×${b.count}',
                            style: T.micro.copyWith(color: Colors.white),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  b.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: T.label.copyWith(fontSize: 12),
                ),
                Text(
                  fmtDayShort(b.earned.first),
                  maxLines: 1,
                  style: T.micro.copyWith(color: c.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

void _showBadge(BuildContext context, Medal b) {
  showAppSheet<void>(
    useRootNavigator: true,
    context: context,
    builder: (ctx) {
      final c = ctx.c;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(b.title),
              Text(nums(b.desc), style: T.meta.copyWith(color: c.ink2)),
              if (b.note != null) ...[
                const SizedBox(height: 4),
                Text(nums(b.note!), style: T.meta.copyWith(color: c.muted)),
              ],
              const SizedBox(height: 12),
              Text(
                b.count > 1 ? 'أخذته ${nums(b.count)} مرات' : 'أخذته مرة',
                style: T.label,
              ),
              const SizedBox(height: 6),
              for (final d in b.earned.take(8))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(
                    fmtDayLong(d),
                    style: T.meta.copyWith(color: c.muted),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
