import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';

/// «كم أخذ فعلًا؟»: نشاط بمؤقت خلص وقته بدون «انتهيت»، فانتهى لحاله عند
/// بدايته + مدته، ونسأل عن المدة الحقيقية (الافتراضي = المخطط).
class AskDurationCards extends ConsumerWidget {
  const AskDurationCards({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final logs = ref.watch(appDataProvider.select((d) => d.logs));
    final asks = <(Day, String, String, int)>[];
    for (final e in meta.entries) {
      if (!e.key.startsWith('askdur|') || e.value.isEmpty) continue;
      final parts = e.key.split('|');
      if (parts.length < 3) continue;
      final d = Day.parse(parts[1]);
      final key = parts.sublist(2).join('|');
      final l = logs[recordKey(d, key)];
      final planned = l == null
          ? 30
          : ((l.plannedEnd ?? 0) - (l.plannedStart ?? 0)).clamp(5, 600);
      asks.add((d, key, e.value, planned));
    }
    if (asks.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        for (final (d, key, title, planned) in asks)
          _AskCard(date: d, itemKey: key, title: title, planned: planned),
      ],
    );
  }
}

class _AskCard extends ConsumerStatefulWidget {
  const _AskCard({
    required this.date,
    required this.itemKey,
    required this.title,
    required this.planned,
  });
  final Day date;
  final String itemKey;
  final String title;
  final int planned;
  @override
  ConsumerState<_AskCard> createState() => _AskCardState();
}

class _AskCardState extends ConsumerState<_AskCard> {
  late int _min = widget.planned;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ctrl = ref.read(appDataProvider.notifier);
    Widget step(IconData i, int d) => IconButton(
      visualDensity: VisualDensity.compact,
      icon: Icon(i, size: 18, color: c.accent),
      onPressed: _min + d < 1 ? null : () => setState(() => _min += d),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(R.md),
          border: Border.all(color: c.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'خلص وقت «${widget.title}». كم أخذ فعلًا؟',
              style: T.cardTitle.copyWith(fontSize: 14),
            ),
            Text(
              'ما ضغطت «انتهيت» فسجّلناه ${fmtDuration(widget.planned)} مثل المخطط.',
              style: T.meta.copyWith(color: c.muted),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                step(Icons.remove, -5),
                Text(fmtDuration(_min), style: T.section),
                step(Icons.add, 5),
                const Spacer(),
                SmallButton(
                  label: 'احفظ',
                  primary: true,
                  onTap: () =>
                      ctrl.setActualMinutes(widget.date, widget.itemKey, _min),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
