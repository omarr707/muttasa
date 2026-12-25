import '../features/progress/plus_offer.dart' show plusNotifications;
import '../features/car/car_model.dart' show carNotifications;
import '../features/day/remind_before.dart' show beforeNotifications;
import '../features/day/sleep_now.dart' show sleepNowOf;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart' show femaleUser;
import 'package:workmanager/workmanager.dart';

import '../main.dart' show boot;
import '../state/providers.dart';
import 'badge.dart';
import 'home_widget_sync.dart';
import 'notifications.dart';

/// اسم المهمة (ونفسه معرّف BGTask في iOS: Info.plist وAppDelegate).
const refreshTask = 'app.muttasa.refresh';

/// كل كم ساعة يجدد التنبيهات بدون ما يفتح المستخدم التطبيق: أندرويد
/// WorkManager، وiOS Background App Refresh (النظام يقرر الوقت الفعلي).
Future<void> registerBackgroundRefresh() async {
  if (kIsWeb ||
      !(defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS)) {
    return;
  }
  try {
    await Workmanager().initialize(backgroundDispatcher);
    await Workmanager().registerPeriodicTask(
      refreshTask,
      refreshTask,
      frequency: const Duration(hours: 6),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
  } catch (e) {
    debugPrint('تعذّر تسجيل مهمة الخلفية: $e');
  }
}

@pragma('vm:entry-point')
void backgroundDispatcher() {
  Workmanager().executeTask((task, _) async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      await refreshNotificationsInBackground();
      return true;
    } catch (e) {
      debugPrint('مهمة الخلفية: $e');
      return false;
    }
  });
}

/// يفتح البيانات ويعيد جدولة التنبيهات للأيام الجاية.
Future<void> refreshNotificationsInBackground() async {
  final c = ProviderContainer(overrides: await boot(waitForUnlock: false));
  try {
    final data = c.read(appDataProvider);
    femaleUser = data.profile?.gender == 'female';
    if (!data.onboarded) return;
    await NotificationService.instance.init();
    await NotificationService.instance.reschedule(
      notificationWindow(
          c.read(engineProvider),
          data.settings,
          c.read(todayProvider),
          c.read(nowMinuteProvider),
          goals: data.goals,
          sleepNow: sleepNowOf(data.meta),
          alarms: alarmKeysOf(data.meta),
          muted: mutedKeysOf(data.meta),
          lastOpen: lastOpenOf(data.meta),
        )
        ..addAll(carNotifications(data.meta, c.read(todayProvider)))
        ..addAll(
          beforeNotifications(
            c.read(engineProvider),
            data.meta,
            c.read(todayProvider),
          ),
        )
        ..addAll(plusNotifications(data.meta, c.read(todayProvider))),
    );
    await syncHomeWidget(
      c.read(engineProvider).day(c.read(todayProvider)),
      c.read(nowMinuteProvider),
    );
    await syncBadge(
      data.meta,
      c.read(engineProvider).day(c.read(todayProvider)),
    );
  } finally {
    c.dispose();
  }
}
