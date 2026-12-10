import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import 'ranges.dart';

/// «حدود القراءة»: منظمة الصحة (افتراضي) أو حدود طبيبك للسكر والضغط.
Future<void> showLimitsSheet(BuildContext context, WidgetRef ref) {
  final meta = ref.read(appDataProvider).meta;
  final cur = DoctorLimits.fromMeta(meta);
  var doctor = cur != null;
  final d = cur ?? const DoctorLimits();
  final f = {
    'fastLow': TextEditingController(text: '${d.fastLow}'),
    'fastHigh': TextEditingController(text: '${d.fastHigh}'),
    'afterHigh': TextEditingController(text: '${d.afterHigh}'),
    'sys': TextEditingController(text: '${d.sys}'),
    'dia': TextEditingController(text: '${d.dia}'),
  };
  Widget field(String key, String label) => Expanded(
    child: TextField(
      controller: f[key],
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: InputDecoration(labelText: label, isDense: true),
    ),
  );
  return showModalBottomSheet<void>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final c = ctx.c;
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SheetHeader('حدود القراءة'),
                  Segmented<bool>(
                    values: const [false, true],
                    labels: const ['منظمة الصحة', 'حدود طبيبي'],
                    selected: doctor,
                    onChanged: (v) => set(() => doctor = v),
                  ),
                  const SizedBox(height: 12),
                  if (!doctor)
                    Text(
                      'السكر صايم: طبيعي أقل من 110، وحدّي 110–125، ومرتفع 126 وفوق.\n'
                      'بعد الأكل أو عشوائي: طبيعي أقل من 140، ومرتفع 200 وفوق.\n'
                      'أقل من 70 منخفض.\n'
                      'الضغط: طبيعي أقل من 130/85، ومرتفع من 140/90.',
                      style: T.meta.copyWith(color: c.ink2, height: 1.7),
                    )
                  else ...[
                    Text(
                      'السكر صايم (ملغ/دل)',
                      style: T.label.copyWith(color: c.ink2),
                    ),
                    Row(
                      children: [
                        field('fastLow', 'منخفض تحت'),
                        const SizedBox(width: 8),
                        field('fastHigh', 'مرتفع فوق'),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'السكر بعد الأكل أو عشوائي',
                      style: T.label.copyWith(color: c.ink2),
                    ),
                    Row(children: [field('afterHigh', 'مرتفع فوق')]),
                    const SizedBox(height: 10),
                    Text(
                      'الضغط (ملم زئبق)',
                      style: T.label.copyWith(color: c.ink2),
                    ),
                    Row(
                      children: [
                        field('sys', 'العالي من'),
                        const SizedBox(width: 8),
                        field('dia', 'النازل من'),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  Text(
                    'للمتابعة فقط، وما يغني عن طبيبك.',
                    style: T.micro.copyWith(color: c.muted),
                  ),
                  const SizedBox(height: 14),
                  PrimaryButton(
                    label: 'احفظ',
                    onPressed: () async {
                      int v(String k, int def) =>
                          int.tryParse(f[k]!.text) ?? def;
                      await ref
                          .read(appDataProvider.notifier)
                          .setMeta(
                            DoctorLimits.metaKey,
                            doctor
                                ? DoctorLimits(
                                    fastLow: v('fastLow', 70),
                                    fastHigh: v('fastHigh', 130),
                                    afterHigh: v('afterHigh', 180),
                                    sys: v('sys', 130),
                                    dia: v('dia', 80),
                                  ).toJson()
                                : '',
                          );
                      if (ctx.mounted) Navigator.pop(ctx);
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
