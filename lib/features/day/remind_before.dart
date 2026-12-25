import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/pickers.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../../core/app_sheet.dart';

// ---------------------------------------------------------------------------
// «ذكّرني قبلها»: لأي شي له يوم (موعد، مهمة، حلاقة، غسيل سيارة، تجديد جواز).
// قبل بيوم = الساعة 8 الليل («بكرة: …»)، وأكثر من كذا = 9 الصبح.
// ---------------------------------------------------------------------------

/// المفتاح: للعنصر المفرد بمعرّفه، وللروتين بمفتاح قاعدته (كل مرة تتكرر).
String beforeKeyOf(PlanItem i) => i.oneOffId != null
    ? 'before.o:${i.oneOffId}'
    : 'before.r:${i.ruleKey ?? i.key.split('#').first}';

String beforeKeyForOneOff(String id) => 'before.o:$id';
String beforeKeyForRule(String ruleKey) => 'before.r:$ruleKey';

/// كم يوم قبل (0 = ما يحتاج).
int beforeDaysOf(Map<String, String> meta, String key) =>
    int.tryParse(meta[key] ?? '') ?? 0;

String beforeLabel(int days) => switch (days) {
  0 => 'ما يحتاج',
  1 => 'قبلها بيوم',
  2 => 'قبلها بيومين',
  7 => 'قبلها بأسبوع',
  _ => nums('قبلها بـ$days أيام'),
};

const beforeOptions = [0, 1, 2, 7];

/// صف الاختيار في شاشات الإضافة والتعديل.
class RemindBeforeField extends StatelessWidget {
  const RemindBeforeField({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const FieldLabel('ذكّرني قبلها'),
      OptionGrid(
        columns: 4,
        children: [
          for (final d in beforeOptions)
            OptionTile(
              label: switch (d) {
                0 => 'لا',
                1 => 'بيوم',
                2 => 'بيومين',
                _ => 'بأسبوع',
              },
              selected: value == d,
              onTap: () => onChanged(d),
            ),
        ],
      ),
    ],
  );
}

/// من ورقة العنصر: اختيار سريع، ويتحفظ على طول.
Future<void> showRemindBeforeSheet(
  BuildContext context,
  WidgetRef ref,
  PlanItem i,
) async {
  final key = beforeKeyOf(i);
  final cur = beforeDaysOf(ref.read(appDataProvider).meta, key);
  final v = await showAppSheet<int>(
    useRootNavigator: true,
    context: context,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetHeader(
              'ذكّرني قبل «${i.title}»',
              subtitle: i.ruleKey != null
                  ? 'كل مرة يتكرر فيها'
                  : 'قبل بيوم يجيك الساعة 8 الليل',
            ),
            OptionGrid(
              columns: 2,
              children: [
                for (final d in beforeOptions)
                  OptionTile(
                    label: beforeLabel(d),
                    selected: cur == d,
                    onTap: () => Navigator.pop(ctx, d),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  if (v == null) return;
  await setBeforeDays(ref, key, v);
  if (context.mounted) {
    toast(context, v == 0 ? 'بدون تذكير مسبق' : 'نذكّرك ${beforeLabel(v)}');
  }
}

Future<void> setBeforeDays(WidgetRef ref, String key, int days) {
  final ctrl = ref.read(appDataProvider.notifier);
  return days == 0 ? ctrl.deleteMeta(key) : ctrl.setMeta(key, '$days');
}

/// التنبيهات المسبقة للأسبوعين الجايين.
List<PlannedNotification> beforeNotifications(
  ScheduleEngine engine,
  Map<String, String> meta,
  Day today,
) {
  final wanted = <String, int>{
    for (final e in meta.entries)
      if (e.key.startsWith('before.') && (int.tryParse(e.value) ?? 0) > 0)
        e.key: int.parse(e.value),
  };
  if (wanted.isEmpty) return const [];
  final out = <PlannedNotification>[];
  final seen = <String>{};
  for (var k = 1; k <= 14; k++) {
    final d = today.add(k);
    for (final i in engine.day(d).items) {
      final key = beforeKeyOf(i);
      final n = wanted[key];
      if (n == null) continue;
      final at = d.add(-n);
      if (at.isBefore(today)) continue;
      final id = '$key@${d.key}';
      if (!seen.add(id)) continue;
      final when = n == 1
          ? 'بكرة'
          : n == 7
          ? 'بعد أسبوع'
          : nums('بعد $n أيام');
      out.add(
        PlannedNotification(
          id: notificationId(at, 'before:$id'),
          date: at,
          minute: n == 1 ? 20 * 60 : 9 * 60,
          kind: NotifyKind.appointments,
          itemKey: i.key,
          title: '$when: ${i.title}',
          body: '${fmtDayLong(d)} · ${fmtTime(i.start % minutesPerDay)}',
          important: true,
        ),
      );
    }
  }
  return out;
}
