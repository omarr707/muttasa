import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';

/// تسجيل الوجبة: وين (بيتي/برّا) وكيف (خفيف/ثقيل) وملاحظة. بدون سعرات.
class MealLog {
  const MealLog({this.tags = const {}, this.note});
  final Set<String> tags;
  final String? note;
  bool get isEmpty => tags.isEmpty && (note == null || note!.isEmpty);

  Map<String, Object?> toJson() => {
    't': tags.toList(),
    if (note != null && note!.isNotEmpty) 'n': note,
  };
  factory MealLog.fromJson(Map<String, Object?> j) => MealLog(
    tags: {for (final x in (j['t'] as List?) ?? const []) x as String},
    note: j['n'] as String?,
  );
}

const mealTags = ['بيتي', 'برّا', 'خفيف', 'ثقيل'];

String _mealKey(Day d, String item) => 'meal.${d.key}.$item';

MealLog mealLogOf(Map<String, String> meta, Day d, String item) {
  final raw = meta[_mealKey(d, item)];
  if (raw == null || raw.isEmpty) return const MealLog();
  try {
    return MealLog.fromJson((jsonDecode(raw) as Map).cast<String, Object?>());
  } catch (_) {
    return const MealLog();
  }
}

/// سناك اليوم: (الدقيقة، الوصف).
List<(int, String)> snacksOf(Map<String, String> meta, Day d) {
  final raw = meta['snack.${d.key}'];
  if (raw == null || raw.isEmpty) return const [];
  try {
    return [
      for (final x in jsonDecode(raw) as List)
        ((x as Map)['m'] as int, x['t'] as String),
    ];
  } catch (_) {
    return const [];
  }
}

Future<void> _saveSnacks(WidgetRef ref, Day d, List<(int, String)> s) => ref
    .read(appDataProvider.notifier)
    .setMeta(
      'snack.${d.key}',
      jsonEncode([
        for (final (m, t) in s) {'m': m, 't': t},
      ]),
    );

/// سطر الشرائح تحت بطاقة الوجبة.
class MealLogRow extends ConsumerWidget {
  const MealLogRow({super.key, required this.item, required this.date});
  final PlanItem item;
  final Day date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final log = ref.watch(
      appDataProvider.select((d) => mealLogOf(d.meta, date, item.key)),
    );
    Future<void> save(MealLog l) async {
      final n = ref.read(appDataProvider.notifier);
      await n.setMeta(_mealKey(date, item.key), jsonEncode(l.toJson()));
      // التسجيل يعني إنك أكلت.
      if (!l.isEmpty && !item.isDoneLike) await n.markDone(date, item);
    }

    Widget chip(String label, bool on, VoidCallback onTap, {IconData? icon}) =>
        Material(
          color: on ? c.accentSoft : c.card,
          shape: StadiumBorder(side: BorderSide(color: on ? c.accent : c.line)),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 14, color: on ? c.accent : c.ink2),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    label,
                    style: T.label.copyWith(
                      fontSize: 12,
                      color: on ? c.accent : c.ink2,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 12, 10),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final t in mealTags)
            chip(t, log.tags.contains(t), () {
              final tags = {...log.tags};
              if (!tags.remove(t)) {
                // بيتي/برّا وخفيف/ثقيل: وحدة من كل زوج.
                final pair = switch (t) {
                  'بيتي' => 'برّا',
                  'برّا' => 'بيتي',
                  'خفيف' => 'ثقيل',
                  _ => 'خفيف',
                };
                tags
                  ..remove(pair)
                  ..add(t);
              }
              save(MealLog(tags: tags, note: log.note));
            }),
          chip(
            log.note?.isNotEmpty == true ? log.note! : 'ملاحظة',
            log.note?.isNotEmpty == true,
            () async {
              final ctrl = TextEditingController(text: log.note);
              final v = await showDialog<String>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: Text('ملاحظة على ${item.title}'),
                  content: TextField(
                    controller: ctrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'مثلًا: كبسة مع الأهل',
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('إلغاء'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
                      child: const Text('احفظ'),
                    ),
                  ],
                ),
              );
              ctrl.dispose();
              if (v != null) await save(MealLog(tags: log.tags, note: v));
            },
            icon: Icons.edit_outlined,
          ),
        ],
      ),
    );
  }
}

/// «+ سناك»: لمسة وحدة، مثل الماء.
Future<void> showSnackSheet(
  BuildContext context,
  WidgetRef ref,
  Day date,
) async {
  final ctrl = TextEditingController();
  const quick = ['تمر وقهوة', 'فاكهة', 'مكسرات', 'حلى', 'معجنات', 'زبادي'];
  final v = await showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        16 + MediaQuery.viewInsetsOf(ctx).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHeader('سناك', subtitle: 'تسجيل بس، بدون سعرات'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final q in quick)
                SmallButton(label: q, onTap: () => Navigator.pop(ctx, q)),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: ctrl,
            decoration: const InputDecoration(hintText: 'أو اكتب وش أكلت'),
            onSubmitted: (t) => Navigator.pop(ctx, t.trim()),
          ),
          const SizedBox(height: 12),
          PrimaryButton(
            label: 'سجّل',
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
          ),
        ],
      ),
    ),
  );
  ctrl.dispose();
  if (v == null || v.isEmpty) return;
  final now = ref.read(nowMinuteProvider);
  final today = ref.read(todayProvider);
  final m = date == today ? now : 16 * 60;
  final list = [...snacksOf(ref.read(appDataProvider).meta, date), (m, v)]
    ..sort((a, b) => a.$1.compareTo(b.$1));
  await _saveSnacks(ref, date, list);
}

/// سطر سناك في الجدول.
class SnackEntry {
  const SnackEntry(this.minute, this.text, this.index);
  final int minute;
  final String text;
  final int index;
}

class SnackTile extends ConsumerWidget {
  const SnackTile({super.key, required this.entry, required this.date});
  final SnackEntry entry;
  final Day date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: c.line),
        ),
        child: Row(
          children: [
            Icon(Icons.cookie_outlined, size: 18, color: c.ink2),
            const SizedBox(width: 8),
            Text('سناك', style: T.label.copyWith(fontSize: 13)),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '${entry.text} · ${nums(fmtTime(entry.minute))}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: T.meta.copyWith(color: c.muted),
              ),
            ),
            IconButton(
              tooltip: 'احذف',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.close, size: 16, color: c.muted),
              onPressed: () {
                final list = [...snacksOf(ref.read(appDataProvider).meta, date)]
                  ..removeAt(entry.index);
                _saveSnacks(ref, date, list);
              },
            ),
          ],
        ),
      ),
    );
  }
}
