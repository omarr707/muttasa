import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';

/// تسجيل الوجبة: وين (بيتي/برّا)، وش أكلت، وكم (صغير/وسط/كبير)، وملاحظة.
/// بدون سعرات.
class MealLog {
  const MealLog({
    this.tags = const {},
    this.note,
    this.foods = const {},
    this.kcal,
  });
  final Set<String> tags;
  final String? note;

  /// السعرات: اختيارية وفاضية افتراضيًا (رقم يكتبه بنفسه).
  final int? kcal;

  /// أنواع الأكل (رز، دجاج…).
  final Set<String> foods;
  bool get isEmpty =>
      tags.isEmpty &&
      foods.isEmpty &&
      kcal == null &&
      (note == null || note!.isEmpty);

  /// الكمية: صغير/وسط/كبير (والقديم خفيف/ثقيل).
  String? get size => tags
      .map(
        (t) => switch (t) {
          'خفيف' => 'صغير',
          'ثقيل' => 'كبير',
          _ => t,
        },
      )
      .where(mealSizes.contains)
      .firstOrNull;

  MealLog copyWith({
    Set<String>? tags,
    String? note,
    Set<String>? foods,
    int? kcal,
    bool clearKcal = false,
  }) => MealLog(
    tags: tags ?? this.tags,
    note: note ?? this.note,
    foods: foods ?? this.foods,
    kcal: clearKcal ? null : (kcal ?? this.kcal),
  );

  /// نص قصير للسجل: «رز، دجاج · وسط · بيتي».
  String get summary => [
    if (foods.isNotEmpty) foods.join('، '),
    ?size,
    ...tags.where((t) => t == 'بيتي' || t == 'برّا'),
    if (kcal != null) nums('$kcal سعرة'),
    if (note?.isNotEmpty == true) note!,
  ].join(' · ');

  Map<String, Object?> toJson() => {
    't': tags.toList(),
    if (foods.isNotEmpty) 'f': foods.toList(),
    if (note != null && note!.isNotEmpty) 'n': note,
    if (kcal != null) 'k': kcal,
  };
  factory MealLog.fromJson(Map<String, Object?> j) => MealLog(
    tags: {for (final x in (j['t'] as List?) ?? const []) x as String},
    foods: {for (final x in (j['f'] as List?) ?? const []) x as String},
    note: j['n'] as String?,
    kcal: (j['k'] as num?)?.toInt(),
  );
}

const mealTags = ['بيتي', 'برّا'];
const mealSizes = ['صغير', 'وسط', 'كبير'];
const mealFoods = [
  'رز',
  'دجاج',
  'لحم',
  'سمك',
  'خبز',
  'معكرونة',
  'سلطة',
  'خضار',
  'شوربة',
  'بقوليات',
  'بيض',
  'ألبان',
  'فاكهة',
  'معجنات',
  'وجبة سريعة',
  'حلى',
];

String mealKey(Day d, String item) => 'meal.${d.key}.$item';

MealLog mealLogOf(Map<String, String> meta, Day d, String item) {
  final raw = meta[mealKey(d, item)];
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

/// «+ سناك» أو «أكلت شي»: لمسة وحدة، مثل الماء، مع الكمية.
Future<void> showSnackSheet(
  BuildContext context,
  WidgetRef ref,
  Day date,
) async {
  final ctrl = TextEditingController();
  const quick = [
    'تمر وقهوة',
    'فاكهة',
    'مكسرات',
    'شوكولاتة',
    'حلى',
    'معجنات',
    'زبادي',
    'مشروب غازي',
  ];
  String? size;
  final v = await showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => Padding(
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
            const SheetHeader('أكلت شي', subtitle: 'تسجيل بس، بدون سعرات'),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final z in mealSizes)
                  ChoiceChip(
                    label: Text(z),
                    selected: size == z,
                    onSelected: (_) => set(() => size = size == z ? null : z),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final q in quick)
                  SmallButton(
                    label: q,
                    onTap: () =>
                        Navigator.pop(ctx, size == null ? q : '$q · $size'),
                  ),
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
              onPressed: () {
                final t = ctrl.text.trim();
                Navigator.pop(
                  ctx,
                  t.isEmpty || size == null ? t : '$t · $size',
                );
              },
            ),
          ],
        ),
      ),
    ),
  );
  ctrl.dispose();
  if (v == null || v.isEmpty) return;
  final now = ref.read(nowMinuteProvider);
  final today = ref.read(todayProvider);
  final m = date == today ? now : 16 * 60;
  final before = snacksOf(ref.read(appDataProvider).meta, date);
  final list = [...before, (m, v)]..sort((a, b) => a.$1.compareTo(b.$1));
  await _saveSnacks(ref, date, list);
  if (context.mounted) {
    toast(
      context,
      'سجّلنا «$v» ✓',
      actionLabel: 'تراجع',
      onAction: () => _saveSnacks(ref, date, before),
    );
  }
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
                final before = snacksOf(ref.read(appDataProvider).meta, date);
                final list = [...before]..removeAt(entry.index);
                _saveSnacks(ref, date, list);
                toast(
                  context,
                  'انحذف',
                  actionLabel: 'تراجع',
                  onAction: () => _saveSnacks(ref, date, before),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
