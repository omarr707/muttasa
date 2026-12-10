import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../health/ranges.dart';

export '../health/ranges.dart' show rangeContextOf;

/// نوع المتابعة من رمز العنصر (السكر أو الضغط أو غيرها).
HealthCheckKind? healthKindOf(PlanItem i) => i.category != 'health'
    ? null
    : HealthCheckKind.values.where((k) => k.icon == i.icon).firstOrNull;

/// القراءة الحقيقية من السجل (بعد القسمة على scale).
num? readingValue(HealthCheckKind k, int? v) =>
    v == null ? null : (k.scale == 1 ? v : v / k.scale);

String fmtReading(num v) => nums(
  v is int || v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1),
);

/// نص القراءة المسجّلة: «120 ملغ/دل» أو «120/80 ملم زئبق».
String? readingText(HealthCheckKind k, ItemLog? log) {
  if (log?.value == null || k.unit == null) return null;
  final v = k == HealthCheckKind.pressure && log!.value2 != null
      ? '${log.value}/${log.value2}'
      : fmtReading(readingValue(k, log!.value)!);
  return nums('$v ${k.unit}');
}

/// وسم قراءة مسجّلة.
ReadingLevel? levelOfLog(HealthCheckKind k, ItemLog? log, RangeContext ctx) {
  final v = readingValue(k, log?.value);
  if (v == null) return null;
  return levelOf(
    k,
    v,
    v2: k == HealthCheckKind.pressure ? log!.value2 : null,
    glucose: k == HealthCheckKind.glucose
        ? GlucoseContext.of(log!.value2)
        : null,
    ctx: ctx,
  );
}

/// «سجّل القراءة»: رقم واحد، ورقمان للضغط، وسياق للسكر. يطلع الوسم وأنت تكتب.
Future<void> logReading(
  BuildContext context,
  WidgetRef ref,
  PlanItem item,
  Day date,
) {
  final kind = healthKindOf(item) ?? HealthCheckKind.other;
  final data = ref.read(appDataProvider);
  final a = TextEditingController();
  final b = TextEditingController();
  final h = TextEditingController(text: data.meta[heightMetaKey] ?? '');
  // السكر: الصبح قبل 11 صايم، وغيره عشوائي. تقدر تغيّره.
  var g = item.start < 11 * 60 ? GlucoseContext.fasting : GlucoseContext.random;
  final decimal = kind.scale > 1;
  return showModalBottomSheet<void>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final c = ctx.c;
        final range = rangeContextOf(data);
        final heightNow = int.tryParse(h.text);
        final rc = RangeContext(
          limits: range.limits,
          heightCm: heightNow ?? range.heightCm,
          bmiAllowed: range.bmiAllowed,
        );
        final v = num.tryParse(a.text.replaceAll('٫', '.'));
        final v2 = int.tryParse(b.text);
        final level = v == null
            ? null
            : levelOf(kind, v, v2: v2, glucose: g, ctx: rc);
        final bmi = kind == HealthCheckKind.weight && v != null
            ? bmiOf(v.toDouble(), rc.heightCm)
            : null;
        final askHeight =
            kind == HealthCheckKind.weight &&
            range.bmiAllowed &&
            range.heightCm == null;
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SheetHeader(item.title),
                  if (kind == HealthCheckKind.glucose) ...[
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final x in GlucoseContext.values)
                          ChoiceChip(
                            label: Text(x.label),
                            selected: g == x,
                            onSelected: (_) => set(() => g = x),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: a,
                          autofocus: true,
                          onChanged: (_) => set(() {}),
                          keyboardType: TextInputType.numberWithOptions(
                            decimal: decimal,
                          ),
                          inputFormatters: [
                            decimal
                                ? FilteringTextInputFormatter.allow(
                                    RegExp(r'[0-9.٫]'),
                                  )
                                : FilteringTextInputFormatter.digitsOnly,
                          ],
                          decoration: InputDecoration(
                            labelText: kind == HealthCheckKind.pressure
                                ? 'الانقباضي (العالي)'
                                : 'القراءة',
                            suffixText: kind == HealthCheckKind.pressure
                                ? null
                                : kind.unit,
                          ),
                        ),
                      ),
                      if (kind == HealthCheckKind.pressure) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: b,
                            onChanged: (_) => set(() {}),
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            decoration: const InputDecoration(
                              labelText: 'الانبساطي (النازل)',
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (askHeight) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: h,
                      onChanged: (_) => set(() {}),
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'طولك (مرة وحدة لمؤشر الكتلة)',
                        suffixText: 'سم',
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  if (level != null)
                    Row(
                      children: [
                        LevelChip(kind, level),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            [
                              if (bmi != null)
                                nums(
                                  'مؤشر الكتلة ${bmi.toStringAsFixed(1)} (تقديري)',
                                ),
                              rc.source(kind),
                            ].join(' · '),
                            style: T.micro.copyWith(color: c.muted),
                          ),
                        ),
                      ],
                    )
                  else
                    Text(
                      'سجّل الرقم كما يطلع في جهازك. للمتابعة فقط، وتقدر تعرضه على طبيبك.',
                      style: T.meta.copyWith(color: c.muted),
                    ),
                  const SizedBox(height: 16),
                  PrimaryButton(
                    label: 'احفظ',
                    onPressed: v == null
                        ? null
                        : () async {
                            final ctrl = ref.read(appDataProvider.notifier);
                            if (askHeight && heightNow != null) {
                              await ctrl.setMeta(heightMetaKey, '$heightNow');
                            }
                            await ctrl.markDone(
                              date,
                              item,
                              value: (v * kind.scale).round(),
                              value2: kind == HealthCheckKind.glucose
                                  ? g.code
                                  : v2,
                            );
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (context.mounted) {
                              toast(
                                context,
                                nums('سجّلنا ${item.title} ✓'),
                                actionLabel: 'تراجع',
                                onAction: () => ctrl.undo(date, item.key),
                              );
                            }
                          },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}
