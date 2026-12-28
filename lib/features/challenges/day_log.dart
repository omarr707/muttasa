import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/app_sheet.dart';
import '../../core/pickers.dart';
import '../../core/theme.dart';
import '../../core/undo.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../day/fast_sheet.dart' show fastBrokeKey, fastDoneKey;
import '../day/sleep_log.dart';
import '../day/water_sheet.dart' show showWaterSheet;
import '../goals/quit_screens.dart' show showSlipSheet;
import 'challenges.dart';
import 'log_session.dart';

// ---------------------------------------------------------------------------
// تسجيل يوم التحدي من التحدي نفسه (umar 2026-12-29): «نفّذته» بلمسة، أو
// «أقل من المطلوب» وتقول كم. لكل المصادر، ونفس سجل «يومي» دايمًا: ما فيه
// عدّ خاص بالتحدي.
// ---------------------------------------------------------------------------

/// اليوم اللي ينسجّل الحين: النوم = ليلة أمس (تنعرف الصبح)، والباقي اليوم.
/// null = التحدي ما بدأ أو خلص، أو أول ليلة ما خلصت.
Day? loggableDay(Challenge ch, Day today) {
  final d = ch.src == 'sleep' ? today.prev : today;
  if (d.isBefore(ch.start) || d.isAfter(ch.end)) return null;
  return d;
}

String fullLabelOf(String src) =>
    src.startsWith('quit:') ? 'يوم نظيف' : 'نفّذته';

/// «أقل من المطلوب»، أو null لو النشاط «تمّ» بس.
String? lessLabelOf(Challenge ch) => ch.src.startsWith('quit:')
    ? 'ما قدرت'
    : ch.src == 'fast' ||
          ch.src == 'sleep' ||
          ch.src == 'water' ||
          logWayOf(ch.src, ch.unit) == LogWay.amount
    ? 'أقل من المطلوب'
    : null;

String _when(WidgetRef ref, Day d, String src) {
  final today = ref.read(todayProvider);
  if (src == 'sleep') {
    return d == today.prev ? 'ليلة أمس' : 'ليلة ${arabicWeekdays[d.weekday]}';
  }
  return d == today ? 'اليوم' : 'يوم ${arabicWeekdays[d.weekday]}';
}

/// كم ساعة صيام المخطط لهاليوم.
int fastHoursOn(WidgetRef ref, Day d) =>
    ref.read(engineProvider).fastingOn(d)?.fastHours ?? 16;

/// «نفّذته»: اليوم كامل بلمسة، ومعه «تراجع».
Future<void> logChallengeFull(
  BuildContext context,
  WidgetRef ref,
  Challenge ch,
  Day day,
) async {
  final ctrl = ref.read(appDataProvider.notifier);
  final when = _when(ref, day, ch.src);
  final snap = UndoSnap.take(context);
  final had = amountOnDay(ref.read(appDataProvider), ch.src, ch.unit, day);
  final target = ch.target ?? 0;
  switch (ch.src) {
    case 'fast':
      await ctrl.setMeta(fastDoneKey(day), '1');
      await ctrl.deleteMeta(fastBrokeKey(day));
    case 'water':
      final left = ((target - (had ?? 0)) * 1000).round();
      if (left > 0) await ctrl.addWater(day, left);
    case 'sleep':
      await _writeSleep(ref, day, target);
    case 'prayer':
      return showPrayerLogSheet(context, ref, day);
    default:
      final amount = logWayOf(ch.src, ch.unit) == LogWay.amount;
      final left = (target - (had ?? 0)).ceil();
      if (amount && (had == 0 || left <= 0) && had != null) break;
      if (!amount && had != null) break;
      await writeSession(
        ref,
        src: ch.src,
        title: ch.title,
        icon: ch.icon,
        unit: ch.unit,
        amount: amount ? left : null,
        target: ch.target,
        day: day,
      );
  }
  if (!context.mounted) return;
  undoToast(context, snap, '${ch.title}: تمّ $when.');
}

/// «أقل من المطلوب»: كم سويت؟ ينحفظ في سجلّك، واليوم يطلع «ناقص».
Future<void> logChallengeLess(
  BuildContext context,
  WidgetRef ref,
  Challenge ch,
  Day day,
) async {
  final today = ref.read(todayProvider);
  final ctrl = ref.read(appDataProvider.notifier);
  final when = _when(ref, day, ch.src);
  if (ch.src.startsWith('quit:')) {
    final q = ref
        .read(appDataProvider)
        .quits
        .where((q) => 'quit:${q.id}' == ch.src)
        .firstOrNull;
    if (q == null) return;
    return showSlipSheet(context, ref, q, day);
  }
  switch (ch.src) {
    case 'water':
      return showWaterSheet(context, ref, day);
    case 'fast':
      final full = fastHoursOn(ref, day);
      final h = await _askHours(
        context,
        title: 'كم ساعة صمت؟',
        subtitle: nums('المطلوب $full ساعة'),
        initial: (full - 2).clamp(1, 23),
        max: full - 1,
        step: 1,
      );
      if (h == null || !context.mounted) return;
      final snap = UndoSnap.take(context);
      // الصيام يبدأ بعد آخر وجبة أمس، فوقت الفطر = بدايته + الساعات.
      final cfg =
          ref.read(engineProvider).fastingOn(day.prev) ??
          ref.read(engineProvider).fastingOn(day);
      final began = (cfg?.lastMeal ?? 20 * 60) - minutesPerDay;
      final broke = (began + h * 60).round().clamp(0, minutesPerDay - 1);
      await ctrl.setMeta(fastBrokeKey(day), '$broke');
      await ctrl.deleteMeta(fastDoneKey(day));
      if (!context.mounted) return;
      undoToast(
        context,
        snap,
        'سجّلنا $when: صمت ${countOf(h.round(), 'ساعة', 'ساعات', two: 'ساعتين')} من $full.',
      );
    case 'sleep':
      final had = sleepLogOf(ref.read(appDataProvider).meta, day);
      final h = await _askHours(
        context,
        title: 'كم ساعة نمت؟',
        subtitle:
            '$when · المطلوب ${amountWithUnit(ch.target ?? 8, ChallengeUnit.hours)}',
        initial: had?.complete == true
            ? (had!.minutes / 30).round() / 2
            : (ch.target ?? 8) - 1,
        max: 14,
        step: .5,
      );
      if (h == null || !context.mounted) return;
      final snap = UndoSnap.take(context);
      await _writeSleep(ref, day, h);
      if (!context.mounted) return;
      undoToast(
        context,
        snap,
        '$when: نمت ${amountWithUnit(h, ChallengeUnit.hours)}.',
      );
    default:
      return logSession(
        context,
        ref,
        src: ch.src,
        title: ch.title,
        icon: ch.icon,
        unit: ch.unit,
        target: ch.target,
        day: day,
        // يوم سابق: الرقم اللي تكتبه هو الصحيح لذاك اليوم.
        replace: day.isBefore(today),
        less: true,
      );
  }
}

/// ينام من موعد نومه لين تكمل [hours]، أو يعدّل نهاية الليلة المسجّلة.
Future<void> _writeSleep(WidgetRef ref, Day night, num hours) {
  final had = sleepLogOf(ref.read(appDataProvider).meta, night);
  final start =
      had?.start ??
      DateTime(
        night.year,
        night.month,
        night.day,
      ).add(Duration(minutes: ref.read(dayPlanProvider(night)).bedtime));
  final awake = had?.awake ?? 0;
  return saveSleepLog(
    ref,
    night,
    SleepLog(
      start: start,
      end: start.add(Duration(minutes: (hours * 60).round() + awake)),
      feel: had?.feel,
      awake: awake,
    ),
  );
}

Future<num?> _askHours(
  BuildContext context, {
  required String title,
  required String subtitle,
  required num initial,
  required num max,
  required num step,
}) {
  num v = initial.clamp(step, max);
  return showAppSheet<num>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => FormSheet(
        title: title,
        subtitle: subtitle,
        saveLabel: 'سجّل',
        onSave: () => Navigator.pop(ctx, v),
        children: [
          NumberStepper(
            value: v,
            min: step,
            max: max,
            step: step,
            format: (n) => amountWithUnit(n, ChallengeUnit.hours),
            onChanged: (n) => set(() => v = n),
          ),
        ],
      ),
    ),
  );
}

/// «سجّل صلواتك»: الخمس بعلامة لكل وحدة صليتها في وقتها. اللي ما دخل وقتها
/// مقفلة.
Future<void> showPrayerLogSheet(BuildContext context, WidgetRef ref, Day day) =>
    showAppSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => Consumer(
        builder: (ctx, ref, _) {
          final c = ctx.c;
          final today = ref.watch(todayProvider);
          final now = ref.watch(nowMinuteProvider);
          final plan = ref.watch(dayPlanProvider(day));
          final ctrl = ref.read(appDataProvider.notifier);
          final items = [
            for (final n in const ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha'])
              ?(plan.byKey('prayer:$n') ??
                  (n == 'dhuhr' ? plan.byKey('prayer:jumuah') : null)),
          ];
          return FormSheet(
            title: 'سجّل صلواتك',
            subtitle: '${fmtDayLong(day)} · علّم اللي صليتها في وقتها',
            saveLabel: 'تمّ',
            onSave: () => Navigator.pop(ctx),
            children: [
              for (final i in items)
                Builder(
                  builder: (_) {
                    final late = i.isDoneLike && i.log?.value == 1;
                    final on = i.isDoneLike && !late;
                    final open = day.isBefore(today) || i.start <= now;
                    return CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(i.title),
                      subtitle: Text(
                        !open
                            ? 'ما دخل وقتها · ${fmtTime(i.start)}'
                            : late
                            ? 'مسجّلة قضاء'
                            : fmtTime(i.start),
                        style: T.meta.copyWith(color: c.muted),
                      ),
                      value: on,
                      onChanged: !open
                          ? null
                          : (v) async {
                              // نشيل القديم أول (مثل «قضاء») عشان ما يبقى أثره.
                              if (i.log != null) await ctrl.undo(day, i.key);
                              if (v == true) {
                                await ctrl.markDone(day, i, at: i.start);
                              }
                            },
                    );
                  },
                ),
            ],
          );
        },
      ),
    );

/// زرين التسجيل لليوم: «نفّذته» و«أقل من المطلوب». بعد ما يتمّ: «✓» و«عدّل».
class DayLogActions extends ConsumerWidget {
  const DayLogActions({
    super.key,
    required this.challenge,
    required this.day,
    required this.mark,
    this.amount,
    this.onPick,
  });
  final Challenge challenge;
  final Day day;
  final DayMark mark;
  final num? amount;

  /// داخل ورقة: ترجع الاختيار (كامل؟) والصفحة تسجّله بعد ما تنقفل.
  final ValueChanged<bool>? onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final ch = challenge;
    final met = mark == DayMark.met;
    final prayer = ch.src == 'prayer';
    final less = lessLabelOf(ch);
    final when = _when(ref, day, ch.src);
    final unit = ch.unit;
    final some = amount != null && amount! > 0;
    Widget pill(String label, IconData icon, bool solid, VoidCallback tap) =>
        PillButton(
          label: label,
          icon: icon,
          expand: true,
          soft: !solid,
          onPressed: tap,
        );
    void full() => onPick != null
        ? onPick!(true)
        : logChallengeFull(context, ref, ch, day);
    void part() => onPick != null
        ? onPick!(false)
        : logChallengeLess(context, ref, ch, day);

    final status = met
        ? '$when تمّ ✓'
        : some && ch.metric == ChallengeMetric.amount && unit != null
        ? '$when: ${amountPlain(amount!)} من ${amountWithUnit(ch.target ?? 0, unit)}'
        : some
        ? '$when: أقل من المطلوب'
        : ch.src == 'sleep'
        ? 'كيف كانت $when؟'
        : 'سويته $when؟';
    final acts = [
      if (prayer)
        pill(met ? 'عدّل صلواتك' : 'سجّل صلواتك', Icons.checklist, !met, full)
      else ...[
        if (!met) pill(fullLabelOf(ch.src), Icons.check, true, full),
        if (less != null)
          pill(
            met && ch.src != 'water' && !ch.src.startsWith('quit:')
                ? 'كان أقل؟ عدّله'
                : met && ch.src == 'water'
                ? 'سجّل زيادة'
                : less,
            Icons.edit_outlined,
            false,
            part,
          ),
      ],
    ];
    final stack =
        MediaQuery.textScalerOf(context).scale(14) >= 18 ||
        MediaQuery.sizeOf(context).width < 360;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          nums(status),
          style: T.cardTitle.copyWith(color: met ? c.good : c.ink),
        ),
        if (acts.isNotEmpty) const SizedBox(height: 10),
        if (stack)
          for (final (k, a) in acts.indexed) ...[
            if (k > 0) const SizedBox(height: 8),
            a,
          ]
        else
          Row(
            children: [
              for (final (k, a) in acts.indexed) ...[
                if (k > 0) const SizedBox(width: 8),
                Expanded(child: a),
              ],
            ],
          ),
      ],
    );
  }
}

/// لمسة على يوم فات في التحدي، أو «سجّل» من بطاقته: نفس الزرين في ورقة.
Future<void> showDayLogSheet(
  BuildContext context,
  WidgetRef ref,
  ChallengeProgress p,
  Day day,
) async {
  final i = day.difference(p.challenge.start);
  final full = await showAppSheet<bool>(
    context: context,
    useRootNavigator: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetHeader('تحدي ${p.challenge.title}', subtitle: fmtDayLong(day)),
            DayLogActions(
              challenge: p.challenge,
              day: day,
              mark: p.marks[i],
              amount: p.amounts[i],
              onPick: (v) => Navigator.pop(ctx, v),
            ),
          ],
        ),
      ),
    ),
  );
  if (full == null || !context.mounted) return;
  await (full
      ? logChallengeFull(context, ref, p.challenge, day)
      : logChallengeLess(context, ref, p.challenge, day));
}
