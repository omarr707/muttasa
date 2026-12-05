import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../state/providers.dart';
import 'sleep_log.dart' show startSleep;

// ---------------------------------------------------------------------------
// «بنام الحين»: نوم مؤقت من زر +. الصفحة تحط شريط «نوم مؤقت» فوق مع
// «صحيت»، والتنبيهات تسكت إلا الصلاة، والمنبه (20د/45د/ساعة…) يرن بتنبيه.
// قرب وقت النوم أو بعد نص الليل يصير نومة الليل نفسها (شاشة النوم).
// ---------------------------------------------------------------------------

const sleepNowKey = 'sleepnow';

class SleepNow {
  const SleepNow(this.start, this.alarm);
  final DateTime start;
  final DateTime? alarm;

  String encode() => jsonEncode({
    's': start.toIso8601String(),
    if (alarm != null) 'a': alarm!.toIso8601String(),
  });

  static SleepNow? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final s = DateTime.tryParse(j['s'] as String? ?? '');
      if (s == null) return null;
      return SleepNow(s, DateTime.tryParse(j['a'] as String? ?? ''));
    } catch (_) {
      return null;
    }
  }

  /// نهاية السكوت: المنبه، أو 3 ساعات لو بدون منبه.
  DateTime get quietUntil => alarm ?? start.add(const Duration(hours: 3));
}

SleepNow? sleepNowOf(Map<String, String> meta) =>
    SleepNow.decode(meta[sleepNowKey]);

String _napsKey(Day d) => 'naps.${d.key}';

/// القيلولات اللي سجّلتها بـ«بنام الحين» في يوم: مجموع الدقائق.
int adhocNapMinutes(Map<String, String> meta, Day d) {
  final raw = meta[_napsKey(d)];
  if (raw == null || raw.isEmpty) return 0;
  try {
    final list = jsonDecode(raw) as List<dynamic>;
    return list.fold<int>(0, (t, e) => t + ((e as Map)['m'] as num).toInt());
  } catch (_) {
    return 0;
  }
}

/// قرب وقت نومك (ساعة ونص قبله) أو قبل صحيانك: نومة الليل.
bool isNightTime(DayPlan plan, int now) {
  final bed = plan.bedtime % minutesPerDay;
  final afterBed = bed >= 12 * 60 ? now >= bed - 90 : now >= bed + 22 * 60;
  return afterBed || now < plan.wake;
}

Future<void> showSleepNowSheet(BuildContext context, WidgetRef ref) async {
  final today = ref.read(todayProvider);
  final now = ref.read(nowMinuteProvider);
  final plan = ref.read(dayPlanProvider(today));
  if (isNightTime(plan, now)) {
    // نومة الليل: نفس شاشة النوم و«صحيت».
    final night = now < plan.wake ? today.prev : today;
    await startSleep(ref, night);
    if (context.mounted) await context.push('/night');
    return;
  }
  await showModalBottomSheet<void>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _SleepNowSheet(plan: plan, now: now),
  );
}

class _SleepNowSheet extends ConsumerStatefulWidget {
  const _SleepNowSheet({required this.plan, required this.now});
  final DayPlan plan;
  final int now;
  @override
  ConsumerState<_SleepNowSheet> createState() => _SleepNowSheetState();
}

class _SleepNowSheetState extends ConsumerState<_SleepNowSheet> {
  int? _alarm = 20;
  bool _beforePrayer = true;

  static const _choices = <int?>[20, 45, 60, 90, null];

  String _label(int? m) => switch (m) {
    null => 'بدون منبه',
    60 => 'ساعة',
    90 => 'ساعة ونص',
    _ => '${nums(m)} د',
  };

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final now = widget.now;
    final end = now + (_alarm ?? 180);
    final prayer = widget.plan.items
        .where((i) => i.kind == ItemKind.prayer)
        .where((i) => i.start > now && i.start < end)
        .firstOrNull;
    var wakeAt = _alarm == null ? null : now + _alarm!;
    if (prayer != null && _beforePrayer) {
      final before = prayer.start - 10;
      wakeAt = wakeAt == null || before < wakeAt ? before : wakeAt;
    }
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.bedtime_outlined, color: c.accent),
                const SizedBox(width: 8),
                Text('بنام الحين', style: T.cardTitle.copyWith(color: c.ink)),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'نوم مؤقت، والتنبيهات تسكت إلا الصلاة. «صحيت» تسجله في نومك.',
              style: T.meta.copyWith(color: c.muted),
            ),
            const SizedBox(height: 14),
            Text('صحّني بعد', style: T.label.copyWith(color: c.ink2)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in _choices)
                  ChoiceChip(
                    label: Text(_label(m)),
                    selected: _alarm == m,
                    onSelected: (_) => setState(() => _alarm = m),
                  ),
              ],
            ),
            if (prayer != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: c.amberSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(Icons.mosque_outlined, color: c.amber, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${prayer.title} ${fmtTime(prayer.start)} داخل نومك. نصحّيك قبلها بـ10 د؟',
                        style: T.meta.copyWith(color: c.ink),
                      ),
                    ),
                    Switch(
                      value: _beforePrayer,
                      onChanged: (v) => setState(() => _beforePrayer = v),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () async {
                final t = ref.read(clockProvider);
                final alarm = wakeAt == null
                    ? null
                    : t.add(Duration(minutes: wakeAt - now));
                await ref
                    .read(appDataProvider.notifier)
                    .setMeta(sleepNowKey, SleepNow(t, alarm).encode());
                if (context.mounted) Navigator.pop(context);
              },
              icon: const Icon(Icons.bedtime),
              label: Text(
                wakeAt == null
                    ? 'نمت'
                    : 'نمت · المنبه ${fmtTime(wakeAt % minutesPerDay)}',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// «صحيت»: نسجّل المدة في قيلولات اليوم ونطفي الوضع.
Future<int> endSleepNow(WidgetRef ref) async {
  final data = ref.read(appDataProvider);
  final s = sleepNowOf(data.meta);
  final ctrl = ref.read(appDataProvider.notifier);
  if (s == null) return 0;
  final t = ref.read(clockProvider);
  final minutes = t.difference(s.start).inMinutes.clamp(0, 12 * 60);
  final day = Day.fromDateTime(s.start);
  final key = _napsKey(day);
  List<dynamic> list;
  try {
    list = jsonDecode(data.meta[key] ?? '[]') as List<dynamic>;
  } catch (_) {
    list = [];
  }
  if (minutes >= 3) {
    list.add({'s': s.start.toIso8601String(), 'm': minutes});
    await ctrl.setMeta(key, jsonEncode(list));
  }
  await ctrl.setMeta(sleepNowKey, '');
  return minutes;
}

/// شريط «نوم مؤقت» فوق يومي وقت ما أنت نايم.
class SleepNowStrip extends ConsumerWidget {
  const SleepNowStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final s = ref.watch(appDataProvider.select((d) => sleepNowOf(d.meta)));
    final t = ref.watch(clockProvider);
    if (s == null) return const SizedBox.shrink();
    final mins = t.difference(s.start).inMinutes;
    // نسيت «صحيت» من زمان: نتجاهله.
    if (mins > 12 * 60) return const SizedBox.shrink();
    int m(DateTime d) => d.hour * 60 + d.minute;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: c.accentSoft,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.accent, width: 1.5),
        ),
        child: Row(
          children: [
            Icon(Icons.bedtime, color: c.accent),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'نوم مؤقت · ${fmtDurShort(mins < 1 ? 1 : mins)}',
                    style: T.cardTitle.copyWith(color: c.ink),
                  ),
                  Text(
                    s.alarm == null
                        ? 'من ${fmtTime(m(s.start))} · بدون منبه'
                        : 'من ${fmtTime(m(s.start))} · المنبه ${fmtTime(m(s.alarm!))}',
                    style: T.meta.copyWith(color: c.muted),
                  ),
                ],
              ),
            ),
            FilledButton(
              onPressed: () async {
                final got = await endSleepNow(ref);
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      got >= 3
                          ? 'نمت ${fmtDurShort(got)} · انحسبت في «نومك»'
                          : 'تمام، رجعنا ليومك',
                    ),
                  ),
                );
              },
              child: const Text('صحيت'),
            ),
          ],
        ),
      ),
    );
  }
}
