import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../services/fx.dart';
import '../../state/providers.dart';
import '../day/ask_row.dart' show isRemindOnly;
import '../day/parent_frame.dart' show isContainer;
import '../day/nap.dart' show napMinutesOf;
import '../day/occasion.dart' show isOccasionItem;
import '../day/sudden.dart' show isSudden;
import '../day/water_sheet.dart' show fmtLiters;
import '../routine/study.dart' show isStudyItem;
import '../../data/repository.dart' show AppData;
import 'night_page.dart' show NightInk;
import '../../core/app_sheet.dart';

// ---------------------------------------------------------------------------
// «راجع يومي»: خيار في صفحة الليل، مو إجبار. يعرض كل عناصر اليوم اللي
// بدأ وقتها بالترتيب، وكل واحد تقدر تقول عنه «سوّيتها» أو «لا»، أو ترجعه.
// التنبيهات فقط (الصلوات والوجبات) ما تدخل، لأنها ما تنحسب.
// ---------------------------------------------------------------------------

/// عناصر المراجعة: المنحسبة اللي بدأ وقتها (أو كل اليوم إذا اليوم خلص).
List<PlanItem> reviewItemsOf(
  DayPlan plan,
  AppSettings settings, {
  required bool wholeDay,
  required int now,
}) =>
    plan.items
        .where(
          (i) =>
              i.counted &&
              !i.partner &&
              !isContainer(i) &&
              !isRemindOnly(settings, i) &&
              i.status != ItemStatus.preJoin &&
              i.status != ItemStatus.postponed &&
              (wholeDay || i.start <= now),
        )
        .toList()
      ..sort((a, b) => a.start.compareTo(b.start));

/// سطر في «يومك بالأرقام»: للقراءة بس.
class DayNumber {
  const DayNumber(this.icon, this.label, this.value);
  final IconData icon;
  final String label;
  final String value;
}

bool _isSuddenMed(PlanItem i) =>
    isSudden(i) && (i.subtitle ?? '').endsWith(':med');

/// كل شي ثاني صار في اليوم وما يدخل في «ردّ عليها». نعرض اللي صار بس.
List<DayNumber> dayNumbersOf(DayPlan plan, AppData data) {
  final out = <DayNumber>[];
  // الماء.
  final ml = waterMl(data.logs[recordKey(plan.date, 'water')]?.value);
  if (ml > 0) {
    out.add(
      DayNumber(
        Icons.water_drop_outlined,
        'الماء',
        nums('${fmtLiters(ml)} من ${fmtLiters(data.settings.waterGoalMl)} لتر'),
      ),
    );
  }
  // الدوام: وقت الوصول والطلوع لو سجّلتها.
  int? at(String k) => data.overrides[recordKey(plan.date, k)]?.start;
  final arrive = at(workArriveKey);
  final leave = at(workLeaveKey);
  if (arrive != null || leave != null) {
    out.add(
      DayNumber(
        Icons.work_outline,
        'الدوام',
        arrive != null && leave != null
            ? nums(
                '${fmtRange(arrive, leave)} · '
                '${fmtDurShort((leave - arrive) % minutesPerDay)}',
              )
            : arrive != null
            ? 'وصلت ${fmtTime(arrive)}'
            : 'طلعت ${fmtTime(leave!)}',
      ),
    );
  }
  // الأدوية بجدولها، و«صار شي ‹ دواء».
  final meds = plan.lines.where((l) => l.kind == LineKind.med).toList();
  final suddenMeds = plan.items.where(_isSuddenMed).length;
  final took = meds.where((l) => l.done && !l.skipped).length + suddenMeds;
  if (took > 0 || meds.any((l) => l.skipped)) {
    out.add(
      DayNumber(
        Icons.medication_outlined,
        'الأدوية',
        meds.isEmpty
            ? nums('أخذت $took')
            : nums('أخذت $took من ${meds.length + suddenMeds}'),
      ),
    );
  }
  // الصلاة: لمن يتابعها فقط (فيه سجل).
  final prayers = plan.items.where((i) => i.kind == ItemKind.prayer).toList();
  final prayed = prayers.where((i) => i.isDoneLike).length;
  if (prayed > 0) {
    out.add(
      DayNumber(
        Icons.mosque_outlined,
        'الصلاة',
        nums('$prayed من ${prayers.length}'),
      ),
    );
  }
  int minutesOf(PlanItem i) => i.log?.value ?? i.duration;
  // المذاكرة والرياضة بالدقائق.
  final study = plan.items
      .where((i) => isStudyItem(i) && i.isDoneLike)
      .fold(0, (a, i) => a + minutesOf(i));
  if (study > 0) {
    out.add(DayNumber(Icons.school_outlined, 'المذاكرة', fmtDurShort(study)));
  }
  const sportIcons = {'sport', 'walk', 'gym', 'run', 'swim'};
  final sport = plan.items
      .where(
        (i) =>
            i.isDoneLike &&
            (i.category == 'sport' || sportIcons.contains(i.icon)),
      )
      .fold(0, (a, i) => a + minutesOf(i));
  if (sport > 0) {
    out.add(DayNumber(Icons.fitness_center, 'الرياضة', fmtDurShort(sport)));
  }
  // القيلولة.
  final nap = napMinutesOf(plan, data.meta);
  if (nap > 0) {
    out.add(DayNumber(Icons.bedtime_outlined, 'القيلولة', fmtDurShort(nap)));
  }
  // المناسبات: المخططة و«صار شي › مناسبة».
  bool suddenOcc(PlanItem i) =>
      isSudden(i) && (i.subtitle ?? '').endsWith(':occasion');
  final occ = [
    for (final i in plan.items)
      if (isOccasionItem(i)) i.title,
    for (final i in plan.items)
      if (suddenOcc(i)) i.title.replaceFirst('مناسبة · ', ''),
  ];
  if (occ.isNotEmpty) {
    out.add(DayNumber(Icons.celebration_outlined, 'المناسبات', occ.join('، ')));
  }
  // «صار شي»: غير الدواء والمناسبات.
  final sudden = [
    for (final i in plan.items)
      if (isSudden(i) && !_isSuddenMed(i) && !suddenOcc(i)) i.title,
  ];
  if (sudden.isNotEmpty) {
    out.add(DayNumber(Icons.bolt_outlined, 'صار شي', sudden.join('، ')));
  }
  return out;
}

Future<void> showDayReview(BuildContext context, Day date) =>
    showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: NightInk.bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .85,
        minChildSize: .5,
        maxChildSize: .95,
        builder: (context, scroll) => _Review(date: date, scroll: scroll),
      ),
    );

class _Review extends ConsumerStatefulWidget {
  const _Review({required this.date, required this.scroll});
  final Day date;
  final ScrollController scroll;
  @override
  ConsumerState<_Review> createState() => _ReviewState();
}

class _ReviewState extends ConsumerState<_Review> {
  /// اللي رديت عليه ينطوي في سطر.
  var _showAnswered = false;

  @override
  Widget build(BuildContext context) {
    final date = widget.date;
    final today = ref.watch(todayProvider);
    final now = ref.watch(nowMinuteProvider);
    final plan = ref.watch(dayPlanProvider(date));
    final data = ref.watch(appDataProvider);
    final ctrl = ref.read(appDataProvider.notifier);
    final items = reviewItemsOf(
      plan,
      data.settings,
      wholeDay: date.isBefore(today),
      now: now,
    );
    final done = items.where((i) => i.isDoneLike).length;
    final no = items.where((i) => i.status == ItemStatus.notDone).length;
    final open = items.length - done - no;
    final pending = items
        .where((i) => !i.isDoneLike && i.status != ItemStatus.notDone)
        .toList();
    final answered = items
        .where((i) => i.isDoneLike || i.status == ItemStatus.notDone)
        .toList();
    final numbers = dayNumbersOf(plan, data);

    Widget row(PlanItem i) => _ReviewRow(
      item: i,
      onDone: () {
        Fx.tap();
        if (i.isDoneLike) {
          ctrl.undo(date, i.key);
        } else {
          ctrl.markDone(date, i);
        }
      },
      onNo: () {
        Fx.tap();
        if (i.status == ItemStatus.notDone) {
          ctrl.undo(date, i.key);
        } else {
          ctrl.setStatus(date, i, ItemStatus.notDone);
        }
      },
    );

    Widget label(String t) => Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 8),
      child: Text(t, style: T.label.copyWith(color: NightInk.muted)),
    );

    return ListView(
      controller: widget.scroll,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Text(
          'مراجعة اليوم',
          style: T.cardTitle.copyWith(color: NightInk.ink, fontSize: 20),
        ),
        const SizedBox(height: 4),
        Text(
          items.isEmpty && numbers.isEmpty
              ? 'ما فيه شي ينراجع اليوم.'
              : items.isEmpty
              ? 'هذا يومك باختصار.'
              : [
                  'سوّيت ${nums(done)} من ${nums(items.length)}',
                  if (open > 0) 'باقي ${nums(open)} بلا رد',
                ].join(' · '),
          style: T.meta.copyWith(color: NightInk.muted),
        ),
        const SizedBox(height: 10),
        if (pending.isNotEmpty) ...[
          label('ردّ عليها'),
          for (final i in pending) row(i),
        ],
        if (answered.isNotEmpty) ...[
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _showAnswered = !_showAnswered),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
              child: Row(
                children: [
                  const Icon(
                    Icons.check_circle_outline,
                    size: 18,
                    color: NightInk.good,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      [
                        if (done > 0) 'سوّيت ${nums(done)}',
                        if (no > 0) 'ما سوّيت ${nums(no)}',
                      ].join(' · '),
                      style: T.body.copyWith(color: NightInk.ink),
                    ),
                  ),
                  Text(
                    _showAnswered ? 'اطوِها' : 'اعرضها',
                    style: T.micro.copyWith(color: NightInk.accent),
                  ),
                ],
              ),
            ),
          ),
          if (_showAnswered)
            for (final i in answered) row(i),
        ],
        if (pending.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'اللي ما رديت عليه يبقى بلا رد، عادي.',
              textAlign: TextAlign.center,
              style: T.meta.copyWith(color: NightInk.muted),
            ),
          )
        else if (items.isNotEmpty)
          Text(
            'راجعت يومك كله. نوم هني.',
            textAlign: TextAlign.center,
            style: T.meta.copyWith(color: NightInk.good),
          ),
        if (numbers.isNotEmpty) ...[
          const SizedBox(height: 8),
          label('يومك بالأرقام'),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            decoration: BoxDecoration(
              color: NightInk.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: NightInk.line),
            ),
            child: Column(
              children: [
                for (final n in numbers)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(n.icon, size: 18, color: NightInk.muted),
                        const SizedBox(width: 10),
                        Text(
                          n.label,
                          style: T.body.copyWith(color: NightInk.ink),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            n.value,
                            textAlign: TextAlign.end,
                            style: T.body.copyWith(color: NightInk.muted),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        _MoodBlock(date: date),
        const SizedBox(height: 12),
        SizedBox(
          height: 48,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: NightInk.accent,
              foregroundColor: NightInk.onAccent,
              textStyle: T.cardTitle,
            ),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('خلصت المراجعة'),
          ),
        ),
      ],
    );
  }
}

class _ReviewRow extends StatelessWidget {
  const _ReviewRow({
    required this.item,
    required this.onDone,
    required this.onNo,
  });
  final PlanItem item;
  final VoidCallback onDone;
  final VoidCallback onNo;

  @override
  Widget build(BuildContext context) {
    final i = item;
    final done = i.isDoneLike;
    final no = i.status == ItemStatus.notDone;
    final mark = done
        ? NightInk.good
        : no
        ? NightInk.muted
        : NightInk.warn;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(
        color: NightInk.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: NightInk.line),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: mark, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  i.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: T.body.copyWith(
                    color: done || no ? NightInk.muted : NightInk.ink,
                    decoration: no ? TextDecoration.lineThrough : null,
                  ),
                ),
                Text(
                  fmtRange(i.start, i.end % minutesPerDay),
                  style: T.micro.copyWith(
                    color: NightInk.muted,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          _Choice(
            label: 'تمّ',
            icon: Icons.check,
            on: done,
            onColor: NightInk.good,
            onTap: onDone,
          ),
          const SizedBox(width: 6),
          _Choice(label: 'لا', on: no, onColor: NightInk.muted, onTap: onNo),
        ],
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.on,
    required this.onColor,
    required this.onTap,
    this.icon,
  });
  final String label;
  final bool on;
  final Color onColor;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: on,
    child: Material(
      color: on ? onColor.withValues(alpha: .2) : NightInk.bg,
      shape: StadiumBorder(
        side: BorderSide(color: on ? onColor : NightInk.line),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: on ? onColor : NightInk.accent),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: T.micro.copyWith(color: on ? onColor : NightInk.ink),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// المزاج والطاقة: سؤال واحد اختياري آخر اليوم. مطفي افتراضيًا،
/// ونقترحه مرة وحدة هنا.
const moodEnabledKey = 'mood.enabled';
String moodKey(Day d) => 'mood.${d.key}';
String energyKey(Day d) => 'energy.${d.key}';

const moodFaces = [
  Icons.sentiment_very_dissatisfied,
  Icons.sentiment_dissatisfied,
  Icons.sentiment_neutral,
  Icons.sentiment_satisfied,
  Icons.sentiment_very_satisfied,
];
const energyLabels = ['تعبان', 'عادي', 'نشيط'];
const moodLabels = ['صعب', 'متعب', 'عادي', 'حلو', 'رائع'];

class _MoodBlock extends ConsumerWidget {
  const _MoodBlock({required this.date});
  final Day date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final ctrl = ref.read(appDataProvider.notifier);
    final on = meta[moodEnabledKey];
    if (on == '0') return const SizedBox.shrink();
    Widget box(List<Widget> children) => Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: NightInk.card,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
    if (on != '1') {
      return box([
        Text(
          'تبغى تسجّل مزاجك آخر كل يوم؟',
          style: T.cardTitle.copyWith(color: NightInk.ink),
        ),
        const SizedBox(height: 4),
        Text(
          'ضغطة وحدة، وبعد أسبوعين نوريك وش يأثر عليه (النوم، الالتزام…).',
          style: T.meta.copyWith(color: NightInk.muted),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: NightInk.accent,
                  foregroundColor: NightInk.onAccent,
                ),
                onPressed: () => ctrl.setMeta(moodEnabledKey, '1'),
                child: const Text('إيه'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextButton(
                style: TextButton.styleFrom(foregroundColor: NightInk.muted),
                onPressed: () => ctrl.setMeta(moodEnabledKey, '0'),
                child: const Text('لا، شكرًا'),
              ),
            ),
          ],
        ),
      ]);
    }
    final mood = int.tryParse(meta[moodKey(date)] ?? '');
    final energy = int.tryParse(meta[energyKey(date)] ?? '');
    return box([
      Row(
        children: [
          Expanded(
            child: Text(
              'كيف كان يومك؟',
              style: T.cardTitle.copyWith(color: NightInk.ink),
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: NightInk.muted,
              visualDensity: VisualDensity.compact,
            ),
            onPressed: () => ctrl.setMeta(moodEnabledKey, '0'),
            child: const Text('أوقفه'),
          ),
        ],
      ),
      const SizedBox(height: 6),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var k = 0; k < 5; k++)
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () {
                Fx.tap();
                ctrl.setMeta(moodKey(date), '${k + 1}');
              },
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Column(
                  children: [
                    Icon(
                      moodFaces[k],
                      size: mood == k + 1 ? 38 : 32,
                      color: mood == k + 1 ? NightInk.accent : NightInk.muted,
                    ),
                    Text(
                      moodLabels[k],
                      style: T.micro.copyWith(
                        color: mood == k + 1 ? NightInk.ink : NightInk.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 6),
      Text('طاقتك؟', style: T.meta.copyWith(color: NightInk.muted)),
      const SizedBox(height: 6),
      Wrap(
        spacing: 6,
        children: [
          for (var k = 0; k < 3; k++)
            ChoiceChip(
              label: Text(energyLabels[k]),
              selected: energy == k + 1,
              onSelected: (_) => ctrl.setMeta(energyKey(date), '${k + 1}'),
            ),
        ],
      ),
    ]);
  }
}
