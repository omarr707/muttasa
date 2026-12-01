import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/hijri.dart';
import '../../core/art/scene.dart';
import '../settings/profile_screen.dart';
import 'ask_duration.dart';
import 'reward_card.dart';
import '../../core/theme.dart';
import '../../core/burst.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../goals/quit_screens.dart';
import '../settings/contacts_screens.dart' show PersonEditPage;
import '../settings/settings_screen.dart' show pushPage;
import 'add_sheet.dart';
import 'breathe_sheet.dart';
import 'flex_work.dart';
import 'friday_sheet.dart';
import 'meals.dart';
import 'rails.dart';
import '../lists/task_lists.dart' show DueListsCard;
import 'season_card.dart';
import 'item_card.dart';
import 'hour_grid.dart';
import 'item_sheet.dart';
import 'light_day_sheet.dart';
import 'missed_sheet.dart';
import 'move_sheet.dart';
import 'now_tag.dart';
import 'outing_slot.dart';
import 'sleep_log.dart' show WakeCard;
import 'night.dart';
import 'parent_frame.dart';
import 'reorder_sheet.dart';
import 'stats_view.dart';
import 'water_sheet.dart';

enum _Tab { timeline, stats }

enum _Filter { all, done }

/// «يومي»: تنفّذ فيه.
class DayScreen extends ConsumerStatefulWidget {
  const DayScreen({super.key, this.focusKey});
  final String? focusKey;
  @override
  ConsumerState<DayScreen> createState() => _DayScreenState();
}

class _DayScreenState extends ConsumerState<DayScreen> {
  _Tab _tab = _Tab.timeline;
  _Filter _filter = _Filter.all;
  bool _showPast = false;
  final Map<String, bool> _frameOpen = {};
  final Set<String> _hideDone = {};
  bool _grid = false;

  /// مفاتيح صفوف الجدول للتمرير للعنصر الحالي أو عنصر الإشعار.
  final Map<String, GlobalKey> _rowKeys = {};

  /// العنصر الابن ← مفتاح الإطار الأب اللي يحتويه.
  final Map<String, String> _frameOf = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final d = ref.read(selectedDayProvider);
      if (shouldShowFriday(ref, d)) showFridaySheet(context, ref, d);
      _scrollTo(widget.focusKey);
    });
  }

  @override
  void didUpdateWidget(DayScreen old) {
    super.didUpdateWidget(old);
    if (widget.focusKey != null && widget.focusKey != old.focusKey) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollTo(widget.focusKey),
      );
    }
  }

  /// يمرّر للعنصر [key] (عنصر الإشعار)، أو للعنصر اللي عليه «الحين»
  /// بحيث يكون في ثلث الشاشة الأعلى.
  void _scrollTo(String? key, {int tries = 0}) {
    if (!mounted || _tab != _Tab.timeline) return;
    final today = ref.read(todayProvider);
    if (key != null && key.startsWith('water#')) {
      showWaterSheet(context, ref, ref.read(selectedDayProvider));
      return;
    }
    final k =
        key ??
        (ref.read(selectedDayProvider) == today
            ? ref.read(nowTargetProvider)?.key
            : null);
    if (k == null) return;
    final target = _rowKeys[_frameOf[k] ?? k]?.currentContext;
    if (target == null) {
      // العنصر في «مضى» المطوي: نفتحه ونعيد المحاولة.
      if (tries < 2 && !_showPast) {
        setState(() => _showPast = true);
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
      target,
      alignment: .25,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    ref.listen(scrollToNowProvider, (_, _) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollTo(null));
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
        (d) => d.meta['quit.invite'] == 'show' && d.quits.isEmpty,
      ),
    );
    final inviteHidden = ref.watch(
      appDataProvider.select((d) => d.meta['contacts.invite'] == 'hidden'),
    );

    return Scaffold(
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      floatingActionButton: _tab == _Tab.stats
          ? null
          : _Fabs(
              onAdd: () => showAddSheet(context, ref, date),
              onRearrange: null,
            ),
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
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
                                            .read(selectedDayProvider.notifier)
                                            .set(today),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: c.accentSoft,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      relative,
                                      style: T.micro.copyWith(color: c.accent),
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
                      IconButton(
                        tooltip: 'رتّب أو خفّف يومي',
                        onPressed: () =>
                            _dayTools(context, date, plan, isToday),
                        icon: Icon(Icons.auto_fix_high, color: c.accent),
                      ),
                    _MiniRing(
                      progress: dayProgress(plan),
                      label: isToday
                          ? 'إنجازك'
                          : 'إنجاز ${arabicWeekdays[date.weekday]}',
                      onTap: () => setState(() => _tab = _Tab.stats),
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: _DayNav(date: date, today: today),
            ),
            SliverToBoxAdapter(
              child: _WeekStrip(selected: date, engine: engine, today: today),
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
                      UnderlineTabs<_Tab>(
                        values: _Tab.values,
                        labels: const ['الجدول', 'الإحصائيات'],
                        selected: _tab,
                        onChanged: (t) => setState(() => _tab = t),
                      ),
                      const Spacer(),
                      if (_tab == _Tab.timeline)
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: _grid ? c.accent : c.ink2,
                            textStyle: T.label.copyWith(fontSize: 12.5),
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () => setState(() => _grid = !_grid),
                          icon: Icon(
                            _grid
                                ? Icons.view_agenda_outlined
                                : Icons.grid_view,
                            size: 18,
                          ),
                          label: Text(_grid ? 'قائمة' : 'ساعات'),
                        ),
                      if (_tab == _Tab.timeline && !_grid)
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: c.ink2,
                            textStyle: T.label.copyWith(fontSize: 12.5),
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () => setState(
                            () => _filter = _filter == _Filter.all
                                ? _Filter.done
                                : _Filter.all,
                          ),
                          icon: const Icon(Icons.filter_list, size: 18),
                          label: Text(
                            _filter == _Filter.all ? 'الكل' : 'المنجزة',
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (_tab == _Tab.stats)
              SliverToBoxAdapter(child: StatsView(date: date))
            else ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!date.isAfter(today))
                        _HabitChips(date: date, plan: plan),
                      SeasonCards(date: date, plan: plan),
                      WorkArriveCard(date: date, plan: plan),
                      DueListsCard(date: date),
                      if (missed.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        MissedBar(
                          count: missed.length,
                          when: missedWhen(missed, plan),
                          onOpen: () => showMissedSheet(context, ref, date),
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
                  sliver: SliverList.list(
                    children: _timeline(context, plan, date, today, settings),
                  ),
                ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
                  child: Column(
                    children: [
                      SleepFrame(plan: plan),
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
    final choice = await showModalBottomSheet<String>(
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
    };
    final items = plan.items
        .where((i) => _filter == _Filter.all || i.isDoneLike)
        .where((i) => !missedKeys.contains(i.key))
        .where((i) => !nestedKeys.contains(i.key))
        .toList();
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
    final lines = _filter == _Filter.all && settings.showLines
        ? plan.lines
              .where((l) => l.kind != LineKind.sleep)
              .where((l) => l.kind != LineKind.water || l == nextWater)
              .where((l) => l.kind != LineKind.stand || l == nextStand)
              // «بدأ صيامك» مكتوب في سطر الشريط نفسه.
              .where((l) => l.key != 'fast:start')
              .toList()
        : <ReminderLine>[];
    final allLines = _filter == _Filter.all && settings.showLines
        ? plan.lines.where((l) => l.kind != LineKind.sleep).toList()
        : <ReminderLine>[];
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
    final railMarks = _filter == _Filter.all
        ? plan.rails.toList()
        : const <SideRail>[];

    if (items.isEmpty &&
        lines.isEmpty &&
        fridayGroup == null &&
        alts.isEmpty &&
        snacks.isEmpty) {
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
      for (final rm in railMarks) (rm.start, rm),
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
                o is SideRail ||
                (o is PlanItem && isContainer(o))
            ? null
            : frames.where((f) => m >= f.start && m < f.end).firstOrNull;
        final all = <(int, Object)>[
          for (final i in frameItems) (i.start, i),
          for (final l in allLines) (l.minute, l),
          for (final a in alts) (a.line.minute, a),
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

    Widget timeCol(int? minute, {double top = 12}) => SizedBox(
      width: 40,
      child: minute == null
          ? null
          : Padding(
              padding: EdgeInsets.only(top: top),
              child: _TimeLabel(minute: minute),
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
      if (e is SideRail) {
        return Row(
          children: [
            timeCol(e.start, top: 8),
            Expanded(child: RailMarkTile(rail: e)),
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
        final inside = isToday && now >= e.start && now < e.end;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              timeCol(e.start, top: 14),
              Expanded(
                child: ParentFrame(
                  item: e,
                  date: date,
                  children: framed[e.key] ?? const [],
                  open: _frameOpen[e.key] ?? inside,
                  onToggle: () => setState(
                    () => _frameOpen[e.key] = !(_frameOpen[e.key] ?? inside),
                  ),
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
          ? ItemCard(
              item: e,
              date: date,
              highlight: widget.focusKey == e.key,
              nested: children[e.key] ?? const [],
            )
          : ReminderLineTile(line: e as ReminderLine, date: date);
      return Padding(
        padding: EdgeInsets.symmetric(vertical: e is PlanItem ? 4 : 0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            timeCol(e is PlanItem ? e.start : null),
            Expanded(child: child),
          ],
        ),
      );
    }

    // الأشرطة الجانبية: مسار على الطرف الثاني، بعيد عن الساعات.
    final rails = _filter == _Filter.all ? plan.rails : const <SideRail>[];
    (int, int) spanOf((int, Object) x) {
      final o = x.$2;
      if (o is PlanItem) {
        return (o.start, o.end > o.start ? o.end : o.start + 1);
      }
      if (o is SideRail) return (o.start, o.start + 1);
      return (x.$1, x.$1 + 1);
    }

    List<Widget> build(List<(int, Object)> list) {
      final out = <Widget>[];
      for (var k = 0; k < list.length; k++) {
        final e = list[k].$2;
        final w = e is PlanItem
            ? KeyedSubtree(
                key: _rowKeys.putIfAbsent(e.key, GlobalKey.new),
                child: row(e),
              )
            : row(e);
        if (rails.isEmpty) {
          out.add(w);
          continue;
        }
        RailSeg? seg(RailKind kind) {
          final (s0, e0) = spanOf(list[k]);
          final rl = railOver(rails, kind, s0, e0);
          if (rl == null) return null;
          bool covers(int j) {
            if (j < 0 || j >= list.length) return false;
            final (ss, ee) = spanOf(list[j]);
            return railOver(rails, kind, ss, ee) == rl;
          }

          // الإطار الطويل: نرسم الجزء اللي يغطيه الشريط من ارتفاعه بس.
          final long = e0 - s0 > 60;
          final from = long && rl.start > s0
              ? (rl.start - s0) / (e0 - s0)
              : 0.0;
          final to = long && rl.end < e0 ? (rl.end - s0) / (e0 - s0) : 1.0;
          final first = from > 0 || !covers(k - 1);
          // الاسم في أول جزء، أو اللي بعده لو الأول سطر قصير.
          final prevIsFirstLine =
              covers(k - 1) && !covers(k - 2) && list[k - 1].$2 is! PlanItem;
          return RailSeg(
            rl,
            label: first || prevIsFirstLine,
            first: first,
            last: to < 1 || !covers(k + 1),
            from: from,
            to: to,
          );
        }

        out.add(
          Stack(
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(end: railLaneWidth),
                child: w,
              ),
              PositionedDirectional(
                end: 0,
                top: 0,
                bottom: 0,
                child: RailLane(
                  fast: seg(RailKind.fast),
                  listen: seg(RailKind.listen),
                ),
              ),
            ],
          ),
        );
      }
      return out;
    }

    if (!isToday || _filter == _Filter.done) return build(entries);

    // اليوم: مضى (مطوي) / بطاقة الحين / الباقي.
    bool isPast((int, Object) e) {
      final o = e.$2;
      if (o is PlanItem) return o.end <= now;
      if (o is _FridayGroup) return o.end <= now;
      if (o is QuitAltEntry) return o.line.minute < now;
      if (o is SnackEntry) return o.minute < now - 60;
      if (o is SideRail) return o.end <= now;
      return (o as ReminderLine).minute < now;
    }

    final past = entries.where(isPast).toList();
    final rest = entries.where((e) => !isPast(e)).toList();
    final pastItems = past
        .where((e) => e.$2 is PlanItem)
        .map((e) => e.$2 as PlanItem);
    final out = <Widget>[];
    if (past.isNotEmpty) {
      out.add(
        _SectionHeader(
          title: 'مضى',
          trailing: pastItems.isEmpty
              ? null
              : '${fmtCount(pastItems.where((i) => i.isDoneLike).length, pastItems.length)} تمّت',
          icon: _showPast ? Icons.expand_less : Icons.expand_more,
          onTap: () => setState(() => _showPast = !_showPast),
        ),
      );
      if (_showPast) out.addAll(build(past));
    }
    // الحين: أدق عنصر حالي (ابن داخل الدوام قبل الدوام نفسه).
    final live = plan.items
        .where((i) => !missedKeys.contains(i.key))
        .where((i) => i.start <= now && i.end > now)
        .toList();
    final current =
        live.where((i) => !isContainer(i)).firstOrNull ?? live.firstOrNull;
    final frame = live.where(isContainer).firstOrNull;
    final upcoming = plan.items
        .where((i) => i.start > now && !i.isDoneLike)
        .firstOrNull;
    out.add(
      const Padding(
        padding: EdgeInsetsDirectional.only(start: 40),
        child: AskDurationCards(),
      ),
    );
    out.add(
      const Padding(
        padding: EdgeInsetsDirectional.only(start: 40),
        child: RewardCard(),
      ),
    );
    // الصباح: «صحيت؟» جنب «الحين» لأن الشاشة تفتح عنده.
    out.add(
      const Padding(
        padding: EdgeInsetsDirectional.only(start: 40),
        child: WakeCard(),
      ),
    );
    // داخل فترة النوم (بعد منتصف الليل أو بعد موعد النوم) نقول «وقت النوم».
    final sleepSpan = current != null
        ? null
        : plan.busy
              .where((b) => b.kind == BusyKind.sleep)
              .where((b) => b.span.start <= now && now < b.span.end)
              .firstOrNull;
    out.add(
      _NowCard(
        now: now,
        current: current,
        frame: frame == current ? null : frame,
        next: upcoming,
        sleepUntil: sleepSpan?.span.end,
      ),
    );
    out.addAll(build(rest));
    return out;
  }
}

/// العمود الجانبي: وقت البداية، والفترة تحته.
class _TimeLabel extends StatelessWidget {
  const _TimeLabel({required this.minute});
  final int minute;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = fmtTime(minute % minutesPerDay);
    final sp = t.lastIndexOf(' ');
    return Column(
      children: [
        Text(
          t.substring(0, sp),
          maxLines: 1,
          style: T.micro.copyWith(color: c.ink2, fontSize: 11.5),
        ),
        Text(
          t.substring(sp + 1),
          maxLines: 1,
          style: T.micro.copyWith(
            color: c.muted,
            fontWeight: FontWeight.w400,
            fontSize: 10,
          ),
        ),
      ],
    );
  }
}

/// بطاقة «الحين»: الساعة الآن، وأنت في إيش، والتالي بعد كم.
class _NowCard extends StatelessWidget {
  const _NowCard({
    required this.now,
    required this.current,
    required this.frame,
    required this.next,
    this.sleepUntil,
  });
  final int now;
  final PlanItem? current;
  final PlanItem? frame;
  final PlanItem? next;

  /// إذا الحين داخل فترة النوم: متى تنتهي (للنص «وقت النوم الحين»).
  final int? sleepUntil;
  @override
  Widget build(BuildContext context) {
    final cur = current;
    final frac = cur == null
        ? 0.0
        : ((now - cur.start) / (cur.end - cur.start).clamp(1, 1440)).clamp(
            0.0,
            1.0,
          );
    final dark = Theme.of(context).brightness == Brightness.dark;
    final asleep = cur == null && sleepUntil != null;
    // شريط اليوم: كتل متدرجة في النهار، والقطة النايمة وقت النوم.
    final bandBg = asleep
        ? const Color(0xFF1C1520)
        : dark
        ? const Color(0xFF2E1C29)
        : const Color(0xFFF6E1E4);
    final band = {
      ...(dark || asleep ? SceneVars.bandDark : SceneVars.bandLight),
      'gapc': bandBg,
      if (asleep) 'sq': const Color(0xFFF3D9C6),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 6),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: bandBg,
          borderRadius: BorderRadius.circular(R.md),
        ),
        child: Stack(
          children: [
            PositionedDirectional(
              end: 0,
              top: 0,
              bottom: 0,
              width: 80,
              child: SceneArt(
                asleep ? 'cat' : 'mass',
                vars: band,
                fit: BoxFit.cover,
                alignment: Alignment.bottomRight,
              ),
            ),
            Padding(
              // نترك مكان الرسمة كامل على الطرف، والنص ما يركب عليها.
              padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 92, 10),
              child: Theme(
                data: asleep ? buildTheme(Brightness.dark) : Theme.of(context),
                child: Builder(builder: (context) => _body(context, frac)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, double frac) {
    final c = context.c;
    final cur = current;
    final nx = next;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: c.now,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                fmtTime(now),
                style: T.label.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                cur != null
                    ? 'أنت الحين في ${cur.title}'
                    : sleepUntil != null
                    ? 'وقت النوم الحين'
                    : 'وقت فاضي الحين',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: T.cardTitle.copyWith(fontSize: 14, color: c.ink),
              ),
            ),
            if (cur == null && sleepUntil != null)
              Text(
                'تصحى ${fmtTime(sleepUntil! % 1440)}',
                style: T.meta.copyWith(color: c.muted),
              ),
          ],
        ),
        if (cur != null) ...[
          const SizedBox(height: 6),
          // «باقي» في سطر الشريط، بعيد عن العنوان والرسمة.
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: frac,
                    minHeight: 4,
                    color: c.now,
                    backgroundColor: c.card.withValues(alpha: .7),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'باقي ${fmtDurShort(cur.end - now)}',
                style: T.meta.copyWith(color: c.now),
              ),
            ],
          ),
        ],
        if (frame != null || nx != null) ...[
          const SizedBox(height: 6),
          Text(
            [
              if (frame != null) 'داخل ${frame!.title}',
              if (nx != null)
                'التالي: ${nx.title} ${fmtTime(nx.start)} · بعد ${fmtDurShort(nx.start - now)}',
            ].join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: T.meta.copyWith(color: c.ink2),
          ),
        ],
      ],
    );
  }
}

/// صف العادات الخفيفة: الماء بعدّاده، والتنفس والوقفة.
/// «٤ من ٨»: الأكواب المشروبة من الهدف (عدد التذكيرات منفصل عنه).
String _waterLabel(WidgetRef ref, Day date, List<ReminderLine> lines) {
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
    final water = plan.lines.where((l) => l.kind == LineKind.water).toList();
    final breaths = plan.lines
        .where((l) => l.kind == LineKind.breathe)
        .toList();
    final breathe =
        breaths.where((l) => !l.done).firstOrNull ?? breaths.firstOrNull;
    final stands = plan.lines.where((l) => l.kind == LineKind.stand).toList();
    final nextStand = stands.where((l) => !l.done).firstOrNull;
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
    final snackOn = ref.watch(
      appDataProvider.select((d) => d.meta['snack.enabled'] != '0'),
    );
    if (water.isEmpty &&
        breathe == null &&
        stands.isEmpty &&
        quits.isEmpty &&
        meals.isEmpty) {
      return const SizedBox.shrink();
    }
    final standDone = ref.watch(
      appDataProvider.select(
        (d) => d.logs[recordKey(date, 'stand')]?.value ?? 0,
      ),
    );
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
            if (water.isNotEmpty)
              chip(
                icon: Icons.water_drop,
                label: _waterLabel(ref, date, water),
                bg: c.waterSoft,
                fg: c.water,
                onTap: () => showWaterSheet(context, ref, date),
                trailing: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: c.water,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.add, size: 16, color: c.card),
                ),
              ),
            if (breathe != null) ...[
              chip(
                icon: Icons.air,
                label: breaths.length > 1
                    ? 'تنفّس ${fmtCount(breaths.where((l) => l.done).length, breaths.length)}'
                    : 'تنفّس',
                done: breaths.every((l) => l.done),
                onTap: () => showBreatheDialog(
                  context,
                  ref,
                  date,
                  lineKey: breathe.done ? null : breathe.key,
                ),
              ),
            ],
            if (stands.isNotEmpty) ...[
              chip(
                icon: Icons.accessibility_new,
                label: standDone > 0 ? 'حركة ${nums(standDone)}' : 'حركة',
                done: stands.every((l) => l.done),
                onTap: () => showMoveDialog(
                  context,
                  ref,
                  date,
                  lineKey: nextStand?.key,
                  seed: standDone,
                ),
              ),
            ],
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
                      label: fmtDayLong(d),
                      excludeSemantics: true,
                      child: GestureDetector(
                        onTap: () => set(d),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          height: 50,
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          decoration: BoxDecoration(
                            color: on ? c.accent : Colors.transparent,
                            borderRadius: BorderRadius.circular(R.md),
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
    final conflicts = plan.conflicts;
    if (conflicts.length == 1) {
      final cf = conflicts.single;
      final target = cf.a.kind == ItemKind.work ? cf.b : cf.a;
      banners.add(
        _Banner(
          icon: Icons.warning_amber_rounded,
          title: '«${cf.a.title}» و«${cf.b.title}» متداخلين',
          body: '${fmtRange(target.start, target.end)} · عدّل واحد منهم.',
          action: 'عدّل',
          onTap: () => showItemSheet(context, ref, target, date),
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
    if (date == today &&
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
              'ما لقينا وقت اليوم لـ«${unplaced.map((u) => u.title).toSet().join('» و«')}»',
          body: unplaced.first.reason == UnplacedReason.cap
              ? 'وصلت الحد اللي حددته للأنشطة الاختيارية. تقدر ترفعه من الإعدادات.'
              : 'يومك مليان في الوقت المناسب لها. تقدر تغيّر وقتها من «روتيني».',
        ),
      );
    }
    if (banners.isEmpty) return const SizedBox.shrink();
    return Column(children: banners);
  }
}

/// قائمة التعارضات: كل زوج بسطر، وزر يعدّل غير الثابت منهما.
Future<void> _showConflicts(
  BuildContext context,
  WidgetRef ref,
  Day date,
) => showModalBottomSheet<void>(
  useRootNavigator: true,
  context: context,
  isScrollControlled: true,
  builder: (ctx) => Consumer(
    builder: (ctx, ref, _) {
      final c = ctx.c;
      final plan = ref.watch(dayPlanProvider(date));
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * .7,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              const SheetHeader('التعارضات'),
              if (plan.conflicts.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: PillButton(
                    label: 'رتّبها بالسحب ونوزّع الأوقات',
                    icon: Icons.swap_vert,
                    expand: true,
                    onPressed: () {
                      final cf = plan.conflicts.first;
                      final target = isMovable(cf.b) ? cf.b : cf.a;
                      Navigator.pop(ctx);
                      showReorderSheet(context, ref, date, around: target);
                    },
                  ),
                ),
              if (plan.conflicts.isEmpty)
                Text('ما فيه تعارض الحين ✓', style: TextStyle(color: c.good)),
              for (final cf in plan.conflicts)
                Builder(
                  builder: (_) {
                    final target = isMovable(cf.b) ? cf.b : cf.a;
                    return Padding(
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
                            label: 'انقل',
                            onTap: () => moveItemFlow(ctx, ref, target, date),
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      );
    },
  ),
);

class _FridayGroup {
  const _FridayGroup(this.start, this.end);
  final int start;
  final int end;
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
          if (date != today)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: SmallButton(
                label: 'اليوم',
                icon: Icons.today_outlined,
                primary: true,
                onTap: () => set(today),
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

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    this.trailing,
    this.icon,
    this.onTap,
  });
  final String title;
  final String? trailing;
  final IconData? icon;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(R.sm),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(4, 12, 0, 4),
        child: Row(
          children: [
            Text(title, style: T.section),
            if (icon != null) Icon(icon, size: 18, color: c.muted),
            const Spacer(),
            if (trailing != null)
              Text(trailing!, style: T.meta.copyWith(color: c.muted)),
          ],
        ),
      ),
    );
  }
}

/// من التسجيل: «فيه عادة تبغى تخففها أو تتركها؟».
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
              const Expanded(
                child: Text(
                  'العادة اللي تبغى تخففها أو تتركها',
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
              const Expanded(
                child: Text('مين تبغى تتواصل معه؟', style: T.cardTitle),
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
                label: 'أضف شخصًا',
                icon: Icons.person_add_alt,
                primary: true,
                onTap: () => pushPage(context, const PersonEditPage()),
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

/// مراجعة سريعة لما انتهى وقته ولم يُسجّل (الفائت فقط، لا المستقبل).
Future<void> showReviewSheet(BuildContext context, WidgetRef ref, Day date) =>
    showModalBottomSheet<void>(
      useRootNavigator: true,
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Consumer(
        builder: (ctx, ref, _) {
          final c = ctx.c;
          final plan = ref.watch(dayPlanProvider(date));
          final ended = endedFilter(ref, date);
          final pending = plan.items
              .where(
                (i) =>
                    i.counted &&
                    ended(i) &&
                    (i.status == ItemStatus.pending ||
                        i.status == ItemStatus.missed),
              )
              .toList();
          final ctrl = ref.read(appDataProvider.notifier);
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * .75,
              ),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  const SheetHeader('راجع يومك'),
                  const SizedBox(height: 8),
                  if (pending.isEmpty)
                    Text('سجلت كل شي ✓', style: TextStyle(color: c.good)),
                  for (final i in pending)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  i.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: T.cardTitle,
                                ),
                                Text(
                                  fmtRange(i.start, i.end),
                                  style: T.meta.copyWith(color: c.muted),
                                ),
                              ],
                            ),
                          ),
                          SmallButton(
                            label: 'تمّت',
                            icon: Icons.check,
                            onTap: () => ctrl.markDone(date, i),
                          ),
                          const SizedBox(width: 6),
                          SmallButton(
                            label: 'لا',
                            onTap: () =>
                                ctrl.setStatus(date, i, ItemStatus.notDone),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
