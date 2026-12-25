import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../data/repository.dart' show AppData;
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../settings/settings_screen.dart' show pushPage;
import 'occasion.dart' show openOccasionPage, occTypes;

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
    final fromGroup = data.meta.entries.any(
      (e) => e.key.startsWith('grp.ev.') && e.value == o.id,
    );
    out.add(
      CalEntry(
        date: o.date,
        title: o.title,
        start: o.start,
        dur: o.duration,
        sub: o.note,
        icon: icon,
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

class CalendarPage extends ConsumerStatefulWidget {
  const CalendarPage({super.key});
  @override
  ConsumerState<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends ConsumerState<CalendarPage> {
  Day? _month;
  Day? _sel;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final data = ref.watch(appDataProvider);
    final month = _month ?? Day(today.year, today.month, 1);
    final sel = _sel ?? today;
    final last = Day(month.year, month.month + 1, 1).add(-1);
    final ahead = today.add(90);
    final to = last.isAfter(ahead) ? last : ahead;
    final from = month.isBefore(today) ? month : today;
    final all = calendarEntries(data: data, from: from, to: to);
    final byDay = <Day, List<CalEntry>>{};
    for (final e in all) {
      (byDay[e.date] ??= []).add(e);
    }
    final dayList = byDay[sel] ?? const <CalEntry>[];
    final next = all.where((e) => e.date.isAfter(sel)).take(12).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('مواعيدي'),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: IconButton.filledTonal(
              tooltip: 'موعد جديد',
              onPressed: () => openOccasionPage(context, date: sel),
              icon: const Icon(Icons.add_rounded),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
          children: [
            _MonthGrid(
              month: month,
              today: today,
              sel: sel,
              byDay: byDay,
              onMonth: (m) => setState(() => _month = m),
              onDay: (d) => setState(() => _sel = d),
            ),
            const SizedBox(height: 8),
            SectionTitle(
              sel == today
                  ? 'اليوم'
                  : sel == today.add(1)
                  ? 'بكرة'
                  : fmtDayLong(sel),
            ),
            if (dayList.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  'ما فيه مواعيد هاليوم',
                  style: T.meta.copyWith(color: c.muted),
                ),
              )
            else
              MCard(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  children: [
                    for (final e in dayList)
                      _EntryRow(e: e, today: today, showDay: false),
                  ],
                ),
              ),
            if (next.isNotEmpty) ...[
              const SizedBox(height: 8),
              const SectionTitle('الجاي'),
              MCard(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  children: [
                    for (final e in next)
                      _EntryRow(e: e, today: today, showDay: true),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            _Note(
              'هنا المؤكد بس: مواعيدك، زواجات، طلعات، مناسبات أشخاصك، ومواعيد مجموعاتك اللي أكّدت حضورها. الدعوات اللي تنتظر ردك في «مشاركة».',
              color: c.muted,
            ),
          ],
        ),
      ),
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
    if (d.month != month.month) return const SizedBox(height: 46);
    final isToday = d == today;
    final isSel = d == sel;
    final es = byDay[d] ?? const <CalEntry>[];
    final kinds = {for (final e in es) e.kind}.take(3);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => onDay(d),
      child: Container(
        height: 46,
        margin: const EdgeInsets.all(1.5),
        decoration: BoxDecoration(
          color: isToday ? c.accent : null,
          borderRadius: BorderRadius.circular(12),
          border: isSel && !isToday
              ? Border.all(color: c.accent, width: 1.5)
              : null,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              nums('${d.day}'),
              style: T.body.copyWith(
                color: isToday ? Colors.white : c.ink,
                fontWeight: es.isNotEmpty || isToday ? FontWeight.w600 : null,
              ),
            ),
            const SizedBox(height: 2),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final k in kinds)
                  Container(
                    width: 5,
                    height: 5,
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    decoration: BoxDecoration(
                      color: isToday ? Colors.white : calColor(c, k),
                      shape: BoxShape.circle,
                    ),
                  ),
                if (kinds.isEmpty) const SizedBox(height: 5),
              ],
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
  });
  final CalEntry e;
  final Day today;
  final bool showDay;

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
      onTap: () {
        ref.read(selectedDayProvider.notifier).set(e.date);
        Navigator.of(context).popUntil((r) => r.isFirst);
      },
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
          ],
        ),
      ),
    );
  }
}
