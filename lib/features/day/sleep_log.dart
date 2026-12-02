import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/fx.dart';
import '../../state/providers.dart';

// ---------------------------------------------------------------------------
// النوم الفعلي: «نمت» و«صحيت» بضغطة، بدون مراقبة للجوال ولا حساسات.
// ليلة اليوم D تبدأ مساء D وتخلص صباح D+1، وتنحفظ في meta تحت sleep.n.<D>.
// ---------------------------------------------------------------------------

/// شعورك لما صحيت.
enum SleepFeel {
  tired('تعبان', Icons.sentiment_dissatisfied_outlined),
  ok('عادي', Icons.sentiment_neutral_outlined),
  rested('مرتاح', Icons.sentiment_satisfied_outlined);

  const SleepFeel(this.label, this.icon);
  final String label;
  final IconData icon;
}

class SleepLog {
  const SleepLog({this.start, this.end, this.feel});
  final DateTime? start;
  final DateTime? end;
  final SleepFeel? feel;

  bool get sleeping => start != null && end == null;
  bool get complete => start != null && end != null;

  /// المدة الفعلية بالدقائق.
  int get minutes =>
      complete ? end!.difference(start!).inMinutes.clamp(0, 16 * 60) : 0;

  SleepLog copyWith({DateTime? start, DateTime? end, SleepFeel? feel}) =>
      SleepLog(
        start: start ?? this.start,
        end: end ?? this.end,
        feel: feel ?? this.feel,
      );

  Map<String, Object?> toJson() => {
    if (start != null) 's': start!.toIso8601String(),
    if (end != null) 'e': end!.toIso8601String(),
    if (feel != null) 'f': feel!.name,
  };

  static SleepLog fromJson(Map<String, dynamic> j) => SleepLog(
    start: DateTime.tryParse(j['s'] as String? ?? ''),
    end: DateTime.tryParse(j['e'] as String? ?? ''),
    feel: SleepFeel.values.asNameMap()[j['f']],
  );
}

String _key(Day night) => 'sleep.n.${night.key}';

SleepLog? sleepLogOf(Map<String, String> meta, Day night) {
  final raw = meta[_key(night)];
  if (raw == null) return null;
  try {
    return SleepLog.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  } catch (_) {
    return null;
  }
}

Future<void> saveSleepLog(WidgetRef ref, Day night, SleepLog log) => ref
    .read(appDataProvider.notifier)
    .setMeta(_key(night), jsonEncode(log.toJson()));

/// وقت النوم بدقائق من منتصف ليل يوم الليلة (بعد منتصف الليل > 1440).
int _bedMinute(Day night, DateTime t) {
  final base = DateTime(night.year, night.month, night.day);
  return t.difference(base).inMinutes;
}

/// مؤشر جودة النوم من 100: المدة (50) + الانتظام (30) + شعورك (20).
/// الانتظام: قرب وقت نومك من متوسط ليالي الأسبوع اللي قبلها، أو من وقتك
/// المخطط إذا ما فيه سجل كافي.
({int score, int duration, int regular, int feel}) sleepScore(
  Map<String, String> meta,
  Day night,
  SleepLog log, {
  required int plannedBed,
}) {
  final h = log.minutes / 60;
  final dur = h >= 7 && h <= 9
      ? 50
      : h < 7
      ? (50 - (7 - h) * 15).round().clamp(0, 50)
      : (50 - (h - 9) * 10).round().clamp(0, 50);
  final prev = <int>[
    for (var k = 1; k <= 7; k++)
      if (sleepLogOf(meta, night.add(-k)) case final l?)
        if (l.start != null) _bedMinute(night.add(-k), l.start!),
  ];
  final ref = prev.length >= 3
      ? prev.reduce((a, b) => a + b) ~/ prev.length
      : plannedBed;
  final diff = (_bedMinute(night, log.start!) - ref).abs();
  final reg = diff <= 20 ? 30 : (30 - (diff - 20) / 4).round().clamp(0, 30);
  final feel = switch (log.feel) {
    SleepFeel.rested => 20,
    SleepFeel.ok => 13,
    SleepFeel.tired => 5,
    null => 13,
  };
  return (score: dur + reg + feel, duration: dur, regular: reg, feel: feel);
}

String scoreLabel(int s) => s >= 80
    ? 'ممتاز'
    : s >= 65
    ? 'جيد'
    : s >= 45
    ? 'متوسط'
    : 'يحتاج اهتمام';

Color scoreColor(int s) => s >= 80
    ? const Color(0xFF7FD39A)
    : s >= 65
    ? const Color(0xFFA9C2EE)
    : s >= 45
    ? const Color(0xFFF0C27A)
    : const Color(0xFFEF9A8A);

/// «نمت»: يبدأ النوم الحين.
Future<void> startSleep(WidgetRef ref, Day night) async {
  Fx.tap();
  await saveSleepLog(ref, night, SleepLog(start: DateTime.now()));
}

/// تراجع عن «نمت» (ضغطها بالغلط).
Future<void> undoSleep(WidgetRef ref, Day night) =>
    ref.read(appDataProvider.notifier).setMeta(_key(night), '');

/// «صحيت»: يخلص النوم الحين. لو ما ضغط «نمت» نسأله متى نام تقريبًا.
Future<void> endSleep(
  BuildContext context,
  WidgetRef ref,
  Day night, {
  required int plannedBed,
}) async {
  final meta = ref.read(appDataProvider).meta;
  var log = sleepLogOf(meta, night) ?? const SleepLog();
  if (log.start == null) {
    final m = await pickTime(
      context,
      initial: plannedBed % minutesPerDay,
      title: 'متى نمت تقريبًا؟',
    );
    if (m == null) return;
    // بعد منتصف الليل (قبل الظهر) = صباح اليوم التالي.
    final base = DateTime(night.year, night.month, night.day);
    final abs = m < 12 * 60 ? m + minutesPerDay : m;
    log = log.copyWith(start: base.add(Duration(minutes: abs)));
  }
  final now = DateTime.now();
  if (!now.isAfter(log.start!)) return;
  Fx.success();
  await saveSleepLog(ref, night, log.copyWith(end: now));
}

/// صف «كيف صحيت؟»: ثلاث ضغطات.
class FeelPicker extends ConsumerWidget {
  const FeelPicker({
    super.key,
    required this.night,
    required this.ink,
    required this.muted,
    required this.bg,
    required this.line,
    required this.accent,
  });
  final Day night;
  final Color ink, muted, bg, line, accent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final log = ref.watch(
      appDataProvider.select((d) => sleepLogOf(d.meta, night)),
    );
    if (log == null || !log.complete) return const SizedBox.shrink();
    return Row(
      children: [
        Text(
          'كيف صحيت؟',
          style: T.micro.copyWith(color: muted, fontWeight: FontWeight.w400),
        ),
        const SizedBox(width: 8),
        for (final f in SleepFeel.values.reversed) ...[
          Expanded(
            child: Material(
              color: log.feel == f ? accent.withValues(alpha: .22) : bg,
              shape: StadiumBorder(
                side: BorderSide(color: log.feel == f ? accent : line),
              ),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () {
                  Fx.tap();
                  saveSleepLog(ref, night, log.copyWith(feel: f));
                },
                child: SizedBox(
                  height: 30,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(f.icon, size: 15, color: accent),
                      const SizedBox(width: 3),
                      Text(f.label, style: T.micro.copyWith(color: ink)),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (f != SleepFeel.values.first) const SizedBox(width: 5),
        ],
      ],
    );
  }
}

/// بطاقة الصباح أعلى يومي: «صحيت؟» إذا ما سجلت الصحيان، وبعدها نتيجة الليلة
/// و«كيف صحيت؟». تختفي الظهر أو إذا قال «مو اليوم».
class WakeCard extends ConsumerWidget {
  const WakeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final now = ref.watch(nowMinuteProvider);
    final night = today.prev;
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final plan = ref.watch(dayPlanProvider(today));
    final last = ref.watch(dayPlanProvider(night));
    final log = sleepLogOf(meta, night);
    final skipKey = 'sleep.skip.${night.key}';
    if (meta[skipKey] != null) return const SizedBox.shrink();
    // من الصحيان المخطط بساعة قبل، لين الظهر (أو 4 ساعات بعد الصحيان).
    final from = plan.wake - 60;
    final to = (plan.wake + 240).clamp(12 * 60, 16 * 60);
    if (now < from || now > to) return const SizedBox.shrink();
    if (log?.complete ?? false) {
      if (log!.feel != null) return const SizedBox.shrink();
      final s = sleepScore(meta, night, log, plannedBed: last.bedtime);
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: MCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.wb_twilight, size: 18, color: c.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'نمت ${fmtDurShort(log.minutes)}',
                      style: T.cardTitle,
                    ),
                  ),
                  _ScorePill(score: s.score),
                ],
              ),
              const SizedBox(height: 8),
              FeelPicker(
                night: night,
                ink: c.ink,
                muted: c.muted,
                bg: c.card,
                line: c.line,
                accent: c.accent,
              ),
            ],
          ),
        ),
      );
    }
    final sleeping = log?.sleeping ?? false;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: MCard(
        child: Row(
          children: [
            Icon(Icons.wb_sunny_outlined, size: 20, color: c.accent),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('صباح الخير', style: T.cardTitle),
                  Text(
                    sleeping
                        ? 'نمت ${fmtTime(_bedMinute(night, log!.start!) % minutesPerDay)}. صحيت؟'
                        : 'سجّل صحيانك ونحسب نومك الفعلي.',
                    style: T.micro.copyWith(
                      color: c.muted,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () =>
                  ref.read(appDataProvider.notifier).setMeta(skipKey, '1'),
              child: const Text('مو اليوم'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
              onPressed: () async {
                await endSleep(context, ref, night, plannedBed: last.bedtime);
                if (context.mounted) unawaited(context.push('/night'));
              },
              child: const Text('صحيت'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScorePill extends StatelessWidget {
  const _ScorePill({required this.score});
  final int score;
  @override
  Widget build(BuildContext context) {
    final col = scoreColor(score);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
      decoration: BoxDecoration(
        color: col.withValues(alpha: .18),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: col),
      ),
      child: Text(
        'جودة ${nums(score)} · ${scoreLabel(score)}',
        style: T.micro.copyWith(color: context.c.ink),
      ),
    );
  }
}

/// نومك هالأسبوع في الإحصائيات: المتوسط، الانتظام، وأفضل ليلة.
class SleepWeekCard extends ConsumerWidget {
  const SleepWeekCard({super.key, required this.date});
  final Day date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final engine = ref.watch(engineProvider);
    final start = date.weekStart;
    final nights = <(Day, SleepLog, int)>[];
    for (var k = 0; k < 7; k++) {
      final d = start.add(k);
      final l = sleepLogOf(meta, d);
      if (l == null || !l.complete) continue;
      final s = sleepScore(meta, d, l, plannedBed: engine.day(d).bedtime);
      nights.add((d, l, s.score));
    }
    if (nights.isEmpty) return const SizedBox.shrink();
    final avg = nights.fold(0, (a, n) => a + n.$2.minutes) ~/ nights.length;
    final avgScore = nights.fold(0, (a, n) => a + n.$3) ~/ nights.length;
    final best = nights.reduce((a, b) => b.$3 > a.$3 ? b : a);
    final bedTimes = [for (final n in nights) _bedMinute(n.$1, n.$2.start!)];
    final spread = bedTimes.length < 2
        ? 0
        : bedTimes.reduce((a, b) => a > b ? a : b) -
              bedTimes.reduce((a, b) => a < b ? a : b);
    Widget stat(String v, String l) => Expanded(
      child: Column(
        children: [
          Text(v, style: T.cardTitle.copyWith(fontFamily: fontDisplay)),
          Text(
            l,
            style: T.micro.copyWith(
              color: c.muted,
              fontWeight: FontWeight.w400,
            ),
          ),
        ],
      ),
    );
    return MCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.bedtime_outlined, size: 18, color: c.accent),
              const SizedBox(width: 8),
              const Expanded(child: Text('نومك هالأسبوع', style: T.cardTitle)),
              _ScorePill(score: avgScore),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              stat(fmtDurShort(avg), 'المتوسط'),
              stat(
                spread <= 30 ? 'منتظم' : 'يتغيّر ${fmtDurShort(spread)}',
                'وقت النوم',
              ),
              stat(arabicWeekdays[best.$1.weekday] ?? '', 'أفضل ليلة'),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'من ${nums(nights.length)} ليالي سجّلتها بـ «نمت» و«صحيت».',
            style: T.micro.copyWith(
              color: c.muted,
              fontWeight: FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}
