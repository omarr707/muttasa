import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../routine/preview.dart' show saveWithPreview;
import '../routine/rule_editors.dart' show FastListenPage;
import '../../core/app_sheet.dart';

/// «فطرت قبل الوقت» ليوم: الدقيقة اللي فطرت فيها.
String fastBrokeKey(Day d) => 'fast.broke.${d.key}';

/// «نفّذته» ليوم: أكّد إنه كمّل صيامه (من التحدي)، ولو ما كان في الخطة.
String fastDoneKey(Day d) => 'fast.done.${d.key}';

int? fastBrokeOf(Map<String, String> meta, Day d) =>
    int.tryParse(meta[fastBrokeKey(d)] ?? '');

int? fastBrokeAt(WidgetRef ref, Day d) => int.tryParse(
  ref.watch(appDataProvider.select((x) => x.meta[fastBrokeKey(d)])) ?? '',
);

/// الأيام اللي كان فيها صيام متقطع من آخر [days] (قبل [today])، وكم التزمت.
({int days, int kept}) fastWeekOf(
  ScheduleEngine engine,
  Map<String, String> meta,
  Day today, {
  int days = 7,
}) {
  var n = 0, kept = 0;
  for (var k = 1; k <= days; k++) {
    final d = today.add(-k);
    if (engine.fastingOn(d) == null) continue;
    n++;
    if (fastBrokeOf(meta, d) == null) kept++;
  }
  return (days: n, kept: kept);
}

/// ضغطة على علامة الصيام أو «صايم · باقي»: كل خيارات الصيام بمكان واحد.
Future<void> showFastSheet(BuildContext context, Day date) =>
    showAppSheet<void>(
      useRootNavigator: true,
      context: context,
      isScrollControlled: true,
      builder: (_) => FastSheet(date: date),
    );

class FastSheet extends ConsumerWidget {
  const FastSheet({super.key, required this.date});
  final Day date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final engine = ref.watch(engineProvider);
    final data = ref.watch(appDataProvider);
    final today = ref.watch(todayProvider);
    final now = ref.watch(nowMinuteProvider);
    final ctrl = ref.read(appDataProvider.notifier);
    final rule = engine
        .rulesOn(date)
        .where((r) => r.kind == RuleKind.fasting)
        .firstOrNull;
    final base = rule?.config as FastingConfig?;
    if (base == null) return const SizedBox.shrink();
    final todayCfg = engine.fastingOn(date);
    final ov = data.overrides[recordKey(date, fastingKey)];
    final off = ov?.off == true;
    final moved = ov?.start != null && !off;
    final broke = fastBrokeOf(data.meta, date);
    final isToday = date == today;
    final week = fastWeekOf(engine, data.meta, today);

    String status() {
      if (off) return 'اليوم بدون صيام.';
      final f = todayCfg ?? base;
      final from = fmtTime(f.firstMeal % minutesPerDay);
      final to = fmtTime(f.lastMeal % minutesPerDay);
      final eatNow = now >= f.firstMeal && now < f.lastMeal;
      final head = isToday && broke == null
          ? (now < f.firstMeal
                ? 'صايم الحين · باقي ${fmtDurShort(f.firstMeal - now)} على الأكل. '
                : eatNow
                ? 'وقت الأكل الحين · لين $to. '
                : 'بدأ صيامك. ')
          : '';
      return '$headتاكل اليوم من $from لين $to${moved ? ' (عدّلته لليوم)' : ''}.';
    }

    void snack(String text, {Future<void> Function()? undo}) {
      final m = ScaffoldMessenger.maybeOf(context);
      m?.hideCurrentSnackBar();
      m?.showSnackBar(
        SnackBar(
          content: Text(nums(text)),
          action: undo == null
              ? null
              : SnackBarAction(label: 'تراجع', onPressed: undo),
        ),
      );
    }

    Future<void> shift(int delta) async {
      final from = (todayCfg ?? base).firstMeal;
      final s = (from + delta).clamp(0, minutesPerDay - 60);
      final prev = ov;
      await ctrl.setOverride(
        DayOverride(
          date: date,
          itemKey: fastingKey,
          start: s,
          reason: 'تعديل الصيام لليوم',
        ),
      );
      if (!context.mounted) return;
      Navigator.of(context).pop();
      snack(
        'اليوم تاكل من ${fmtTime(s)}، والوجبات انتقلت معه.',
        undo: () => prev == null
            ? ctrl.clearOverride(date, fastingKey)
            : ctrl.setOverride(prev),
      );
    }

    Future<void> logBroke() async {
      var m = isToday ? now : null;
      m ??= await pickTime(context, initial: 13 * 60, title: 'متى فطرت؟');
      if (m == null) return;
      await ctrl.setMeta(fastBrokeKey(date), '$m');
      if (!context.mounted) return;
      Navigator.of(context).pop();
      snack(
        'سجّلناها: فطرت ${fmtTime(m)}. ما عليه، بكرة يوم جديد.',
        undo: () => ctrl.deleteMeta(fastBrokeKey(date)),
      );
    }

    Future<void> edit() async {
      final nav = Navigator.of(context, rootNavigator: true);
      Navigator.of(context).pop();
      final cfg = await nav.push(
        MaterialPageRoute<RuleConfig>(
          fullscreenDialog: true,
          builder: (_) => FastListenPage(fasting: base, lockMode: true),
        ),
      );
      if (cfg is! FastingConfig) return;
      final ctx = nav.context;
      if (!ctx.mounted) return;
      await saveWithPreview(ctx, ref, rule, cfg, key: 'fasting');
    }

    Future<void> stop() async {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('توقف الصيام المتقطع؟'),
          content: const Text(
            'من اليوم ما نحط أوقات صيام، والوجبات ترجع لأوقاتها. '
            'اللي فات يبقى في سجلّك، وتقدر ترجّعه من «+».',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('لا'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('أوقفه'),
            ),
          ],
        ),
      );
      if (ok != true) return;
      await ctrl.removeRule('fasting', from: today);
      if (!context.mounted) return;
      Navigator.of(context).pop();
      snack('وقّفنا الصيام المتقطع من اليوم.');
    }

    Widget chip(String label, int delta) =>
        ActionChip(label: Text(label), onPressed: () => shift(delta));

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                IconSquare(
                  Icons.hourglass_bottom,
                  bg: c.amberSoft,
                  fg: c.amber,
                  size: 40,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        nums('الصيام المتقطع ${base.label}'),
                        style: T.cardTitle.copyWith(color: c.ink),
                      ),
                      Text(
                        nums(status()),
                        style: T.meta.copyWith(color: c.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (week.days > 0)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  nums(
                    'التزمت ${week.kept} من ${week.days} أيام صيام آخر أسبوع.',
                  ),
                  style: T.meta.copyWith(color: c.ink2),
                ),
              ),
            SettingsGroup(
              title: 'اليوم',
              children: [
                if (broke == null && !off)
                  SettingsRow(
                    icon: Icons.no_food_outlined,
                    title: 'فطرت قبل الوقت',
                    subtitle: 'نسجّل إن اليوم ما التزمت، بدون ما نغيّر وجباتك.',
                    onTap: logBroke,
                  )
                else if (broke != null)
                  SettingsRow(
                    icon: Icons.no_food_outlined,
                    title: nums('فطرت ${fmtTime(broke)}'),
                    subtitle: 'اليوم محسوب ما التزمت.',
                    trailing: TextButton(
                      onPressed: () => ctrl.deleteMeta(fastBrokeKey(date)),
                      child: const Text('امسحها'),
                    ),
                  ),
                if (!off)
                  SettingsRow(
                    icon: Icons.event_busy_outlined,
                    title: 'بدون صيام اليوم',
                    subtitle: 'مناسبة أو سفر أو تعب: اليوم ما ينحسب عليك.',
                    onTap: () async {
                      await ctrl.setOverride(
                        DayOverride(
                          date: date,
                          itemKey: fastingKey,
                          off: true,
                          reason: 'بدون صيام اليوم',
                        ),
                      );
                      if (!context.mounted) return;
                      Navigator.of(context).pop();
                      snack(
                        'اليوم بدون صيام، والوجبات رجعت لأوقاتها.',
                        undo: () => ctrl.clearOverride(date, fastingKey),
                      );
                    },
                  ),
                if (ov != null)
                  SettingsRow(
                    icon: Icons.restart_alt,
                    title: 'رجّعه مثل العادة',
                    subtitle: nums(
                      'تاكل من ${fmtTime(base.firstMeal)} لين ${fmtTime(base.lastMeal % minutesPerDay)}.',
                    ),
                    onTap: () async {
                      await ctrl.clearOverride(date, fastingKey);
                      if (context.mounted) Navigator.of(context).pop();
                    },
                  ),
              ],
            ),
            if (!off) ...[
              const FieldLabel('وقت الأكل اليوم'),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  chip('قدّمه ساعة', -60),
                  chip('قدّمه نص ساعة', -30),
                  chip('أجّله نص ساعة', 30),
                  chip('أجّله ساعة', 60),
                  chip('أجّله ساعتين', 120),
                ],
              ),
            ],
            SettingsGroup(
              title: 'الصيام',
              children: [
                SettingsRow(
                  icon: Icons.tune,
                  title: 'عدّل الصيام',
                  subtitle: 'النظام ووقت أول وجبة والأيام',
                  onTap: edit,
                ),
                SettingsRow(
                  icon: Icons.delete_outline,
                  title: 'أوقف الصيام المتقطع',
                  danger: true,
                  onTap: stop,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
