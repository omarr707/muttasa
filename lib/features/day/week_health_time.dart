import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../lists/task_lists.dart' show taskListsProvider;
import 'fast_sheet.dart' show fastBrokeOf, fastDoneKey;
import 'fun.dart' show FunWeekCard;
import '../logs/log_page.dart' show openLogPage;
import '../logs/logs.dart' show seriesIdOf;
import 'health_sheet.dart'
    show healthKindOf, levelOfLog, readingText, readingValue;
import '../health/ranges.dart' show LevelChip, rangeContextOf;

const _prayerKeys = [
  'prayer:fajr',
  'prayer:dhuhr',
  'prayer:asr',
  'prayer:maghrib',
  'prayer:isha',
];
const _prayerShort = ['الفجر', 'الظهر', 'العصر', 'المغرب', 'العشاء'];

Widget _head(BuildContext context, IconData icon, String title, String? end) {
  final c = context.c;
  return Row(
    children: [
      Icon(icon, size: 18, color: c.ink2),
      const SizedBox(width: 8),
      Expanded(child: Text(title, style: T.cardTitle)),
      if (end != null) Text(nums(end), style: T.meta.copyWith(color: c.muted)),
    ],
  );
}

/// عمود أيام الأسبوع: حرف أول اليوم تحت كل عمود.
String _dayLetter(Day d) =>
    const {6: 'س', 7: 'ح', 1: 'ن', 2: 'ث', 3: 'ر', 4: 'خ', 5: 'ج'}[d.weekday]!;

/// «صحتي» هالأسبوع: الماء، الصلاة في وقتها، القراءات، الوجبات والصيام.
class HealthWeekSection extends ConsumerWidget {
  const HealthWeekSection({super.key, required this.date});
  final Day date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final engine = ref.watch(engineProvider);
    final today = ref.watch(todayProvider);
    final week = engine.week(date);
    final now = ref.watch(nowMinuteProvider);
    final past = week.where((p) => !p.date.isAfter(today)).toList();
    final cards = <Widget>[];

    // الماء: الأكواب من المل المسجّل (مثل شريحة الماء في يومي).
    final rc = engine
        .rulesOn(date)
        .map((r) => r.config)
        .whereType<RemindersConfig>()
        .firstOrNull;
    final goalMl = ref.watch(
      appDataProvider.select((d) => d.settings.waterGoalMl),
    );
    final logsW = ref.watch(appDataProvider.select((d) => d.logs));
    final per = rc == null ? 250 : (goalMl / rc.cups).round().clamp(1, 5000);
    final water = [
      for (final p in week)
        (
          p.date,
          rc == null
              ? p.lines.where((l) => l.kind == LineKind.water && l.done).length
              : waterMl(logsW[recordKey(p.date, 'water')]?.value) ~/ per,
          rc == null
              ? p.lines.where((l) => l.kind == LineKind.water).length
              : (p.lines.any((l) => l.kind == LineKind.water) ? rc.cups : 0),
        ),
    ];
    if (water.any((w) => w.$3 > 0)) {
      // متوسط الأيام اللي سجّلت فيها، مثل «الماء باليوم» فوق.
      final pastW = water.where((w) => !w.$1.isAfter(today) && w.$2 > 0);
      final avg = pastW.isEmpty
          ? 0
          : (pastW.fold(0, (a, w) => a + w.$2) / pastW.length).round();
      final target = water.map((w) => w.$3).fold(0, math.max);
      cards.add(
        MCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _head(
                context,
                Icons.water_drop_outlined,
                'الماء',
                'متوسط $avg من $target',
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 70,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final (d, done, total) in water)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Container(
                                height: total == 0
                                    ? 2
                                    : 2 + 50 * (done / math.max(1, target)),
                                decoration: BoxDecoration(
                                  color: d.isAfter(today)
                                      ? c.sunk
                                      : (done >= total && total > 0
                                            ? c.water
                                            : c.waterSoft),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _dayLetter(d),
                                style: T.micro.copyWith(
                                  color: d == today ? c.ink : c.muted,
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
          ),
        ),
      );
    }

    // الصلاة في وقتها: لمن يسجّلها بس، والقضاء واللي ما دخل وقته ما ينحسب.
    bool onTime(PlanItem i) =>
        i.log?.status == ItemStatus.done && i.log?.value != 1;
    final hasPrayers = week.any(
      (p) => p.items.any(
        (i) =>
            i.kind == ItemKind.prayer &&
            (i.counted || i.log?.status == ItemStatus.done),
      ),
    );
    if (hasPrayers) {
      var on = 0;
      var all = 0;
      for (final p in past) {
        for (final k in _prayerKeys) {
          final i =
              p.byKey(k) ??
              (k == 'prayer:dhuhr' ? p.byKey('prayer:jumuah') : null);
          if (i == null || i.status == ItemStatus.preJoin) continue;
          if (p.date == today && i.start > now && !onTime(i)) continue;
          all++;
          if (onTime(i)) on++;
        }
      }
      cards.add(
        MCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _head(
                context,
                Icons.mosque_outlined,
                'الصلاة في وقتها',
                '$on من $all',
              ),
              const SizedBox(height: 10),
              for (var r = 0; r < _prayerKeys.length; r++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 48,
                        child: Text(
                          _prayerShort[r],
                          style: T.micro.copyWith(color: c.muted),
                        ),
                      ),
                      for (final p in week)
                        Expanded(
                          child: Container(
                            height: 12,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              color: () {
                                final i =
                                    p.byKey(_prayerKeys[r]) ??
                                    (r == 1 ? p.byKey('prayer:jumuah') : null);
                                if (i == null || p.date.isAfter(today)) {
                                  return c.sunk;
                                }
                                return onTime(i) ? c.good : c.line;
                              }(),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    }

    // القراءات: آخر قراءة لكل متابعة، بدون تقييم.
    final logs = ref.watch(appDataProvider.select((d) => d.logs));
    final readings = <String, (String, int)>{};
    final series = <String, List<double>>{};
    final ids = <String, (String, String)>{};
    final lastLog = <String, (HealthCheckKind, ItemLog?)>{};
    for (final p in past) {
      for (final i in p.items) {
        final k = healthKindOf(i);
        if (k == null || !k.hasReading) continue;
        final log = logs[recordKey(p.date, i.key)];
        final t = readingText(k, log);
        if (t == null) continue;
        final v = log?.value;
        if (v != null) {
          (series[i.title] ??= []).add(readingValue(k, v)!.toDouble());
        }
        final prev = readings[i.title];
        readings[i.title] = (t, (prev?.$2 ?? 0) + 1);
        ids[i.title] = (seriesIdOf(i), i.icon);
        lastLog[i.title] = (k, log);
      }
    }
    if (readings.isNotEmpty) {
      cards.add(
        MCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _head(context, Icons.monitor_heart_outlined, 'القراءات', null),
              const SizedBox(height: 2),
              // كل قراءة سطر يفتح صفحة سجلها الموحدة (نفس «سجلّاتي»).
              for (final e in readings.entries)
                InkWell(
                  onTap: () => openLogPage(
                    context,
                    id: ids[e.key]!.$1,
                    title: e.key,
                    icon: ids[e.key]!.$2,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                e.key,
                                style: T.cardTitle.copyWith(fontSize: 14),
                              ),
                              Text(
                                nums(
                                  'آخر قراءة ${e.value.$1} · ${e.value.$2} هالأسبوع',
                                ),
                                style: T.meta.copyWith(color: c.muted),
                              ),
                            ],
                          ),
                        ),
                        if (levelOfLog(
                              lastLog[e.key]!.$1,
                              lastLog[e.key]!.$2,
                              rangeContextOf(ref.read(appDataProvider)),
                            )
                            case final lv?)
                          LevelChip(lastLog[e.key]!.$1, lv),
                        if ((series[e.key]?.length ?? 0) > 1)
                          SizedBox(
                            height: 28,
                            width: 64,
                            child: CustomPaint(
                              painter: _Spark(series[e.key]!, c.accent),
                            ),
                          ),
                        const EnterChevron(),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 4),
              Text(
                'تسجيل فقط. أي تقييم عند طبيبك.',
                style: T.micro.copyWith(color: c.muted),
              ),
            ],
          ),
        ),
      );
    }

    // الوجبات والصيام.
    var meals = 0;
    var mealsAll = 0;
    var fastDays = 0;
    final metaF = ref.watch(appDataProvider.select((d) => d.meta));
    for (final p in past) {
      // التذكير بس (بدون تأكيد) ما نقول عنه «أكلت».
      final m = p.items.where(
        (i) =>
            i.kind == ItemKind.meal &&
            (i.counted || i.log?.status == ItemStatus.done) &&
            i.status != ItemStatus.preJoin &&
            (p.date != today || i.isDoneLike || i.end <= now),
      );
      mealsAll += m.length;
      meals += m.where((i) => i.log?.status == ItemStatus.done).length;
      // الصيام: يوم كسره ما ينحسب، واليوم ينحسب لو قال «نفّذته».
      final fasted = metaF.containsKey(fastDoneKey(p.date));
      if (fasted ||
          p.date != today &&
              p.rails.any((r) => r.kind == RailKind.fast) &&
              fastBrokeOf(metaF, p.date) == null) {
        fastDays++;
      }
    }
    final snacks = ref.watch(
      appDataProvider.select(
        (d) => past
            .map((p) => d.meta['snack.${p.date.key}'])
            .where((x) => x != null && x.length > 2)
            .length,
      ),
    );
    if (mealsAll > 0 || fastDays > 0) {
      cards.add(
        MCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _head(
                context,
                Icons.restaurant_outlined,
                'الوجبات والصيام',
                null,
              ),
              const SizedBox(height: 6),
              Text(
                nums(
                  [
                    if (mealsAll > 0) '$meals من $mealsAll وجبة',
                    if (snacks > 0) 'سناك في $snacks أيام',
                    if (fastDays > 0) 'صيام متقطع $fastDays أيام',
                  ].join(' · '),
                ),
                style: T.meta.copyWith(color: c.ink2),
              ),
            ],
          ),
        ),
      );
    }

    if (cards.isEmpty) return const SizedBox.shrink();
    return _Section(title: 'صحتي', cards: cards);
  }
}

/// «وقتي» هالأسبوع: الدوام، التواصل، الادخار والقوائم.
class TimeWeekSection extends ConsumerWidget {
  const TimeWeekSection({super.key, required this.date});
  final Day date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final engine = ref.watch(engineProvider);
    final today = ref.watch(todayProvider);
    final now = ref.watch(nowMinuteProvider);
    final week = engine.week(date);
    final cards = <Widget>[];

    // الدوام: الساعات الفعلية لين الحين، ومتوسط الوصول للمرن.
    final perDay = <(Day, int)>[];
    final arrivals = <int>[];
    final overrides = ref.watch(appDataProvider.select((d) => d.overrides));
    var early = 0;
    for (final p in week) {
      var mins = 0;
      for (final i in p.items.where((i) => i.kind == ItemKind.work)) {
        if (p.date.isAfter(today)) continue;
        final end = p.date == today ? math.min(i.end, now) : i.end;
        if (end <= i.start) continue;
        var m = end - i.start;
        final b = i.workBreak;
        if (b != null && end > b.start) m -= math.min(end, b.end) - b.start;
        mins += m;
      }
      perDay.add((p.date, mins));
      final a = engine.arrivedAt(p.date);
      if (a != null) arrivals.add(a);
      final left = overrides[recordKey(p.date, workLeaveKey)]?.start;
      if (left != null && !p.date.isAfter(today)) {
        final w = engine
            .rulesOn(p.date)
            .map((r) => r.config)
            .whereType<WorkConfig>()
            .firstOrNull;
        if (w != null && w.flexible) {
          final start = a ?? engine.usualArrival(p.date, w);
          if (left < start + w.flexMinutes + w.breakMinutes) early++;
        } else {
          early++;
        }
      }
    }
    final workTotal = perDay.fold(0, (a, d) => a + d.$2);
    final hasWork = week.any(
      (p) => p.items.any((i) => i.kind == ItemKind.work),
    );
    if (hasWork) {
      final maxM = perDay.map((d) => d.$2).fold(1, math.max);
      cards.add(
        MCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _head(
                context,
                Icons.work_outline,
                'الدوام',
                fmtDurShort(workTotal),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 64,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final (d, m) in perDay)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Container(
                                height: 2 + 44 * (m / maxM),
                                decoration: BoxDecoration(
                                  color: m == 0 ? c.sunk : c.accentSoft,
                                  border: m == 0
                                      ? null
                                      : Border.all(color: c.accent),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _dayLetter(d),
                                style: T.micro.copyWith(
                                  color: d == today ? c.ink : c.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (arrivals.isNotEmpty || early > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    nums(
                      [
                        if (arrivals.isNotEmpty)
                          'متوسط الوصول ${fmtTime((arrivals.reduce((a, b) => a + b) / arrivals.length / 5).round() * 5)}',
                        if (early == 1) 'طلعت بدري مرة',
                        if (early == 2) 'طلعت بدري مرتين',
                        if (early > 2) 'طلعت بدري $early مرات',
                      ].join(' · '),
                    ),
                    style: T.meta.copyWith(color: c.muted),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    // الترفيه.
    cards.add(const FunWeekCard());

    // التواصل.
    final people = <String>{};
    var contacts = 0;
    var calls = 0;
    var visits = 0;
    for (final p in week.where((p) => !p.date.isAfter(today))) {
      for (final i in p.items.where(
        (i) => i.category == 'contacts' && i.isDoneLike,
      )) {
        contacts++;
        people.add(i.personId ?? i.title);
        if (i.icon == 'call') calls++;
        if (i.icon == 'visit') visits++;
      }
    }
    if (contacts > 0) {
      cards.add(
        MCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _head(
                context,
                Icons.forum_outlined,
                'التواصل',
                '$contacts هالأسبوع',
              ),
              const SizedBox(height: 4),
              Text(
                nums(
                  [
                    people.length == 1 ? 'شخص واحد' : '${people.length} أشخاص',
                    if (calls > 0) '$calls اتصالات',
                    if (visits > 0) '$visits زيارات',
                    if (contacts - calls - visits > 0)
                      '${contacts - calls - visits} رسائل',
                  ].join(' · '),
                ),
                style: T.meta.copyWith(color: c.ink2),
              ),
            ],
          ),
        ),
      );
    }

    // الادخار والقوائم.
    final lists = ref.watch(taskListsProvider).where((l) => l.hasCost);
    final currency = ref.watch(
      appDataProvider.select((d) => d.profile?.currency ?? 'ريال'),
    );
    final paid = lists.fold(0, (a, l) => a + l.paid);
    final total = lists.fold(0, (a, l) => a + l.total);
    final savLogs = ref.watch(appDataProvider.select((d) => d.logs));
    final savedItems = [
      for (final p in week.where((p) => !p.date.isAfter(today)))
        for (final i in p.items)
          if (i.kind == ItemKind.savings && i.isDoneLike) (p.date, i),
    ];
    final saved = savedItems.length;
    final savedAmount = savedItems.fold(
      0,
      (a, e) => a + (savLogs[recordKey(e.$1, e.$2.key)]?.value ?? 0),
    );
    if (total > 0 || saved > 0) {
      cards.add(
        MCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _head(context, Icons.savings_outlined, 'الادخار والقوائم', null),
              const SizedBox(height: 4),
              Text(
                nums(
                  [
                    if (savedAmount > 0)
                      'ادخرت ${fmtThousands(savedAmount)} $currency'
                    else if (saved > 0)
                      'سجّلت الادخار',
                    if (total > 0)
                      'دفعت ${fmtThousands(paid)} من ${fmtThousands(total)} $currency في قوائمك',
                  ].join(' · '),
                ),
                style: T.meta.copyWith(color: c.ink2),
              ),
            ],
          ),
        ),
      );
    }

    if (cards.isEmpty) return const SizedBox.shrink();
    return _Section(title: 'وقتي', cards: cards);
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.cards});
  final String title;
  final List<Widget> cards;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(title),
        for (final w in cards)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: w),
      ],
    ),
  );
}

/// خط بسيط للقراءات (بدون محاور ولا تقييم).
class _Spark extends CustomPainter {
  _Spark(this.values, this.color);
  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final lo = values.reduce(math.min);
    final hi = values.reduce(math.max);
    final span = hi - lo == 0 ? 1.0 : hi - lo;
    final n = values.length;
    Offset pt(int k) => Offset(
      // من اليمين لليسار مع اتجاه الواجهة.
      size.width - 4 - (size.width - 8) * k / (n - 1),
      size.height - 4 - (size.height - 8) * (values[k] - lo) / span,
    );
    final path = Path()..moveTo(pt(0).dx, pt(0).dy);
    for (var k = 1; k < n; k++) {
      path.lineTo(pt(k).dx, pt(k).dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
    final dot = Paint()..color = color;
    for (var k = 0; k < n; k++) {
      canvas.drawCircle(pt(k), k == n - 1 ? 3.5 : 2, dot);
    }
  }

  @override
  bool shouldRepaint(_Spark old) => old.values != values || old.color != color;
}
