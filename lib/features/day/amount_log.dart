import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../logs/logs.dart' show seriesIdOf;
import '../../core/app_sheet.dart';

/// نوع الكمية اللي تنسجّل مع «تم» (اختياري).
enum AmountKind {
  /// القرآن: من صفحة إلى صفحة (المصحف ٦٠٤ صفحة).
  quran('كم قريت؟', 'صفحة'),

  /// القراءة: كم صفحة.
  pages('كم قريت؟', 'صفحة'),

  /// اللغة/الدورة: كم دقيقة.
  minutes('كم دقيقة؟', 'دقيقة'),

  /// المشي: المسافة (value2 بعُشر الكيلو) والمدة (value بالدقائق).
  walk('كم مشيت؟', 'كم');

  const AmountKind(this.ask, this.unit);
  final String ask;
  final String unit;
}

/// عناصر تقبل تسجيل كمية بعد «تم». اللي لها صفحات محددة (ورد/ختمة/كتاب)
/// تسجّل من صفحة لصفحة، ونبدأ بالمخطط لها.
AmountKind? amountKindOf(PlanItem i) {
  if (i.pagesFrom != null) return AmountKind.quran;
  if (i.kind == ItemKind.quran || i.category == 'quran' || i.icon == 'quran') {
    return AmountKind.quran;
  }
  if (i.icon == 'book') return AmountKind.pages;
  if (i.icon == 'walk') return AmountKind.walk;
  const minuteIcons = {'language', 'course', 'sport', 'laptop'};
  if (minuteIcons.contains(i.icon)) return AmountKind.minutes;
  return null;
}

const quranLastPageKey = 'quran.lastPage';

/// مفتاح وحدة السلسلة في «سجلّاتي».
String logUnitKey(String seriesId) => 'log.unit.$seriesId';

/// نافذة «كم قريت؟»: تسجّل «تم» مع الكمية.
Future<void> showAmountLogSheet(
  BuildContext context,
  WidgetRef ref,
  PlanItem i,
  Day date,
) {
  final kind = amountKindOf(i)!;
  final meta = ref.read(appDataProvider).meta;
  final last = int.tryParse(meta[quranLastPageKey] ?? '') ?? 0;
  final isQuran =
      i.kind == ItemKind.quran || i.category == 'quran' || i.icon == 'quran';
  final maxPage = isQuran ? 604 : 9999;
  var from = i.log?.value ?? i.pagesFrom ?? (last >= 604 ? 1 : last + 1);
  var to = i.log?.value2 ?? i.pagesTo ?? (from + 9).clamp(from, maxPage);
  var count =
      i.log?.value ??
      (kind == AmountKind.minutes || kind == AmountKind.walk
          ? (i.end - i.start).clamp(5, 180)
          : 10);
  return showAppSheet<void>(
    useRootNavigator: true,
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final c = ctx.c;
        Widget stepper(
          String label,
          int v,
          ValueChanged<int> on, {
          int step = 1,
        }) => Expanded(
          child: Column(
            children: [
              Text(label, style: TextStyle(color: c.ink2)),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    onPressed: () => on(v + step),
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                  Text(
                    nums(v),
                    style: const TextStyle(
                      fontFamily: fontDisplay,
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  IconButton(
                    onPressed: v > step ? () => on(v - step) : null,
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                ],
              ),
            ],
          ),
        );
        final quran = kind == AmountKind.quran;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${kind.ask} · ${i.title}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'اختياري: يظهر في «سجلّاتي»',
                  style: TextStyle(color: c.muted, fontSize: 12),
                ),
                const SizedBox(height: 12),
                Row(
                  children: quran
                      ? [
                          stepper(
                            'من صفحة',
                            from,
                            (v) => set(() {
                              from = v.clamp(1, maxPage);
                              if (to < from) to = from;
                            }),
                          ),
                          stepper(
                            'إلى صفحة',
                            to,
                            (v) => set(() => to = v.clamp(from, maxPage)),
                          ),
                        ]
                      : [
                          stepper(
                            kind == AmountKind.pages ? 'صفحات' : 'دقائق',
                            count,
                            (v) => set(() => count = v),
                            step: kind == AmountKind.pages ? 1 : 5,
                          ),
                        ],
                ),
                if (quran) ...[
                  const SizedBox(height: 8),
                  Text(
                    nums('${to - from + 1} صفحات'),
                    style: TextStyle(color: c.muted),
                  ),
                ],
                const SizedBox(height: 12),
                PrimaryButton(
                  label: 'سجّل',
                  onPressed: () async {
                    Navigator.pop(ctx);
                    final ctrl = ref.read(appDataProvider.notifier);
                    await ctrl.markDone(
                      date,
                      i,
                      at: i.log?.doneAt,
                      value: quran ? from : count,
                      value2: quran ? to : null,
                    );
                    await ctrl.setMeta(logUnitKey(seriesIdOf(i)), kind.unit);
                    if (quran && isQuran) {
                      await ctrl.setMeta(quranLastPageKey, '$to');
                    }
                  },
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
