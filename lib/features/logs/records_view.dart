import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../car/car_page.dart' show openCarPage;
import '../car/car_model.dart' show carOf;
import '../health/ranges.dart';
import 'log_page.dart';
import 'logs.dart';
import '../settings/plus_page.dart' show requirePlus;
import 'report_pdf.dart';

const _groupTitles = {
  'health': 'الصحة',
  'meds': 'الأدوية',
  'sleep': 'النوم',
  'habits': 'عاداتي',
  'work': 'الدوام',
  'car': 'السيارة',
};

/// «سجلّاتي»: كل شي سجّلته في مكان واحد، وتقرير شامل PDF.
class RecordsView extends ConsumerStatefulWidget {
  const RecordsView({super.key});
  @override
  ConsumerState<RecordsView> createState() => _RecordsViewState();
}

class _RecordsViewState extends ConsumerState<RecordsView> {
  var _range = LogRange.month;
  var _busy = false;

  /// سجلات شلتها من التقرير.
  final _off = <String>{};

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final data = ref.watch(appDataProvider);
    final today = ref.watch(todayProvider);
    final all = allSeries(data, health: healthLookupOf(data));
    final hasCar = carOf(data.meta) != null;
    final groups = <String, List<LogSeries>>{};
    for (final s in all) {
      (groups[s.group] ??= []).add(s);
    }
    final first = [
      for (final s in all)
        for (final p in s.points) p.date,
    ].fold<Day>(today, (a, b) => b.isBefore(a) ? b : a);
    final from = _range == LogRange.all ? first : today.add(-(_range.days - 1));
    final picked = all.where((s) => !_off.contains(s.id)).toList();
    // ملخص صحتك هالشهر: توزيع الوسوم.
    final monthFrom = today.add(-29);
    final healthRows = <(String, int, int, int)>[];
    for (final s in all.where((s) => s.health != null)) {
      final lv = [for (final p in s.between(monthFrom, today)) ?p.level];
      if (lv.isEmpty) continue;
      healthRows.add((
        s.title,
        (100 * lv.where((l) => l == ReadingLevel.normal).length / lv.length)
            .round(),
        lv
            .where(
              (l) =>
                  l == ReadingLevel.high ||
                  l == ReadingLevel.veryHigh ||
                  l == ReadingLevel.borderline,
            )
            .length,
        lv.where((l) => l == ReadingLevel.low).length,
      ));
    }

    Widget row(LogSeries s) {
      final last = s.last;
      final lastText = last == null
          ? 'لسا ما سجّلت'
          : '${s.kind == LogKind.entries ? s.points.firstWhere((p) => p.col == 'what', orElse: () => last).text ?? '' : cellText(s, last)} · ${fmtDayShort(last.date)}';
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: MCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          onTap: () => s.id == 'car'
              ? openCarPage(context)
              : openLogPage(context, id: s.id, title: s.title, icon: s.icon),
          child: Row(
            children: [
              IconSquare(iconFor(s.icon)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.title, style: T.cardTitle),
                    Text(
                      lastText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.meta.copyWith(color: c.muted),
                    ),
                  ],
                ),
              ),
              EnterChevron(color: c.muted),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
      children: [
        if (healthRows.isNotEmpty) ...[
          MCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('صحتك آخر 30 يوم', style: T.cardTitle),
                const SizedBox(height: 6),
                for (final r in healthRows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Expanded(child: Text(r.$1, style: T.meta)),
                        LevelChip(
                          HealthCheckKind.other,
                          ReadingLevel.normal,
                          text: nums('${r.$2}٪ طبيعي'),
                        ),
                        if (r.$3 > 0) ...[
                          const SizedBox(width: 4),
                          LevelChip(
                            HealthCheckKind.other,
                            ReadingLevel.high,
                            text: nums('${r.$3} مرتفع'),
                          ),
                        ],
                        if (r.$4 > 0) ...[
                          const SizedBox(width: 4),
                          LevelChip(
                            HealthCheckKind.other,
                            ReadingLevel.low,
                            text: nums('${r.$4} منخفض'),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (all.isEmpty)
          const EmptyHint(
            icon: Icons.history,
            title: 'سجلّاتك',
            when:
                'أول ما تسجّل شي (تمّ، قراءة، دواء، نوم) يطلع سجله هنا يوم بيوم، '
                'وتقدر تطلّع منه تقرير PDF.',
          ),
        for (final g in _groupTitles.keys)
          if (groups[g] != null) ...[
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 6),
              child: Text(
                _groupTitles[g]!,
                style: T.label.copyWith(color: c.muted),
              ),
            ),
            for (final s in groups[g]!) row(s),
          ],
        if (!hasCar) ...[
          const SizedBox(height: 4),
          MCard(
            dashed: true,
            onTap: () => openCarPage(context),
            child: Row(
              children: [
                Icon(Icons.directions_car_outlined, color: c.ink2),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('أضف سيارتك', style: T.cardTitle),
                      Text(
                        'الزيت والكفرات والاستمارة بمواعيدها',
                        style: T.meta.copyWith(color: c.muted),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.add, color: c.muted),
              ],
            ),
          ),
        ],
        if (all.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text('تقرير شامل', style: T.section.copyWith(color: c.ink)),
          const SizedBox(height: 8),
          Segmented<LogRange>(
            values: LogRange.values,
            labels: [for (final r in LogRange.values) r.label],
            selected: _range,
            onChanged: (r) => setState(() => _range = r),
          ),
          const SizedBox(height: 10),
          Text('وش يدخل في التقرير؟', style: T.label.copyWith(color: c.muted)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final s in all)
                FilterChip(
                  label: Text(s.title),
                  selected: !_off.contains(s.id),
                  onSelected: (on) =>
                      setState(() => on ? _off.remove(s.id) : _off.add(s.id)),
                ),
            ],
          ),
          const SizedBox(height: 10),
          PrimaryButton(
            label: _busy
                ? 'نجهّز التقرير…'
                : nums('طلّع تقرير PDF (${picked.length} سجل)'),
            onPressed: _busy || picked.isEmpty
                ? null
                : () async {
                    if (!requirePlus(context, ref)) return;
                    setState(() => _busy = true);
                    try {
                      await shareLogReport(
                        picked,
                        from: from,
                        to: today,
                        name: 'سجلّاتي',
                      );
                    } catch (_) {
                      if (context.mounted) {
                        toast(context, 'ما قدرنا نطلّع التقرير');
                      }
                    } finally {
                      if (mounted) setState(() => _busy = false);
                    }
                  },
          ),
          const SizedBox(height: 6),
          Text(
            nums(
              'من ${fmtDayShort(from)} إلى ${fmtDayShort(today)}. أرقامك كما سجّلتها، بدون تقييم طبي.',
            ),
            textAlign: TextAlign.center,
            style: T.meta.copyWith(color: c.muted),
          ),
        ],
      ],
    );
  }
}
