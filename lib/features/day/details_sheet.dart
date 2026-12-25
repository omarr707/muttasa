import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/undo.dart';
import '../../core/pickers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../logs/logs.dart' show seriesIdOf;
import 'amount_log.dart';
import '../routine/study.dart' show isStudyItem, showStudyDetails, studySummary;
import 'meals.dart';
import '../../core/app_sheet.dart';

// ---------------------------------------------------------------------------
// «تمّ» أولًا، والتفاصيل بعدين: بعد ما يتعلّم النشاط منجز يطلع تحته
// «+ أضف تفاصيل» (أو ملخصه مع «عدّل»). تقفل الورقة بدون حفظ؟ يبقى منجز.
// تفتحها مرة ثانية؟ تعدّل نفس السجل.
// ---------------------------------------------------------------------------

/// هل لهذا النشاط تفاصيل تنسجّل بعد «تمّ»؟
bool hasDetails(PlanItem i) =>
    i.kind == ItemKind.meal || isStudyItem(i) || amountKindOf(i) != null;

/// ملخص التفاصيل المسجّلة (فاضي = ما فيه شي).
String detailsSummary(Map<String, String> meta, PlanItem i, Day date) {
  if (i.kind == ItemKind.meal) return mealLogOf(meta, date, i.key).summary;
  if (isStudyItem(i)) return studySummary(meta, i, date);
  final l = i.log;
  if (l == null || l.value == null) return '';
  return switch (amountKindOf(i)) {
    AmountKind.quran => nums('صفحة ${l.value} إلى ${l.value2 ?? l.value}'),
    AmountKind.pages => nums('${l.value} صفحة'),
    AmountKind.minutes => fmtDurShort(l.value!.round()),
    AmountKind.walk => walkSummary(l.value!.round(), l.value2?.round()),
    null => '',
  };
}

/// «3.2 كم · 35 د · 5.5 كم/س».
String walkSummary(int minutes, int? tenthsKm) {
  final parts = <String>[
    if (tenthsKm != null && tenthsKm > 0)
      '${(tenthsKm / 10).toStringAsFixed(1)} كم',
    fmtDurShort(minutes),
    if (tenthsKm != null && tenthsKm > 0 && minutes > 0)
      '${(tenthsKm / 10 / (minutes / 60)).toStringAsFixed(1)} كم/س',
  ];
  return nums(parts.join(' · '));
}

/// يفتح ورقة التفاصيل المناسبة.
Future<void> openDetails(
  BuildContext context,
  WidgetRef ref,
  PlanItem i,
  Day date,
) {
  if (i.kind == ItemKind.meal) return showMealDetails(context, ref, i, date);
  if (isStudyItem(i)) return showStudyDetails(context, ref, i, date);
  if (amountKindOf(i) == AmountKind.walk) {
    return showWalkDetails(context, ref, i, date);
  }
  return showAmountLogSheet(context, ref, i, date);
}

/// السطر تحت البطاقة المنجزة: «+ أضف تفاصيل» أو الملخص مع «عدّل».
class DetailsRow extends ConsumerWidget {
  const DetailsRow({super.key, required this.item, required this.date});
  final PlanItem item;
  final Day date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final sum = detailsSummary(meta, item, date);
    final hint = isStudyItem(item)
        ? 'المادة والدرس'
        : switch (amountKindOf(item)) {
            AmountKind.walk => 'المسافة والمدة',
            AmountKind.quran || AmountKind.pages => 'كم صفحة',
            AmountKind.minutes => 'كم دقيقة',
            null => 'وش أكلت',
          };
    return InkWell(
      onTap: () => openDetails(context, ref, item, date),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 12, 10),
        child: Row(
          children: [
            Icon(
              sum.isEmpty ? Icons.add : Icons.notes_outlined,
              size: 16,
              color: c.accent,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                sum.isEmpty ? 'أضف تفاصيل' : sum,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: T.label.copyWith(
                  color: sum.isEmpty ? c.accent : c.ink2,
                  fontWeight: sum.isEmpty ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              sum.isEmpty ? hint : 'عدّل',
              style: T.micro.copyWith(
                color: sum.isEmpty ? c.muted : c.accent,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// أكلات كتبتها قبل (الأحدث أول)، وبعدها الأنواع الشائعة.
List<String> recentFoods(Map<String, String> meta) {
  final keys = meta.keys.where((k) => k.startsWith('meal.')).toList()
    ..sort((a, b) => b.compareTo(a));
  final out = <String>[];
  for (final k in keys) {
    try {
      final j = jsonDecode(meta[k]!) as Map;
      for (final f in (j['f'] as List?) ?? const []) {
        final s = '$f'.trim();
        if (s.isNotEmpty && !out.contains(s)) out.add(s);
      }
    } catch (_) {}
    if (out.length >= 6) break;
  }
  for (final f in const [
    'رز ودجاج',
    'ساندويتش',
    'سلطة',
    'شوربة',
    'بيض',
    'فول',
  ]) {
    if (out.length >= 6) break;
    if (!out.contains(f)) out.add(f);
  }
  return out;
}

/// تفاصيل الوجبة: «وش أكلت؟» نص حر + اللي أكلته قبل، والكمية والسعرات
/// اختيارية (السعرات فاضية افتراضيًا).
Future<void> showMealDetails(
  BuildContext context,
  WidgetRef ref,
  PlanItem i,
  Day date,
) {
  final meta = ref.read(appDataProvider).meta;
  final log = mealLogOf(meta, date, i.key);
  final what = TextEditingController(text: log.foods.join('، '));
  final kcal = TextEditingController(text: log.kcal?.toString() ?? '');
  var size = log.size;
  final recent = recentFoods(meta);
  return showAppSheet<void>(
    useRootNavigator: true,
    isScrollControlled: true,
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => FormSheet(
        title: 'وش أكلت؟',
        subtitle: '${i.title} · كل شي اختياري',
        saveLabel: 'احفظ التفاصيل',
        onSave: () async {
          final foods = what.text
              .split(RegExp('[،,]'))
              .map((x) => x.trim())
              .where((x) => x.isNotEmpty)
              .toSet();
          final tags = {...log.tags}..removeAll([...mealSizes, 'خفيف', 'ثقيل']);
          if (size != null) tags.add(size!);
          final k = int.tryParse(toLatinDigits(kcal.text.trim()));
          final next = MealLog(
            tags: tags,
            foods: foods,
            note: log.note,
            kcal: k != null && k > 0 ? k : null,
          );
          final snap = UndoSnap.take(ctx);
          final n = ref.read(appDataProvider.notifier);
          await n.setMeta(mealKey(date, i.key), jsonEncode(next.toJson()));
          if (!i.isDoneLike) await n.markDone(date, i);
          if (ctx.mounted) Navigator.pop(ctx);
          if (context.mounted) undoToast(context, snap, 'انحفظت تفاصيل الأكل');
        },
        children: [
          TextField(
            controller: what,
            autofocus: log.foods.isEmpty,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(hintText: 'مثلًا: كبسة دجاج'),
          ),
          const SizedBox(height: 8),
          Text('أكلت قبل', style: T.micro.copyWith(color: ctx.c.muted)),
          const SizedBox(height: 6),
          OptionGrid(
            children: [
              for (final f in recent)
                OptionTile(
                  label: f,
                  selected: what.text.trim() == f,
                  onTap: () => set(() => what.text = f),
                ),
            ],
          ),
          const SizedBox(height: 14),
          const FieldLabel('الكمية (اختياري)'),
          OptionGrid(
            children: [
              for (final z in mealSizes)
                OptionTile(
                  label: z,
                  selected: size == z,
                  onTap: () => set(() => size = size == z ? null : z),
                ),
            ],
          ),
          const SizedBox(height: 14),
          const FieldLabel('السعرات (اختياري)'),
          TextField(
            controller: kcal,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              hintText: 'اتركها فاضية لو ما تدري',
              suffixText: 'سعرة',
            ),
          ),
        ],
      ),
    ),
  );
}

/// تفاصيل المشي: المسافة والمدة (والخطوات اختيارية)، والسرعة تنحسب.
Future<void> showWalkDetails(
  BuildContext context,
  WidgetRef ref,
  PlanItem i,
  Day date,
) {
  final data = ref.read(appDataProvider);
  var minutes = i.log?.value?.round() ?? (i.end - i.start).clamp(5, 240);
  var tenths = i.log?.value2?.round() ?? 0;
  final stepsKey = 'walk.steps.${date.key}.${i.key}';
  final steps = TextEditingController(text: data.meta[stepsKey] ?? '');
  // أطول مسافة هالأسبوع (قبل هذا التسجيل).
  final sid = seriesIdOf(i);
  final week = date.weekStart;
  var best = 0;
  for (final l in data.logs.values) {
    if (l.itemKey.split('#').first != sid) continue;
    if (l.date.isBefore(week) || l.date.isAfter(week.add(6))) continue;
    if (l.date == date && l.itemKey == i.key) continue;
    best = best > (l.value2?.round() ?? 0) ? best : (l.value2?.round() ?? 0);
  }
  return showAppSheet<void>(
    useRootNavigator: true,
    isScrollControlled: true,
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final speed = tenths > 0 && minutes > 0
            ? tenths / 10 / (minutes / 60)
            : null;
        return FormSheet(
          title: i.title,
          subtitle: 'كل شي اختياري، ويظهر في «سجلّاتي»',
          saveLabel: 'احفظ التفاصيل',
          onSave: () async {
            final snap = UndoSnap.take(ctx);
            final n = ref.read(appDataProvider.notifier);
            await n.markDone(
              date,
              i,
              at: i.log?.doneAt,
              value: minutes,
              value2: tenths > 0 ? tenths : null,
            );
            await n.setMeta('log.unit.$sid', AmountKind.walk.unit);
            final st = toLatinDigits(steps.text.trim());
            await n.setMeta(stepsKey, int.tryParse(st) == null ? '' : st);
            if (ctx.mounted) Navigator.pop(ctx);
            if (context.mounted) undoToast(context, snap, 'انحفظ مشيك');
          },
          children: [
            const FieldLabel('المسافة'),
            NumberStepper(
              value: tenths,
              unit: 'كم',
              max: 500,
              format: (v) => nums((v / 10).toStringAsFixed(1)),
              onChanged: (v) => set(() => tenths = v.toInt()),
            ),
            const SizedBox(height: 12),
            const FieldLabel('المدة'),
            NumberStepper(
              value: minutes,
              unit: 'دقيقة',
              min: 5,
              max: 600,
              step: 5,
              onChanged: (v) => set(() => minutes = v.toInt()),
            ),
            const SizedBox(height: 12),
            const FieldLabel('الخطوات (اختياري)'),
            TextField(
              controller: steps,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(hintText: 'مثلًا 4200'),
            ),
            if (speed != null) ...[
              const SizedBox(height: 12),
              SummaryLine(
                icon: Icons.speed,
                text: [
                  'سرعتك ${speed.toStringAsFixed(1)} كم/س',
                  if (tenths > best && best > 0) 'أطول مسافة هذا الأسبوع',
                  if (tenths <= best)
                    'أطول مسافة هالأسبوع ${(best / 10).toStringAsFixed(1)} كم',
                ].join(' · '),
              ),
            ],
          ],
        );
      },
    ),
  );
}
