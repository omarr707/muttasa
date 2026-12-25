import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    hide Day;
import 'package:schedule_core/schedule_core.dart';
import 'package:timezone/timezone.dart' as tz;

import '../features/day/sleep_now.dart' show SleepNow;

/// ما يُرسل عند الضغط على تنبيه أو زر داخله.
class NotificationTap {
  const NotificationTap({
    required this.date,
    required this.itemKey,
    this.action,
  });
  final Day date;
  final String itemKey;

  /// 'done' أو 'snooze' أو 'call' أو null (فتح).
  final String? action;
}

/// NotificationScheduler: نافذة متحركة (اليوم والغد وبعده) بـ zonedSchedule.
/// iOS يسمح بـ 64 تنبيهًا معلّقًا فقط، فلا نجدول أبعد.
class NotificationService {
  NotificationService._();
  static final instance = NotificationService._();

  final _plugin = FlutterLocalNotificationsPlugin();
  final taps = StreamController<NotificationTap>.broadcast();
  bool _ready = false;
  bool _exact = false;

  /// آخر ضغطة إشعار: «يومي» ما تفتح الترحيب أو شاشة النوم فوقها.
  DateTime? lastTapAt;
  bool get tappedJustNow =>
      lastTapAt != null &&
      DateTime.now().difference(lastTapAt!) < const Duration(seconds: 8);

  NotificationTap? launchTap;

  static const _channels = {
    NotifyKind.prayer: ('prayer', 'الصلاة', Importance.max),
    NotifyKind.appointments: ('appointments', 'المواعيد', Importance.high),
    NotifyKind.routine: ('routine', 'الروتين', Importance.defaultImportance),
    NotifyKind.water: ('water', 'الماء', Importance.low),
    NotifyKind.suggestions: (
      'suggestions',
      'العبارات والاقتراحات',
      Importance.low,
    ),
  };

  Future<void> init() async {
    if (_ready || kIsWeb) return;
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    final darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
      notificationCategories: [
        DarwinNotificationCategory(
          'item',
          actions: [
            DarwinNotificationAction.plain(
              'done',
              'تمّ',
              options: {DarwinNotificationActionOption.foreground},
            ),
            DarwinNotificationAction.plain(
              'snooze',
              'بعد ساعة',
              options: {DarwinNotificationActionOption.foreground},
            ),
          ],
        ),
        DarwinNotificationCategory(
          'med',
          actions: [
            DarwinNotificationAction.plain(
              'done',
              'أخذته',
              options: {DarwinNotificationActionOption.foreground},
            ),
            DarwinNotificationAction.plain(
              'snooze',
              'بعد 10 د',
              options: {DarwinNotificationActionOption.foreground},
            ),
          ],
        ),
        DarwinNotificationCategory(
          'contact',
          actions: [
            DarwinNotificationAction.plain(
              'call',
              'اتصل',
              options: {DarwinNotificationActionOption.foreground},
            ),
            DarwinNotificationAction.plain(
              'snooze',
              'بعد ساعة',
              options: {DarwinNotificationActionOption.foreground},
            ),
            DarwinNotificationAction.plain(
              'done',
              'تمّ',
              options: {DarwinNotificationActionOption.foreground},
            ),
          ],
        ),
      ],
    );
    await _plugin.initialize(
      settings: InitializationSettings(android: android, iOS: darwin),
      onDidReceiveNotificationResponse: (r) {
        final t = _parse(r.payload, r.actionId);
        if (t == null) return;
        // التطبيق لسّا يقوم (ما فيه مستمع): نحفظه لين تجهز الواجهة،
        // بدل ما يضيع الضغط وينفتح «يومي» على العموم.
        if (taps.hasListener) {
          taps.add(t);
        } else {
          launchTap = t;
        }
      },
    );
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true && launchTap == null) {
      launchTap = _parse(
        launch!.notificationResponse?.payload,
        launch.notificationResponse?.actionId,
      );
    }
    final androidImpl = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (androidImpl != null) {
      // قناة لكل نوع، فيتحكم المستخدم بصوت الصلاة منفصلًا.
      for (final ch in _channels.values) {
        await androidImpl.createNotificationChannel(
          AndroidNotificationChannel(ch.$1, ch.$2, importance: ch.$3),
        );
      }
      // الأدوية: قناة لكل صوت (أندرويد يربط الصوت بالقناة).
      for (final t in MedTone.values) {
        await androidImpl.createNotificationChannel(_medChannel(t.file));
      }
      _exact = await androidImpl.canScheduleExactNotifications() ?? false;
    }
    _ready = true;
  }

  static AndroidNotificationChannel _medChannel(
    String? sound,
  ) => AndroidNotificationChannel(
    'med_${sound ?? 'system'}',
    sound == null
        ? 'الأدوية'
        : 'الأدوية · ${MedTone.values.firstWhere((t) => t.file == sound).label}',
    importance: Importance.high,
    sound: sound == null ? null : RawResourceAndroidNotificationSound(sound),
  );

  NotificationDetails _details(PlannedNotification n) {
    if (n.med || n.sound != null) {
      final ch = _medChannel(n.sound);
      return NotificationDetails(
        android: AndroidNotificationDetails(
          ch.id,
          ch.name,
          importance: Importance.high,
          priority: Priority.high,
          sound: ch.sound,
          category: AndroidNotificationCategory.reminder,
          actions: !n.med
              ? null
              : const [
                  AndroidNotificationAction(
                    'done',
                    'أخذته',
                    showsUserInterface: true,
                  ),
                  AndroidNotificationAction(
                    'snooze',
                    'بعد 10 د',
                    showsUserInterface: true,
                  ),
                ],
        ),
        iOS: DarwinNotificationDetails(
          categoryIdentifier: n.med ? 'med' : null,
          sound: n.sound == null ? null : '${n.sound}.wav',
          interruptionLevel: n.important || !n.med
              ? InterruptionLevel.timeSensitive
              : InterruptionLevel.active,
        ),
      );
    }
    final ch = _channels[n.kind]!;
    return NotificationDetails(
      android: AndroidNotificationDetails(
        ch.$1,
        ch.$2,
        importance: ch.$3,
        priority: n.kind == NotifyKind.prayer
            ? Priority.max
            : Priority.defaultPriority,
        category: n.kind == NotifyKind.prayer
            ? AndroidNotificationCategory.reminder
            : null,
        actions: !n.actionable
            ? null
            : [
                if (n.contact)
                  const AndroidNotificationAction(
                    'call',
                    'اتصل',
                    showsUserInterface: true,
                  ),
                const AndroidNotificationAction(
                  'snooze',
                  'بعد ساعة',
                  showsUserInterface: true,
                ),
                const AndroidNotificationAction(
                  'done',
                  'تمّ',
                  showsUserInterface: true,
                ),
              ],
      ),
      iOS: DarwinNotificationDetails(
        categoryIdentifier: !n.actionable
            ? null
            : (n.contact ? 'contact' : 'item'),
        // مستوى الانتباه time-sensitive للصلاة والمواعيد فقط.
        interruptionLevel:
            (n.kind == NotifyKind.prayer || n.kind == NotifyKind.appointments)
            ? InterruptionLevel.timeSensitive
            : InterruptionLevel.active,
      ),
    );
  }

  /// تنبيه واحد بعد [minutes] (دواء «بعد 10 د»).
  Future<void> snooze({
    required Day date,
    required String itemKey,
    required String title,
    required String body,
    String? sound,
    int minutes = 10,
  }) async {
    if (!_ready) return;
    final when = tz.TZDateTime.now(tz.local).add(Duration(minutes: minutes));
    final n = PlannedNotification(
      id: notificationId(date, '$itemKey#snooze'),
      date: date,
      minute: 0,
      kind: NotifyKind.appointments,
      itemKey: itemKey,
      title: title,
      body: body,
      actionable: true,
      med: true,
      sound: sound,
    );
    try {
      await _plugin.zonedSchedule(
        id: n.id,
        scheduledDate: when,
        title: title,
        body: body,
        payload: '${date.key}|$itemKey',
        androidScheduleMode: _exact
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
        notificationDetails: _details(n),
      );
    } catch (e) {
      debugPrint('تعذّر التأجيل: $e');
    }
  }

  NotificationTap? _parse(String? payload, String? action) {
    if (payload == null || !payload.contains('|')) return null;
    final i = payload.indexOf('|');
    return NotificationTap(
      date: Day.parse(payload.substring(0, i)),
      itemKey: payload.substring(i + 1),
      action: (action == null || action.isEmpty) ? null : action,
    );
  }

  /// Android 13+: نطلب الإذن بعد التهيئة مع شرح، لا عند أول فتح.
  /// Android 14+: المنبّه الدقيق غير ممنوح افتراضيًا، نطلبه لدقة الصلاة.
  Future<bool> requestPermissions() async {
    await init();
    final androidImpl = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (androidImpl != null) {
      final ok = await androidImpl.requestNotificationsPermission() ?? false;
      if (!(await androidImpl.canScheduleExactNotifications() ?? false)) {
        await androidImpl.requestExactAlarmsPermission();
      }
      _exact = await androidImpl.canScheduleExactNotifications() ?? false;
      return ok;
    }
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    return await ios?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        ) ??
        false;
  }

  /// هل التنبيهات مسموحة الحين؟ (null = ما نقدر نعرف، مثل الاختبارات)
  Future<bool?> enabled() async {
    try {
      await init();
      final androidImpl = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (androidImpl != null) {
        return await androidImpl.areNotificationsEnabled();
      }
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      if (ios != null) return (await ios.checkPermissions())?.isEnabled;
    } catch (_) {}
    return null;
  }

  /// يستبدل كل التنبيهات المعلّقة بالخطة الجديدة. المعرّف مشتق من (date, itemKey).
  Future<void> reschedule(List<PlannedNotification> list) async {
    if (!_ready) return;
    try {
      await _plugin.cancelAllPendingNotifications();
      final cap = defaultTargetPlatform == TargetPlatform.iOS ? 60 : 240;
      for (final n in list.take(cap)) {
        final when = tz.TZDateTime.from(n.when, tz.local);
        if (when.isBefore(tz.TZDateTime.now(tz.local))) continue;
        await _plugin.zonedSchedule(
          id: n.id,
          scheduledDate: when,
          title: n.title,
          body: n.body,
          payload: '${n.date.key}|${n.itemKey}',
          androidScheduleMode: _exact
              ? AndroidScheduleMode.exactAllowWhileIdle
              : AndroidScheduleMode.inexactAllowWhileIdle,
          notificationDetails: _details(n),
        );
      }
    } catch (e) {
      debugPrint('تعذّر جدولة التنبيهات: $e');
    }
  }
}

/// يجمع خطط التنبيه للأيام القادمة. أندرويد: أسبوع كامل (والخلفية تجدد
/// كل كم ساعة). iOS (حد 64 معلّقًا): كل شي ليومين، والصلاة والمواعيد لعشرة
/// أيام، وآخر تنبيه «افتح مُتَّسَع» عشان ما تنقطع.
List<PlannedNotification> notificationWindow(
  ScheduleEngine engine,
  AppSettings s,
  Day today,
  int now, {
  List<Goal> goals = const [],
  bool? ios,
  SleepNow? sleepNow,
  Set<String> alarms = const {},
  Set<String> muted = const {},
  Day? lastOpen,
}) {
  final isIos = ios ?? defaultTargetPlatform == TargetPlatform.iOS;
  // «بنام الحين»: سكوت إلا الصلاة لين المنبه.
  bool quietNow(PlannedNotification n) =>
      sleepNow != null &&
      n.kind != NotifyKind.prayer &&
      !n.important &&
      n.when.isAfter(sleepNow.start) &&
      n.when.isBefore(sleepNow.quietUntil);
  List<PlannedNotification> dayOf(int k) {
    final plan = engine.day(today.add(k));
    // وقت القيلولة ساكت مثل وقت النوم، إلا الصلاة والقيلولة نفسها.
    final naps = plan.items.where((i) => i.icon == 'nap').toList();
    return planNotifications(
      plan,
      s,
      today: today,
      now: now,
      // العبارة التحفيزية تدخل ضمن الحد اليومي، وتسقط أول شي.
      extra: [
        ?phraseNotification(engine, s.motivation, today.add(k), goals: goals),
        // «لما أغيب بس»: بعد يومين و5 و10 من آخر فتح، مربوطة بعادتك أو هدفك.
        ?comebackNotification(
          s.motivation,
          today.add(k),
          lastOpen: lastOpen,
          habit: _habitName(engine, today),
          goal: goals.isEmpty ? null : goals.first.title,
        ),
      ],
    ).send.map((n) => withAlarm(n, alarms)).where((n) {
      if (quietNow(n)) return false;
      // «بدون»: اخترت ما ننبّهك لهذا النشاط من بطاقته.
      if (muted.contains(alertKeyOf(n.itemKey))) return false;
      if (n.kind == NotifyKind.prayer || n.important) return true;
      return !naps.any(
        (i) => n.itemKey != i.key && n.minute > i.start && n.minute < i.end,
      );
    }).toList();
  }

  final alarm = sleepNowAlarm(sleepNow);
  if (!isIos) {
    return [?alarm, for (var k = 0; k < 7; k++) ...dayOf(k)];
  }

  const cap = 60;
  final out = <PlannedNotification>[
    ?alarm,
    for (var k = 0; k < 2; k++) ...dayOf(k),
  ];
  var lastDay = today.add(1);
  for (var k = 2; k <= 10 && out.length < cap - 1; k++) {
    final key = [
      for (final n in dayOf(k))
        if (n.kind == NotifyKind.prayer ||
            n.kind == NotifyKind.appointments ||
            n.itemKey == 'comeback')
          n,
    ];
    if (out.length + key.length > cap - 1) break;
    out.addAll(key);
    lastDay = today.add(k);
  }
  out.sort((a, b) => a.when.compareTo(b.when));
  final kept = out.take(cap - 1).toList();
  if (kept.isNotEmpty) lastDay = kept.last.date;
  // آخر يوم مغطّى، الساعة 8 مساءً: نذكّره يفتح التطبيق.
  kept.add(
    PlannedNotification(
      id: notificationId(lastDay, 'open-app'),
      date: lastDay,
      minute: 20 * 60,
      kind: NotifyKind.appointments,
      itemKey: 'open-app',
      title: 'افتح مُتَّسَع',
      body: 'افتح مُتَّسَع عشان نكمّل تنبيهاتك للأيام الجاية.',
    ),
  );
  return kept;
}

// ---------------------------------------------------------------------------
// «نبّهني»: منبّه قصير (ست ثواني) بدل الإشعار العادي، تختاره لكل نشاط.
// ---------------------------------------------------------------------------

/// النشاط بدون رقم الجلسة: «habit:quran#2» ← «habit:quran».
String alertKeyOf(String itemKey) => itemKey.split('#').first;

String alarmMetaKey(String itemKey) => 'alert.${alertKeyOf(itemKey)}';

/// الأنشطة اللي اخترت لها «نبّهني».
Set<String> alarmKeysOf(Map<String, String> meta) => {
  for (final e in meta.entries)
    if (e.key.startsWith('alert.') && e.value == 'alarm')
      e.key.substring('alert.'.length),
};

/// أول عادة فعّالة باسمها (لرسالة الغياب).
String? _habitName(ScheduleEngine e, Day d) {
  for (final r in e.rulesOn(d)) {
    final c = r.config;
    if (c is FlexConfig && r.kind == RuleKind.habit && c.title.isNotEmpty) {
      return c.title;
    }
  }
  return null;
}

/// مفتاح آخر يوم فتحت فيه التطبيق (أساس رسائل الغياب).
const lastOpenKey = 'app.lastOpen';

Day? lastOpenOf(Map<String, String> meta) {
  final v = meta[lastOpenKey];
  if (v == null || v.isEmpty) return null;
  try {
    return Day.parse(v);
  } catch (_) {
    return null;
  }
}

/// الأنشطة اللي اخترت لها «بدون تنبيه».
Set<String> mutedKeysOf(Map<String, String> meta) => {
  for (final e in meta.entries)
    if (e.key.startsWith('alert.') && e.value == 'off')
      e.key.substring('alert.'.length),
};

PlannedNotification withAlarm(PlannedNotification n, Set<String> alarms) {
  if (n.med || n.sound != null || !alarms.contains(alertKeyOf(n.itemKey))) {
    return n;
  }
  return PlannedNotification(
    id: n.id,
    date: n.date,
    minute: n.minute,
    kind: n.kind,
    itemKey: n.itemKey,
    title: n.title,
    body: n.body,
    actionable: n.actionable,
    contact: n.contact,
    suggestion: n.suggestion,
    sound: MedTone.alarm.file,
    important: true,
  );
}

/// شاشة مساعدة: هل الإذن مطلوب؟
Future<bool?> askNotificationPermission(
  BuildContext context,
) => showDialog<bool>(
  context: context,
  builder: (ctx) => AlertDialog(
    title: const Text('نذكّرك في وقتك؟'),
    content: const Text(
      'نرسل تنبيهات محلية من جهازك فقط: الصلاة في وقتها، والمواعيد والروتين قبلها بدقائق. تقدر تتحكم بكل نوع من الإعدادات.',
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(ctx, false),
        child: const Text('لاحقًا'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(ctx, true),
        child: const Text('فعّل التنبيهات'),
      ),
    ],
  ),
);

/// منبه «بنام الحين»: تنبيه بصوت وأعلى أهمية في وقته.
PlannedNotification? sleepNowAlarm(SleepNow? s) {
  final a = s?.alarm;
  if (a == null || a.isBefore(DateTime.now())) return null;
  final d = Day.fromDateTime(a);
  return PlannedNotification(
    id: notificationId(d, 'sleepnow-alarm'),
    date: d,
    minute: a.hour * 60 + a.minute,
    kind: NotifyKind.prayer,
    itemKey: 'sleepnow-alarm',
    title: 'صحّ النوم',
    body: 'خلص نومك المؤقت. افتح مُتَّسَع واضغط «صحيت».',
    sound: s!.tone,
    important: true,
  );
}
