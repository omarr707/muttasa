import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../../core/app_sheet.dart';

/// أنواع المشروب. الماء بس يدخل في هدف الماء؛ الباقي يتسجّل في يومك.
const drinkTypes = [
  ('water', 'ماء', Icons.water_drop_outlined),
  ('coffee', 'قهوة', Icons.coffee_outlined),
  ('tea', 'شاي', Icons.emoji_food_beverage_outlined),
  ('juice', 'عصير', Icons.local_bar_outlined),
  ('milk', 'حليب', Icons.local_drink_outlined),
  ('other', 'غيره', Icons.local_cafe_outlined),
];

(String, String, IconData) drinkType(String id) =>
    drinkTypes.firstWhere((t) => t.$1 == id, orElse: () => drinkTypes.last);

String _key(Day d) => 'drink.${d.key}';

/// المشروبات غير الماء: (الدقيقة، النوع، المل).
List<(int, String, int)> drinksOf(Map<String, String> meta, Day d) {
  final raw = meta[_key(d)];
  if (raw == null || raw.isEmpty) return const [];
  try {
    return [
      for (final x in jsonDecode(raw) as List)
        ((x as Map)['m'] as int, x['t'] as String, x['ml'] as int),
    ];
  } catch (_) {
    return const [];
  }
}

Future<void> saveDrinks(WidgetRef ref, Day d, List<(int, String, int)> list) {
  final sorted = [...list]..sort((a, b) => a.$1.compareTo(b.$1));
  return ref
      .read(appDataProvider.notifier)
      .setMeta(
        _key(d),
        sorted.isEmpty
            ? ''
            : jsonEncode([
                for (final x in sorted) {'m': x.$1, 't': x.$2, 'ml': x.$3},
              ]),
      );
}

/// يسجّل مشروب غير الماء الحين.
Future<void> addDrink(WidgetRef ref, Day d, String type, int ml, int minute) {
  final before = drinksOf(ref.read(appDataProvider).meta, d);
  return saveDrinks(ref, d, [...before, (minute, type, ml)]);
}

/// سطر مشروب في يومي (الماء من شرباته، والباقي من سجل المشروبات).
class DrinkEntry {
  const DrinkEntry(this.minute, this.type, this.ml, this.index);
  final int minute;
  final String type;
  final int ml;

  /// ترتيبه في قائمته (شربات الماء أو المشروبات).
  final int index;
  bool get isWater => type == 'water';
}

List<DrinkEntry> drinkEntriesOf(
  Map<String, String> meta,
  List<(int, int)> sips,
  Day d,
) => [
  for (final (k, s) in sips.indexed) DrinkEntry(s.$1, 'water', s.$2, k),
  for (final (k, x) in drinksOf(meta, d).indexed)
    DrinkEntry(x.$1, x.$2, x.$3, k),
]..sort((a, b) => a.minute.compareTo(b.minute));

/// سطر خفيف مكتمل في يومي؛ الضغط يفتح التعديل (الوقت، الكمية، الحذف).
class DrinkTile extends ConsumerWidget {
  const DrinkTile({super.key, required this.entry, required this.date});
  final DrinkEntry entry;
  final Day date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final t = drinkType(entry.type);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Material(
        color: c.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: c.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => showDrinkEdit(context, ref, date, entry),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            child: Row(
              children: [
                Icon(t.$3, size: 18, color: entry.isWater ? c.water : c.ink2),
                const SizedBox(width: 8),
                Text(t.$2, style: T.label.copyWith(fontSize: 13)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    nums('${entry.ml} مل · ${fmtTime(entry.minute)}'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.meta.copyWith(color: c.muted),
                  ),
                ),
                Icon(Icons.check_circle, size: 16, color: c.good),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

const _editAmounts = [150, 250, 330, 500];

/// تعديل مشروب مسجّل: الكمية، الوقت، أو الحذف.
Future<void> showDrinkEdit(
  BuildContext context,
  WidgetRef ref,
  Day date,
  DrinkEntry e,
) async {
  var ml = e.ml;
  var minute = e.minute;
  final t = drinkType(e.type);
  final res = await showAppSheet<String>(
    context: context,
    useRootNavigator: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(t.$2, subtitle: nums('$ml مل · ${fmtTime(minute)}')),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final a in {..._editAmounts, e.ml})
                    ChoiceChip(
                      label: Text(nums('$a مل')),
                      selected: ml == a,
                      showCheckmark: false,
                      onSelected: (_) => set(() => ml = a),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.schedule),
                title: const Text('الوقت'),
                trailing: Text(fmtTime(minute)),
                onTap: () async {
                  final p = await showTimePicker(
                    context: ctx,
                    initialTime: TimeOfDay(
                      hour: minute ~/ 60,
                      minute: minute % 60,
                    ),
                  );
                  if (p != null) set(() => minute = p.hour * 60 + p.minute);
                },
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  TextButton.icon(
                    onPressed: () => Navigator.pop(ctx, 'delete'),
                    icon: Icon(
                      Icons.delete_outline,
                      color: Colors.red.shade400,
                    ),
                    label: Text(
                      'احذف',
                      style: TextStyle(color: Colors.red.shade400),
                    ),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, 'save'),
                    child: const Text('احفظ'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
  if (res == null) return;
  final ctrl = ref.read(appDataProvider.notifier);
  if (e.isWater) {
    final before = ctrl.waterSips(date);
    if (e.index >= before.length) return;
    final next = [...before];
    if (res == 'delete') {
      next.removeAt(e.index);
    } else {
      next[e.index] = (minute, ml);
      next.sort((a, b) => a.$1.compareTo(b.$1));
    }
    await ctrl.setWaterSips(date, next);
    if (context.mounted && res == 'delete') {
      toast(
        context,
        'انحذف',
        actionLabel: 'تراجع',
        onAction: () => ctrl.setWaterSips(date, before),
      );
    }
  } else {
    final before = drinksOf(ref.read(appDataProvider).meta, date);
    if (e.index >= before.length) return;
    final next = [...before];
    if (res == 'delete') {
      next.removeAt(e.index);
    } else {
      next[e.index] = (minute, e.type, ml);
    }
    await saveDrinks(ref, date, next);
    if (context.mounted && res == 'delete') {
      toast(
        context,
        'انحذف',
        actionLabel: 'تراجع',
        onAction: () => saveDrinks(ref, date, before),
      );
    }
  }
}
