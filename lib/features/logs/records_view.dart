import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../car/car_page.dart' show openCarPage;
import '../car/car_model.dart' show carOf;
import 'log_page.dart';
import 'logs.dart';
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
    final from = today.add(-(_range.days - 1));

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
              Icon(Icons.chevron_left, color: c.muted),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
      children: [
        if (all.isEmpty)
          MCard(
            child: Text(
              'لما تسجّل قراءة أو دواء أو نوم أو مؤقت، يطلع سجله هنا يوم بيوم، '
              'وتقدر تطلّع منه تقرير PDF.',
              style: T.meta.copyWith(color: c.muted),
            ),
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
          PrimaryButton(
            label: _busy ? 'نجهّز التقرير…' : 'طلّع تقرير PDF لكل سجلّاتي',
            onPressed: _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    try {
                      await shareLogReport(
                        all,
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
