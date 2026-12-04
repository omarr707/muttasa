import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import 'nap.dart';

/// تنبيه فقط؟ (الصلوات والوجبات افتراضيًا، والمستخدم يقدر يشغّل المتابعة).
bool isRemindOnly(AppSettings s, PlanItem i) =>
    s.remindOnly.contains(i.kind.name) ||
    (i.ruleKey != null && s.remindOnly.contains(i.ruleKey));

/// سؤال البطاقة في وقتها: فعل واحد يناسب نوعها، بدون لوم.
String askQuestion(PlanItem i, {required bool late}) {
  final t = i.title;
  if (isNap(i)) return late ? 'نمت القيلولة؟' : 'وقت القيلولة';
  return switch (i.kind) {
    ItemKind.prayer => late ? 'صليت $t؟' : 'حان وقت $t',
    ItemKind.adhkar => late ? 'قلت $t؟' : 'نبدأ $t؟',
    ItemKind.quran => late ? 'قرأت وردك؟' : 'نقرأ وردك؟',
    ItemKind.meal => late ? 'أكلت؟' : 'وقت $t، بالعافية',
    ItemKind.task => late ? 'خلّصت «$t»؟' : 'نبدأ «$t»؟',
    _ => late ? 'سوّيت «$t»؟' : 'جاهز لـ«$t»؟',
  };
}

/// صف السؤال تحت البطاقة: «تمّ» و«بعد 15 د» في وقتها، و«سوّيتها/لا» بعده.
class AskRow extends ConsumerWidget {
  const AskRow({
    super.key,
    required this.item,
    required this.date,
    this.late = false,
  });
  final PlanItem item;
  final Day date;
  final bool late;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final ctrl = ref.read(appDataProvider.notifier);
    final now = ref.watch(nowMinuteProvider);
    Future<void> done() async {
      await ctrl.markDone(date, item);
      if (context.mounted) {
        toast(
          context,
          'تمّت ✓ ${item.title}',
          actionLabel: 'تراجع',
          onAction: () => ctrl.undo(date, item.key),
        );
      }
    }

    return Container(
      margin: const EdgeInsetsDirectional.fromSTEB(10, 0, 10, 10),
      padding: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: double.infinity,
            child: Text(
              askQuestion(item, late: late),
              style: T.label.copyWith(color: c.ink),
            ),
          ),
          SmallButton(
            label: isNap(item) && late
                ? 'إيه، ${fmtDurShort(item.duration)}'
                : (late ? 'سوّيتها' : 'تمّ'),
            primary: true,
            onTap: done,
          ),
          if (isNap(item) && late)
            SmallButton(
              label: 'كم نمت؟',
              onTap: () => askNapAmount(context, ref, item, date),
            ),
          if (!late && !item.fixed)
            SmallButton(
              label: 'بعد 15 د',
              onTap: () async {
                final start = ((now + 15 + 4) ~/ 5) * 5;
                await ctrl.moveOnce(date, item, start);
                if (context.mounted) {
                  toast(context, 'نذكّرك ${fmtTime(start)}');
                }
              },
            ),
          if (late)
            SmallButton(
              label: 'لا',
              onTap: () => ctrl.setStatus(date, item, ItemStatus.notDone),
            ),
        ],
      ),
    );
  }
}

/// سطر لطيف للتنبيه فقط وقت العنصر («وقت الغداء، بالعافية»).
class RemindLine extends StatelessWidget {
  const RemindLine({super.key, required this.text});
  final String text;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 12, 10),
      child: Row(
        children: [
          Icon(Icons.notifications_none, size: 15, color: c.muted),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text, style: T.meta.copyWith(color: c.ink2)),
          ),
        ],
      ),
    );
  }
}
