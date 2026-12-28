import 'dart:math' as math;
import 'calendar_page.dart';
import 'announce_card.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:schedule_core/schedule_core.dart';

import '../car/car_page.dart' show CarDayCard;
import '../shop/shop_day.dart'
    show ShopDayCard, ShopEntry, ShopTile, shopEntriesOf;
import '../../core/hijri.dart';
import '../settings/profile_screen.dart';
import 'ask_duration.dart';
import 'reward_card.dart';
import '../../core/theme.dart';
import '../../core/burst.dart';
import '../../core/widgets.dart';
import '../../services/notifications.dart' show NotificationService;
import '../search/search_page.dart' show openSearch;
import '../settings/people_bulk.dart' show openAddPeople;
import '../../state/providers.dart';
import '../goals/quit_screens.dart';
import '../settings/settings_screen.dart' show pushPage;
import '../challenges/challenges.dart' show ChallengeProgress;
import '../challenges/challenges_page.dart'
    show ChallengeDetailPage, challengeProgressProvider;
import 'add_sheet.dart';
import 'sudden.dart' show SuddenFab, isSudden, showSuddenSheet;
import 'flex_work.dart';
import 'free_time_sheet.dart';
import 'friend_line.dart';
import 'friday_sheet.dart';
import 'meals.dart';
import '../onboarding/welcome.dart' show showWelcomeOnce, welcomePendingKey;
import 'drinks.dart' show DrinkEntry, DrinkTile, drinkEntriesOf;
import 'fast_sheet.dart' show fastBrokeAt;
import 'rails.dart';
import '../lists/task_lists.dart'
    show DueListsCard, LinkedListsBlock, rollLinkedLists;
import 'season_card.dart';
import 'item_card.dart';
import 'hour_grid.dart';
import 'hours.dart';
import 'first_run.dart' show FirstTipsCard, NotifPermissionCard;
import 'sleep_now.dart' show NapEntry, NapTile, SleepBanner, napsOf;
import 'item_sheet.dart';
import 'light_day_sheet.dart';
import 'missed_sheet.dart';
import 'now_tag.dart';
import 'outing_slot.dart';
import 'sleep_log.dart' show WakeCard;
import '../night/night_page.dart';
import 'conflict_sheet.dart';
import 'account_nudge.dart';
import 'welcome_back.dart';
import 'parent_frame.dart';
import 'reorder_sheet.dart';
import '../../core/reveal.dart';
import '../settings/settings_gear.dart';
import '../../core/app_sheet.dart';

enum _Filter { all, done }

/// «يومي»: تنفّذ فيه.
class DayScreen extends ConsumerStatefulWidget {
  const DayScreen({super.key, this.focusKey, this.focusNonce});
  final String? focusKey;

  /// يتغير مع كل ضغطة تنبيه، فنفس التنبيه مرتين يفتح مرتين.
  final String? focusNonce;
  @override
  ConsumerState<DayScreen> createState() => _DayScreenState();
}

class _DayScreenState extends ConsumerState<DayScreen> {
  /// «الشهر»: التقويم مكان قائمة اليوم.
  var _monthView = false;

  /// من التقويم: يروح ليومه ويوقف على الحدث نفسه.
  void _openFromCalendar(CalEntry e) {
    ref.read(selectedDayProvider.notifier).set(e.date);
    setState(() => _monthView = false);
    final key = e.dayKey;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _scrollTo(key, tries: 1),
    );
  }

  _Filter _filter = _Filter.all;

  /// الفراغات الطويلة اللي فتحتها (بدقيقة بدايتها).
  final Set<int> _openGaps = {};

  /// قسم «الليل»: null يعني الافتراضي (مفتوح وأنت صاحي قبل صحيانك).
  bool? _nightOpen;

  final _scroll = ScrollController();

  /// سطر الموسم يظهر بس لما تكون بطاقات الموسم فوق برّا الشاشة.
  final _seasonHidden = ValueNotifier<bool>(false);
  final _hereKey = GlobalKey();
  final _nightHereKey = GlobalKey();

  /// «ارجع للحين» تظهر لما يكون «أنت هنا» برّا الشاشة.
  bool _awayFromNow = false;
  final Map<String, bool> _frameOpen = {};
  final Set<String> _hideDone = {};
  bool _grid = false;

  /// مفاتيح صفوف الجدول للتمرير للعنصر الحالي أو عنصر الإشعار.
  final Map<String, GlobalKey> _rowKeys = {};

  /// مفاتيح العناصر داخل الإطارات.
  final Map<String, GlobalKey> _childKeys = {};

  /// العنصر الابن ← مفتاح الإطار الأب اللي يحتويه.
  final Map<String, String> _frameOf = {};

  /// آخر عنصر انضاف: نبرزه ثواني.
  String? _flash;
  Timer? _flashTimer;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final h = _scroll.offset > 160;
      if (h != _seasonHidden.value) _seasonHidden.value = h;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final d = ref.read(selectedDayProvider);
      unawaited(autoWake(ref));
      unawaited(rollLinkedLists(ref, ref.read(todayProvider)));
      unawaited(ref.read(appDataProvider.notifier).enableLoveTouchOnce());
      if (_openNightIfAsleep()) return;
      // ترحيب مرة وحدة بعد التهيئة.
      // الترحيب والرجوع وحفظ الحساب: بعد ما تقفل، ننزل للحين برضو
      // (قبل كان يوقف فوق، ومؤشر «الحين» ما يبان بعد تسجيل الدخول).
      var shown = false;
      // جاي من إشعار: يفتح الشي نفسه، بدون ترحيب فوقه.
      final fromTap =
          widget.focusKey != null || NotificationService.instance.tappedJustNow;
      if (fromTap) {
        shown = true;
      } else if (ref.read(appDataProvider).meta[welcomePendingKey] == '1') {
        await showWelcomeOnce(context, ref);
        shown = true;
      } else if (await maybeWelcomeBack(context, ref)) {
        shown = true;
      } else if (mounted && await maybeAccountNudge(context, ref)) {
        shown = true;
      }
      if (!mounted) return;
      if (!shown && shouldShowFriday(ref, d)) {
        unawaited(showFridaySheet(context, ref, d));
      }
      _scrollTo(widget.focusKey);
      // البيانات ممكن توصل بعد أول رسم (استرجاع الحساب): نعيد المحاولة.
      _retryTimer = Timer(const Duration(milliseconds: 900), () {
        if (mounted && !_userScrolled) _scrollTo(widget.focusKey, tries: 1);
      });
    });
    _life = AppLifecycleListener(
      onResume: () {
        unawaited(autoWake(ref));
        unawaited(rollLinkedLists(ref, ref.read(todayProvider)));
        _openNightIfAsleep();
      },
    );
  }

  late final AppLifecycleListener _life;

  @override
  void dispose() {
    _flashTimer?.cancel();
    _retryTimer?.cancel();
    _spotTimer?.cancel();
    _life.dispose();
    _scroll.dispose();
    _seasonHidden.dispose();
    super.dispose();
  }

  /// سياق «أنت هنا»: خط الليل، أو خط الحين، أو بطاقة العنصر الجاري.
  BuildContext? _nowContext() {
    final k = ref.read(nowTargetProvider)?.key;
    final inFrame = frameNowContexts.where((c) => c.mounted).firstOrNull;
    return _nightHereKey.currentContext ??
        _hereKey.currentContext ??
        inFrame ??
        (k == null
            ? null
            : _childKeys[k]?.currentContext ??
                  _rowKeys[_frameOf[k] ?? k]?.currentContext);
  }

  /// «صار شي» يصغر لأيقونة وقت التمرير، ويرجع لما توقف.
  bool _scrolling = false;

  /// المستخدم حرّك الشاشة بنفسه: ما نسحبه للحين بعدها.
  bool _userScrolled = false;
  Timer? _retryTimer;
  Timer? _spotTimer;

  bool _onScroll(ScrollNotification n) {
    final moving = n is ScrollUpdateNotification && (n.scrollDelta ?? 0) != 0;
    if (n is ScrollStartNotification && n.dragDetails != null) {
      _userScrolled = true;
    }
    if (n is ScrollStartNotification || moving) {
      if (!_scrolling) setState(() => _scrolling = true);
    } else if (n is ScrollEndNotification && _scrolling) {
      setState(() => _scrolling = false);
    }
    if (n is! ScrollEndNotification && n is! ScrollUpdateNotification) {
      return false;
    }
    _checkAway();
    return false;
  }

  /// «ارجع للحين» تظهر بس لما «أنت هنا» برّا الشاشة فعلًا (بعد كل رسم
  /// وكل تمرير، مو بس مع التمرير).
  void _checkAway() {
    if (!mounted) return;
    final isToday = ref.read(selectedDayProvider) == ref.read(todayProvider);
    var away = false;
    if (isToday && !_grid) {
      final ctx = _nowContext();
      final box = ctx?.findRenderObject();
      if (box is RenderBox && box.attached) {
        final y = box.localToGlobal(Offset.zero).dy;
        final h = MediaQuery.sizeOf(context).height;
        away = y < 140 || y > h - 120;
      } else {
        // المؤشر بعيد لدرجة إن القائمة ما رسمته: أكيد أنت بعيد عنه.
        away = ref.read(nowTargetProvider) != null;
      }
    }
    if (away != _awayFromNow) setState(() => _awayFromNow = away);
  }

  /// فتح التطبيق وهو نايم: شاشة النوم مباشرة («صحيت»).
  bool _openNightIfAsleep() {
    if (!mounted ||
        widget.focusKey != null ||
        NotificationService.instance.tappedJustNow ||
        !isAsleep(ref)) {
      return false;
    }
    final loc = GoRouter.of(context).state.matchedLocation;
    if (loc == '/night') return false;
    unawaited(context.push('/night'));
    return true;
  }

  @override
  void didUpdateWidget(DayScreen old) {
    super.didUpdateWidget(old);
    if (widget.focusKey != null &&
        (widget.focusKey != old.focusKey ||
            widget.focusNonce != old.focusNonce)) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollTo(widget.focusKey),
      );
    }
  }

  /// الإشعار: فتح الشي نفسه صار من فوق (app.dart › openFromNotification)
  /// عشان يطلع فوق أي صفحة. هنا بس اللي يخص «يومي» نفسها.
  bool _openFromNotification(String key) {
    if (key == 'sleepnow-alarm' || key == 'open-app') {
      if (_scroll.hasClients) _scroll.jumpTo(0);
      return true;
    }
    if (key == 'sleep') {
      unawaited(context.push('/night'));
      return true;
    }
    return false;
  }

  /// يمرّر للعنصر [key] (عنصر الإشعار)، أو للعنصر اللي عليه «الحين»
  /// بحيث يكون في ثلث الشاشة الأعلى.
  /// «أضف هنا» في قسم الليل. داخل النوم المخطط: نبيّن التعارض وأنت تقرر.
  Future<void> _addInNight(Day date, int a, int b, bool sleep) async {
    final now = ref.read(nowMinuteProvider);
    final isToday = date == ref.read(todayProvider);
    final at = isToday && a < now ? ((now + 4) ~/ 5) * 5 : a;
    if (b - at < 10) return;
    if (sleep) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('هذا وقت نومك'),
          content: Text(
            nums(
              'نومك المخطط لين ${fmtTime(b % minutesPerDay)}. اللي تضيفه هنا بيتعارض مع نومك، والقرار لك.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('رجوع'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('أضف رغم التعارض'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    if (!mounted) return;
    await showAddSheet(
      context,
      ref,
      date,
      start: at,
      end: sleep ? at + 30 : (b - at > 60 ? at + 60 : b),
    );
  }

  /// «العودة لليوم»: يحدد اليوم وينزل للحين في الجدول.
  void _backToToday() {
    ref.read(selectedDayProvider.notifier).set(ref.read(todayProvider));
    setState(() => _monthView = false);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollTo(null));
  }

  void _scrollTo(String? key, {int tries = 0}) {
    if (!mounted) return;
    final today = ref.read(todayProvider);
    if (key != null && tries == 0 && _openFromNotification(key)) return;
    // «وين أنا؟»: بعد ما توصل الشاشة للحين، المؤشر يسوي حركة تلفت النظر.
    if (key == null && tries == 0 && ref.read(selectedDayProvider) == today) {
      _spotTimer?.cancel();
      _spotTimer = Timer(const Duration(milliseconds: 420), () {
        if (mounted) ref.read(hereSpotlightProvider.notifier).fire();
      });
    }
    final k =
        key ??
        (ref.read(selectedDayProvider) == today
            ? ref.read(nowTargetProvider)?.key
            : null);
    // صاحي بعد نص الليل: «أنت هنا» في قسم الليل.
    final night = key == null ? _nightHereKey.currentContext : null;
    if (night != null) {
      Scrollable.ensureVisible(
        night,
        alignment: .3,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOut,
      );
      return;
    }
    // ما فيه عنصر جاري: خط «أنت هنا» بين البطاقات.
    final here = key == null ? _hereKey.currentContext : null;
    if (here != null) {
      Scrollable.ensureVisible(
        here,
        alignment: .3,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOut,
      );
      return;
    }
    if (k == null) return;
    final target = _rowKeys[_frameOf[k] ?? k]?.currentContext;
    if (target == null) {
      if (tries < 2) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _scrollTo(key, tries: tries + 1),
        );
      }
      return;
    }
    final f = _frameOf[k];
    if (f != null && _frameOpen[f] == false) {
      setState(() => _frameOpen[f] = true);
    }
    Scrollable.ensureVisible(
      _childKeys[k]?.currentContext ?? target,
      alignment: .25,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    // بعد كل رسم (تأكيد بند، تغيّر الوقت): نتأكد إن «ارجع للحين» في محلها.
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkAway());
    ref.listen(scrollToNowProvider, (_, _) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollTo(null));
    });
    // بعد أي إضافة: ننقلك لمكانها ونبرزها (بعد قفزة «الحين» لو تغيّر اليوم).
    ref.listen(revealProvider, (_, r) {
      if (r == null) return;
      void go(int n) => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (n > 0) return go(n - 1);
        setState(() => _flash = r.$1);
        _scrollTo(r.$1, tries: 1);
        _flashTimer?.cancel();
        _flashTimer = Timer(const Duration(milliseconds: 2400), () {
          if (mounted) setState(() => _flash = null);
        });
      });
      go(2);
    });
    // تغيير اليوم: اليوم يفتح على الحين، وباقي الأيام على أولها.
    ref.listen(selectedDayProvider, (_, d) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (d == ref.read(todayProvider)) {
          _scrollTo(null);
        } else if (_scroll.hasClients) {
          _scroll.jumpTo(0);
        }
      });
    });
    final date = ref.watch(selectedDayProvider);
    final today = ref.watch(todayProvider);
    final plan = ref.watch(dayPlanProvider(date));
    final engine = ref.watch(engineProvider);
    final profile = ref.watch(appDataProvider.select((d) => d.profile))!;
    final settings = ref.watch(appDataProvider.select((d) => d.settings));
    final now = ref.watch(nowMinuteProvider);
    final isToday = date == today;
    final missed = isToday ? missedToday(plan, now) : const <PlanItem>[];
    final fold = ref.watch(appDataProvider.select((d) => foldEmptyOf(d.meta)));

    // الرأس: اسم اليوم بخط كبير، وبجانبه «اليوم/بكرة/أمس»، وتحته التاريخ.
    final greg = nums(
      '${date.day} ${arabicMonths[date.month - 1]} ${date.year}',
    );
    final hijri = nums(hijriLabel(date, offset: profile.hijriOffset));
    final dateLine = switch (settings.headerDate) {
      HeaderDate.gregorian => greg,
      HeaderDate.hijri => hijri,
      HeaderDate.both =>
        '$greg · ${nums(hijriLabel(date, offset: profile.hijriOffset, short: true))}',
    };
    final relative = switch (date.difference(today)) {
      0 => 'اليوم',
      1 => 'بكرة',
      -1 => 'أمس',
      _ => null,
    };
    final contacts = ref.watch(appDataProvider.select((d) => d.contacts));
    final noPeople = ref.watch(appDataProvider.select((d) => d.people.isEmpty));
    final quitInvite = ref.watch(
      appDataProvider.select(
        (d) => d.quits.isEmpty && quitInviteDue(d.meta['quit.invite'], today),
      ),
    );
    final inviteHidden = ref.watch(
      appDataProvider.select((d) => d.meta['contacts.invite'] == 'hidden'),
    );

    return Scaffold(
      // «+» تحت على اليسار في مكانه، و«صار شي» تحت على اليمين (لليوم بس).
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (isToday && !_monthView)
              SuddenFab(
                compact: _scrolling,
                onTap: () => showSuddenSheet(context, ref),
              ),
            const Spacer(),
            // «ارجع للحين» بين الزرين تحت، عشان ما تغطي البطاقات.
            if (isToday && !_grid && !_monthView && _awayFromNow) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: c.now,
                    foregroundColor: Colors.white,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: () => _scrollTo(null),
                  icon: const Icon(Icons.my_location, size: 16),
                  label: const Text('الحين'),
                ),
              ),
              const Spacer(),
            ],
            _Fabs(
              onAdd: () => _monthView
                  ? showCalendarAdd(context, ref, date)
                  : showAddSheet(context, ref, date),
              onRearrange: null,
            ),
          ],
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: CustomScrollView(
                controller: _scroll,
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                      child: Row(
                        children: [
                          // الصورة قبل التاريخ: تفتح الملف الشخصي.
                          const ProfileAvatar(size: 40),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        arabicWeekdays[date.weekday]!,
                                        maxLines: 1,
                                        style: T.brand,
                                      ),
                                    ),
                                    if (relative != null) ...[
                                      const SizedBox(width: 8),
                                      GestureDetector(
                                        onTap: relative == 'اليوم'
                                            ? null
                                            : () => ref
                                                  .read(
                                                    selectedDayProvider
                                                        .notifier,
                                                  )
                                                  .set(today),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: c.accentSoft,
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                          ),
                                          child: Text(
                                            relative,
                                            style: T.micro.copyWith(
                                              color: c.accent,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                Text(
                                  dateLine,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: T.meta.copyWith(color: c.muted),
                                ),
                              ],
                            ),
                          ),
                          if (!date.isBefore(today))
                            _TopIcon(
                              tooltip: 'رتّب أو خفّف يومي',
                              onPressed: () =>
                                  _dayTools(context, date, plan, isToday),
                              icon: Icon(Icons.auto_fix_high, color: c.accent),
                            ),
                          const SettingsGear(),
                          _MiniRing(
                            progress: dayProgress(plan),
                            label: isToday
                                ? 'إنجازك'
                                : 'إنجاز ${arabicWeekdays[date.weekday]}',
                            onTap: () => context.go('/progress'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  // «اليوم | الشهر»: التقويم داخل يومي (umar 2026-12-25).
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
                      child: Segmented<bool>(
                        values: const [false, true],
                        labels: const ['يومي', 'الشهر'],
                        selected: _monthView,
                        onChanged: (v) => setState(() => _monthView = v),
                      ),
                    ),
                  ),
                  if (_monthView)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 140),
                        child: CalendarView(
                          onOpen: _openFromCalendar,
                          onSelect: (d) =>
                              ref.read(selectedDayProvider.notifier).set(d),
                        ),
                      ),
                    )
                  else ...[
                    SliverToBoxAdapter(
                      child: _DayNav(date: date, today: today),
                    ),
                    SliverToBoxAdapter(
                      child: _WeekStrip(
                        selected: date,
                        engine: engine,
                        today: today,
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border(bottom: BorderSide(color: c.line)),
                          ),
                          child: Row(
                            children: [
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  foregroundColor: c.ink2,
                                  textStyle: T.label.copyWith(fontSize: 12.5),
                                  visualDensity: VisualDensity.compact,
                                ),
                                onPressed: () => context.push('/lists'),
                                icon: const Icon(Icons.checklist, size: 18),
                                label: const Text('قوائمي'),
                              ),
                              const Spacer(),
                              // تحكم واحد: «عرض كل الساعات» / «طي الفترات».
                              // الطي يطوي الفراغات وساعات النوم اللي فتحتها
                              // بيدك، حتى لو كانت فوق خارج الشاشة.
                              if (!_grid)
                                Builder(
                                  builder: (_) {
                                    final expanded =
                                        !fold ||
                                        _openGaps.isNotEmpty ||
                                        _nightOpen == true;
                                    return TextButton.icon(
                                      style: TextButton.styleFrom(
                                        foregroundColor: expanded
                                            ? c.accent
                                            : c.ink2,
                                        textStyle: T.label.copyWith(
                                          fontSize: 12.5,
                                        ),
                                        visualDensity: VisualDensity.compact,
                                      ),
                                      onPressed: () {
                                        setState(() {
                                          _openGaps.clear();
                                          _nightOpen = expanded ? false : null;
                                        });
                                        ref
                                            .read(appDataProvider.notifier)
                                            .setMeta(
                                              hoursMetaKey,
                                              expanded ? 'fold' : 'all',
                                            );
                                      },
                                      icon: Icon(
                                        expanded
                                            ? Icons.unfold_less
                                            : Icons.unfold_more,
                                        size: 18,
                                      ),
                                      label: Text(
                                        expanded
                                            ? 'طي الفترات'
                                            : 'عرض كل الساعات',
                                      ),
                                    );
                                  },
                                ),
                              IconButton(
                                tooltip: 'بحث',
                                visualDensity: VisualDensity.compact,
                                color: c.ink2,
                                onPressed: () => openSearch(context),
                                icon: const Icon(Icons.search, size: 20),
                              ),
                              IconButton(
                                tooltip: _grid ? 'قائمة' : 'رتّب يومي',
                                visualDensity: VisualDensity.compact,
                                color: _grid ? c.accent : c.ink2,
                                onPressed: () => setState(() => _grid = !_grid),
                                icon: Icon(
                                  _grid
                                      ? Icons.view_agenda_outlined
                                      : Icons.grid_view,
                                  size: 20,
                                ),
                              ),
                              if (!_grid)
                                IconButton(
                                  tooltip: _filter == _Filter.all
                                      ? 'المنجزة بس'
                                      : 'الكل',
                                  visualDensity: VisualDensity.compact,
                                  color: _filter == _Filter.all
                                      ? c.ink2
                                      : c.accent,
                                  onPressed: () => setState(
                                    () => _filter = _filter == _Filter.all
                                        ? _Filter.done
                                        : _Filter.all,
                                  ),
                                  icon: const Icon(Icons.filter_list, size: 20),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    ...[
                      // الحالة الفعلية («نوم مؤقت · صحيت») وسطر «بعد كذا: …»
                      // ثابتين فوق وأنت تنزل في اليوم.
                      // تتصفّح يوم ثاني: التاريخ و«العودة لليوم» ثابتين فوق.
                      if (!isToday)
                        PinnedHeaderSliver(
                          child: _BackToTodayBar(
                            date: date,
                            onBack: _backToToday,
                          ),
                        ),
                      if (isToday)
                        PinnedHeaderSliver(
                          child: ColoredBox(
                            color: c.page,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  LateNightBanner(date: date, top: false),
                                  SleepBanner(
                                    fallback: FriendLine(
                                      plan: plan,
                                      now: now,
                                      waiting: missed.length,
                                      onReview: () =>
                                          showMissedSheet(context, ref, date),
                                      onOpen: (i) =>
                                          showItemSheet(context, ref, i, date),
                                      onEnded: (i) =>
                                          showItemSheet(context, ref, i, date),
                                      onDone: (i) => ref
                                          .read(appDataProvider.notifier)
                                          .markDone(date, i),
                                      onLater: (i) => ref
                                          .read(appDataProvider.notifier)
                                          .moveOnce(date, i, now + 15),
                                      onFree: (from, m) => showFreeTimeSheet(
                                        context,
                                        ref,
                                        date,
                                        from: from,
                                        minutes: m,
                                      ),
                                    ),
                                  ),
                                  // بطاقة الموسم فوق؟ سطر يذكّر بها.
                                  ValueListenableBuilder<bool>(
                                    valueListenable: _seasonHidden,
                                    builder: (context, hidden, _) => !hidden
                                        ? const SizedBox.shrink()
                                        : SeasonPeek(
                                            date: date,
                                            plan: plan,
                                            onOpen: () => _scroll.animateTo(
                                              0,
                                              duration: const Duration(
                                                milliseconds: 350,
                                              ),
                                              curve: Curves.easeOut,
                                            ),
                                          ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // أول تجربة: التلميحات الثلاث وإذن التنبيهات.
                              if (isToday) ...[
                                const AnnounceCards(),
                                const FirstTipsCard(),
                                const NotifPermissionCard(),
                              ],
                              // «صباح الخير» أول شي في اليوم (لين الظهر).
                              if (isToday) const WakeCard(),
                              if (!date.isAfter(today)) ...[
                                const SizedBox(height: 8),
                                _HabitChips(date: date, plan: plan),
                                if (plan.rails.isNotEmpty)
                                  RailStrip(
                                    rails: plan.rails,
                                    now: isToday ? now : null,
                                    date: date,
                                    broke: fastBrokeAt(ref, date),
                                  ),
                              ],
                              SeasonCards(date: date, plan: plan),
                              WorkArriveCard(date: date, plan: plan),
                              DueListsCard(date: date),
                              LinkedListsBlock(date: date, work: false),
                              // اليوم: «راجع» في سطر الرفيق. الأيام الماضية: الشريط.
                              if (missed.isNotEmpty && !isToday) ...[
                                const SizedBox(height: 8),
                                MissedBar(
                                  count: missed.length,
                                  when: missedWhen(missed, plan),
                                  onOpen: () =>
                                      showMissedSheet(context, ref, date),
                                ),
                              ],
                              _Banners(date: date, plan: plan, today: today),
                              if (isToday) QuitCheckInCard(date: today.prev),
                              QuitCheckInCard(date: date),
                              if (isToday &&
                                  contacts.enabled &&
                                  noPeople &&
                                  !inviteHidden)
                                const _ContactsInvite(),
                              if (isToday && quitInvite) const _QuitInvite(),
                            ],
                          ),
                        ),
                      ),
                      if (_grid)
                        SliverToBoxAdapter(
                          child: HourGrid(date: date, plan: plan),
                        )
                      else
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(12, 4, 16, 8),
                          // كل الصفوف مبنية (مو كسولة) عشان نقدر نمرّر للحين وين ما كان.
                          sliver: SliverToBoxAdapter(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (_filter == _Filter.all) ...[
                                  NightSection(
                                    plan: plan,
                                    open: _nightOpen,
                                    hereKey: _nightHereKey,
                                    onAdd: date.isBefore(today)
                                        ? null
                                        : (a, b, {sleep = false}) =>
                                              _addInNight(date, a, b, sleep),
                                    onToggle: () => setState(
                                      () => _nightOpen =
                                          !(_nightOpen ??
                                              (isToday && now < plan.wake)),
                                    ),
                                  ),
                                  const DayPart(night: false),
                                ],
                                ..._timeline(
                                  context,
                                  plan,
                                  date,
                                  today,
                                  settings,
                                ),
                              ],
                            ),
                          ),
                        ),
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
                          child: Column(
                            children: [
                              NightEntry(plan: plan),
                              const SizedBox(height: 12),
                              TextButton(
                                onPressed: () => ref
                                    .read(selectedDayProvider.notifier)
                                    .set(date.next),
                                child: Text(
                                  'عرض اليوم التالي · ${fmtDayLong(date.next)}',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// زر العصا: «رتّب يومي» (اليوم) و«يوم خفيف».
  Future<void> _dayTools(
    BuildContext context,
    Day date,
    DayPlan plan,
    bool isToday,
  ) async {
    final choice = await showAppSheet<String>(
      useRootNavigator: true,
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isToday)
              ListTile(
                leading: const Icon(Icons.auto_fix_high),
                title: const Text('رتّب يومي'),
                subtitle: const Text('المتأخر ينتقل لأقرب وقت فاضي بعد الآن'),
                onTap: () => Navigator.pop(ctx, 'rearrange'),
              ),
            ListTile(
              leading: const Icon(Icons.swap_vert),
              title: const Text('رتّب بالسحب'),
              subtitle: const Text('اختر الترتيب، ونوزّع الأوقات بين الثابت'),
              onTap: () => Navigator.pop(ctx, 'reorder'),
            ),
            ListTile(
              leading: const Icon(Icons.spa_outlined),
              title: const Text('يوم خفيف'),
              subtitle: const Text(
                'الثابت يبقى، والمرن نقترح نأجله. تراجع قبل التطبيق',
              ),
              onTap: () => Navigator.pop(ctx, 'light'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    if (choice == 'rearrange') {
      await rearrangeFlow(context, ref, date, plan);
    } else if (choice == 'reorder') {
      await showReorderSheet(context, ref, date);
    } else if (choice == 'light') {
      await showLightDaySheet(context, ref, date);
    }
  }

  List<Widget> _timeline(
    BuildContext context,
    DayPlan plan,
    Day date,
    Day today,
    AppSettings settings,
  ) {
    final c = context.c;
    final now = ref.watch(nowMinuteProvider);
    final isToday = date == today;
    final missedKeys = isToday
        ? missedToday(plan, now).map((i) => i.key).toSet()
        : const <String>{};
    // العناصر الفرعية: أعمال الجمعة داخل بطاقتها، وما أضافه المستخدم «تحت بطاقة»
    // يظهر داخل البطاقة الأب نفسها.
    final oneOffs = ref.watch(appDataProvider.select((d) => d.oneOffs));
    final parentOf = <String, String>{
      for (final o in oneOffs)
        if (o.parent != null && o.date == date) o.itemKey: o.parent!,
    };
    final children = <String, List<PlanItem>>{};
    for (final i in plan.items) {
      final p = parentOf[i.key];
      if (p != null && plan.byKey(p) != null) {
        (children[p] ??= []).add(i);
      }
    }
    final nestedKeys = {
      for (final l in children.values) ...l.map((i) => i.key),
      // الاستماع داخل بطاقة اللي يصاحبه.
      ...hostedCompanions(plan),
    };
    final items = plan.items
        .where((i) => _filter == _Filter.all || i.isDoneLike)
        .where((i) => !missedKeys.contains(i.key))
        .where((i) => !nestedKeys.contains(i.key))
        // اللي قبل صحيانك في قسم «الليل» فوق.
        .where((i) => _filter != _Filter.all || !isNightItem(plan, i))
        .toList();
    final fold = ref.watch(appDataProvider.select((d) => foldEmptyOf(d.meta)));
    // داخل الإطارات نعرض الفترة كاملة: حتى اللي فات (رمادي) وكل التذكيرات.
    final frameItems = _filter == _Filter.all
        ? plan.items.where((i) => !nestedKeys.contains(i.key)).toList()
        : items;
    final virtual = _filter == _Filter.all
        ? virtualFrames(plan)
        : const <PlanItem>[];
    // الماء يعيش في شريحته فوق، وفي الجدول نعرض تذكيره الجاي فقط.
    final nextWater = isToday
        ? plan.lines
              .where(
                (l) => l.kind == LineKind.water && !l.done && l.minute >= now,
              )
              .firstOrNull
        : null;
    // ومثله الحركة: التمرين الجاي فقط.
    final nextStand = isToday
        ? plan.lines
              .where(
                (l) =>
                    l.kind == LineKind.stand && !l.done && l.minute >= now - 30,
              )
              .firstOrNull
        : null;
    final meds = plan.lines.where((l) => l.kind == LineKind.med).toList();
    final lines = _filter == _Filter.all && settings.showLines
        ? plan.lines
              .where((l) => l.kind != LineKind.sleep)
              .where((l) => l.kind != LineKind.water || l == nextWater)
              .where((l) => l.kind != LineKind.stand || l == nextStand)
              // «بدأ صيامك» مكتوب في سطر الشريط نفسه.
              .where((l) => l.key != 'fast:start')
              .toList()
        // الدواء يطلع دايمًا، حتى لو الخطوط الخفيفة مخفية.
        : meds;
    final allLines = _filter == _Filter.all && settings.showLines
        ? plan.lines.where((l) => l.kind != LineKind.sleep).toList()
        : meds;
    // أعمال الجمعة صارت داخل إطار «صلاة الجمعة» (والكهف داخل الصباح).
    const _FridayGroup? fridayGroup = null;

    // بدائل «ترك عادة»: أسطر اختيارية منقّطة، ما تدخل في الإنجاز.
    final alts = _filter == _Filter.all && settings.showLines
        ? [for (final l in dayQuitLines(ref, date, plan)) QuitAltEntry(l)]
        : const <QuitAltEntry>[];

    // السناك المسجّل، وسطور بداية الصيام (عشان الشريط يلقى له مكان).
    final snackRaw = ref.watch(
      appDataProvider.select((d) => d.meta['snack.${date.key}']),
    );
    final snacks = _filter == _Filter.all && snackRaw != null
        ? [
            for (final (k, (m, t)) in snacksOf({
              'snack.${date.key}': snackRaw,
            }, date).indexed)
              SnackEntry(m, t, k),
          ]
        : const <SnackEntry>[];
    // المشروبات (الماء وغيره): كل شربة تطلع بوقتها مكتملة، وتنضغط للتعديل.
    final drinkMeta = ref.watch(
      appDataProvider.select(
        (d) => (d.meta['water.${date.key}'], d.meta['drink.${date.key}']),
      ),
    );
    final drinks = _filter == _Filter.all
        ? drinkEntriesOf(
            {'drink.${date.key}': drinkMeta.$2 ?? ''},
            ref.read(appDataProvider.notifier).waterSips(date),
            date,
          )
        : const <DrinkEntry>[];
    // الغفوات المسجّلة (القاعدة 1: كل شي صار يظهر في يومي بوقته).
    final napsRaw = ref.watch(
      appDataProvider.select((d) => d.meta['naps.${date.key}']),
    );
    final naps = napsRaw != null
        ? napsOf({'naps.${date.key}': napsRaw}, date)
        : const <NapEntry>[];
    // «تسوّقت» بوقتها (القاعدة 1).
    final shopRaw = ref.watch(
      appDataProvider.select(
        (d) => (d.meta['shop.spend'], d.meta['shop.lists']),
      ),
    );
    final shops = _filter == _Filter.all && shopRaw.$1 != null
        ? shopEntriesOf({
            'shop.spend': shopRaw.$1!,
            'shop.lists': shopRaw.$2 ?? '',
          }, date)
        : const <ShopEntry>[];
    // الصيام: علامة البداية والنهاية على الخط نفسه (والخط يتلوّن بينهم).
    final railMarks = _filter == _Filter.all
        ? [
            for (final r in plan.rails.where(
              (r) => r.kind == RailKind.fast,
            )) ...[
              if (r.start > plan.wake) FastMark(r),
              if (r.end < plan.bedtime.clamp(0, minutesPerDay))
                FastMark(r, end: true),
            ],
          ]
        : const <FastMark>[];

    if (items.isEmpty &&
        lines.isEmpty &&
        fridayGroup == null &&
        alts.isEmpty &&
        snacks.isEmpty &&
        naps.isEmpty &&
        shops.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _filter == _Filter.done
                ? 'ما فيه شي منجز بعد.'
                : (missedKeys.isNotEmpty
                      ? 'الباقي في «راجعها» فوق.'
                      : 'يومك فاضي. أضف من «روتيني» أو من زر +.'),
            textAlign: TextAlign.center,
            style: T.body.copyWith(color: c.muted),
          ),
        ),
      ];
    }

    // ندمج البطاقات والخطوط بالترتيب الزمني.
    var entries = <(int, Object)>[
      for (final i in items) (i.start, i),
      for (final l in lines) (l.minute, l),
      for (final a in alts) (a.line.minute, a),
      for (final dr in drinks) (dr.minute, dr),
      // السناك داخل وقت الإطار ينعرض بعده (الإطار ما يضم إلا عناصر الجدول).
      for (final sn in snacks)
        (
          items
                  .where(isContainer)
                  .where((f) => sn.minute >= f.start && sn.minute < f.end)
                  .firstOrNull
                  ?.end ??
              sn.minute,
          sn,
        ),
      for (final n in naps)
        (
          items
                  .where(isContainer)
                  .where((f) => n.minute >= f.start && n.minute < f.end)
                  .firstOrNull
                  ?.end ??
              n.minute,
          n,
        ),
      for (final sh in shops)
        (
          items
                  .where(isContainer)
                  .where((f) => sh.minute >= f.start && sh.minute < f.end)
                  .firstOrNull
                  ?.end ??
              sh.minute,
          sh,
        ),
      for (final rm in railMarks) (rm.minute, rm),
      if (fridayGroup != null) (fridayGroup.start, fridayGroup),
    ]..sort((a, b) => a.$1.compareTo(b.$1));

    // الإطار الأب: الدوام والتزاماتي والفترات الطويلة، والصباح والجمعة،
    // تضم كل ما يقع داخل وقتها (حتى اللي فات، ويظهر رمادي).
    final framed = <String, List<Object>>{};
    if (_filter == _Filter.all) {
      final frames = [...items.where(isContainer), ...virtual];
      if (frames.isNotEmpty) {
        PlanItem? frameAt(int m, Object o) =>
            o is _FridayGroup ||
                o is SnackEntry ||
                o is NapEntry ||
                o is ShopEntry ||
                o is FastMark ||
                (o is PlanItem && isContainer(o))
            ? null
            : frames.where((f) => m >= f.start && m < f.end).firstOrNull;
        final all = <(int, Object)>[
          for (final i in frameItems) (i.start, i),
          for (final l in allLines) (l.minute, l),
          for (final a in alts) (a.line.minute, a),
          for (final dr in drinks) (dr.minute, dr),
        ]..sort((a, b) => a.$1.compareTo(b.$1));
        for (final e in all) {
          final f = frameAt(e.$1, e.$2);
          if (f == null) continue;
          (framed[f.key] ??= []).add(e.$2);
          final o = e.$2;
          if (o is PlanItem) _frameOf[o.key] = f.key;
        }
        entries = [
          for (final e in entries)
            if (frameAt(e.$1, e.$2) == null) e,
          for (final v in virtual)
            if (framed.containsKey(v.key)) (v.start, v),
        ]..sort((a, b) => a.$1.compareTo(b.$1));
      }
    }

    // عناصر بأوقات متداخلة: بطاقة وحدة «N في نفس الوقت».
    bool groupable(Object o) =>
        o is PlanItem &&
        !isContainer(o) &&
        !o.asFrame &&
        !framed.containsKey(o.key) &&
        !isSudden(o) &&
        o.end > o.start;
    final grouped = <(int, Object)>[];
    for (var k = 0; k < entries.length; k++) {
      final e = entries[k];
      if (!groupable(e.$2)) {
        grouped.add(e);
        continue;
      }
      final members = [e.$2 as PlanItem];
      final between = <(int, Object)>[];
      var end = members.first.end;
      var j = k + 1;
      while (j < entries.length && entries[j].$1 < end) {
        final o = entries[j].$2;
        if (groupable(o)) {
          members.add(o as PlanItem);
          if (o.end > end) end = o.end;
        } else {
          between.add(entries[j]);
        }
        j++;
      }
      if (members.length < 2) {
        grouped.add(e);
        continue;
      }

      // اللي يهمك أول (يُحسب)، والباقي تحته بأزرارهم.
      members.sort((a, b) {
        if (a.counted != b.counted) return a.counted ? -1 : 1;
        return a.start.compareTo(b.start);
      });
      final first = (e.$2 as PlanItem).key;
      // المفتاح للتمرير: أول عنصر بالوقت.
      for (final m in members) {
        if (m.key != first) _frameOf[m.key] = first;
      }
      grouped.add((e.$1, _SameTime(members, e.$1, end, first)));
      // الأسطر اللي داخل وقت المجموعة تنعرض بعدها.
      grouped.addAll(between);
      k = j - 1;
    }
    entries = grouped;

    // خط زمني نحيف بدل عمود الوقت: نقطة بحالة العنصر، والوقت داخل البطاقة.
    Widget timeCol(int? minute, {double top = 12, PlanItem? item}) => SizedBox(
      width: 18,
      child: item == null
          ? null
          : Padding(
              padding: EdgeInsets.only(top: top + 6),
              child: _RailDot(item: item, now: isToday ? now : null),
            ),
    );

    Widget row(Object e) {
      if (e is _FridayGroup) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              timeCol(e.start),
              Expanded(
                child: FridayCard(date: date, plan: plan),
              ),
            ],
          ),
        );
      }
      if (e is _SameTime) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              timeCol(e.start, top: 14, item: e.items.first),
              Expanded(
                child: _SameTimeCard(group: e, date: date),
              ),
            ],
          ),
        );
      }
      if (e is SnackEntry) {
        return Row(
          children: [
            timeCol(null),
            Expanded(
              child: SnackTile(entry: e, date: date),
            ),
          ],
        );
      }
      if (e is ShopEntry) {
        return Row(
          children: [
            timeCol(null),
            Expanded(child: ShopTile(entry: e)),
          ],
        );
      }
      if (e is DrinkEntry) {
        return Row(
          children: [
            timeCol(null),
            Expanded(
              child: DrinkTile(entry: e, date: date),
            ),
          ],
        );
      }
      if (e is NapEntry) {
        return Row(
          children: [
            timeCol(e.minute, top: 8),
            Expanded(
              child: NapTile(entry: e, date: date),
            ),
          ],
        );
      }
      if (e is FastMark) {
        return Row(
          children: [
            timeCol(e.minute, top: 8),
            Expanded(
              child: RailMarkTile(mark: e, date: date),
            ),
          ],
        );
      }
      if (e is QuitAltEntry) {
        return Row(
          children: [
            timeCol(null),
            Expanded(
              child: QuitAltTile(line: e.line, date: date),
            ),
          ],
        );
      }
      if (e is PlanItem &&
          (framed.containsKey(e.key) ||
              (e.asFrame && _filter == _Filter.all))) {
        final complete = frameComplete(e, framed[e.key] ?? const []);
        // مفتوح دايمًا (المكتمل يبان باهت)، وينطوي بس لو ضغطته، ونتذكر.
        final closedKey = 'frame.closed.${date.key}.${e.key}';
        final openByDefault =
            ref.watch(appDataProvider.select((d) => d.meta[closedKey])) != '1';
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 18,
                child: Padding(
                  padding: const EdgeInsets.only(top: 20),
                  child: _RailDot(
                    item: e,
                    now: isToday ? now : null,
                    complete: complete,
                  ),
                ),
              ),
              Expanded(
                child: ParentFrame(
                  item: e,
                  date: date,
                  keyFor: (k) => _childKeys.putIfAbsent(k, GlobalKey.new),
                  children: framed[e.key] ?? const [],
                  open: _frameOpen[e.key] ?? openByDefault,
                  onToggle: () {
                    final open = !(_frameOpen[e.key] ?? openByDefault);
                    setState(() => _frameOpen[e.key] = open);
                    ref
                        .read(appDataProvider.notifier)
                        .setMeta(closedKey, open ? '' : '1');
                  },
                  hideDone: _hideDone.contains(e.key),
                  onToggleDone: () => setState(() {
                    if (!_hideDone.remove(e.key)) _hideDone.add(e.key);
                  }),
                  altBuilder: (a) =>
                      QuitAltTile(line: a.line, date: date, showTime: false),
                ),
              ),
            ],
          ),
        );
      }
      final child = e is PlanItem
          ? Reveal(
              active: _flash == e.key,
              scroll: false,
              child: ItemCard(
                item: e,
                date: date,
                highlight: widget.focusKey == e.key || _flash == e.key,
                nested: children[e.key] ?? const [],
              ),
            )
          : ReminderLineTile(line: e as ReminderLine, date: date);
      return Padding(
        padding: EdgeInsets.symmetric(vertical: e is PlanItem ? 4 : 0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            timeCol(
              e is PlanItem ? e.start : null,
              item: e is PlanItem ? e : null,
            ),
            Expanded(child: child),
          ],
        ),
      );
    }

    int endOf(Object o, int start) => switch (o) {
      final PlanItem i => i.end,
      final _SameTime g => g.end,
      final _FridayGroup g => g.end,
      _ => start,
    };

    // الفراغات الحقيقية من الجدول (مع القصيرة بين الأنشطة).
    final free = freeGaps(plan, minLength: 15);
    List<Widget> gaps(int from, int to) => [
      for (final w in gapRows(
        free: free
            .where(
              (g) => g.start >= from - 5 && g.start < to && g.start <= from + 5,
            )
            .firstOrNull,
        from: from,
        to: to,
        fold: fold,
        open: _openGaps.contains(from),
        onOpen: () => setState(() => _openGaps.add(from)),
        onSuggest: isToday && to - now >= quickFreeMinutes
            ? (a, b) {
                final at = a > now ? a : now;
                showFreeTimeSheet(
                  context,
                  ref,
                  date,
                  from: at,
                  minutes: b - at,
                );
              }
            : null,
        // أي فراغ حقيقي يتلمس: «أضف في هذا الوقت» باليوم والوقت جاهزين.
        // فراغ فات (أو يوم فات): ما فيه «أضف هنا».
        onAdd: date.isBefore(today) || (isToday && to - now < 10)
            ? null
            : (a, b) {
                final at = isToday && a < now ? ((now + 4) ~/ 5) * 5 : a;
                if (b - at < 10) return;
                // مدة مقترحة تخلص قبل أقرب التزام (ساعة بالكثير)، وتقدر تعدّلها.
                showAddSheet(
                  context,
                  ref,
                  date,
                  start: at,
                  end: b - at > 60 ? at + 60 : b,
                );
              },
      ))
        _onRail(fast: fastAt(plan, from) != null, w),
    ];

    /// الصفوف بالترتيب، وبينها الساعات الفاضية، و«أنت هنا» عند [here].
    List<Widget> build(List<(int, Object)> list, {int? here, int? free}) {
      final out = <Widget>[];
      int? cursor;
      var placed = here == null;
      void placeHere() {
        if (cursor != null && here! > cursor!) out.addAll(gaps(cursor!, here));
        out.add(
          KeyedSubtree(
            key: _hereKey,
            child: _onRail(
              fast: fastAt(plan, here!) != null,
              HereLine(
                now: here,
                free: free,
                onFree: free == null
                    ? null
                    : () => showFreeTimeSheet(
                        context,
                        ref,
                        date,
                        from: here,
                        minutes: free,
                      ),
              ),
            ),
          ),
        );
        if (cursor == null || here > cursor!) cursor = here;
        placed = true;
      }

      for (var k = 0; k < list.length; k++) {
        final e = list[k].$2;
        final start = list[k].$1;
        if (!placed && start > here!) placeHere();
        if (cursor != null && start > cursor!) out.addAll(gaps(cursor!, start));
        final end = endOf(e, start);
        if (cursor == null || end > cursor!) cursor = end;
        final rowKey = e is PlanItem
            ? e.key
            : e is _SameTime
            ? e.key
            : null;
        final w = _onRail(
          fast: fastAt(plan, list[k].$1) != null,
          rowKey != null
              ? KeyedSubtree(
                  key: _rowKeys.putIfAbsent(rowKey, GlobalKey.new),
                  child: row(e),
                )
              : row(e),
        );
        out.add(w);
      }
      if (!placed) placeHere();
      // بعد آخر شي لين موعد النوم: فراغ المساء كمان يتلمس.
      final bed = plan.bedtime.clamp(0, minutesPerDay);
      if (cursor != null && bed - cursor! >= 15) {
        out.addAll(gaps(cursor!, bed));
      }
      return out;
    }

    if (!isToday || _filter == _Filter.done) return build(entries);

    // اليوم: كل اليوم بالترتيب، والصفحة تفتح على «أنت هنا».
    final live = plan.items
        .where((i) => !missedKeys.contains(i.key))
        // حتى المنجز: إذا أنت داخل وقته، «أنت هنا» في بطاقته مو خط منفصل.
        .where((i) => i.start <= now && i.end > now)
        .toList();
    final current =
        live.where((i) => !isContainer(i)).firstOrNull ?? live.firstOrNull;
    final out = <Widget>[
      const Padding(
        padding: EdgeInsetsDirectional.only(start: 18),
        child: AskDurationCards(),
      ),
      const Padding(
        padding: EdgeInsetsDirectional.only(start: 18),
        child: RewardCard(),
      ),
      Padding(
        padding: const EdgeInsetsDirectional.only(start: 18),
        child: CarDayCard(date: date),
      ),
      Padding(
        padding: const EdgeInsetsDirectional.only(start: 18),
        child: ShopDayCard(date: date),
      ),
    ];
    // داخل فترة النوم (بعد منتصف الليل أو بعد موعد النوم) «أنت هنا» في
    // قسم الليل، مو هنا.
    final sleepSpan = current != null
        ? null
        : plan.busy
              .where((b) => b.kind == BusyKind.sleep)
              .where((b) => b.span.start <= now && now < b.span.end)
              .firstOrNull;
    final showHere = sleepSpan == null && current == null && now >= plan.wake;
    final next = entries
        .map((e) => e.$2)
        .whereType<PlanItem>()
        .where((i) => i.start > now)
        .map((i) => i.start)
        .fold<int?>(null, (m, v) => m == null || v < m ? v : m);
    out.addAll(
      build(
        entries,
        here: showHere ? now : null,
        free: next == null ? null : next - now,
      ),
    );
    return out;
  }
}

/// الخط الزمني النحيف خلف الصف: خط رفيع تمرّ عليه نقاط الحالة.
/// وقت الصيام: الخط نفسه كهرماني وأعرض.
Widget _onRail(Widget row, {bool fast = false}) => Builder(
  builder: (context) => Stack(
    children: [
      PositionedDirectional(
        start: fast ? 3 : 4,
        top: 0,
        bottom: 0,
        width: fast ? 4 : 2,
        child: ColoredBox(color: fast ? context.c.amber : context.c.line),
      ),
      row,
    ],
  ),
);

/// نقطة الخط الزمني: أخضر تمّ، مرجاني الحين، كهرماني ينتظر ردك، وفاضية للجاي.
/// الحين بالوقت نفسه: حتى لو العنصر تمّ، حلقته مرجانية لأنك داخل وقته.
class _RailDot extends StatelessWidget {
  const _RailDot({required this.item, required this.now, this.complete});
  final PlanItem item;

  /// الدقيقة الحالية إذا اليوم المعروض هو اليوم.
  final int? now;

  /// للإطارات: مكتمل بكل ما فيه (بدل حالة الإطار نفسه).
  final bool? complete;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final n = now;
    final done = complete ?? item.isDoneLike;
    final live = n != null && item.start <= n && n < item.end;
    final waiting =
        !done &&
        n != null &&
        item.end <= n &&
        item.counted &&
        item.status == ItemStatus.pending;
    final fill = done
        ? c.good
        : live
        ? c.now
        : waiting
        ? c.amber
        : c.bg;
    final edge = live
        ? c.now
        : done
        ? c.good
        : waiting
        ? c.amber
        : c.lineStrong;
    return Align(
      alignment: AlignmentDirectional.topStart,
      child: Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: fill,
          shape: BoxShape.circle,
          border: Border.all(color: edge, width: 2),
          boxShadow: live
              ? [
                  BoxShadow(
                    color: c.now.withValues(alpha: .25),
                    spreadRadius: 3,
                  ),
                ]
              : null,
        ),
      ),
    );
  }
}

/// صف العادات الخفيفة: الماء بعدّاده، والتنفس والوقفة.
/// «٤ من ٨»: الأكواب المشروبة من الهدف (عدد التذكيرات منفصل عنه).
String waterLabel(WidgetRef ref, Day date, List<ReminderLine> lines) {
  final rc = ref
      .watch(engineProvider)
      .rulesOn(date)
      .map((r) => r.config)
      .whereType<RemindersConfig>()
      .firstOrNull;
  if (rc == null) {
    return fmtCount(lines.where((l) => l.done).length, lines.length);
  }
  final goalMl = ref.watch(
    appDataProvider.select((d) => d.settings.waterGoalMl),
  );
  final per = (goalMl / rc.cups).round().clamp(1, 5000);
  final ml = waterMl(
    ref.watch(
      appDataProvider.select((d) => d.logs[recordKey(date, 'water')]?.value),
    ),
  );
  return fmtCount(ml ~/ per, rc.cups);
}

class _HabitChips extends ConsumerWidget {
  const _HabitChips({required this.date, required this.plan});
  final Day date;
  final DayPlan plan;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final quits = date == today
        ? ref.watch(
            appDataProvider.select(
              (d) => d.quits
                  .where((q) => q.active && !date.isBefore(q.startDay))
                  .toList(),
            ),
          )
        : const <QuitPlan>[];
    final shownQuit = quits.where((q) => !q.isPrivate).firstOrNull;
    final meals = plan.items.where((i) => i.kind == ItemKind.meal).toList();
    // وقت الصيام المتقطع: ما نعرض «سناك» (ولا يذكّرك بالأكل).
    final fastingNow =
        date == ref.watch(todayProvider) &&
        fastAt(plan, ref.watch(nowMinuteProvider)) != null &&
        fastBrokeAt(ref, date) == null;
    final snackOn =
        !fastingNow &&
        ref.watch(
          appDataProvider.select((d) => d.meta['snack.enabled'] != '0'),
        );
    // التحديات الشغّالة اليوم: «مشي 3/7»، وتتعلّم ✓ لما يتمّ يومها.
    final challenges = date == today
        ? ref
              .watch(challengeProgressProvider)
              .where((p) => p.todayIndex >= 0)
              .take(3)
              .toList()
        : const <ChallengeProgress>[];
    if (quits.isEmpty && meals.isEmpty && challenges.isEmpty) {
      return const SizedBox.shrink();
    }
    Widget chip({
      required IconData icon,
      required String label,
      required VoidCallback onTap,
      Color? bg,
      Color? fg,
      bool done = false,
      Widget? trailing,
    }) => Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: bg ?? c.card,
        shape: StadiumBorder(
          side: BorderSide(color: bg == null ? c.line : Colors.transparent),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              10,
              4,
              trailing == null ? 12 : 4,
              4,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  done ? Icons.check : icon,
                  size: 16,
                  color: done ? c.good : (fg ?? c.ink2),
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: T.label.copyWith(color: fg ?? c.ink, fontSize: 12.5),
                ),
                if (trailing != null) ...[const SizedBox(width: 6), trailing],
              ],
            ),
          ),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      // صف واحد يتمرر أفقيًا، وكل شريحة بعرضها الكامل.
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        child: Row(
          spacing: 8,
          children: [
            // الماء والتنفّس والحركة صارت في «صار شي › سجّل سريع» (بدون تكرار).
            if (meals.isNotEmpty) ...[
              chip(
                icon: Icons.restaurant,
                label:
                    'وجبات ${fmtCount(meals.where((i) => i.isDoneLike).length, meals.length)}',
                done: meals.every((i) => i.isDoneLike),
                onTap: () {
                  final next = meals.where((i) => !i.isDoneLike).firstOrNull;
                  if (next != null) showItemSheet(context, ref, next, date);
                },
              ),
              if (snackOn)
                chip(
                  icon: Icons.add,
                  label: 'سناك',
                  fg: c.accent,
                  onTap: () => showSnackSheet(context, ref, date),
                ),
            ],
            // ترك عادة: «يوم 50» و«جاتني رغبة». العادة الخاصة ما يظهر يومها.
            if (shownQuit != null) ...[
              chip(
                icon: quitIcon(shownQuit.kind),
                label: nums('يوم ${shownQuit.dayNumber(date)}'),
                onTap: () => openQuit(context, shownQuit),
              ),
            ],
            if (quits.isNotEmpty) ...[
              chip(
                icon: Icons.self_improvement,
                label: 'جاتني رغبة',
                onTap: () => urgeFor(context, ref, date),
              ),
            ],
            for (final p in challenges)
              chip(
                icon: Icons.emoji_events_outlined,
                label: nums(
                  '${p.challenge.title} ${p.met}/${p.challenge.goal}',
                ),
                done: p.todayMet,
                onTap: () =>
                    pushPage(context, ChallengeDetailPage(id: p.challenge.id)),
              ),
          ],
        ),
      ),
    );
  }
}

class _MiniRing extends StatelessWidget {
  const _MiniRing({required this.progress, required this.label, this.onTap});
  final Progress progress;
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final full = progress.total > 0 && progress.done >= progress.total;
    return Semantics(
      button: true,
      label: '$label ${progress.done} من ${progress.total}',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Burst(
              child: ProgressRing(
                progress: progress.ratio,
                size: 46,
                stroke: 4,
                // تتلوّن من الأزرق للأخضر كل ما قربت من الكمال.
                color: full
                    ? c.good
                    : Color.lerp(
                        c.accent,
                        c.good,
                        (progress.ratio * progress.ratio * .7).clamp(0.0, 1.0),
                      ),
                // العدد بدل نسبة صفرية لا تقول شي: «3/8» من مهام اليوم.
                child: progress.total == 0
                    ? Icon(Icons.check, size: 18, color: c.muted)
                    : (full
                          ? Icon(Icons.check, size: 20, color: c.good)
                          : Directionality(
                              textDirection: TextDirection.ltr,
                              child: Text(
                                nums('${progress.done}/${progress.total}'),
                                style: T.micro.copyWith(
                                  fontSize: 11.5,
                                  color: c.ink,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            )),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: T.micro.copyWith(
                fontSize: 10,
                color: c.muted,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WeekStrip extends ConsumerWidget {
  const _WeekStrip({
    required this.selected,
    required this.engine,
    required this.today,
  });
  final Day selected;
  final ScheduleEngine engine;
  final Day today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final ws = selected.weekStart;
    final set = ref.read(selectedDayProvider.notifier).set;
    return GestureDetector(
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v.abs() < 200) return;
        // اتجاه عربي: السحب لليمين يرجع للأسبوع السابق.
        set(selected.add(v > 0 ? 7 : -7));
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        child: Row(
          children: [
            for (var k = 0; k < 7; k++)
              Expanded(
                child: Builder(
                  builder: (_) {
                    final d = ws.add(k);
                    final on = d == selected;
                    final p = dayProgress(engine.day(d));
                    final fg = on ? c.onAccent : c.ink;
                    return Semantics(
                      button: true,
                      selected: on,
                      label: d == today
                          ? 'اليوم، ${fmtDayLong(d)}'
                          : fmtDayLong(d),
                      excludeSemantics: true,
                      child: GestureDetector(
                        onTap: () => set(d),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          height: 50,
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          // المعروض: خلفية ممتلئة. اليوم الحالي: إطار.
                          decoration: BoxDecoration(
                            color: on ? c.accent : Colors.transparent,
                            borderRadius: BorderRadius.circular(R.md),
                            border: d == today && !on
                                ? Border.all(color: c.accent, width: 1.5)
                                : null,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                arabicWeekdayLetters[d.weekday]!,
                                style: T.micro.copyWith(
                                  color: on ? c.onAccent : c.muted,
                                ),
                              ),
                              Text(
                                nums(d.day),
                                style: T.section.copyWith(
                                  color: fg,
                                  height: 1.3,
                                  fontWeight: d == today
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                              Container(
                                width: 4,
                                height: 4,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: p.total == 0
                                      ? Colors.transparent
                                      : (on
                                            ? c.onAccent
                                            : (p.ratio >= .999
                                                  ? c.good
                                                  : c.lineStrong)),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Fabs extends StatelessWidget {
  const _Fabs({required this.onAdd, required this.onRearrange});
  final VoidCallback onAdd;
  final VoidCallback? onRearrange;

  Widget _circle(
    BuildContext context, {
    required String label,
    required IconData icon,
    required double size,
    required bool primary,
    required VoidCallback onTap,
  }) {
    final c = context.c;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        label: label,
        child: Container(
          width: size,
          height: size,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: shadowFloat,
          ),
          child: Material(
            color: primary ? c.accent : c.card,
            shape: CircleBorder(
              side: primary ? BorderSide.none : BorderSide(color: c.line),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Icon(
                icon,
                color: primary ? c.onAccent : c.accent,
                size: size * .46,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (onRearrange != null) ...[
        _circle(
          context,
          label: 'رتّب أو خفّف يومي',
          icon: Icons.auto_fix_high,
          size: 42,
          primary: false,
          onTap: onRearrange!,
        ),
        const SizedBox(height: 12),
      ],
      _circle(
        context,
        label: 'إضافة',
        icon: Icons.add,
        size: 52,
        primary: true,
        onTap: onAdd,
      ),
    ],
  );
}

class _Banners extends ConsumerWidget {
  const _Banners({required this.date, required this.plan, required this.today});
  final Day date;
  final DayPlan plan;
  final Day today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final banners = <Widget>[];
    final conflicts = visibleConflicts(ref, plan);
    if (conflicts.length == 1) {
      final cf = conflicts.single;
      final target = cf.a.kind == ItemKind.work ? cf.b : cf.a;
      banners.add(
        _Banner(
          icon: Icons.warning_amber_rounded,
          title: '«${cf.a.title}» و«${cf.b.title}» متداخلين',
          body: '${fmtRange(target.start, target.end)} · مين أولى؟',
          action: 'عدّل',
          onTap: () => showConflictFix(context, ref, date, cf),
        ),
      );
    } else if (conflicts.length > 1) {
      banners.add(
        _Banner(
          icon: Icons.warning_amber_rounded,
          title: '${nums(conflicts.length)} تعارضات في هذا اليوم',
          body: 'مواعيد متداخلة. رتّبها مرة وحدة.',
          action: 'رتّبها',
          onTap: () => _showConflicts(context, ref, date),
        ),
      );
    }
    // اليوم يطلع فوق ثابت (تحت سطر «الحين»)، الأيام الثانية هنا.
    if (date != today) banners.add(LateNightBanner(date: date));
    if (date == today) {
      final y = ref.watch(dayPlanProvider(today.prev));
      final missed = y.items
          .where(
            (i) => i.counted && i.status == ItemStatus.missed && i.log == null,
          )
          .length;
      if (missed > 0) {
        banners.add(
          _Banner(
            icon: Icons.history,
            title: 'أمس فيه ${nums(missed)} ما سجلتها',
            body: 'تنحسب «فاتت»، وتقدر تسجلها الحين.',
            action: 'راجعها',
            onTap: () => ref.read(selectedDayProvider.notifier).set(today.prev),
          ),
        );
      }
    }
    // المراجعة الأسبوعية في اليوم اللي يختاره المستخدم.
    // ما تطلع إلا بعد أسبوع كامل من أول استخدام.
    final joined = ref.read(appDataProvider).profile!.joinedAt;
    final usedWeek = !Day(
      joined.year,
      joined.month,
      joined.day,
    ).add(7).isAfter(today);
    if (date == today &&
        usedWeek &&
        today.weekday == reviewDayOf(ref) &&
        ref.watch(
              appDataProvider.select((d) => d.meta[reviewDoneKey(today)]),
            ) ==
            null) {
      banners.add(
        _Banner(
          icon: Icons.insights_outlined,
          title: 'مراجعة أسبوعك جاهزة',
          body: 'وش مشى زين، ووش تأجل كثير، واقتراح تقرر فيه.',
          action: 'افتحها',
          onTap: () => showWeeklyReview(context, ref),
        ),
      );
    }
    // الطلعة اللي ما لقت وقت: «تحتاج موعدًا» مع يوم بديل.
    for (final u in plan.unplaced) {
      final kind = outingKindOf(u.key);
      if (kind == null || date.isBefore(today)) continue;
      final o = ref
          .watch(appDataProvider.select((d) => d.contacts))
          .outing(kind);
      banners.add(
        _Banner(
          icon: Icons.event_note,
          title: 'تحتاج موعدًا: ${kind.label}',
          body: outingSlotText(ref, o, date),
          action: 'اختر موعدًا',
          onTap: () => showOutingSlotSheet(context, ref, kind, date),
        ),
      );
    }
    final unplaced = plan.unplaced
        .where((u) => outingKindOf(u.key) == null)
        .toList();
    if (unplaced.isNotEmpty) {
      banners.add(
        _Banner(
          icon: Icons.hourglass_empty,
          title:
              'يحتاج وقت: «${unplaced.map((u) => u.title).toSet().join('» و«')}»',
          body: unplaced.first.reason == UnplacedReason.cap
              ? 'وصلت الحد اللي حددته للأنشطة الاختيارية. تقدر ترفعه من الإعدادات.'
              : 'ما لقينا لها وقت اليوم، يومك مليان في الوقت المناسب لها.',
          action: 'عدّل',
          onTap: () => context.go('/routine'),
        ),
      );
    }
    if (banners.isEmpty) return const SizedBox.shrink();
    return Column(children: banners);
  }
}

/// قائمة التعارضات: «رتّبها تلقائيًا» أو بالسحب، وكل زوج بسطر معه «عدّل».
Future<void> _showConflicts(BuildContext context, WidgetRef ref, Day date) =>
    showAppSheet<void>(
      useRootNavigator: true,
      context: context,
      isScrollControlled: true,
      builder: (_) => _ConflictsSheet(page: context, pageRef: ref, date: date),
    );

class _ConflictsSheet extends ConsumerStatefulWidget {
  const _ConflictsSheet({
    required this.page,
    required this.pageRef,
    required this.date,
  });

  /// الصفحة تحت: ورقة السحب تفتح منها بعد ما تنقفل هذي.
  final BuildContext page;
  final WidgetRef pageRef;
  final Day date;
  @override
  ConsumerState<_ConflictsSheet> createState() => _ConflictsSheetState();
}

class _ConflictsSheetState extends ConsumerState<_ConflictsSheet> {
  AutoArranged? _done;

  Future<void> _auto(List<Conflict> conflicts) async {
    final r = await applyAutoArrange(ref, widget.date, conflicts);
    if (!mounted) return;
    setState(() => _done = r);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final date = widget.date;
    final plan = ref.watch(dayPlanProvider(date));
    final conflicts = visibleConflicts(ref, plan);
    final now = date == ref.watch(todayProvider)
        ? ref.watch(nowMinuteProvider)
        : 0;
    final can = autoArrange(plan, conflicts, now: now).moves.isNotEmpty;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * .7,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            const SheetHeader('التعارضات'),
            if (_done case final d?)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 8, 8),
                decoration: BoxDecoration(
                  color: c.goodSoft,
                  borderRadius: BorderRadius.circular(R.sm),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final l in d.lines)
                            Text(l, style: T.body.copyWith(color: c.ink)),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () async {
                        await d.undo();
                        if (mounted) setState(() => _done = null);
                      },
                      child: const Text('تراجع'),
                    ),
                  ],
                ),
              ),
            if (can) ...[
              PillButton(
                label: 'رتّبها تلقائيًا',
                icon: Icons.auto_fix_high,
                expand: true,
                onPressed: () => _auto(conflicts),
              ),
              const SizedBox(height: 8),
            ],
            if (conflicts.isNotEmpty) ...[
              if (!can)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'الباقي ما نقدر ننقله لحالنا. اضغط «عدّل» واختر مين أولى.',
                    style: T.meta.copyWith(color: c.ink2),
                  ),
                ),
              if (conflicts.any((x) => isMovable(x.a) || isMovable(x.b)))
                PillButton(
                  label: 'أرتّبها بالسحب',
                  icon: Icons.swap_vert,
                  soft: true,
                  expand: true,
                  onPressed: () {
                    final cf = conflicts.first;
                    final target = isMovable(cf.b) ? cf.b : cf.a;
                    Navigator.pop(context);
                    showReorderSheet(
                      widget.page,
                      widget.pageRef,
                      date,
                      around: target,
                    );
                  },
                ),
              const SizedBox(height: 6),
            ] else
              Text('ما فيه تعارض الحين ✓', style: TextStyle(color: c.good)),
            for (final cf in conflicts)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${cf.a.title} · ${cf.b.title}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: T.cardTitle.copyWith(fontSize: 14),
                          ),
                          Text(
                            '${fmtRange(cf.a.start, cf.a.end)} و${fmtRange(cf.b.start, cf.b.end)}',
                            style: T.meta.copyWith(color: c.muted),
                          ),
                        ],
                      ),
                    ),
                    SmallButton(
                      label: 'عدّل',
                      onTap: () => showConflictFix(context, ref, date, cf),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FridayGroup {
  const _FridayGroup(this.start, this.end);
  final int start;
  final int end;
}

/// عناصر وقتها متداخل.
class _SameTime {
  const _SameTime(this.items, this.start, this.end, this.key);
  final List<PlanItem> items;

  /// مفتاح الصف (أول عنصر بالوقت).
  final String key;
  final int start;
  final int end;
}

/// «3 في نفس الوقت»: الرئيسي فوق، والباقي صفوف كل واحد بأزراره.
class _SameTimeCard extends StatelessWidget {
  const _SameTimeCard({required this.group, required this.date});
  final _SameTime group;
  final Day date;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      decoration: BoxDecoration(
        color: c.sunk,
        borderRadius: BorderRadius.circular(R.md + 2),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(4, 0, 4, 6),
            child: Row(
              children: [
                Icon(Icons.layers_outlined, size: 15, color: c.muted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${nums(group.items.length)} في نفس الوقت · '
                    '${fmtRange(group.start, group.end % minutesPerDay)}',
                    style: T.micro.copyWith(color: c.ink2),
                  ),
                ),
              ],
            ),
          ),
          for (final (k, i) in group.items.indexed) ...[
            if (k > 0) const SizedBox(height: 6),
            ItemCard(item: i, date: date),
          ],
        ],
      ),
    );
  }
}

/// السابق والتالي، وزر «اليوم» يرجعك لتاريخ اليوم من أي يوم.
class _DayNav extends ConsumerWidget {
  const _DayNav({required this.date, required this.today});
  final Day date;
  final Day today;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final set = ref.read(selectedDayProvider.notifier).set;
    final ws = date.weekStart;
    final we = ws.add(6);
    final range = ws.month == we.month
        ? '${nums(ws.day)} – ${nums(we.day)} ${arabicMonths[we.month - 1]}'
        : '${fmtDayShort(ws)} – ${fmtDayShort(we)}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
      child: Row(
        children: [
          IconButton(
            tooltip: 'اليوم السابق',
            visualDensity: VisualDensity.compact,
            onPressed: () => set(date.prev),
            // تنعكس في العربي فتشير لليمين: السابق في جهة البداية.
            icon: Icon(Icons.chevron_left, color: c.ink2),
          ),
          Expanded(
            child: Text(
              range,
              textAlign: TextAlign.center,
              style: T.label.copyWith(color: c.ink2),
            ),
          ),
          IconButton(
            tooltip: 'اليوم التالي',
            visualDensity: VisualDensity.compact,
            onPressed: () => set(date.next),
            icon: Icon(Icons.chevron_right, color: c.ink2),
          ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.icon,
    required this.title,
    required this.body,
    this.action,
    this.onTap,
  });
  final IconData icon;
  final String title;
  final String body;
  final String? action;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 10, 10),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(R.md),
        border: Border.all(color: c.line),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: c.amber),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: T.cardTitle.copyWith(fontSize: 14),
                ),
                Text(
                  body,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: T.meta.copyWith(color: c.muted),
                ),
              ],
            ),
          ),
          if (action != null) SmallButton(label: action!, onTap: onTap),
        ],
      ),
    );
  }
}

class _QuitInvite extends ConsumerWidget {
  const _QuitInvite();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final ctrl = ref.read(appDataProvider.notifier);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.sunk,
        borderRadius: BorderRadius.circular(R.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.spa_outlined, color: c.ink2),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  g(
                    'العادة اللي تبغى تخففها أو تتركها',
                    'العادة اللي تبغين تخففينها أو تتركينها',
                  ),
                  style: T.cardTitle,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'نحط لها خطة صغيرة داخل يومك، ونبدأ بعادة وحدة.',
            style: T.meta.copyWith(color: c.ink2, fontSize: 13),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              SmallButton(
                label: 'ابدأ',
                primary: true,
                onTap: () async {
                  await ctrl.setMeta('quit.invite', 'hidden');
                  if (context.mounted) await openQuitSetup(context);
                },
              ),
              const SizedBox(width: 8),
              SmallButton(
                label: 'لاحقًا',
                onTap: () => ctrl.setMeta('quit.invite', 'hidden'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// التواصل مفعّل بلا أشخاص: نطلب أول اسم بدل ما يبقى القسم صامتًا.
class _ContactsInvite extends ConsumerWidget {
  const _ContactsInvite();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.accentSoft,
        borderRadius: BorderRadius.circular(R.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.forum_outlined, color: c.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  g('مين تبغى تتواصل معه؟', 'مين تبغين تتواصلين معه؟'),
                  style: T.cardTitle,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'أضف أهلك وأصحابك، ونقترح لك اتصال أو رسالة في وقت فاضي من يومك.',
            style: T.meta.copyWith(color: c.ink2, fontSize: 13),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              SmallButton(
                label: 'أضف أشخاص',
                icon: Icons.group_add_outlined,
                primary: true,
                onTap: () => openAddPeople(context),
              ),
              const SizedBox(width: 8),
              SmallButton(
                label: 'لاحقًا',
                onTap: () => ref
                    .read(appDataProvider.notifier)
                    .setMeta('contacts.invite', 'hidden'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// هل انتهى وقت العنصر؟ الأيام الماضية كلها انتهت، والقادمة لا شي،
/// واليوم: اللي نهايته قبل الحين (والعابر لمنتصف الليل ما انتهى).
bool Function(PlanItem) endedFilter(WidgetRef ref, Day date) {
  final today = ref.watch(todayProvider);
  if (date.isBefore(today)) return (_) => true;
  if (date.isAfter(today)) return (_) => false;
  final now = ref.watch(nowMinuteProvider);
  return (i) => i.end > i.start && i.end <= now;
}

/// دعوة «فيه عادة تبغى تتركها؟»: 'show' أو 'from:<يوم>' (بعد أول يوم).
bool quitInviteDue(String? v, Day today) {
  if (v == 'show') return true;
  if (v == null || !v.startsWith('from:')) return false;
  try {
    return Day.parse(v.substring(5)).compareTo(today) <= 0;
  } catch (_) {
    return false;
  }
}

/// أيقونة في الشريط العلوي، أضيق من IconButton: خمس أيقونات واسم اليوم كامل.
class _TopIcon extends StatelessWidget {
  const _TopIcon({
    required this.tooltip,
    required this.onPressed,
    required this.icon,
  });
  final String tooltip;
  final VoidCallback onPressed;
  final Widget icon;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: InkResponse(
      onTap: onPressed,
      radius: 20,
      child: SizedBox(width: 34, height: 40, child: Center(child: icon)),
    ),
  );
}

/// سهرة تعدّي وقت نومك: نومك المعروض يبقى كما هو، وتختار أنت «أخّر نوم
/// الليلة». بعد الاختيار تقدر ترجّع نومك المخطط.
class LateNightBanner extends ConsumerWidget {
  const LateNightBanner({super.key, required this.date, this.top = true});
  final Day date;

  /// مسافة فوق مثل باقي التنبيهات (لا في الشريط الثابت).
  final bool top;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.watch(engineProvider);
    final late = engine.lateConflictOn(date);
    final data = ref.read(appDataProvider.notifier);
    Widget wrap(Widget w) =>
        top ? w : Padding(padding: const EdgeInsets.only(bottom: 6), child: w);
    if (late != null) {
      return wrap(
        _Banner(
          icon: Icons.nights_stay_outlined,
          title: nums(
            '«${late.title}» تنتهي ${fmtTime(late.end % minutesPerDay)}، بعد وقت نومك',
          ),
          body: nums(
            'نومك المخطط ${fmtTime(engine.bedtimeOn(date) % minutesPerDay)} يبقى كما هو. لو بتسهر، أخّر نوم الليلة.',
          ),
          action: 'أخّر نوم الليلة',
          onTap: () => data.setOverride(
            DayOverride(
              date: date,
              itemKey: lateNightKey,
              start: ref.read(nowMinuteProvider),
            ),
          ),
        ),
      );
    }
    final opted = ref.watch(
      appDataProvider.select(
        (d) => d.overrides[recordKey(date, lateNightKey)] != null,
      ),
    );
    final applied = opted ? engine.lateNightOn(date) : null;
    if (applied == null) return const SizedBox.shrink();
    return wrap(
      _Banner(
        icon: Icons.nights_stay_outlined,
        title: nums(
          'أخّرت نوم الليلة لـ${fmtTime(applied.bed % minutesPerDay)}',
        ),
        body: 'بعد «${applied.title}». تقدر ترجّع نومك المخطط.',
        action: 'رجّع نومي',
        onTap: () => data.clearOverride(date, lateNightKey),
      ),
    );
  }
}

/// شريط ثابت وأنت تتصفّح يوم غير اليوم: التاريخ و«العودة لليوم».
/// الزر ينبض مرة وحدة لما تبعد عن اليوم (إلا مع «تقليل الحركة»).
class _BackToTodayBar extends StatefulWidget {
  const _BackToTodayBar({required this.date, required this.onBack});
  final Day date;
  final VoidCallback onBack;
  @override
  State<_BackToTodayBar> createState() => _BackToTodayBarState();
}

class _BackToTodayBarState extends State<_BackToTodayBar>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );
  var _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!MediaQuery.of(context).disableAnimations) _pulse.forward();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final d = widget.date;
    return ColoredBox(
      color: c.page,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
        child: Row(
          children: [
            Expanded(
              child: Text(
                nums('${arabicWeekdays[d.weekday]} ${fmtDayShort(d)}'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: T.label.copyWith(color: c.ink2),
              ),
            ),
            AnimatedBuilder(
              animation: _pulse,
              builder: (context, child) => Transform.scale(
                // نبضة وحدة: يكبر شوي ويرجع.
                scale: 1 + 0.08 * math.sin(math.pi * _pulse.value),
                child: child,
              ),
              child: SmallButton(
                label: 'العودة لليوم',
                icon: Icons.today_outlined,
                primary: true,
                onTap: widget.onBack,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
