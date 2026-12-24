import '../logs/log_page.dart' show openLogPage;
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/fx.dart';
import '../../state/providers.dart';
import 'nap.dart';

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
  const SleepLog({
    this.start,
    this.end,
    this.feel,
    this.awake = 0,
    this.pausedAt,
  });
  final DateTime? start;
  final DateTime? end;
  final SleepFeel? feel;

  /// النوم المقسّم: دقائق الصحيان بين الفترات («برجع أنام»).
  final int awake;

  /// صحى بالليل وللحين ما رجع نام (ينتظر «برجع أنام» أو «أبدأ يومي»).
  final DateTime? pausedAt;

  bool get sleeping => start != null && end == null;
  bool get complete => start != null && end != null;
  bool get paused => sleeping && pausedAt != null;

  /// المدة الفعلية بالدقائق (بدون وقت الصحيان بين الفترات).
  int get minutes => complete
      ? (end!.difference(start!).inMinutes - awake).clamp(0, 16 * 60)
      : 0;

  SleepLog copyWith({
    DateTime? start,
    DateTime? end,
    SleepFeel? feel,
    int? awake,
    DateTime? pausedAt,
    bool clearPause = false,
  }) => SleepLog(
    start: start ?? this.start,
    end: end ?? this.end,
    feel: feel ?? this.feel,
    awake: awake ?? this.awake,
    pausedAt: clearPause ? null : (pausedAt ?? this.pausedAt),
  );

  Map<String, Object?> toJson() => {
    if (start != null) 's': start!.toIso8601String(),
    if (end != null) 'e': end!.toIso8601String(),
    if (feel != null) 'f': feel!.name,
    if (awake > 0) 'a': awake,
    if (pausedAt != null) 'p': pausedAt!.toIso8601String(),
  };

  static SleepLog fromJson(Map<String, dynamic> j) => SleepLog(
    start: DateTime.tryParse(j['s'] as String? ?? ''),
    end: DateTime.tryParse(j['e'] as String? ?? ''),
    feel: SleepFeel.values.asNameMap()[j['f']],
    awake: (j['a'] as num?)?.toInt() ?? 0,
    pausedAt: DateTime.tryParse(j['p'] as String? ?? ''),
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
  int nap = 0,
}) {
  // المدة على المجموع (الليل + القيلولة)، والانتظام على نوم الليل بس.
  final h = (log.minutes + nap) / 60;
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

String _lyingKey(Day night) => 'sleep.lying.${night.key}';

/// «ما جاني النوم للحين»: في السرير وما نام.
bool isLyingAwake(Map<String, String> meta, Day night) =>
    meta[_lyingKey(night)] == '1';

/// في السرير وما جاه النوم: نبدأ السجل (لو ما بدأ) ونعلّم إنه صاحي.
Future<void> lieAwake(WidgetRef ref, Day night) async {
  final meta = ref.read(appDataProvider).meta;
  if (sleepLogOf(meta, night)?.start == null) {
    await saveSleepLog(ref, night, SleepLog(start: DateTime.now()));
  }
  await ref.read(appDataProvider.notifier).setMeta(_lyingKey(night), '1');
}

/// «نمت الحين»: النوم الفعلي يبدأ من هالحين.
Future<void> fellAsleep(WidgetRef ref, Day night) async {
  final log = sleepLogOf(ref.read(appDataProvider).meta, night);
  Fx.tap();
  await saveSleepLog(
    ref,
    night,
    (log ?? const SleepLog()).copyWith(start: DateTime.now()),
  );
  await ref.read(appDataProvider.notifier).setMeta(_lyingKey(night), '');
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
  bool assumeStart = false,
}) async {
  final meta = ref.read(appDataProvider).meta;
  var log = sleepLogOf(meta, night) ?? const SleepLog();
  if (log.start == null && assumeStart) {
    // النوم التلقائي: نام في موعده.
    final base = DateTime(night.year, night.month, night.day);
    log = log.copyWith(start: base.add(Duration(minutes: plannedBed)));
  }
  if (log.start == null) {
    final m = await pickTime(
      context,
      initial: plannedBed % minutesPerDay,
      title: g('متى نمت تقريبًا؟', 'متى نمتي تقريبًا؟'),
    );
    if (m == null) return;
    // بعد منتصف الليل (قبل الظهر) = صباح اليوم التالي.
    final base = DateTime(night.year, night.month, night.day);
    final abs = m < 12 * 60 ? m + minutesPerDay : m;
    log = log.copyWith(start: base.add(Duration(minutes: abs)));
  }
  // صحى بالليل وما رجع نام: الصحيان من وقت ما قام.
  final now = log.pausedAt ?? DateTime.now();
  if (!now.isAfter(log.start!)) return;
  Fx.success();
  await saveSleepLog(ref, night, log.copyWith(end: now, clearPause: true));
}

/// «صحيت شوي»: صحى بالليل وناوي يرجع ينام (النوم المقسّم).
Future<void> pauseSleep(WidgetRef ref, Day night) async {
  final log = sleepLogOf(ref.read(appDataProvider).meta, night);
  if (log == null || !log.sleeping) return;
  Fx.tap();
  await saveSleepLog(ref, night, log.copyWith(pausedAt: DateTime.now()));
}

/// «برجع أنام»: وقت الصحيان ينطرح من النوم، وتبدأ الفترة الثانية.
Future<void> resumeSleep(WidgetRef ref, Day night) async {
  final log = sleepLogOf(ref.read(appDataProvider).meta, night);
  if (log == null || log.pausedAt == null) return;
  Fx.tap();
  final gap = DateTime.now().difference(log.pausedAt!).inMinutes;
  await saveSleepLog(
    ref,
    night,
    log.copyWith(awake: log.awake + gap.clamp(0, 12 * 60), clearPause: true),
  );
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
          g('كيف صحيت؟', 'كيف صحيتي؟'),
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
    final name = ref.watch(
      appDataProvider.select((d) => d.profile?.name ?? ''),
    );
    final plan = ref.watch(dayPlanProvider(today));
    final last = ref.watch(dayPlanProvider(night));
    final log = sleepLogOf(meta, night);
    final skipKey = 'sleep.skip.${night.key}';
    if (meta[skipKey] != null) return const SizedBox.shrink();
    // من الصحيان المخطط بساعة قبل، لين الظهر.
    if (now < plan.wake - 60 || now >= 14 * 60) return const SizedBox.shrink();
    if (log?.sleeping ?? false) return const SizedBox.shrink();
    final hello = name.isEmpty ? 'صباح الخير' : 'صباح الخير يا $name';

    // أول شي في يومك من الحين.
    final first =
        plan.items
            .where(
              (i) =>
                  !i.partner &&
                  i.end > now &&
                  i.status != ItemStatus.done &&
                  i.status != ItemStatus.auto,
            )
            .toList()
          ..sort((a, b) => a.start.compareTo(b.start));
    final next = first.isEmpty ? null : first.first;

    final lines = <Widget>[];
    if (log?.complete ?? false) {
      final nap = napMinutesOf(last, meta);
      final mins = log!.minutes + nap;
      final prev = <int>[
        for (var k = 1; k <= 7; k++)
          if (sleepLogOf(meta, night.add(-k)) case final l? when l.complete)
            l.minutes,
      ];
      String vs = '';
      if (prev.length >= 3) {
        final avg = prev.fold(0, (a, b) => a + b) ~/ prev.length;
        final d = mins - avg;
        vs = d.abs() < 15
            ? ' · مثل متوسطك'
            : d < 0
            ? ' · أقل من متوسطك بـ ${fmtDurShort(-d)}'
            : ' · أكثر من متوسطك بـ ${fmtDurShort(d)}';
      }
      final s = sleepScore(
        meta,
        night,
        log,
        plannedBed: last.bedtime,
        nap: nap,
      );
      lines.add(
        Row(
          children: [
            Expanded(
              child: Text(
                'صحيت ${fmtTime(_bedMinute(night, log.end!) % minutesPerDay)}'
                ' · نمت ${fmtDurShort(mins)}'
                '${nap > 0 ? ' (منها قيلولة ${fmtDurShort(nap)})' : ''}'
                '${log.awake > 0 ? ' · على فترتين' : ''}$vs',
                style: T.micro.copyWith(
                  color: c.muted,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              onPressed: () => editWake(context, ref, night),
              child: const Text('عدّل'),
            ),
          ],
        ),
      );
      if (log.feel == null) {
        lines.add(
          FeelPicker(
            night: night,
            ink: c.ink,
            muted: c.muted,
            bg: c.card,
            line: c.line,
            accent: c.accent,
          ),
        );
      } else {
        lines.add(
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: _ScorePill(score: s.score),
          ),
        );
      }
    } else {
      lines.add(
        Row(
          children: [
            Expanded(
              child: Text(
                g(
                  'سجّل صحيانك ونحسب نومك الفعلي.',
                  'سجّلي صحيانك ونحسب نومك الفعلي.',
                ),
                style: T.micro.copyWith(
                  color: c.muted,
                  fontWeight: FontWeight.w400,
                ),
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
              onPressed: () =>
                  endSleep(context, ref, night, plannedBed: last.bedtime),
              child: const Text('صحيت'),
            ),
          ],
        ),
      );
    }
    if (next != null) {
      lines.add(
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            next.start <= now
                ? 'أول يومك: ${next.title} · الحين'
                : 'أول يومك: ${next.title} · ${fmtTime(next.start)}',
            style: T.micro.copyWith(color: c.ink),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: MCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(hello, style: T.cardTitle)),
                Icon(Icons.wb_sunny_rounded, size: 26, color: c.amber),
              ],
            ),
            const SizedBox(height: 2),
            ...lines,
          ],
        ),
      ),
    );
  }
}

/// «عدّل» وقت الصحيان (النوم التلقائي يفترض موعدك).
Future<void> editWake(BuildContext context, WidgetRef ref, Day night) async {
  final log = sleepLogOf(ref.read(appDataProvider).meta, night);
  if (log == null || !log.complete) return;
  final m = await pickTime(
    context,
    initial: _bedMinute(night, log.end!) % minutesPerDay,
    title: g('متى صحيت؟', 'متى صحيتي؟'),
  );
  if (m == null) return;
  final base = DateTime(night.year, night.month, night.day);
  final end = base.add(Duration(minutes: minutesPerDay + m));
  if (!end.isAfter(log.start!)) return;
  await saveSleepLog(ref, night, log.copyWith(end: end));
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
      onTap: () =>
          openLogPage(context, id: 'sleep', title: 'النوم', icon: 'moon'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.bedtime_outlined, size: 18, color: c.accent),
              const SizedBox(width: 8),
              const Expanded(child: Text('نومك هالأسبوع', style: T.cardTitle)),
              _ScorePill(score: avgScore),
              const SizedBox(width: 4),
              EnterChevron(size: 18, color: c.muted),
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
