import 'features/day/add_sheet.dart' show showAddSheet;
import 'features/day/sleep_now.dart' show showSleepNowSheet;
import 'features/day/sudden.dart' show showSuddenSheet;
import 'services/badge.dart';
import 'services/live_activity.dart';
import 'services/shortcuts.dart';
import 'services/push.dart';
import 'features/home/groups.dart' show inviteCodeOf, groupsProvider;
import 'features/home/sharing_page.dart' show handleInviteLink, openSharedItem;
import 'features/progress/plus_offer.dart' show plusNotifications;
import 'features/car/car_model.dart' show carNotifications;
import 'features/day/remind_before.dart' show beforeNotifications;
import 'features/day/sleep_now.dart' show sleepNowOf;
import 'features/day/parent_frame.dart' show isContainer;
import 'dart:async';

import 'package:app_links/app_links.dart';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import 'core/art/logo.dart';
import 'core/art/scene.dart';
import 'core/theme.dart';
import 'features/day/now_tag.dart' show scrollToNowProvider;
import 'features/meds/meds.dart' show takeMed, snoozeMed;
import 'features/day/notification_open.dart' show openFromNotification;
import 'router.dart';
import 'services/backend.dart';
import 'services/contact_actions.dart';
import 'services/backup.dart';
import 'services/cloud/cloud.dart';
import 'services/home_widget_sync.dart';
import 'services/notifications.dart';
import 'state/providers.dart';
import 'features/day/series.dart' show extendSeries;

class MuttasaApp extends ConsumerStatefulWidget {
  const MuttasaApp({super.key, this.notifications = true});

  /// يُطفأ في الاختبارات.
  final bool notifications;

  @override
  ConsumerState<MuttasaApp> createState() => _MuttasaAppState();
}

class _MuttasaAppState extends ConsumerState<MuttasaApp>
    with WidgetsBindingObserver {
  Timer? _debounce;
  StreamSubscription<NotificationTap>? _taps;
  StreamSubscription<Uri>? _links;
  StreamSubscription<Map<String, String>>? _pushTaps;

  /// وضع توفير البطارية: نوقف حركة الرسومات لحالها.
  bool _saver = false;

  /// افتتاح الشعار عند تشغيل التطبيق (ما يظهر في الاختبارات).
  /// ما نعرضه إذا انفتح التطبيق من تنبيه: نروح للحدث مباشرة.
  late bool _intro =
      widget.notifications && NotificationService.instance.launchTap == null;
  bool _introFading = false;

  Future<void> _checkSaver() async {
    if (!widget.notifications) return;
    try {
      final v = await Battery().isInBatterySaveMode;
      if (mounted && v != _saver) setState(() => _saver = v);
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    SceneLib.load();
    _checkSaver();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onOpen());
    if (widget.notifications) {
      _taps = NotificationService.instance.taps.stream.listen(_handleTap);
      _takeLaunchTap();
      AppShortcuts.init(_handleShortcut);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => LiveActivity.sync(ref.read(appDataProvider)),
      );
      _startLinks();
    }
  }

  /// رابط دعوة (muttasa.app/j/?c=…) وإشعارات المجموعات: تفتح البطاقة.
  Future<void> _startLinks() async {
    PushService.instance.start();
    _pushTaps = PushService.instance.taps.stream.listen(_openPush);
    try {
      final links = AppLinks();
      _links = links.uriLinkStream.listen(_openLink);
    } catch (_) {}
    final launch = await PushService.instance.launchTap();
    if (launch != null) unawaited(_openPush(launch));
  }

  Future<BuildContext?> _rootContext() async {
    final router = ref.read(routerProvider);
    router.go('/day');
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    final nav = router.routerDelegate.navigatorKey.currentContext;
    return nav != null && nav.mounted ? nav : null;
  }

  Future<void> _openLink(Uri uri) async {
    // روابطنا بس (مو رجوع تسجيل الدخول من قوقل مثلًا).
    if (uri.host != 'muttasa.app' && uri.scheme != 'muttasa') return;
    final code = inviteCodeOf(uri.toString());
    if (code == null || !ref.read(appDataProvider).onboarded) return;
    final nav = await _rootContext();
    if (nav != null && nav.mounted) await handleInviteLink(nav, ref, code);
  }

  Future<void> _openPush(Map<String, String> p) async {
    final nav = await _rootContext();
    if (nav != null && nav.mounted) {
      await openSharedItem(nav, ref, p['group']!, p['item']);
    }
  }

  /// اختصار من أيقونة التطبيق: نفتح «يومي» وبعدها الورقة نفسها.
  Future<void> _handleShortcut(String type) async {
    final router = ref.read(routerProvider);
    final today = ref.read(todayProvider);
    ref.read(selectedDayProvider.notifier).set(today);
    router.go('/day');
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    final nav = router.routerDelegate.navigatorKey.currentContext;
    if (nav == null || !nav.mounted) return;
    switch (type) {
      case 'sudden':
        await showSuddenSheet(nav, ref);
      case 'add':
        await showAddSheet(nav, ref, today);
      case 'sleep':
        await showSleepNowSheet(nav, ref);
    }
  }

  /// ضغطة تنبيه وصلت قبل ما نسمع (فتح بارد أو رجوع من الخلفية).
  void _takeLaunchTap() {
    final launch = NotificationService.instance.launchTap;
    if (launch != null) {
      NotificationService.instance.launchTap = null;
      NotificationService.instance.lastTapAt = DateTime.now();
      WidgetsBinding.instance.addPostFrameCallback((_) => _handleTap(launch));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounce?.cancel();
    _taps?.cancel();
    _links?.cancel();
    _pushTaps?.cancel();
    super.dispose();
  }

  DateTime? _pausedAt;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _pausedAt = DateTime.now();
      ref.read(groupsProvider.notifier).flushShop();
    }
    if (state == AppLifecycleState.resumed) {
      // اللي ما انرسل للمجموعات (انقطع النت أو انقفل التطبيق) يكمل.
      ref.read(groupsProvider.notifier).resume();
      if (widget.notifications) _takeLaunchTap();
      _onOpen();
      _checkSaver();
      if (widget.notifications) {
        AppShortcuts.takePending().then((t) {
          if (t != null && mounted) _handleShortcut(t);
        });
      }
      // رجع بعد أكثر من دقيقتين: نمرّر للعنصر الحالي. أقل من كذا: مكانه.
      final away = _pausedAt == null
          ? Duration.zero
          : DateTime.now().difference(_pausedAt!);
      if (away > const Duration(minutes: 2) && !_fromTap) {
        ref.read(scrollToNowProvider.notifier).request();
      }
    }
  }

  /// عند الفتح: تحديث الساعة، إقفال الأيام الماضية، وإعادة جدولة التنبيهات.
  Future<void> _onOpen() async {
    ref.read(clockProvider.notifier).refresh();
    if (!ref.read(appDataProvider).onboarded) return;
    await ref.read(appDataProvider.notifier).closePastDays();
    await ref.read(appDataProvider.notifier).autoEndTimers();
    // الأحداث والمناسبات المتكررة: نولّد المرات الجاية.
    await extendSeries(ref);
    // آخر فتح: رسائل الغياب تنحسب منه، وتنلغي لما ترجع.
    final todayKey = ref.read(todayProvider).key;
    if (ref.read(appDataProvider).meta[lastOpenKey] != todayKey) {
      await ref.read(appDataProvider.notifier).setMeta(lastOpenKey, todayKey);
    }
    if (widget.notifications) {
      // نسخة تلقائية يومية على الجهاز.
      unawaited(
        BackupService.autoBackup(
          ref.read(appDataProvider.notifier).exportBackup(),
          ref.read(todayProvider),
        ),
      );
    }
    if (widget.notifications) {
      await ref.read(appDataProvider.notifier).refreshCalendar();
      // القياس اليومي المجهول (لوحة التحكم). يفشل بهدوء.
      unawaited(
        Backend.ping(
          data: ref.read(appDataProvider),
          engine: ref.read(engineProvider),
          today: ref.read(todayProvider),
          account: ref.read(cloudProvider).signedIn,
        ),
      );
    }
    _scheduleSoon();
  }

  void _scheduleSoon() {
    if (!widget.notifications) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 800), () {
      if (!mounted || !ref.read(appDataProvider).onboarded) return;
      final engine = ref.read(engineProvider);
      final s = ref.read(appDataProvider).settings;
      final today = ref.read(todayProvider);
      final now = ref.read(nowMinuteProvider);
      NotificationService.instance.reschedule(
        notificationWindow(
            engine,
            s,
            today,
            now,
            goals: ref.read(appDataProvider).goals,
            sleepNow: sleepNowOf(ref.read(appDataProvider).meta),
            alarms: alarmKeysOf(ref.read(appDataProvider).meta),
            muted: mutedKeysOf(ref.read(appDataProvider).meta),
            lastOpen: lastOpenOf(ref.read(appDataProvider).meta),
          )
          ..addAll(carNotifications(ref.read(appDataProvider).meta, today))
          ..addAll(
            beforeNotifications(engine, ref.read(appDataProvider).meta, today),
          )
          ..addAll(plusNotifications(ref.read(appDataProvider).meta, today)),
      );
      unawaited(syncHomeWidget(engine.day(today), now));
      unawaited(syncBadge(ref.read(appDataProvider).meta, engine.day(today)));
    });
  }

  /// آخر ضغطة تنبيه: نمنع «ارجع للحين» التلقائي يغطي على الحدث.
  DateTime? _tapAt;
  bool get _fromTap =>
      _tapAt != null &&
      DateTime.now().difference(_tapAt!) < const Duration(seconds: 5);
  int _tapSeq = 0;

  Future<void> _handleTap(NotificationTap t) async {
    _tapAt = DateTime.now();
    NotificationService.instance.lastTapAt = _tapAt;
    final ctrl = ref.read(appDataProvider.notifier);
    final plan = ref.read(dayPlanProvider(t.date));
    final item = plan.byKey(t.itemKey);
    final medLine = t.itemKey.startsWith('med:')
        ? plan.lines.where((l) => l.key == t.itemKey).firstOrNull
        : null;
    if (medLine != null && t.action == 'done') {
      await takeMed(ref, t.date, medLine.key);
      return;
    } else if (medLine != null && t.action == 'snooze') {
      await snoozeMed(ref, t.date, medLine);
      return;
    } else if (item != null && t.action == 'done') {
      await ctrl.markDone(t.date, item);
    } else if (item != null && t.action == 'call') {
      final person = ref
          .read(appDataProvider)
          .people
          .where((p) => p.id == item.personId)
          .firstOrNull;
      if (person != null) await openContact(person, call: true);
    } else if (item != null && t.action == 'snooze') {
      final slot = postponeHourSlot(
        plan,
        item,
        ref.read(nowMinuteProvider),
        frameKeys: {
          for (final f in plan.items)
            if (isContainer(f)) f.key,
        },
      );
      if (slot != null) await ctrl.postponeHour(t.date, item, slot);
    }
    ref.read(selectedDayProvider.notifier).set(t.date);
    // دايمًا نمرّر المفتاح: الماء والحركة والتنفّس سطور خفيفة مو عناصر،
    // وكانت تفتح «يومي» بدون ما تفتح نافذتها. والرقم يخلي نفس التنبيه
    // مرتين يفتح مرتين.
    _tapSeq++;
    final router = ref.read(routerProvider);
    router.go(
      t.itemKey == 'open-app'
          ? '/day'
          : '/day?focus=${Uri.encodeQueryComponent(t.itemKey)}&n=$_tapSeq',
    );
    // سوّاها من زر الإشعار نفسه: خلاص.
    if (t.action != null || t.itemKey == 'open-app') return;
    // نفتح الشي نفسه فوق كل شي (صفحة ثانية، ترحيب، شاشة النوم)، بعد ما
    // تستقر «يومي». قبل كانت تنفتح من «يومي» وتضيع تحت الصفحات المفتوحة.
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    final nav = router.routerDelegate.navigatorKey.currentContext;
    if (nav == null || !nav.mounted) return;
    openFromNotification(nav, ref, t.date, t.itemKey);
  }

  @override
  Widget build(BuildContext context) {
    // أي تغيير في الجدول يعيد حساب التنبيهات القادمة.
    ref.listen(engineProvider, (_, _) => _scheduleSoon());
    ref.listen(
      appDataProvider.select((d) => d.meta['sleepnow']),
      (_, _) => _scheduleSoon(),
    );
    ref.listen(todayProvider, (_, _) => _onOpen());
    if (widget.notifications) {
      ref.listen(appDataProvider, (_, d) => LiveActivity.sync(d));
    }
    // يبقي الحساب والمزامنة شغّالة طول ما التطبيق مفتوح.
    ref.watch(cloudProvider.select((c) => c.signedIn));
    if (widget.notifications) ref.watch(pushSyncProvider);
    final router = ref.watch(routerProvider);
    final s = ref.watch(appDataProvider.select((d) => d.settings));
    useArabicDigits = s.arabicDigits;
    femaleUser =
        ref.watch(appDataProvider.select((d) => d.profile?.gender)) == 'female';
    return MaterialApp.router(
      title: 'مُتَّسَع',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: switch (s.theme) {
        ThemePref.system => ThemeMode.system,
        ThemePref.light => ThemeMode.light,
        ThemePref.dark => ThemeMode.dark,
      },
      // حجم الخط من الإعدادات، مع سقف لتكبير النظام حتى لا تلتف العناوين.
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        final system = mq.textScaler.scale(10) / 10;
        final scale = s.fontSize.factor * system.clamp(.85, 1.1);
        // «تقليل الحركة»: من الجوال، أو من الإعدادات، أو مع توفير البطارية.
        final still = mq.disableAnimations || !s.motion || _saver;
        Widget app = MediaQuery(
          data: mq.copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: still,
          ),
          child: child!,
        );
        if (_intro) {
          app = Stack(
            children: [
              app,
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: _introFading,
                  child: AnimatedOpacity(
                    opacity: _introFading ? 0 : 1,
                    duration: const Duration(milliseconds: 280),
                    onEnd: () => setState(() => _intro = false),
                    child: _IntroSplash(
                      onDone: () =>
                          Future.delayed(const Duration(milliseconds: 250), () {
                            if (mounted) setState(() => _introFading = true);
                          }),
                    ),
                  ),
                ),
              ),
            ],
          );
        }
        return app;
      },
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: router,
    );
  }
}

/// الافتتاح: المربعات تتجمع من الزوايا، ثم «الحين» المرجاني، ثم الاسم.
class _IntroSplash extends StatefulWidget {
  const _IntroSplash({required this.onDone});
  final VoidCallback onDone;
  @override
  State<_IntroSplash> createState() => _IntroSplashState();
}

class _IntroSplashState extends State<_IntroSplash> {
  bool _name = false;

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 800), () {
      if (mounted) setState(() => _name = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ColoredBox(
      color: c.page,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LogoMark(
              size: 112,
              center: c.coral,
              motion: LogoMotion.intro,
              onDone: widget.onDone,
            ),
            const SizedBox(height: 14),
            AnimatedOpacity(
              opacity: _name ? 1 : 0,
              duration: const Duration(milliseconds: 400),
              child: const Wordmark(height: 56),
            ),
          ],
        ),
      ),
    );
  }
}
