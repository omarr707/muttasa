import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/line_art.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../goals/quit_screens.dart' show unlockPrivate;
import 'day_screen.dart' show showReviewSheet, endedFilter;
import 'parent_frame.dart' show Pulse;
import 'sleep_log.dart';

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

Future<void> showJournalSheet(BuildContext context, WidgetRef ref, Day date) =>
    showModalBottomSheet<void>(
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
            Text(_q, style: T.screenTitle.copyWith(fontSize: 17, height: 1.6)),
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
                  const EmptyArt(
                    kind: EmptyArtKind.journal,
                    title: 'دفترك فاضي',
                    body:
                        'سطر واحد الليلة يكفي. التدوين يجيك قبل النوم بسؤال واحد.',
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
  static const bg = Color(0xFF1E1526);
  static const deep = Color(0xFF140E1B);
  static const card = Color(0xFF2A1F33);
  static const ink = Color(0xFFF6E9DE);
  static const muted = Color(0xFFA595A0);
  static const line = Color(0xFF3A2C44);
  static const accent = Color(0xFFE3A6BD);
  static const moon = Color(0xFFF3D9C6);
  static const onAccent = Color(0xFF2A1222);

  /// مرجاني: أقل من 7 ساعات.
  static const warn = Color(0xFFF2826A);
  static const good = Color(0xFF6FCB95);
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
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final log = sleepLogOf(meta, date);
    final base = DateTime(date.year, date.month, date.day);
    int absOf(DateTime t) => t.difference(base).inMinutes;
    // لو سجّل «نمت» نحسب من وقته الفعلي.
    final startAbs = log?.start != null ? absOf(log!.start!) : bed;
    final len = (wakeAbs - startAbs).clamp(1, 24 * 60);
    // الوقت الحالي نسبةً لليلة هذا اليوم.
    final nowAbs = date == today ? now : (date.next == today ? 1440 + now : -1);
    final sleeping = log?.sleeping ?? false;
    final woke = log?.complete ?? false;
    final inSleep = !woke && (sleeping || (nowAbs >= bed && nowAbs < wakeAbs));
    final near = !sleeping && nowAbs >= 0 && nowAbs < bed && bed - nowAbs <= 10;
    final after = woke || nowAbs >= wakeAbs || date.isBefore(today.prev);
    final p = woke
        ? 1.0
        : inSleep
        ? ((nowAbs - startAbs) / len).clamp(0.0, 1.0)
        : (after ? 1.0 : 0.0);
    // «نمت» يبان من 3 ساعات قبل وقت النوم لين الصحيان.
    final canStart = log == null && nowAbs >= bed - 180 && nowAbs < wakeAbs;
    // «صحيت» إذا هو نايم، أو الصباح وما سجّل شي.
    final canEnd =
        sleeping ||
        (log == null && nowAbs >= wakeAbs - 60 && date.next == today);
    final score = woke
        ? sleepScore(meta, date, log!, plannedBed: bed).score
        : null;
    final mode = woke
        ? _SleepMode.woke
        : inSleep
        ? _SleepMode.sleeping
        : _SleepMode.awake;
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
            shape: const StadiumBorder(side: BorderSide(color: _Night.line)),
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
          color: sleeping ? _Night.deep : _Night.bg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: sleeping
                ? _Night.moon.withValues(alpha: .5)
                : inSleep || near
                ? _Night.accent
                : _Night.line,
            width: inSleep || near ? 2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  sleeping ? Icons.bedtime : Icons.bedtime_outlined,
                  size: 18,
                  color: sleeping ? _Night.moon : _Night.accent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        sleeping
                            ? 'نايم من ${fmtTime(startAbs % minutesPerDay)}'
                            : 'وقت النوم',
                        style: T.cardTitle.copyWith(
                          color: _Night.ink,
                          fontSize: 14,
                        ),
                      ),
                      if (sleeping)
                        Text(
                          'تصبح على خير',
                          style: T.micro.copyWith(
                            color: _Night.muted,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                    ],
                  ),
                ),
                if (woke && log!.minutes < 7 * 60)
                  Container(
                    margin: const EdgeInsetsDirectional.only(end: 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: _Night.warn.withValues(alpha: .18),
                      border: Border.all(color: _Night.warn),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'أقل من ${nums(7)}',
                      style: T.micro.copyWith(color: _Night.warn),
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
                      sleeping
                          ? 'نايم · باقي ${fmtDurShort((wakeAbs - nowAbs).clamp(0, 24 * 60))}'
                          : inSleep
                          ? 'الحين · باقي ${fmtDurShort(wakeAbs - nowAbs)}'
                          : 'بعد ${fmtDurShort(bed - nowAbs)}',
                      style: T.micro.copyWith(color: _Night.onAccent),
                    ),
                  ),
                if (score != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: scoreColor(score).withValues(alpha: .18),
                      border: Border.all(color: scoreColor(score)),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'جودة ${nums(score)} · ${scoreLabel(score)}',
                      style: T.micro.copyWith(color: _Night.ink),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            // الرسمة تتفاعل: تطفي لما تنام، والشمس تطلع لما تصحى، ولمسها
            // يقول لك كم باقي.
            GestureDetector(
              onTap: () => toast(context, switch (mode) {
                _SleepMode.sleeping =>
                  'باقي على صحيانك ${fmtDurShort((wakeAbs - nowAbs).clamp(0, 24 * 60))}',
                _SleepMode.woke => 'نمت ${fmtDurShort(log!.minutes)} فعليًا',
                _SleepMode.awake =>
                  nowAbs >= 0 && nowAbs < bed
                      ? 'باقي على نومك ${fmtDurShort(bed - nowAbs)}'
                      : 'تنام ${fmtTime(bed)}',
              }),
              child: AspectRatio(
                aspectRatio: 260 / 104,
                child: AnimatedSwitcher(
                  duration: Duration(milliseconds: motion ? 700 : 0),
                  child: _Sleeper(
                    key: ValueKey(mode),
                    animate: motion,
                    mode: mode,
                    progress: p,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  fmtDurShort(woke ? log!.minutes : len),
                  style: const TextStyle(
                    fontFamily: fontDisplay,
                    fontSize: 24,
                    fontWeight: FontWeight.w500,
                    color: _Night.ink,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  woke
                      ? 'نمت فعليًا'
                      : sleeping
                      ? 'لو صحيت ${fmtTime(nextWake)}'
                      : inSleep
                      ? 'نومك الليلة'
                      : (after ? 'نمت (مخطط)' : 'نوم الليلة'),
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
                  log?.start != null ? 'نمت ' : 'تنام ',
                  style: T.micro.copyWith(
                    color: _Night.muted,
                    fontWeight: FontWeight.w400,
                  ),
                ),
                Text(
                  fmtTime(startAbs % minutesPerDay),
                  style: T.micro.copyWith(color: _Night.ink),
                ),
                const Spacer(),
                Text(
                  woke ? 'صحيت ' : 'تصحى ',
                  style: T.micro.copyWith(
                    color: _Night.muted,
                    fontWeight: FontWeight.w400,
                  ),
                ),
                Text(
                  fmtTime(woke ? absOf(log!.end!) % minutesPerDay : nextWake),
                  style: T.micro.copyWith(color: _Night.ink),
                ),
              ],
            ),
            if (woke) ...[
              const SizedBox(height: 10),
              FeelPicker(
                night: date,
                ink: _Night.ink,
                muted: _Night.muted,
                bg: _Night.card,
                line: _Night.line,
                accent: _Night.accent,
              ),
            ],
            if (!woke && len < 7 * 60) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(Icons.info_outline, size: 15, color: _Night.warn),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'أقل من ${nums(7)} ساعات الليلة. نم ${fmtTime((nextWake - 7 * 60 - 15) % minutesPerDay)} عشان تكمل ${nums(7)} ساعات',
                      style: T.micro.copyWith(
                        color: _Night.warn,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            // قبل النوم: «نمت» وجنبه «راجع يومك» و«تدوين» في صف واحد.
            if (canStart || (!inSleep && !after && !sleeping)) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  if (canStart) ...[
                    Expanded(
                      flex: 13,
                      child: SizedBox(
                        height: 36,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: _Night.accent,
                            foregroundColor: _Night.onAccent,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          onPressed: () => startSleep(ref, date),
                          icon: const Icon(Icons.bedtime, size: 17),
                          label: const Text('نمت'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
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
            // بعد «نمت»: شكل الليل، والزر يصير «صحيت» مع تراجع صغير.
            if (canEnd) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 38,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: _Night.ink,
                          foregroundColor: const Color(0xFF3B1A30),
                        ),
                        onPressed: () =>
                            endSleep(context, ref, date, plannedBed: bed),
                        icon: const Icon(Icons.wb_sunny_outlined, size: 18),
                        label: const Text('صحيت'),
                      ),
                    ),
                  ),
                  if (sleeping) ...[
                    const SizedBox(width: 6),
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: _Night.muted,
                      ),
                      onPressed: () => undoSleep(ref, date),
                      child: const Text('تراجع'),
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
enum _SleepMode { awake, sleeping, woke }

class _Sleeper extends StatefulWidget {
  const _Sleeper({
    super.key,
    required this.animate,
    required this.mode,
    required this.progress,
  });
  final bool animate;
  final _SleepMode mode;
  final double progress;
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
      size: Size.infinite,
      painter: _SleeperPainter(
        widget.animate ? _a.value : .5,
        widget.mode,
        widget.progress,
      ),
    ),
  );
}

class _SleeperPainter extends CustomPainter {
  _SleeperPainter(this.t, this.mode, this.progress);
  final double t;
  final _SleepMode mode;
  final double progress;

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

    final sleeping = mode == _SleepMode.sleeping;
    final woke = mode == _SleepMode.woke;
    if (woke) {
      // شمس تطلع: دائرة وأشعة.
      final sun = Paint()
        ..color = _Night.warn
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round;
      const c0 = Offset(56, 30);
      canvas.drawCircle(c0, 10, sun);
      for (var k = 0; k < 8; k++) {
        final a = k * 3.14159 / 4;
        final d = Offset(_cos(a), _sin(a));
        canvas.drawLine(c0 + d * 14, c0 + d * (17 + 2 * _wave(t + k / 8)), sun);
      }
    } else {
      // هلال يمشي في السما مع الليل.
      final x = 30 + 100 * (sleeping ? progress : 0.2);
      final y = 30 - 14 * (1 - (2 * (sleeping ? progress : 0.2) - 1).abs());
      final moon = Path()
        ..addOval(Rect.fromCircle(center: Offset(x, y), radius: 13));
      final cut = Path()
        ..addOval(Rect.fromCircle(center: Offset(x + 7, y - 6), radius: 11));
      canvas.drawPath(Path.combine(PathOperation.difference, moon, cut), acc);
      // نجوم تلمع وقت النوم.
      void star(Offset o, double r, double ph) {
        final a = sleeping ? (0.35 + 0.65 * (0.5 + 0.5 * _wave(t + ph))) : .7;
        canvas.drawCircle(
          o,
          r,
          Paint()..color = _Night.muted.withValues(alpha: a),
        );
      }

      star(const Offset(98, 14), 1.2, 0);
      star(const Offset(30, 46), 1, .3);
      star(const Offset(122, 30), 1, .6);
      if (sleeping) {
        star(const Offset(140, 10), 1, .15);
        star(const Offset(78, 40), .9, .45);
      }
    }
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

    if (sleeping) {
      z(150, 26, 7, 0);
      z(164, 14, 5, .35);
    }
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
    // صاحي: الرأس مرفوع شوي والعين مفتوحة.
    final hy = woke ? 48.0 : 54.0;
    canvas.drawCircle(Offset(186, hy), 10, ink);
    if (sleeping) {
      canvas.drawPath(
        Path()
          ..moveTo(180, hy)
          ..quadraticBezierTo(183, hy + 2.5, 186, hy),
        ink,
      );
    } else {
      canvas.drawCircle(Offset(182, hy - 1), 1.3, Paint()..color = _Night.ink);
      if (woke) {
        canvas.drawPath(
          Path()
            ..moveTo(179, hy + 4)
            ..quadraticBezierTo(182, hy + 6.5, 185, hy + 4),
          ink,
        );
      }
    }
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

  static double _sin(double a) => math.sin(a);
  static double _cos(double a) => math.cos(a);

  static double _wave(double x) {
    // موجة ناعمة بدون dart:math لتبسيط الاختبار.
    final f = x - x.floorToDouble();
    final tri = f < .5 ? f * 2 : 2 - f * 2;
    return tri * 2 - 1;
  }

  @override
  bool shouldRepaint(_SleeperPainter old) =>
      old.t != t || old.mode != mode || old.progress != progress;
}
