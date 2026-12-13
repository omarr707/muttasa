import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/library.dart';
import '../../state/providers.dart';
import 'labels.dart';
import 'preview.dart';
import 'rule_editors.dart';

/// أعمال البيت بالترتيب اللي يمشي فيه الأسبوع.
const homePlanKeys = [
  'habit:mealprep',
  'habit:dinnerprep',
  'habit:groceries',
  'habit:laundry',
  'habit:ironing',
  'habit:cleaning',
  'car:wash',
  'habit:metime',
];

/// «خطة البيت»: كل أعمال البيت في صفحة وحدة، كم تاخذ من أسبوعك، وتضيف أو
/// تعدّل أي وحدة منها.
class HomePlanPage extends ConsumerWidget {
  const HomePlanPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final engine = ref.watch(engineProvider);
    final rules = {
      for (final r in engine.rulesOn(today, includePaused: true)) r.key: r,
    };
    final entries = [
      for (final k in homePlanKeys)
        ?libraryEntries.where((e) => e.key == k).firstOrNull,
    ];
    var weekly = 0.0;
    for (final e in entries) {
      final cfg = rules[e.key]?.config;
      if (cfg is FlexConfig) {
        weekly += cfg.timesPerMonth * 7 / 30 * cfg.duration;
      }
    }
    final added = entries.where((e) => rules.containsKey(e.key)).length;
    return Scaffold(
      appBar: AppBar(title: const Text('خطة البيت')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
        children: [
          MCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  added == 0
                      ? 'رتّب أعمال البيت مرة وحدة'
                      : nums(
                          '$added من ${entries.length} · ${fmtDurShort(weekly.round())} بالأسبوع',
                        ),
                  style: T.cardTitle,
                ),
                const SizedBox(height: 4),
                Text(
                  'نوزّعها على أيامك الفاضية، وتطلع في يومي بوقتها. '
                  'الوجبات نفسها تبقى تذكير، والتحضير هو اللي ينحسب.',
                  style: T.meta.copyWith(color: c.muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          for (final e in entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _Row(entry: e, rule: rules[e.key]),
            ),
        ],
      ),
    );
  }
}

class _Row extends ConsumerWidget {
  const _Row({required this.entry, required this.rule});
  final LibraryEntry entry;
  final Rule? rule;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final cfg = rule?.config;
    Future<void> edit() async {
      final next = await editRuleConfig(
        context,
        cfg ?? entry.build(),
        weekend: ref.read(appDataProvider).profile!.weekend,
      );
      if (next != null && context.mounted) {
        await saveWithPreview(context, ref, rule, next, key: entry.key);
      }
    }

    return MCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      onTap: rule == null ? null : edit,
      child: Row(
        children: [
          IconSquare(iconFor(entry.icon)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(entry.title, style: T.cardTitle),
                Text(
                  cfg is FlexConfig
                      ? nums(
                          '${recurrenceLabel(cfg.recurrence)} · ${fmtDurShort(cfg.duration)}',
                        )
                      : entry.description,
                  style: T.meta.copyWith(color: c.muted),
                ),
              ],
            ),
          ),
          if (rule == null)
            PillButton(label: 'أضف', dense: true, onPressed: edit)
          else
            EnterChevron(color: c.muted),
        ],
      ),
    );
  }
}
