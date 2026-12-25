import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../meds/meds.dart' show showMedSheet;
import '../night/day_review.dart' show showDayReview;
import 'breathe_sheet.dart' show showBreatheDialog;
import 'commute_sheet.dart' show showCommuteSheet;
import 'item_sheet.dart' show showItemSheet;
import 'move_sheet.dart' show showMoveDialog;
import 'night.dart' show showJournalSheet;
import 'water_sheet.dart' show showWaterSheet;
import '../../core/app_sheet.dart';

/// ضغطة الإشعار تفتح الشي نفسه بخياره السريع: الدواء «أخذته»، الماء
/// والحركة والتنفّس نوافذها، وأي عنصر ثاني ورقته («تمّ»، «بعد ساعة»…).
/// [context] من الـNavigator الأعلى، عشان تطلع فوق أي صفحة مفتوحة.
/// يرجّع false لو ما فيه شي ينفتح (نكتفي بالتمرير له في «يومي»).
bool openFromNotification(
  BuildContext context,
  WidgetRef ref,
  Day date,
  String key,
) {
  final plan = ref.read(dayPlanProvider(date));
  final line = plan.lines.where((l) => l.key == key).firstOrNull;
  if (key.startsWith('med:')) {
    if (line == null) return false;
    showMedSheet(context, ref, date, line.minute);
    return true;
  }
  if (key.startsWith('water#')) {
    showWaterSheet(context, ref, date);
    return true;
  }
  if (key.startsWith('stand#')) {
    showMoveDialog(context, ref, date, lineKey: key);
    return true;
  }
  if (key.startsWith('breathe#')) {
    showBreatheDialog(context, ref, date, lineKey: key);
    return true;
  }
  if (key == 'journal') {
    showJournalSheet(context, ref, date);
    return true;
  }
  if (key == 'review') {
    showDayReview(context, date);
    return true;
  }
  if (line != null && line.kind == LineKind.commute) {
    showCommuteSheet(context, ref, date, line);
    return true;
  }
  if (line != null && isTomorrowLine(line.key)) {
    ref.read(selectedDayProvider.notifier).set(date.add(1));
    return true;
  }
  if (line != null && line.kind == LineKind.custom) {
    showLineDoneSheet(context, ref, date, line);
    return true;
  }
  final item = plan.byKey(key);
  if (item == null) return false;
  showItemSheet(context, ref, item, date);
  return true;
}

/// تذكير خفيف (سطر) من إشعار: «تمّ» بلمسة.
Future<void> showLineDoneSheet(
  BuildContext context,
  WidgetRef ref,
  Day date,
  ReminderLine line,
) => showAppSheet<void>(
  context: context,
  useRootNavigator: true,
  builder: (ctx) {
    final c = ctx.c;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetHeader(line.title, subtitle: fmtTime(line.minute)),
            if (line.done)
              Text(
                'سجّلته ✓',
                style: T.body.copyWith(color: c.good),
                textAlign: TextAlign.center,
              )
            else
              PrimaryButton(
                label: 'تمّ',
                onPressed: () async {
                  await ref
                      .read(appDataProvider.notifier)
                      .toggleLine(date, line.key, true);
                  if (ctx.mounted) Navigator.pop(ctx);
                },
              ),
          ],
        ),
      ),
    );
  },
);
