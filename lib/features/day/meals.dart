import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import 'fast_sheet.dart' show fastBrokeKey, fastBrokeOf;
import 'rails.dart' show fastAt;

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
  // اللي أكلته قبل (آخر 60 يوم)، الأكثر أول، وبعده الاقتراحات.
  final meta = ref.read(appDataProvider).meta;
  final count = <String, int>{};
  for (var k = 1; k <= 60; k++) {
    for (final (_, t) in snacksOf(meta, date.add(-k))) {
      final name = t.split(' · ').first.trim();
      if (name.isNotEmpty) count[name] = (count[name] ?? 0) + 1;
    }
  }
  final past = count.keys.toList()
    ..sort((a, b) => count[b]!.compareTo(count[a]!));
  final ideas = [
    for (final q in quick)
      if (!count.containsKey(q)) q,
  ];
  // الصيام المتقطع: لو الحين وقت صيام، ننبّه قبل التسجيل.
  String? fastNote;
  if (date == ref.read(todayProvider)) {
    final now = ref.read(nowMinuteProvider);
    final r = fastAt(ref.read(dayPlanProvider(date)), now);
    if (r != null &&
        fastBrokeOf(ref.read(appDataProvider).meta, date) == null) {
      fastNote =
          g(
            'أنت صايم الحين، ونافذة الأكل بعد ${fmtDurShort(r.end - now)}. ',
            'أنتِ صايمة الحين، ونافذة الأكل بعد ${fmtDurShort(r.end - now)}. ',
          ) +
          g(
            'لو أكلت فعلًا سجّلها، وصيامك اليوم ينحسب لين الحين.',
            'لو أكلتي فعلًا سجّليها، وصيامك اليوم ينحسب لين الحين.',
          );
    }
  }
  if (!context.mounted) return;
  final v = await Navigator.of(context, rootNavigator: true).push<String>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _SnackPage(
        ctrl: ctrl,
        past: past.take(8).toList(),
        ideas: ideas,
        fastNote: fastNote,
      ),
    ),
  );
  Future<void>.delayed(const Duration(seconds: 1), ctrl.dispose);
  if (v == null || v.isEmpty) return;
  final now = ref.read(nowMinuteProvider);
  final today = ref.read(todayProvider);
  final m = date == today ? now : 16 * 60;
  final before = snacksOf(ref.read(appDataProvider).meta, date);
  final list = [...before, (m, v)]..sort((a, b) => a.$1.compareTo(b.$1));
  await _saveSnacks(ref, date, list);
  // أكل وقت الصيام: ينحسب «فطرت» لليوم (وتقدر تمسحها من علامة الصيام).
  final broke = fastNote != null;
  if (broke) {
    await ref.read(appDataProvider.notifier).setMeta(fastBrokeKey(date), '$m');
  }
  if (context.mounted) {
    toast(
      context,
      broke ? 'سجّلنا «$v» · فطرت ${fmtTime(m)}' : 'سجّلنا «$v» ✓',
      actionLabel: 'تراجع',
      onAction: () async {
        await _saveSnacks(ref, date, before);
        if (broke) {
          await ref
              .read(appDataProvider.notifier)
              .deleteMeta(fastBrokeKey(date));
        }
      },
    );
  }
}

/// صفحة «أكلت شي»: شي جديد من فوق، واللي أكلته قبل والاقتراحات بطاقات
/// تختارها، والحجم اختياري.
class _SnackPage extends StatefulWidget {
  const _SnackPage({
    required this.ctrl,
    required this.past,
    required this.ideas,
    this.fastNote,
  });
  final String? fastNote;
  final TextEditingController ctrl;
  final List<String> past;
  final List<String> ideas;
  @override
  State<_SnackPage> createState() => _SnackPageState();
}

class _SnackPageState extends State<_SnackPage> {
  String? _picked;
  String? _size;

  String get _what => widget.ctrl.text.trim().isNotEmpty
      ? widget.ctrl.text.trim()
      : (_picked ?? '');

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget card(String t, IconData icon) {
      final on = _picked == t && widget.ctrl.text.trim().isEmpty;
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: on ? c.nowSoft : c.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: on ? c.now : c.line, width: on ? 1.6 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => setState(() {
              widget.ctrl.clear();
              _picked = on ? null : t;
              FocusScope.of(context).unfocus();
            }),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: Row(
                children: [
                  Icon(icon, color: c.ink2),
                  const SizedBox(width: 12),
                  Expanded(child: Text(t, style: T.body)),
                  Icon(
                    on ? Icons.check_circle : Icons.circle_outlined,
                    color: on ? c.now : c.line,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return FormPage(
      title: 'أكلت شي',
      saveLabel: 'سجّل',
      onSave: _what.isEmpty
          ? null
          : () => Navigator.pop(
              context,
              _size == null ? _what : '$_what · $_size',
            ),
      children: [
        if (widget.fastNote case final note?)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: c.amberSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.hourglass_bottom, color: c.amber),
                const SizedBox(width: 10),
                Expanded(child: Text(note, style: T.meta)),
              ],
            ),
          )
        else
          Text('تسجيل بس، بدون سعرات', style: T.meta.copyWith(color: c.muted)),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.line),
          ),
          child: Row(
            children: [
              Icon(Icons.add, color: c.ink2),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: widget.ctrl,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: g(
                      'شي ثاني؟ اكتب وش أكلت',
                      'شي ثاني؟ اكتبي وش أكلتي',
                    ),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (widget.past.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('أكلته قبل', style: T.label.copyWith(color: c.muted)),
          const SizedBox(height: 6),
          for (final t in widget.past) card(t, Icons.history),
        ],
        if (widget.ideas.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('أفكار', style: T.label.copyWith(color: c.muted)),
          const SizedBox(height: 6),
          for (final t in widget.ideas) card(t, Icons.cookie_outlined),
        ],
        const SizedBox(height: 10),
        Text('الكمية (اختياري)', style: T.label.copyWith(color: c.ink2)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final z in mealSizes)
              ChoiceChip(
                label: Text(z),
                selected: _size == z,
                onSelected: (_) =>
                    setState(() => _size = _size == z ? null : z),
              ),
          ],
        ),
      ],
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
