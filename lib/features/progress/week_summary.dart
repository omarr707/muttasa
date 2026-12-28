import 'package:flutter/material.dart';
import '../shop/shop_model.dart';
import '../shop/shop_page.dart' show openShopPage;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/repository.dart';
import '../../state/providers.dart';
import '../logs/log_page.dart';
import '../logs/logs.dart';

// ---------------------------------------------------------------------------
// «ملخص أسبوعك» و«لاحظنا» و«أقوى وأضعف» في «إنجازي».
// «لاحظنا» يربط شيئين بعد أسبوعين من البيانات. ملاحظة فقط، بدون نصيحة.
// ---------------------------------------------------------------------------

/// قيمة كل يوم في سلسلة (مجموع أو متوسط).
Map<Day, double> dailyOf(LogSeries s, {bool average = false}) {
  final sum = <Day, double>{};
  final n = <Day, int>{};
  for (final p in s.points) {
    if (p.missed) continue;
    final v = (amountOf(s, p) ?? 1).toDouble();
    sum[p.date] = (sum[p.date] ?? 0) + v;
    n[p.date] = (n[p.date] ?? 0) + 1;
  }
  if (!average) return sum;
  return {for (final e in sum.entries) e.key: e.value / n[e.key]!};
}

/// «لاحظنا»: جمل قصيرة تربط شيئين، لو الفرق واضح والأيام كافية.
List<String> insightsOf(AppData data, Day today, {HealthLookup? health}) {
  final all = allSeries(data, health: health);
  LogSeries? byId(String id) => all.where((s) => s.id == id).firstOrNull;
  final from = today.add(-41);
  bool inRange(Day d) => !d.isBefore(from) && !d.isAfter(today);
  final out = <String>[];

  // يقارن متوسط [target] بين أيام فيها الشرط وأيام بدونه.
  (double, double)? compare(
    Map<Day, double> target,
    bool Function(Day d) cond, {
    required Set<Day> known,
  }) {
    final yes = <double>[], no = <double>[];
    for (final e in target.entries) {
      if (!inRange(e.key) || !known.contains(e.key)) continue;
      (cond(e.key) ? yes : no).add(e.value);
    }
    if (yes.length < 4 || no.length < 4) return null;
    double avg(List<double> l) => l.reduce((a, b) => a + b) / l.length;
    return (avg(yes), avg(no));
  }

  final sleep = byId('sleep');
  final mood = byId('mood');
  final moods = mood == null ? <Day, double>{} : dailyOf(mood, average: true);
  final sleepMin = sleep == null ? <Day, double>{} : dailyOf(sleep);

  // 1) النوم والمزاج: الليلة محفوظة بيوم بدايتها، فنوم «اليوم» = ليلة أمس.
  if (moods.isNotEmpty && sleepMin.isNotEmpty) {
    final r = compare(
      moods,
      (d) => (sleepMin[d.prev] ?? 0) >= 7 * 60,
      known: {for (final d in sleepMin.keys) d.next},
    );
    if (r != null && r.$1 - r.$2 >= .5) {
      out.add('أيام نومك 7 ساعات وأكثر، مزاجك أحسن.');
    }
  }

  // 2) الحركة: أيام الرياضة أو المشي.
  final move = all.where(
    (s) =>
        (s.group == 'habits' || s.group == 'sport') &&
        (s.group == 'sport' ||
            s.icon == 'sport' ||
            s.icon == 'walk' ||
            s.id.contains('walk') ||
            s.id.contains('sport')),
  );
  final moveDays = {
    for (final s in move)
      for (final p in s.points)
        if (!p.missed) p.date,
  };
  if (moveDays.length >= 4) {
    final everyDay = {for (var d = from; !d.isAfter(today); d = d.next) d};
    if (moods.isNotEmpty) {
      final r = compare(moods, moveDays.contains, known: everyDay);
      if (r != null && r.$1 - r.$2 >= .5) {
        out.add('بالأيام اللي تحركت فيها، مزاجك أعلى.');
      }
    }
    // السكر الصايم.
    for (final s in all.where((s) => s.health == HealthCheckKind.glucose)) {
      final fasting = <Day, List<double>>{};
      for (final p in s.points) {
        if (p.v == null || p.sub != 'صايم') continue;
        (fasting[p.date] ??= []).add(p.v!.toDouble());
      }
      final daily = {
        for (final e in fasting.entries)
          e.key: e.value.reduce((a, b) => a + b) / e.value.length,
      };
      // اليوم اللي قبله تحرّكت؟
      final r = compare(
        daily,
        (d) => moveDays.contains(d.prev),
        known: everyDay,
      );
      if (r != null && r.$2 - r.$1 >= 5) {
        out.add('سكرك الصايم أقل بعد الأيام اللي تحركت فيها.');
      }
      break;
    }
  }

  // 3) نوم آخر أسبوعين قليل.
  final recent = [
    for (final e in sleepMin.entries)
      if (!e.key.isBefore(today.add(-14)) && !e.key.isAfter(today)) e.value,
  ];
  if (out.length < 2 && recent.length >= 5) {
    final avgSleep = recent.reduce((a, b) => a + b) / recent.length;
    if (avgSleep < 6.5 * 60) {
      out.add(
        nums(
          'متوسط نومك آخر أسبوعين ${fmtDurShort(avgSleep.round())}، أقل من 7 ساعات.',
        ),
      );
    }
  }
  return out.take(3).toList();
}

class WeekSummary extends ConsumerWidget {
  const WeekSummary({super.key, required this.date});
  final Day date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final data = ref.watch(appDataProvider);
    final today = ref.watch(todayProvider);
    final engine = ref.watch(engineProvider);
    final health = healthLookupOf(data);
    final all = allSeries(data, health: health);
    final from = today.add(-6);

    // ملخص الأسبوع من السجلات.
    final tiles =
        <(String, String, String, String)>[]; // (عنوان، رقم، id، أيقونة)
    void add(LogSeries s, String label) {
      final pts = s.between(from, today);
      if (pts.isEmpty) return;
      final h = headlineOf(s, pts, 7);
      // الرقم مع وحدته (٠٫٥ لتر، ٣٢ صفحة) بدل رقم بلا معنى.
      final unit = s.unit != null && h.$2.startsWith(s.unit!)
          ? ' ${s.unit}'
          : '';
      tiles.add((label, '${h.$1}$unit', s.id, s.icon));
    }

    for (final s in all) {
      if (tiles.length >= 6) break;
      if (s.id == 'sleep') add(s, 'متوسط النوم');
      if (s.id == 'mood') add(s, 'المزاج');
      if (s.id == 'water') add(s, 'الماء باليوم');
      if (s.id.startsWith('quit:')) add(s, s.title);
      if (s.unit == 'صفحة') add(s, s.title);
      if (s.kind == LogKind.minutes &&
          (s.group == 'habits' || s.group == 'sport')) {
        add(s, s.title);
      }
    }

    // أقوى وأضعف من خطط آخر 14 يوم.
    final now = ref.watch(nowMinuteProvider);
    final per = <String, (int, int)>{};
    for (var d = today.add(-13); !d.isAfter(today); d = d.next) {
      for (final i in engine.day(d).items) {
        if (i.optional && !i.isDoneLike) continue;
        // نفس حساب الدائرة: بدون المؤجل واللي قبل ما تبدأ معنا.
        if (!countsSoFar(i, d, today, now)) continue;
        final name = i.category == 'contacts' ? 'التواصل' : i.title;
        final cur = per[name] ?? (0, 0);
        per[name] = (cur.$1 + (i.isDoneLike ? 1 : 0), cur.$2 + 1);
      }
    }
    final ranked = per.entries.where((e) => e.value.$2 >= 3).toList()
      ..sort(
        (a, b) => (b.value.$1 / b.value.$2).compareTo(a.value.$1 / a.value.$2),
      );
    // أقوى وأضعف: نسبة اللي سوّيته من المخطط له، لكل نشاط.
    final best = ranked.isEmpty
        ? null
        : (ranked.first.key, ranked.first.value.$1, ranked.first.value.$2);
    final worst = ranked.length < 2
        ? null
        : (ranked.last.key, ranked.last.value.$1, ranked.last.value.$2);
    final notes = insightsOf(data, today, health: health);

    // المصاريف: سطر واحد «صرفت 480 من 500» (الميزانيات الأسبوعية).
    // الميزانية تنقارن بصرف قوائمها هي بس، ومن بداية أسبوعها.
    final spends = shopSpendsOf(data.meta);
    final budgeted = shopListsOf(
      data.meta,
    ).where((l) => l.repeat == ShopRepeat.weekly && l.budget != null).toList();
    final weekBudget = budgeted.fold<int>(0, (a, l) => a + l.budget!);
    final inBudget = budgeted.fold<int>(
      0,
      (a, l) => a + spentIn(l, spends, today),
    );
    final spent = inBudget > 0
        ? inBudget
        : spends
              .where(
                (x) =>
                    x.amount != null &&
                    !x.date.isBefore(from) &&
                    !x.date.isAfter(today),
              )
              .fold<int>(0, (a, x) => a + x.amount!);

    final joined = data.profile == null
        ? 0
        : today.difference(data.profile!.joinDay);
    if (tiles.isEmpty && notes.isEmpty && best == null && spent == 0) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: EmptyHint(
          icon: Icons.insights_outlined,
          title: 'ملخص أسبوعك',
          when: joined < 3
              ? 'بعد ${nums(3)} أيام من التسجيل يطلع هنا ملخص أسبوعك، '
                    'وبعد أسبوعين نبدأ نلاحظ أشياء في يومك.'
              : 'سجّل من بطاقات يومي (تمّ، كم قريت، قراءة…) ويطلع هنا ملخصها.',
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (tiles.isNotEmpty) ...[
            const SectionTitle('آخر 7 أيام'),
            // صفوف تملأ العرض: 1 كامل، 2 نص نص، 3 أثلاث، 4 = 2+2، 5 = 3+2.
            for (final row in _rows(tiles.length))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SizedBox(
                  height: 92,
                  child: Row(
                    children: [
                      for (final (k, t) in [
                        for (final x in row) (x, tiles[x]),
                      ]) ...[
                        if (k != row.first) const SizedBox(width: 8),
                        Expanded(
                          child: MCard(
                            padding: const EdgeInsets.all(10),
                            onTap: () => openLogPage(
                              context,
                              id: t.$3,
                              title: t.$1,
                              icon: t.$4,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Icon(iconFor(t.$4), size: 18, color: c.ink2),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: AlignmentDirectional.centerStart,
                                  child: Text(t.$2, style: T.cardTitle),
                                ),
                                Text(
                                  t.$1,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: T.micro.copyWith(color: c.muted),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
          if (spent > 0) ...[
            const SizedBox(height: 4),
            MCard(
              onTap: () => openShopPage(context),
              child: Row(
                children: [
                  Icon(Icons.shopping_cart_outlined, size: 20, color: c.ink2),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      inBudget > 0
                          ? 'صرفت ${budgetText(spent, weekBudget)} هالأسبوع'
                          : 'صرفت ${money(spent)} في آخر 7 أيام',
                      style: T.body.copyWith(color: c.ink),
                    ),
                  ),
                  EnterChevron(color: c.muted),
                ],
              ),
            ),
          ],
          if (notes.isEmpty && joined < 14) ...[
            const SizedBox(height: 12),
            EmptyHint(
              icon: Icons.insights,
              title: 'لاحظنا',
              when: nums(
                'بعد ${14 - joined} يوم نبدأ نلاحظ أشياء من سجلّك '
                '(مثل: نومك وأثره على يومك).',
              ),
            ),
          ],
          if (notes.isNotEmpty) ...[
            const SizedBox(height: 12),
            MCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.insights, size: 18, color: c.accent),
                      const SizedBox(width: 6),
                      Text(
                        'لاحظنا',
                        style: T.cardTitle.copyWith(color: c.accent),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  for (final n in notes)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(n, style: T.meta.copyWith(color: c.ink)),
                    ),
                  Text(
                    'ملاحظات من سجلّك، مو نصيحة طبية.',
                    style: T.micro.copyWith(color: c.muted),
                  ),
                ],
              ),
            ),
          ],
          if (best != null) ...[
            const SizedBox(height: 12),
            MCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('أقوى وأضعف (آخر أسبوعين)', style: T.cardTitle),
                  const SizedBox(height: 6),
                  _rankRow(context, Icons.trending_up, c.good, best),
                  if (worst != null && worst.$1 != best.$1)
                    _rankRow(context, Icons.trending_down, c.coral, worst),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _rankRow(
    BuildContext context,
    IconData icon,
    Color color,
    (String, int, int) r,
  ) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(child: Text(r.$1, style: T.meta)),
        Text(
          nums('${r.$2} من ${r.$3}'),
          style: T.meta.copyWith(color: context.c.muted),
        ),
      ],
    ),
  );
}

/// تقسيم المربعات على صفوف بدون فراغ في آخر صف.
List<List<int>> _rows(int n) {
  final sizes = n <= 3
      ? [n]
      : n == 4
      ? [2, 2]
      : [3, n - 3];
  final out = <List<int>>[];
  var i = 0;
  for (final k in sizes) {
    out.add([for (var j = 0; j < k; j++) i + j]);
    i += k;
  }
  return out;
}
