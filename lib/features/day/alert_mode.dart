import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/setting_row.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/fx.dart';
import '../../services/notifications.dart' show alarmMetaKey, alertKeyOf;
import '../../services/plus.dart' show plusUnlockedProvider;
import '../../state/providers.dart';
import '../settings/plus_page.dart' show PlusBadge, requirePlus;
import '../../core/app_sheet.dart';

/// كيف ننبّهك لنشاط: إشعار عادي، منبّه بصوت، أو بدون.
enum AlertMode {
  notify('إشعار', 'تنبيه عادي في وقته', Icons.notifications_none),
  alarm('منبّه', 'صوت منبّه قصير في وقته', Icons.alarm),
  off('بدون', 'ما ننبّهك لهذا النشاط', Icons.notifications_off_outlined);

  const AlertMode(this.label, this.hint, this.icon);
  final String label;
  final String hint;
  final IconData icon;
}

AlertMode alertModeOf(Map<String, String> meta, String itemKey) =>
    switch (meta[alarmMetaKey(itemKey)]) {
      'alarm' => AlertMode.alarm,
      'off' => AlertMode.off,
      _ => AlertMode.notify,
    };

Future<void> setAlertMode(WidgetRef ref, String itemKey, AlertMode m) => ref
    .read(appDataProvider.notifier)
    .setMeta(alarmMetaKey(itemKey), switch (m) {
      AlertMode.notify => '',
      AlertMode.alarm => 'alarm',
      AlertMode.off => 'off',
    });

/// الأنشطة اللي لها تنبيه في هذا اليوم (حسب إعدادات التنبيهات).
final notifyingKeysProvider = Provider.family<Set<String>, Day>((ref, day) {
  final plan = ref.watch(dayPlanProvider(day));
  final s = ref.watch(appDataProvider.select((d) => d.settings));
  return {
    for (final n in planNotifications(plan, s, today: day, now: -1).send)
      alertKeyOf(n.itemKey),
  };
});

/// أيقونة صغيرة في ركن البطاقة: جرس للإشعار، ساعة للمنبّه، جرس مشطوب
/// للبدون. ضغطها يغيّر الطريقة. null = النشاط ما له تنبيه أصلًا.
class AlertBadge extends ConsumerWidget {
  const AlertBadge({super.key, required this.item, required this.date});
  final PlanItem item;
  final Day date;

  static bool shows(WidgetRef ref, PlanItem i, Day date) {
    final mode = alertModeOf(ref.watch(appDataProvider).meta, i.key);
    if (mode != AlertMode.notify) return true;
    return ref.watch(notifyingKeysProvider(date)).contains(alertKeyOf(i.key));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final mode = alertModeOf(ref.watch(appDataProvider).meta, item.key);
    return Semantics(
      button: true,
      label: 'طريقة التنبيه: ${mode.label}',
      excludeSemantics: true,
      child: InkResponse(
        radius: 16,
        onTap: () => pickAlertMode(context, ref, item),
        child: Icon(
          mode.icon,
          size: 14,
          color: mode == AlertMode.alarm ? c.now : c.muted,
        ),
      ),
    );
  }
}

/// «كيف أنبّهك؟» لنشاط من بطاقته.
Future<void> pickAlertMode(
  BuildContext context,
  WidgetRef ref,
  PlanItem item,
) async {
  final cur = alertModeOf(ref.read(appDataProvider).meta, item.key);
  final plus = ref.read(plusUnlockedProvider);
  final m = await showAppSheet<AlertMode>(
    useRootNavigator: true,
    context: context,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetHeader('كيف أنبّهك؟', subtitle: item.title),
            for (final x in AlertMode.values)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: IconSquare(x.icon),
                title: Text(x.label),
                subtitle: Text(x.hint),
                trailing: x == AlertMode.alarm && !plus && x != cur
                    ? const PlusBadge()
                    : Icon(
                        x == cur ? Icons.check_circle : Icons.circle_outlined,
                        color: x == cur ? ctx.c.now : ctx.c.line,
                      ),
                onTap: () => Navigator.pop(ctx, x),
              ),
          ],
        ),
      ),
    ),
  );
  if (m == null || m == cur || !context.mounted) return;
  // المنبّه من بلس.
  if (m == AlertMode.alarm && !requirePlus(context, ref)) return;
  Fx.tap();
  await setAlertMode(ref, item.key, m);
  if (context.mounted) {
    toast(context, switch (m) {
      AlertMode.notify => 'بنذكّرك بإشعار وقت «${item.title}»',
      AlertMode.alarm => 'بنبّهك بمنبّه وقت «${item.title}»',
      AlertMode.off => 'ما بننبّهك لـ«${item.title}»',
    });
  }
}

/// «كيف أذكّرك؟» في نماذج الإعداد: صف بالقيمة الحالية، إشعار أو منبّه.
class AlertModeRow extends ConsumerWidget {
  const AlertModeRow({super.key, required this.value, required this.onChanged});
  final AlertMode value;
  final ValueChanged<AlertMode> onChanged;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plus = ref.watch(plusUnlockedProvider);
    return SettingRow(
      label: 'كيف أذكّرك؟',
      value: value.label,
      onTap: () async {
        final m = await pickOne<AlertMode>(
          context,
          title: 'كيف أذكّرك في وقته؟',
          values: const [AlertMode.notify, AlertMode.alarm],
          label: (m) =>
              m == AlertMode.alarm && !plus ? '${m.label} (بلس)' : m.label,
          selected: value,
        );
        if (m == null || !context.mounted) return;
        // المنبّه من بلس.
        if (m == AlertMode.alarm && !requirePlus(context, ref)) return;
        onChanged(m);
      },
    );
  }
}
