import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../data/repository.dart' show AppData;
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../settings/settings_screen.dart' show pushPage;
import '../home/sharing_page.dart' show openSharedItem, PendingInvites;
import '../home/groups.dart' show groupsProvider;
import 'item_sheet.dart' show showItemSheet;
import 'add_sheet.dart' show showAddSheet;
import 'sudden.dart' show showSuddenSheet;
import '../../core/app_sheet.dart';
import '../../core/pickers.dart';
import '../routine/routine_screen.dart' show routineOpenLibrary;
import 'occasion.dart' show occTypes;

// ---------------------------------------------------------------------------
// «مواعيدي» (umar 2026-12-25): كل اللي مو روتين في مكان واحد: زواجات،
// مواعيد، طلعات، مناسبات الأشخاص، ومواعيد المجموعات. شهر بنقاط، وتحته يوم
// مختار، ثم «الجاي». المؤكد بس؛ الدعوات المعلّقة في «بانتظار ردّك».
// ---------------------------------------------------------------------------

void openCalendar(BuildContext context) =>
    pushPage(context, const CalendarPage());

enum CalKind {
  appointment('موعد'),
  outing('طلعة'),
  occasion('مناسبة'),
  shared('مشاركة'),
  person('مناسبة');

  const CalKind(this.label);
  final String label;
}

class CalEntry {
  const CalEntry({
    required this.date,
    required this.title,
    required this.kind,
    this.start,
    this.dur,
    this.sub,
    this.icon,
    this.pending = false,
    this.oneOffId,
    this.groupItemId,
  });
  final Day date;
  final String title;
  final CalKind kind;
  final int? start;
  final int? dur;
  final String? sub;
  final String? icon;

  /// موعد مجموعة ما رديت عليه.
  final bool pending;

  /// موعد في يومك (يفتح مكانه في يومي ويتعدل).
  final String? oneOffId;

  /// بطاقة المجموعة اللي جا منها.
  final String? groupItemId;

  /// مفتاح العنصر في يومي.
  String? get dayKey => oneOffId == null ? null : 'once:$oneOffId';
}

const _outingIcons = {
  'friends',
  'cafe',
  'coffee',
  'movie',
  'fun',
  'hike',
  'leisure',
  'visit',
  'dinner',
  'family',
};

IconData calIcon(String? name) {
  if (name != null && name.startsWith('occ.')) {
    final t = occTypes.where((t) => t.iconName == name).firstOrNull;
    if (t != null) return t.icon;
  }
  return iconFor(name ?? 'event');
}

/// كل المواعيد بين [from] و[to] (شاملة)، بدون الروتين وأدوارك المتكررة.
List<CalEntry> calendarEntries({
  required AppData data,
  required Day from,
  required Day to,
}) {
  bool inRange(Day d) => !d.isBefore(from) && !d.isAfter(to);
  final out = <CalEntry>[];
  for (final o in data.oneOffs) {
    if (!inRange(o.date) || o.parent != null) continue;
    if (o.kind != OneOffKind.event && o.kind != OneOffKind.period) continue;
    if (o.title.endsWith('(دورك)')) continue;
    final icon = o.icon;
    final link = data.meta.entries
        .where((e) => e.key.startsWith('grp.ev.') && e.value == o.id)
        .firstOrNull;
    final fromGroup = link != null;
    out.add(
      CalEntry(
        date: o.date,
        title: o.title,
        start: o.start,
        dur: o.duration,
        sub: o.note,
        icon: icon,
        oneOffId: o.id,
        groupItemId: link?.key.substring('grp.ev.'.length),
        kind: fromGroup
            ? CalKind.shared
            : (icon ?? '').startsWith('occ.')
            ? CalKind.occasion
            : (icon != null && _outingIcons.contains(icon)) ||
                  o.title.contains('طلعة')
            ? CalKind.outing
            : CalKind.appointment,
      ),
    );
  }
  // مواعيد تقويم الجوال المربوط.
  for (final e in data.calendar.events) {
    if (!inRange(e.date)) continue;
    out.add(
      CalEntry(
        date: e.date,
        title: e.title,
        start: e.start,
        dur: e.start != null && e.end != null ? e.end! - e.start! : null,
        sub: e.calendar ?? e.source,
        kind: CalKind.appointment,
      ),
    );
  }
  // مناسبات الأشخاص (أعياد الميلاد، ذكرى الزواج…).
  for (final p in data.people) {
    for (final oc in p.occasions) {
      for (var y = from.year; y <= to.year; y++) {
        if (oc.year != null && oc.year != y) continue;
        if (oc.day > 28 && DateTime(y, oc.month + 1, 0).day < oc.day) continue;
        final d = Day(y, oc.month, oc.day);
        if (!inRange(d)) continue;
        out.add(
          CalEntry(
            date: d,
            title: '${oc.kind.label} ${p.name}',
            kind: CalKind.person,
            sub: 'من التواصل',
            icon: 'gift',
          ),
        );
      }
    }
  }
  out.sort((a, b) {
    final c = a.date.compareTo(b.date);
    return c != 0 ? c : (a.start ?? -1).compareTo(b.start ?? -1);
  });
  return out;
}

/// صفحة «مواعيدي» لحالها (من البحث). في يومي نفسها تطلع من «الشهر».
class CalendarPage extends ConsumerWidget {
  const CalendarPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: const Text('مواعيدي')),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
        child: CalendarView(
          onOpen: (e) {
            ref.read(selectedDayProvider.notifier).set(e.date);
            Navigator.of(context).popUntil((r) => r.isFirst);
          },
        ),
      ),
    ),
  );
}

/// الشهر: الأحداث مكتوبة داخل خاناتها (فكرة TimeTree)، لمسة على يوم تعرض
/// قائمته تحت، ولمسة على حدث تفتحه في يومي. ✎ يعدّله من هنا.
class CalendarView extends ConsumerStatefulWidget {
  const CalendarView({super.key, required this.onOpen, this.onSelect});

  /// يفتح الحدث في يومي.
  final ValueChanged<CalEntry> onOpen;

  /// اليوم المختار تغيّر (لـ«+»).
  final ValueChanged<Day>? onSelect;

  @override
  ConsumerState<CalendarView> createState() => _CalendarViewState();
}

class _CalendarViewState extends ConsumerState<CalendarView> {
  Day? _month;
  Day? _sel;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final data = ref.watch(appDataProvider);
    final month = _month ?? Day(today.year, today.month, 1);
    final Day sel = _sel ?? ref.watch(selectedDayProvider);
    final first = month.weekStart;
    final last = Day(month.year, month.month + 1, 1).add(-1);
    final ahead = today.add(90);
    final to = last.isAfter(ahead) ? last : ahead;
    final from = first.isBefore(today) ? first : today;
    final all = calendarEntries(data: data, from: from, to: to);
    final byDay = <Day, List<CalEntry>>{};
    for (final e in all) {
      (byDay[e.date] ??= []).add(e);
    }
    final dayList = byDay[sel] ?? const <CalEntry>[];
    final next = all.where((e) => e.date.isAfter(sel)).take(12).toList();
    Widget row(CalEntry e, bool showDay) =>
        _EntryRow(e: e, today: today, showDay: showDay, onOpen: widget.onOpen);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _MonthGrid(
          month: month,
          today: today,
          sel: sel,
          byDay: byDay,
          onMonth: (m) => setState(() => _month = m),
          onDay: (d) {
            setState(() => _sel = d);
            widget.onSelect?.call(d);
          },
        ),
        const SizedBox(height: 8),
        // التاريخ المختار فوق قائمته دايمًا، و«اليوم» تمييز له بس.
        SectionTitle(
          nums(
            sel == today
                ? 'اليوم · ${fmtDayLong(sel)}'
                : sel == today.add(1)
                ? 'بكرة · ${fmtDayLong(sel)}'
                : fmtDayLong(sel),
          ),
        ),
        if (dayList.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              'ما فيه مواعيد هاليوم. «+» تحت تضيف له.',
              style: T.meta.copyWith(color: c.muted),
            ),
          )
        else
          MCard(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Column(children: [for (final e in dayList) row(e, false)]),
          ),
        if (next.isNotEmpty) ...[
          const SizedBox(height: 8),
          const SectionTitle('الجاي'),
          MCard(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Column(children: [for (final e in next) row(e, true)]),
          ),
        ],
        const SizedBox(height: 8),
        const PendingInvites(),
        const SizedBox(height: 4),
        _Note(
          'هنا المؤكد بس: مواعيدك، زواجات، طلعات، مناسبات أشخاصك، ومواعيد مجموعاتك اللي أكّدت حضورها. الدعوات اللي تنتظر ردك فوق في «بانتظار ردّك».',
          color: c.muted,
        ),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text, {required this.color});
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Icon(Icons.info_outline, size: 15, color: color),
      ),
      const SizedBox(width: 6),
      Expanded(
        child: Text(text, style: T.micro.copyWith(color: color)),
      ),
    ],
  );
}

Color calColor(MColors c, CalKind k) => switch (k) {
  CalKind.appointment => c.accent,
  CalKind.outing => c.now,
  CalKind.occasion => c.good,
  CalKind.shared => c.water,
  CalKind.person => c.amber,
};

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.month,
    required this.today,
    required this.sel,
    required this.byDay,
    required this.onMonth,
    required this.onDay,
  });
  final Day month;
  final Day today;
  final Day sel;
  final Map<Day, List<CalEntry>> byDay;
  final ValueChanged<Day> onMonth;
  final ValueChanged<Day> onDay;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final first = month.weekStart;
    final last = Day(month.year, month.month + 1, 1).add(-1);
    final weeks = (last.difference(first) ~/ 7) + 1;
    const heads = ['س', 'ح', 'ن', 'ث', 'ر', 'خ', 'ج'];
    return Column(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'الشهر اللي قبل',
              onPressed: () => onMonth(Day(month.year, month.month - 1, 1)),
              // الأيقونة تنقلب في العربي: هذا يطلع سهم لليمين (للخارج).
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Text(
                nums('${arabicMonths[month.month - 1]} ${month.year}'),
                textAlign: TextAlign.center,
                style: T.cardTitle,
              ),
            ),
            IconButton(
              tooltip: 'الشهر اللي بعد',
              onPressed: () => onMonth(Day(month.year, month.month + 1, 1)),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        Row(
          children: [
            for (final h in heads)
              Expanded(
                child: Text(
                  h,
                  textAlign: TextAlign.center,
                  style: T.micro.copyWith(color: c.muted),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var w = 0; w < weeks; w++)
          Row(
            children: [
              for (var k = 0; k < 7; k++)
                Expanded(child: _cell(context, first.add(w * 7 + k))),
            ],
          ),
      ],
    );
  }

  Widget _cell(BuildContext context, Day d) {
    final c = context.c;
    if (d.month != month.month) return const SizedBox(height: 62);
    final isToday = d == today;
    final isSel = d == sel;
    final es = byDay[d] ?? const <CalEntry>[];
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => onDay(d),
      child: Container(
        height: 62,
        margin: const EdgeInsets.all(1),
        padding: const EdgeInsets.fromLTRB(2, 3, 2, 2),
        decoration: BoxDecoration(
          color: isSel ? c.accentSoft.withValues(alpha: .55) : null,
          borderRadius: BorderRadius.circular(10),
          // اليوم: رقم معبّى. المختار: إطار (فما يختلطون).
          border: isSel
              ? Border.all(color: c.accent, width: 1.5)
              : Border(top: BorderSide(color: c.line)),
        ),
        child: Column(
          children: [
            Container(
              width: 22,
              height: 18,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isToday ? c.accent : null,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                nums('${d.day}'),
                style: T.micro.copyWith(
                  color: isToday ? c.onAccent : c.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            // أول حدثين مكتوبين داخل الخانة، والباقي «+n».
            for (final e in es.take(2))
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 2),
                padding: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  color: calColor(c, e.kind),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  e.title,
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  softWrap: false,
                  style: const TextStyle(
                    fontSize: 8.5,
                    height: 1.35,
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            if (es.length > 2)
              Text(
                nums('+${es.length - 2}'),
                style: TextStyle(fontSize: 8.5, height: 1.2, color: c.muted),
              ),
          ],
        ),
      ),
    );
  }
}

class _EntryRow extends ConsumerWidget {
  const _EntryRow({
    required this.e,
    required this.today,
    required this.showDay,
    required this.onOpen,
  });
  final CalEntry e;
  final Day today;
  final bool showDay;
  final ValueChanged<CalEntry> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final col = calColor(c, e.kind);
    final when = showDay
        ? (e.date == today.add(1)
              ? 'بكرة'
              : nums('${arabicWeekdays[e.date.weekday]} ${e.date.day}'))
        : (e.start == null ? 'كل اليوم' : fmtTime(e.start!));
    return InkWell(
      onTap: () => onOpen(e),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            SizedBox(
              width: 74,
              child: Text(when, style: T.meta.copyWith(color: c.muted)),
            ),
            IconSquare(
              calIcon(e.icon),
              bg: col.withValues(alpha: .14),
              fg: col,
              size: 32,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.cardTitle.copyWith(fontSize: 15),
                  ),
                  if (showDay && e.start != null || e.sub != null)
                    Text(
                      nums(
                        [
                          if (showDay && e.start != null) fmtTime(e.start!),
                          ?e.sub,
                        ].join(' · '),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.micro.copyWith(
                        color: e.pending ? c.now : c.muted,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: col.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                e.kind.label,
                style: T.micro.copyWith(
                  color: col,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (e.oneOffId != null || e.groupItemId != null)
              IconButton(
                tooltip: 'تعديل',
                visualDensity: VisualDensity.compact,
                onPressed: () => editCalEntry(context, ref, e),
                icon: Icon(Icons.edit_outlined, size: 18, color: c.muted),
              ),
          ],
        ),
      ),
    );
  }
}

/// ✎ من التقويم: موعد المجموعة يفتح بطاقته (المنظّم يعدّل والباقين يردّون)،
/// وموعدك يفتح نفس خيارات البطاقة في يومي (عدّل، انقل، أجّل، احذف).
Future<void> editCalEntry(
  BuildContext context,
  WidgetRef ref,
  CalEntry e,
) async {
  final g = e.groupItemId;
  if (g != null) {
    final item = ref
        .read(groupsProvider)
        .snap
        .items
        .where((i) => i.id == g)
        .firstOrNull;
    if (item != null) {
      await openSharedItem(context, ref, item.groupId, item.id);
      return;
    }
  }
  final key = e.dayKey;
  if (key == null) return;
  final plan = ref.read(dayPlanProvider(e.date));
  final it = plan.items.where((i) => i.key == key).firstOrNull;
  if (it == null) return;
  await showItemSheet(context, ref, it, e.date);
}

/// «+» في الشهر: إضافتين مثل يومي («صار شي» للحين، و«أضف» بكل الفئات
/// لليوم المختار)، وتحتها اللي تقدر تشغّله لروتينك من المكتبة.
Future<void> showCalendarAdd(
  BuildContext context,
  WidgetRef ref,
  Day day,
) async {
  final pick = await showAppSheet<String>(
    context: context,
    useRootNavigator: true,
    builder: (ctx) {
      final c = ctx.c;
      Widget big(String id, IconData ic, String t, String sub, Color bg) =>
          Expanded(
            child: Material(
              color: bg,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => Navigator.pop(ctx, id),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(ic, color: c.accent),
                      const SizedBox(height: 6),
                      Text(t, style: T.cardTitle),
                      Text(sub, style: T.micro.copyWith(color: c.muted)),
                    ],
                  ),
                ),
              ),
            ),
          );
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(fmtDayLong(day), style: T.meta.copyWith(color: c.muted)),
              const SizedBox(height: 10),
              Row(
                children: [
                  big(
                    'sudden',
                    Icons.bolt_rounded,
                    'صار شي',
                    'سجّل اللي صار الحين',
                    c.nowSoft,
                  ),
                  const SizedBox(width: 8),
                  big(
                    'add',
                    Icons.add_rounded,
                    'أضف لهاليوم',
                    'موعد، مناسبة، مهمة، عادة…',
                    c.accentSoft,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'تبي تضيف لروتينك؟',
                style: T.label.copyWith(color: c.muted),
              ),
              const SizedBox(height: 6),
              OptionGrid(
                columns: 2,
                children: [
                  OptionTile(
                    label: 'من المكتبة',
                    icon: Icons.auto_awesome_outlined,
                    selected: false,
                    onTap: () => Navigator.pop(ctx, 'library'),
                  ),
                  OptionTile(
                    label: 'تشكيلتي',
                    icon: Icons.tune,
                    selected: false,
                    onTap: () => Navigator.pop(ctx, 'routine'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
  if (pick == null || !context.mounted) return;
  switch (pick) {
    case 'sudden':
      await showSuddenSheet(context, ref);
    case 'add':
      await showAddSheet(context, ref, day);
    case 'library':
      routineOpenLibrary.value = true;
      GoRouter.of(context).go('/routine');
    case 'routine':
      routineOpenLibrary.value = false;
      GoRouter.of(context).go('/routine');
  }
}
