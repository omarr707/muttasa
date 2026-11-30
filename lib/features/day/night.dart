import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../goals/quit_screens.dart' show unlockPrivate;
import 'day_screen.dart' show showReviewSheet, endedFilter;
import 'parent_frame.dart' show Pulse;

// ---------------------------------------------------------------------------
// التدوين
// ---------------------------------------------------------------------------

/// أسئلة التدوين: سؤال واحد كل يوم، ويتبدّل بـ «سؤال ثاني».
const journalQuestions = [
  'وش أبرز شي صار لك اليوم؟',
  'مين الشخص اللي فرّحك اليوم؟',
  'وش الشي اللي تعلمته اليوم؟',
  'شي صغير تشكر الله عليه اليوم؟',
  'وش الشي اللي تبغى تسويه أحسن بكرة؟',
];

Day? _tryDay(String s) {
  try {
    return s.isEmpty ? null : Day.parse(s);
  } catch (_) {
    return null;
  }
}

int _dayIndex(Day d) =>
    DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ 86400000;

String journalQuestionFor(Day d, {int shift = 0}) =>
    journalQuestions[(_dayIndex(d) + shift) % journalQuestions.length];

/// سطر من «دفتري». يبقى في الجوال (القاعدة مشفّرة) وما يطلع في التقارير.
class JournalEntry {
  const JournalEntry(this.date, this.question, this.answer, {this.mood});
  final Day date;
  final String question;
  final String answer;
  final String? mood;

  Map<String, Object?> toJson() => {'q': question, 'a': answer, 'm': mood};
}

String _jKey(Day d) => 'journal.d.${d.key}';

JournalEntry? journalOf(Map<String, String> meta, Day d) {
  final raw = meta[_jKey(d)];
  if (raw == null || raw.isEmpty) return null;
  try {
    final j = (jsonDecode(raw) as Map).cast<String, Object?>();
    return JournalEntry(
      d,
      j['q'] as String? ?? '',
      j['a'] as String? ?? '',
      mood: j['m'] as String?,
    );
  } catch (_) {
    return null;
  }
}

List<JournalEntry> allJournal(Map<String, String> meta) {
  final out = <JournalEntry>[];
  for (final k in meta.keys) {
    if (!k.startsWith('journal.d.')) continue;
    final d = _tryDay(k.substring('journal.d.'.length));
    if (d == null) continue;
    final e = journalOf(meta, d);
    if (e != null && e.answer.trim().isNotEmpty) out.add(e);
  }
  out.sort((a, b) => b.date.compareTo(a.date));
  return out;
}

/// «أبرز أسبوعك»: يوم يختاره المستخدم من الأسبوع.
String bestOfWeekKey(Day weekStart) => 'journal.best.${weekStart.key}';

Future<void> showJournalSheet(
  BuildContext context,
  WidgetRef ref,
  Day date,
) => showModalBottomSheet<void>(
  useRootNavigator: true,
  context: context,
  isScrollControlled: true,
  builder: (ctx) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
    child: _JournalSheet(date: date),
  ),
);

class _JournalSheet extends ConsumerStatefulWidget {
  const _JournalSheet({required this.date});
  final Day date;
  @override
  ConsumerState<_JournalSheet> createState() => _JournalSheetState();
}

class _JournalSheetState extends ConsumerState<_JournalSheet> {
  late final JournalEntry? _old = journalOf(
    ref.read(appDataProvider).meta,
    widget.date,
  );
  late String _q = _old?.question ?? journalQuestionFor(widget.date);
  late final _text = TextEditingController(text: _old?.answer ?? '');
  late String? _mood = _old?.mood;
  var _shift = 0;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final a = _text.text.trim();
    if (a.isEmpty) return;
    final ctrl = ref.read(appDataProvider.notifier);
    await ctrl.setMeta(
      _jKey(widget.date),
      jsonEncode(JournalEntry(widget.date, _q, a, mood: _mood).toJson()),
    );
    await ctrl.toggleLine(widget.date, 'journal', true);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.edit_note, color: c.amber),
                const SizedBox(width: 6),
                const Expanded(child: Text('تدوين', style: T.cardTitle)),
                TextButton(
                  onPressed: () => Navigator.of(context, rootNavigator: true)
                    ..pop()
                    ..push(
                      MaterialPageRoute<void>(
                        builder: (_) => const JournalPage(),
                      ),
                    ),
                  child: const Text('دفتري'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _q,
              style: T.screenTitle.copyWith(fontSize: 17, height: 1.6),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _text,
              autofocus: _old == null,
              minLines: 3,
              maxLines: 6,
              textInputAction: TextInputAction.newline,
              decoration: InputDecoration(
                hintText: 'سطر واحد يكفي…',
                filled: true,
                fillColor: c.page,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(R.md),
                  borderSide: BorderSide(color: c.line),
                ),
              ),
            ),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () => setState(() {
                    _shift++;
                    _q = journalQuestionFor(widget.date, shift: _shift);
                  }),
                  icon: const Icon(Icons.autorenew, size: 16),
                  label: const Text('سؤال ثاني'),
                ),
                const Spacer(),
                Text(
                  'يبقى في جوالك بس',
                  style: T.micro.copyWith(
                    color: c.muted,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'كيف كان يومك؟ (اختياري)',
              style: T.micro.copyWith(color: c.muted),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                for (final m in const ['حلو', 'عادي', 'متعب']) ...[
                  Expanded(
                    child: SmallButton(
                      label: m,
                      selected: _mood == m,
                      onTap: () =>
                          setState(() => _mood = _mood == m ? null : m),
                    ),
                  ),
                  if (m != 'متعب') const SizedBox(width: 6),
                ],
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: _save,
                    child: const Text('احفظ'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('مو الليلة'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// «دفتري»: ذكرياتك بالأسبوع والشهر. تقدر تقفلها بالبصمة.
class JournalPage extends ConsumerStatefulWidget {
  const JournalPage({super.key});
  @override
  ConsumerState<JournalPage> createState() => _JournalPageState();
}

class _JournalPageState extends ConsumerState<JournalPage> {
  var _range = 0; // 0 الأسبوع، 1 الشهر، 2 الكل
  bool? _open;

  @override
  void initState() {
    super.initState();
    final locked = ref.read(appDataProvider).meta['journal.lock'] == '1';
    if (!locked) {
      _open = true;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final ok = await unlockPrivate(context);
        if (!mounted) return;
        if (!ok) return Navigator.pop(context);
        setState(() => _open = true);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final today = ref.watch(todayProvider);
    final locked = meta['journal.lock'] == '1';
    final all = allJournal(meta);
    final from = switch (_range) {
      0 => today.weekStart,
      1 => Day(today.year, today.month, 1),
      _ => null,
    };
    final list = from == null
        ? all
        : all.where((e) => !e.date.isBefore(from)).toList();
    final best = journalOf(
      meta,
      _tryDay(meta[bestOfWeekKey(today.weekStart)] ?? '') ?? today.prev,
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('دفتري'),
        actions: [
          IconButton(
            tooltip: locked ? 'إلغاء القفل' : 'قفل بالبصمة',
            icon: Icon(locked ? Icons.lock : Icons.lock_open_outlined),
            onPressed: () => ref
                .read(appDataProvider.notifier)
                .setMeta('journal.lock', locked ? '0' : '1'),
          ),
        ],
      ),
      body: _open != true
          ? const SizedBox.shrink()
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Segmented<int>(
                  values: const [0, 1, 2],
                  labels: const ['الأسبوع', 'الشهر', 'الكل'],
                  selected: _range,
                  small: true,
                  onChanged: (v) => setState(() => _range = v),
                ),
                const SizedBox(height: 12),
                if (meta[bestOfWeekKey(today.weekStart)] != null &&
                    best != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: c.amberSoft,
                      borderRadius: BorderRadius.circular(R.md),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.star, color: c.amber, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'أبرز أسبوعك',
                                style: T.micro.copyWith(color: c.amber),
                              ),
                              Text(best.answer, style: T.body),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                if (list.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'ما كتبت شي هنا بعد. التدوين يجيك قبل النوم بسؤال واحد.',
                      textAlign: TextAlign.center,
                      style: T.body.copyWith(color: c.muted),
                    ),
                  ),
                for (final e in list)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: c.card,
                      borderRadius: BorderRadius.circular(R.md),
                      border: Border.all(color: c.line),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                fmtDayLong(e.date),
                                style: T.micro.copyWith(color: c.ink2),
                              ),
                            ),
                            if (e.mood != null)
                              Text(
                                e.mood!,
                                style: T.micro.copyWith(color: c.muted),
                              ),
                            // نجمة «أبرز أسبوعك» من أيام الأسبوع نفسه.
                            InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () => ref
                                  .read(appDataProvider.notifier)
                                  .setMeta(
                                    bestOfWeekKey(e.date.weekStart),
                                    e.date.key,
                                  ),
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: Icon(
                                  meta[bestOfWeekKey(e.date.weekStart)] ==
                                          e.date.key
                                      ? Icons.star
                                      : Icons.star_border,
                                  size: 18,
                                  color: c.amber,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          e.question,
                          style: T.micro.copyWith(
                            color: c.amber,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(e.answer, style: T.body),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                Text(
                  'اللي تكتبه ما يطلع من جوالك، وما يدخل في التقرير اللي تشاركه.',
                  textAlign: TextAlign.center,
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

// ---------------------------------------------------------------------------
// إطار النوم
// ---------------------------------------------------------------------------

/// ألوان الإطار ثابتة (داكن هادي في الوضعين).
class _Night {
  static const bg = Color(0xFF1B2335);
  static const card = Color(0xFF242E44);
  static const ink = Color(0xFFEEF1F7);
  static const muted = Color(0xFFA3AEC6);
  static const line = Color(0xFF34405A);
  static const accent = Color(0xFFA9C2EE);
  static const warn = Color(0xFFF0C27A);
  static const good = Color(0xFF7FD39A);
}

/// آخر سطر في يومي: إطار داكن فيه رسمة شخص نايم، وساعات النوم، ومؤشر يمشي
/// داخله وقت النوم، وقبل النوم زرّين: «راجع يومك» و«تدوين».
class SleepFrame extends ConsumerWidget {
  const SleepFrame({super.key, required this.plan});
  final DayPlan plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final now = ref.watch(nowMinuteProvider);
    final date = plan.date;
    final bed = plan.bedtime;
    if (bed >= minutesPerDay || date.isAfter(today)) {
      return const SizedBox.shrink();
    }
    final nextWake = ref.watch(dayPlanProvider(date.next)).wake;
    final wakeAbs = minutesPerDay + nextWake;
    final len = (wakeAbs - bed).clamp(1, 24 * 60);
    // الوقت الحالي نسبةً لليلة هذا اليوم.
    final nowAbs = date == today ? now : (date.next == today ? 1440 + now : -1);
    final inSleep = nowAbs >= bed && nowAbs < wakeAbs;
    final near = nowAbs >= 0 && nowAbs < bed && bed - nowAbs <= 10;
    final after = nowAbs >= wakeAbs || date.isBefore(today.prev);
    final p = inSleep ? (nowAbs - bed) / len : (after ? 1.0 : 0.0);
    final ended = endedFilter(ref, date);
    final pending = plan.items
        .where((i) => i.counted && i.status == ItemStatus.pending && ended(i))
        .length;
    final journal = plan.lines.where((l) => l.key == 'journal').firstOrNull;
    final journalDone = journal?.done ?? false;
    final motion =
        ref.watch(appDataProvider.select((d) => d.settings.motion)) &&
        !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);

    Widget btn(IconData icon, String label, bool done, VoidCallback onTap) =>
        Expanded(
          child: Material(
            color: _Night.card,
            shape: const StadiumBorder(
              side: BorderSide(color: _Night.line),
            ),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: onTap,
              child: SizedBox(
                height: 34,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      done ? Icons.check_circle : icon,
                      size: 16,
                      color: done ? _Night.good : _Night.accent,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: T.micro.copyWith(color: _Night.ink),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

    final dot = Container(
      width: 12,
      height: 12,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: _Night.accent,
      ),
    );

    return Semantics(
      label: 'وقت النوم ${fmtTime(bed)}، الصحيان ${fmtTime(nextWake)}',
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: _Night.bg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: inSleep || near ? _Night.accent : _Night.line,
            width: inSleep || near ? 2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.bedtime_outlined,
                  size: 18,
                  color: _Night.accent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'وقت النوم',
                    style: T.cardTitle.copyWith(
                      color: _Night.ink,
                      fontSize: 14,
                    ),
                  ),
                ),
                if (inSleep || near)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: _Night.accent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      inSleep
                          ? 'الحين · باقي ${fmtDurShort(wakeAbs - nowAbs)}'
                          : 'بعد ${fmtDurShort(bed - nowAbs)}',
                      style: T.micro.copyWith(color: const Color(0xFF0E1A33)),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            AspectRatio(
              aspectRatio: 260 / 104,
              child: _Sleeper(animate: motion),
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  fmtDurShort(len),
                  style: const TextStyle(
                    fontFamily: fontDisplay,
                    fontSize: 24,
                    fontWeight: FontWeight.w500,
                    color: _Night.ink,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  inSleep ? 'نومك الليلة' : (after ? 'نمت' : 'نوم الليلة'),
                  style: T.micro.copyWith(
                    color: _Night.muted,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, cons) {
                final w = cons.maxWidth;
                return SizedBox(
                  height: 14,
                  child: Stack(
                    alignment: AlignmentDirectional.centerStart,
                    children: [
                      Container(
                        height: 6,
                        decoration: BoxDecoration(
                          color: _Night.line,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      Container(
                        width: w * p,
                        height: 6,
                        decoration: BoxDecoration(
                          color: _Night.accent.withValues(alpha: .55),
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      PositionedDirectional(
                        start: (w - 12) * p,
                        child: inSleep && motion ? Pulse(child: dot) : dot,
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Text(
                  'تنام ',
                  style: T.micro.copyWith(
                    color: _Night.muted,
                    fontWeight: FontWeight.w400,
                  ),
                ),
                Text(
                  fmtTime(bed),
                  style: T.micro.copyWith(color: _Night.ink),
                ),
                const Spacer(),
                Text(
                  'تصحى ',
                  style: T.micro.copyWith(
                    color: _Night.muted,
                    fontWeight: FontWeight.w400,
                  ),
                ),
                Text(
                  fmtTime(nextWake),
                  style: T.micro.copyWith(color: _Night.ink),
                ),
              ],
            ),
            if (len < 7 * 60) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(
                    Icons.info_outline,
                    size: 15,
                    color: _Night.warn,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'أقل من ${nums(7)} ساعات الليلة. تقدّم النوم شوي؟',
                      style: T.micro.copyWith(
                        color: _Night.warn,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (!inSleep && !after) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  btn(
                    Icons.fact_check_outlined,
                    pending == 0
                        ? 'راجعت يومك'
                        : 'راجع يومك · ${nums(pending)}',
                    pending == 0,
                    () => showReviewSheet(context, ref, date),
                  ),
                  if (journal != null) ...[
                    const SizedBox(width: 6),
                    btn(
                      Icons.edit_note,
                      journalDone ? 'دوّنت' : 'تدوين',
                      journalDone,
                      () => showJournalSheet(context, ref, date),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// رسمة شخص نايم بخط واحد، والـ z تتنفس ببطء.
class _Sleeper extends StatefulWidget {
  const _Sleeper({required this.animate});
  final bool animate;
  @override
  State<_Sleeper> createState() => _SleeperState();
}

class _SleeperState extends State<_Sleeper>
    with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _a.repeat();
  }

  @override
  void didUpdateWidget(_Sleeper old) {
    super.didUpdateWidget(old);
    if (widget.animate && !_a.isAnimating) _a.repeat();
    if (!widget.animate) _a.stop();
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _a,
    builder: (_, _) => CustomPaint(
      painter: _SleeperPainter(widget.animate ? _a.value : .5),
    ),
  );
}

class _SleeperPainter extends CustomPainter {
  _SleeperPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    // الرسمة مصممة على 260×104، وتنعكس للعربي (الرأس يمين).
    final s = size.width / 260;
    canvas.scale(s);
    final ink = Paint()
      ..color = _Night.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final soft = Paint()
      ..color = _Night.muted
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    final acc = Paint()
      ..color = _Night.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;

    // هلال.
    final moon = Path()
      ..addOval(Rect.fromCircle(center: const Offset(56, 26), radius: 13));
    final cut = Path()
      ..addOval(Rect.fromCircle(center: const Offset(63, 20), radius: 11));
    canvas.drawPath(Path.combine(PathOperation.difference, moon, cut), acc);
    // نجوم.
    final dots = Paint()..color = _Night.muted;
    canvas.drawCircle(const Offset(98, 14), 1.2, dots);
    canvas.drawCircle(const Offset(30, 40), 1, dots);
    canvas.drawCircle(const Offset(122, 30), 1, dots);
    // z z تتنفس.
    void z(double x, double y, double w, double phase) {
      final a = (0.25 + 0.75 * (0.5 + 0.5 * _wave(t + phase))).clamp(0.0, 1.0);
      final p = Paint()
        ..color = _Night.muted.withValues(alpha: a)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round;
      final dy = -3 * (0.5 + 0.5 * _wave(t + phase));
      canvas.drawPath(
        Path()
          ..moveTo(x, y + dy)
          ..lineTo(x + w, y + dy)
          ..lineTo(x, y + w + dy)
          ..lineTo(x + w, y + w + dy),
        p,
      );
    }

    z(150, 26, 7, 0);
    z(164, 14, 5, .35);
    // السرير: لوح الرأس، المرتبة، القاعدة، الأرجل.
    canvas.drawPath(
      Path()
        ..moveTo(236, 90)
        ..lineTo(236, 44)
        ..quadraticBezierTo(236, 36, 228, 36)
        ..lineTo(224, 36)
        ..quadraticBezierTo(216, 36, 216, 44)
        ..lineTo(216, 78),
      ink,
    );
    canvas.drawLine(const Offset(18, 90), const Offset(18, 70), ink);
    canvas.drawLine(const Offset(12, 78), const Offset(236, 78), ink);
    canvas.drawLine(const Offset(16, 90), const Offset(238, 90), ink);
    canvas.drawLine(const Offset(24, 90), const Offset(24, 98), soft);
    canvas.drawLine(const Offset(230, 90), const Offset(230, 98), soft);
    // المخدة والرأس والعين المغمضة.
    canvas.drawPath(
      Path()
        ..moveTo(206, 70)
        ..quadraticBezierTo(206, 62, 196, 62)
        ..lineTo(182, 62)
        ..quadraticBezierTo(174, 62, 174, 70),
      ink,
    );
    canvas.drawCircle(const Offset(186, 54), 10, ink);
    canvas.drawPath(
      Path()
        ..moveTo(180, 54)
        ..quadraticBezierTo(183, 56.5, 186, 54),
      ink,
    );
    // البطانية تغطي الجسم.
    canvas.drawPath(
      Path()
        ..moveTo(178, 70)
        ..cubicTo(168, 54, 138, 52, 112, 56)
        ..cubicTo(82, 60, 52, 60, 24, 66)
        ..lineTo(24, 78),
      ink,
    );
    canvas.drawPath(
      Path()
        ..moveTo(70, 64)
        ..quadraticBezierTo(78, 70, 82, 78),
      soft,
    );
    canvas.drawPath(
      Path()
        ..moveTo(120, 58)
        ..quadraticBezierTo(124, 66, 126, 78),
      soft,
    );
  }

  static double _wave(double x) {
    // موجة ناعمة بدون dart:math لتبسيط الاختبار.
    final f = x - x.floorToDouble();
    final tri = f < .5 ? f * 2 : 2 - f * 2;
    return tri * 2 - 1;
  }

  @override
  bool shouldRepaint(_SleeperPainter old) => old.t != t;
}
