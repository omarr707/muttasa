import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/line_art.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../goals/quit_screens.dart' show unlockPrivate;
import '../../core/app_sheet.dart';

// ---------------------------------------------------------------------------
// التدوين
// ---------------------------------------------------------------------------

/// أسئلة التدوين: سؤال واحد كل يوم، ويتبدّل بـ «سؤال ثاني».
List<String> get journalQuestions => [
  'وش أبرز شي صار لك اليوم؟',
  'مين الشخص اللي فرّحك اليوم؟',
  'وش الشي اللي تعلمته اليوم؟',
  'شي صغير تشكر الله عليه اليوم؟',
  g(
    'وش الشي اللي تبغى تسويه أحسن بكرة؟',
    'وش الشي اللي تبغين تسوينه أحسن بكرة؟',
  ),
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

/// يحفظ سطر التدوين ويعلّم خط «تدوين» كمنتهي.
Future<void> saveJournal(
  WidgetRef ref,
  Day d,
  String q,
  String a, {
  String? mood,
}) async {
  final ctrl = ref.read(appDataProvider.notifier);
  await ctrl.setMeta(
    _jKey(d),
    jsonEncode(JournalEntry(d, q, a, mood: mood).toJson()),
  );
  await ctrl.toggleLine(d, 'journal', true);
}

/// «أبرز أسبوعك»: يوم يختاره المستخدم من الأسبوع.
String bestOfWeekKey(Day weekStart) => 'journal.best.${weekStart.key}';

Future<void> showJournalSheet(BuildContext context, WidgetRef ref, Day date) =>
    showAppSheet<void>(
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
    await saveJournal(ref, widget.date, _q, a, mood: _mood);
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
  const JournalPage({super.key, this.embedded = false});

  /// داخل «تقدّمي»: بدون شريط علوي، والقفل يطلب البصمة بزر.
  final bool embedded;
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
    } else if (widget.embedded) {
      _open = false;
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
    final lockBtn = IconButton(
      tooltip: locked ? 'إلغاء القفل' : 'قفل بالبصمة',
      icon: Icon(locked ? Icons.lock : Icons.lock_open_outlined),
      onPressed: () => ref
          .read(appDataProvider.notifier)
          .setMeta('journal.lock', locked ? '0' : '1'),
    );
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(title: const Text('دفتري'), actions: [lockBtn]),
      body: _open != true
          ? (widget.embedded
                ? Center(
                    child: FilledButton.icon(
                      onPressed: () async {
                        final ok = await unlockPrivate(context);
                        if (ok && mounted) setState(() => _open = true);
                      },
                      icon: const Icon(Icons.lock_outline),
                      label: const Text('افتح دفتري'),
                    ),
                  )
                : const SizedBox.shrink())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (widget.embedded)
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton.icon(
                      onPressed: lockBtn.onPressed,
                      icon: lockBtn.icon,
                      label: Text(locked ? 'مقفل بالبصمة' : 'قفل بالبصمة'),
                    ),
                  ),
                // إضافة سطر من هنا مباشرة، مو بس من صفحة الليل.
                FilledButton.tonalIcon(
                  onPressed: () => showJournalSheet(context, ref, today),
                  icon: const Icon(Icons.edit_note),
                  label: Text(
                    journalOf(meta, today)?.answer.trim().isNotEmpty == true
                        ? 'عدّل سطر اليوم'
                        : 'اكتب في دفترك',
                  ),
                ),
                const SizedBox(height: 12),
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
                  GestureDetector(
                    onTap: () => showJournalSheet(context, ref, e.date),
                    child: Container(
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
