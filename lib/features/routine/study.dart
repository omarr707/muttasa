import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../core/pickers.dart';
import '../../core/theme.dart';
import '../../core/undo.dart';
import '../../core/widgets.dart';
import '../../core/setting_row.dart';
import '../../data/repository.dart' show AppData;
import '../../state/providers.dart';
import '../day/amount_log.dart' show logUnitKey;
import '../day/remind_before.dart';
import '../logs/logs.dart' show seriesIdOf;
import '../settings/settings_screen.dart' show pushPage;
import 'library_add.dart' show addOrEditLibraryEntry;
import 'preview.dart' show saveWithPreview;
import 'rule_editors.dart' show editRuleConfig;
import '../../core/app_sheet.dart';

// ---------------------------------------------------------------------------
// «مذاكرتي»: المذاكرة عادة بموادها، والاختبار والواجب مهام لها تاريخ.
// المنهجية: ما فيه نوع بند جديد. الجلسة «تمّ» + «أضف تفاصيل» (المادة،
// الدقائق، الدرس، سهل أو صعب). قبل الاختبار تصير الجلسات مراجعة لمادته،
// والأيام اللي ما فيها مذاكرة تنضاف لها جلسة مراجعة.
// ---------------------------------------------------------------------------

const studyKey = 'habit:study';

String studyLogKey(Day d, String itemKey) => 'study.log.${d.key}|$itemKey';
String examMetaKey(String id) => 'study.exam.$id';
String hwMetaKey(String id) => 'study.hw.$id';
String revMetaKey(String id) => 'study.rev.$id';

/// إعداد مذاكرة (الجديد بفئته، والقديم من اسمه).
bool isStudyConfig(RuleConfig? c) =>
    c is FlexConfig &&
    c.kind == RuleKind.habit &&
    (c.category == 'study' || c.title.contains('مذاكر'));

/// جلسة مذاكرة أو مراجعة في يومي.
bool isStudyItem(PlanItem i) =>
    i.category == 'study' ||
    i.ruleKey == studyKey ||
    (i.kind == ItemKind.habit && i.title.contains('مذاكر')) ||
    (i.oneOffId != null && i.icon == 'course' && i.title.startsWith('مراجعة'));

/// قاعدة المذاكرة (لو موجودة).
Rule? studyRuleOf(ScheduleEngine engine, Day d) {
  final rules = engine.rulesOn(d, includePaused: true);
  return rules.where((r) => r.key == studyKey).firstOrNull ??
      rules.where((r) => isStudyConfig(r.config)).firstOrNull;
}

List<String> subjectsOf(RuleConfig? c) => c is FlexConfig
    ? [for (final s in (c.extra?['subjects'] as List?) ?? const []) '$s']
    : const [];

int reviewDaysOf(RuleConfig? c) =>
    c is FlexConfig ? ((c.extra?['review'] as num?)?.toInt() ?? 3) : 3;

Map<String, dynamic>? _json(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  try {
    return (jsonDecode(raw) as Map).cast<String, dynamic>();
  } catch (_) {
    return null;
  }
}

// ---------------------------------------------------------------------------
// الاختبارات والواجبات.
// ---------------------------------------------------------------------------

class StudyExam {
  const StudyExam(this.o, this.subject, this.lessons);
  final OneOff o;
  final String subject;
  final String lessons;
  Day get date => o.date;
}

List<StudyExam> examsOf(AppData data) {
  final out = <StudyExam>[];
  for (final o in data.oneOffs) {
    final j = _json(data.meta[examMetaKey(o.id)]);
    if (j == null) continue;
    out.add(StudyExam(o, '${j['s'] ?? ''}', '${j['l'] ?? ''}'));
  }
  out.sort((a, b) => a.date.compareTo(b.date));
  return out;
}

class Homework {
  const Homework(this.o, this.subject, this.what, this.due);
  final OneOff o;
  final String subject;
  final String what;
  final Day due;
}

List<Homework> homeworkOf(AppData data) {
  final out = <Homework>[];
  for (final o in data.oneOffs) {
    final j = _json(data.meta[hwMetaKey(o.id)]);
    if (j == null) continue;
    Day due;
    try {
      due = Day.parse('${j['due']}');
    } catch (_) {
      due = o.date;
    }
    out.add(Homework(o, '${j['s'] ?? ''}', '${j['w'] ?? ''}', due));
  }
  out.sort((a, b) => a.due.compareTo(b.due));
  return out;
}

bool _oneOffDone(ScheduleEngine engine, OneOff o) =>
    engine
        .day(o.date)
        .items
        .where((i) => i.oneOffId == o.id)
        .firstOrNull
        ?.isDoneLike ??
    false;

String daysLeftLabel(int n) => switch (n) {
  <= 0 => 'اليوم',
  1 => 'بكرة',
  2 => 'بعد يومين',
  _ => nums('بعد $n أيام'),
};

// ---------------------------------------------------------------------------
// مادة الجلسة: مراجعة الاختبار القريب، وإلا توزيعك، وإلا بالدور.
// ---------------------------------------------------------------------------

class StudyFocus {
  const StudyFocus(this.subject, {this.exam, this.daysLeft});
  final String subject;
  final StudyExam? exam;
  final int? daysLeft;

  String get text => exam == null
      ? subject
      : (daysLeft == 0
            ? 'اختبار $subject اليوم'
            : 'مراجعة $subject · الاختبار ${daysLeftLabel(daysLeft!)}');
}

StudyFocus? studyFocusFor(
  ScheduleEngine engine,
  AppData data,
  PlanItem item,
  Day d,
) {
  final exams = examsOf(data);
  if (item.oneOffId != null) {
    final j = _json(data.meta[revMetaKey(item.oneOffId!)]);
    if (j == null) return null;
    final ex = exams.where((e) => e.o.id == j['e']).firstOrNull;
    return StudyFocus(
      '${j['s'] ?? ''}',
      exam: ex,
      daysLeft: ex?.date.difference(d),
    );
  }
  final rule = studyRuleOf(engine, d);
  final c = rule?.config;
  final review = reviewDaysOf(c);
  final near = exams
      .where((e) => !e.date.isBefore(d) && e.date.difference(d) <= review)
      .firstOrNull;
  if (near != null) {
    return StudyFocus(
      near.subject,
      exam: near,
      daysLeft: near.date.difference(d),
    );
  }
  final subjects = subjectsOf(c);
  if (subjects.isEmpty || c is! FlexConfig) return null;
  final plan = (c.extra?['plan'] as Map?) ?? const {};
  final fixed = (plan['${d.weekday}'] as num?)?.toInt();
  if (fixed != null && fixed >= 0 && fixed < subjects.length) {
    return StudyFocus(subjects[fixed]);
  }
  // بالدور: ترتيب الجلسة بين جلسات الأسبوع.
  final rk = item.ruleKey ?? rule!.key;
  final back = (d.weekday - weekOrder.first + 7) % 7;
  var idx = 0;
  for (var x = d.add(-back); x.isBefore(d); x = x.next) {
    idx += engine
        .day(x)
        .items
        .where((i) => i.ruleKey == rk && i.oneOffId == null)
        .length;
  }
  final today = engine
      .day(d)
      .items
      .where((i) => i.ruleKey == rk && i.oneOffId == null)
      .toList();
  idx += today.indexWhere((i) => i.key == item.key).clamp(0, 6);
  return StudyFocus(subjects[idx % subjects.length]);
}

/// الجلسة: 25 د مذاكرة و5 استراحة، والباقي مراجعة سريعة.
List<FrameStep> pomodoroSteps(int total) {
  final out = <FrameStep>[];
  var left = total;
  while (left > 0) {
    final s = left >= 25 ? 25 : left;
    out.add(FrameStep('جلسة مذاكرة', s));
    left -= s;
    if (left >= 15) {
      out.add(const FrameStep('استراحة', 5));
      left -= 5;
    } else if (left > 0) {
      out.add(FrameStep('مراجعة سريعة', left));
      left = 0;
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// تفاصيل الجلسة: المادة، الدقائق، الدرس، وكيف كان.
// ---------------------------------------------------------------------------

const _levels = ['سهل', 'متوسط', 'صعب'];

class StudyLog {
  const StudyLog(this.subject, this.lesson, this.level);
  final String? subject;
  final String lesson;
  final int? level;
}

StudyLog? studyLogOf(Map<String, String> meta, Day d, String itemKey) {
  final j = _json(meta[studyLogKey(d, itemKey)]);
  if (j == null) return null;
  return StudyLog(
    switch (j['s']) {
      final String s when s.isNotEmpty => s,
      _ => null,
    },
    '${j['l'] ?? ''}',
    (j['d'] as num?)?.toInt(),
  );
}

String studySummary(Map<String, String> meta, PlanItem i, Day d) {
  final l = studyLogOf(meta, d, i.key);
  final v = i.log?.value;
  return nums(
    [
      ?l?.subject,
      if (v != null && v > 0) fmtDurShort(v),
      if (l != null && l.lesson.isNotEmpty) l.lesson,
      if (l?.level case final lv? when lv >= 0 && lv < 3) _levels[lv],
    ].join(' · '),
  );
}

Future<void> showStudyDetails(
  BuildContext context,
  WidgetRef ref,
  PlanItem i,
  Day date,
) async {
  final data = ref.read(appDataProvider);
  final engine = ref.read(engineProvider);
  final focus = studyFocusFor(engine, data, i, date);
  final subjects = [
    ...subjectsOf(studyRuleOf(engine, date)?.config),
    if (focus != null &&
        !subjectsOf(studyRuleOf(engine, date)?.config).contains(focus.subject))
      focus.subject,
  ].where((s) => s.isNotEmpty).toList();
  final prior = studyLogOf(data.meta, date, i.key);
  String? subject = prior?.subject ?? focus?.subject;
  var minutes = i.log?.value ?? (i.end - i.start).clamp(5, 240);
  final lesson = TextEditingController(text: prior?.lesson ?? '');
  final other = TextEditingController();
  int? level = prior?.level;
  final snap = UndoSnap.take(context);
  final ok = await showAppSheet<bool>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => FormSheet(
        title: 'وش ذاكرت؟',
        subtitle: 'اختياري: يظهر في «مذاكرتي» و«سجلّاتي»',
        saveLabel: 'سجّل',
        onSave: () => Navigator.pop(ctx, true),
        children: [
          const FieldLabel('المادة'),
          if (subjects.isNotEmpty)
            ChoiceChips<String>(
              values: subjects,
              label: (s) => s,
              selected: (s) => s == subject,
              onSelected: (s) => set(() {
                subject = s;
                other.clear();
              }),
            ),
          if (subjects.isNotEmpty) const SizedBox(height: 8),
          TextField(
            controller: other,
            onChanged: (v) => set(() {
              if (v.trim().isNotEmpty) subject = v.trim();
            }),
            decoration: InputDecoration(
              hintText: subjects.isEmpty ? 'مثل: رياضيات' : 'مادة ثانية',
              isDense: true,
            ),
          ),
          const FieldLabel('كم دقيقة؟'),
          DurationPicker(
            value: minutes,
            options: const [25, 45, 60, 90, 120],
            onChanged: (v) => set(() => minutes = v),
          ),
          const FieldLabel('وش الدرس؟ (اختياري)'),
          TextField(
            controller: lesson,
            decoration: const InputDecoration(
              hintText: 'مثل: الفصل 3، المعادلات',
              isDense: true,
            ),
          ),
          const FieldLabel('كيف كان؟'),
          ChoiceChips<int>(
            values: const [0, 1, 2],
            label: (v) => _levels[v],
            selected: (v) => v == level,
            onSelected: (v) => set(() => level = level == v ? null : v),
          ),
        ],
      ),
    ),
  );
  final lessonText = lesson.text.trim();
  Future<void>.delayed(const Duration(seconds: 1), () {
    lesson.dispose();
    other.dispose();
  });
  if (ok != true) return;
  final ctrl = ref.read(appDataProvider.notifier);
  await ctrl.markDone(date, i, at: i.log?.doneAt, value: minutes);
  await ctrl.setMeta(logUnitKey(seriesIdOf(i)), 'دقيقة');
  await ctrl.setMeta(
    studyLogKey(date, i.key),
    jsonEncode({'s': ?subject, 'l': lessonText, 'd': ?level}),
  );
  if (context.mounted) {
    undoToast(context, snap, nums('سجّلنا ${fmtDurShort(minutes)} مذاكرة'));
  }
}

// ---------------------------------------------------------------------------
// سجل المذاكرة: كل جلسة منجزة بمادتها ودقائقها.
// ---------------------------------------------------------------------------

class StudySession {
  const StudySession(this.date, this.subject, this.minutes, this.log);
  final Day date;
  final String subject;
  final int minutes;
  final StudyLog? log;
}

/// مفتاح قاعدة المذاكرة من البيانات مباشرة (بدون المحرك).
String? studyRuleKeyOf(AppData data) =>
    data.rules.where((r) => r.key == studyKey).firstOrNull?.key ??
    data.rules.where((r) => isStudyConfig(r.config)).firstOrNull?.key;

List<StudySession> studySessions(AppData data) {
  final rk = studyRuleKeyOf(data) ?? studyKey;
  final out = <StudySession>[];
  for (final l in data.logs.values) {
    if (l.status != ItemStatus.done) continue;
    final k = l.itemKey;
    final isRule = k == rk || k.startsWith('$rk#') || l.category == 'study';
    final isRev =
        k.startsWith('once:') &&
        data.meta.containsKey(revMetaKey(k.substring(5)));
    if (!isRule && !isRev) continue;
    final log = studyLogOf(data.meta, l.date, k);
    var subject = log?.subject;
    if (subject == null && isRev) {
      subject = '${_json(data.meta[revMetaKey(k.substring(5))])?['s'] ?? ''}';
    }
    final planned = l.plannedStart != null && l.plannedEnd != null
        ? l.plannedEnd! - l.plannedStart!
        : 0;
    out.add(
      StudySession(
        l.date,
        (subject == null || subject.isEmpty) ? 'بدون مادة' : subject,
        l.value ?? planned,
        log,
      ),
    );
  }
  out.sort((a, b) => b.date.compareTo(a.date));
  return out;
}

// ---------------------------------------------------------------------------
// إعداد المذاكرة: المواد ← الأيام والوقت ← التوزيع والمراجعة.
// ---------------------------------------------------------------------------

class StudySetupPage extends ConsumerStatefulWidget {
  const StudySetupPage({super.key, required this.initial});
  final FlexConfig initial;
  @override
  ConsumerState<StudySetupPage> createState() => _StudySetupPageState();
}

class _StudySetupPageState extends ConsumerState<StudySetupPage> {
  late final List<String> _subjects = [...subjectsOf(widget.initial)];
  final _new = TextEditingController();
  late Set<int> _days;
  late bool _fixed = widget.initial.preferred != null;
  late int _time = widget.initial.preferred ?? 16 * 60;
  late Window _window = widget.initial.windows.isEmpty
      ? Window.afternoon
      : widget.initial.windows.first;
  late int _duration = widget.initial.duration;
  // أول إعداد: التقسيم مفعّل افتراضيًا.
  late bool _pomodoro =
      widget.initial.asFrame || widget.initial.extra?['subjects'] == null;
  late final Map<int, int> _plan = {
    for (final e
        in ((widget.initial.extra?['plan'] as Map?) ?? const {}).entries)
      if (int.tryParse('${e.key}') case final k?)
        if (e.value case final num v) k: v.toInt(),
  };
  late int _review = reviewDaysOf(widget.initial);
  late bool _holidayOff = widget.initial.extra?['holidayOff'] != false;

  @override
  void initState() {
    super.initState();
    final weekend = ref.read(appDataProvider).profile?.weekend ?? const {5, 6};
    _days = switch (widget.initial.recurrence) {
      Weekdays(:final days) => {...days},
      _ => {
        for (final d in weekOrder)
          if (!weekend.contains(d)) d,
      },
    };
  }

  @override
  void dispose() {
    _new.dispose();
    super.dispose();
  }

  void _addSubject() {
    final s = _new.text.trim();
    if (s.isEmpty || _subjects.contains(s)) return;
    setState(() {
      _subjects.add(s);
      _new.clear();
    });
  }

  void _removeSubject(int k) => setState(() {
    _subjects.removeAt(k);
    // التوزيع يمشي على الترتيب: نشيل اللي يشير للمحذوفة ونزحزح اللي بعدها.
    _plan.removeWhere((_, v) => v == k);
    _plan.updateAll((_, v) => v > k ? v - 1 : v);
  });

  /// كم يوم له مادة ثابتة (والباقي بالدور).
  int get _pinned => _days.where((d) => (_plan[d] ?? -1) >= 0).length;

  static String _reviewLabel(int n) => switch (n) {
    2 => 'يومين',
    7 => 'أسبوع',
    _ => nums('$n أيام'),
  };

  /// «توزيع المواد»: لكل يوم مادة ثابتة، أو «بالدور» ونوزّعها.
  Future<void> _pickPlan() async {
    final v = await editInSheet<Map<int, int>>(
      context,
      title: 'توزيع المواد',
      subtitle: 'اتركها «بالدور» ونوزّعها لك، أو ثبّت مادة ليوم.',
      initial: {..._plan},
      builder: (ctx, v, set) => Column(
        children: [
          for (final d in weekOrder.where(_days.contains))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 76,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(arabicWeekdays[d]!, style: T.label),
                    ),
                  ),
                  Expanded(
                    child: ChoiceChips<int>(
                      values: [
                        -1,
                        for (var k = 0; k < _subjects.length; k++) k,
                      ],
                      label: (k) => k < 0 ? 'بالدور' : _subjects[k],
                      selected: (k) => (v[d] ?? -1) == k,
                      onSelected: (k) =>
                          set(k < 0 ? ({...v}..remove(d)) : {...v, d: k}),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    if (v == null) return;
    setState(
      () => _plan
        ..clear()
        ..addAll(v),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final title = widget.initial.title.trim().isEmpty
        ? 'المذاكرة'
        : widget.initial.title;
    return FormPage(
      title: 'مذاكرتي',
      saveLabel: 'احفظ',
      onSave: _days.isEmpty
          ? null
          : () => Navigator.pop(
              context,
              widget.initial.copyWith(
                title: title,
                icon: 'course',
                category: 'study',
                recurrence: Weekdays({..._days}),
                duration: _duration,
                windows: [_window],
                preferred: _fixed ? _time : null,
                clearPreferred: !_fixed,
                perDay: 1,
                asFrame: _pomodoro,
                steps: _pomodoro ? pomodoroSteps(_duration) : const [],
                extra: {
                  'subjects': _subjects,
                  'plan': {
                    for (final e in _plan.entries)
                      if (_days.contains(e.key)) '${e.key}': e.value,
                  },
                  'review': _review,
                  'holidayOff': _holidayOff,
                },
              ),
            ),
      children: [
        const FieldLabel('موادك'),
        if (_subjects.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (k, s) in _subjects.indexed)
                InputChip(label: Text(s), onDeleted: () => _removeSubject(k)),
            ],
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _new,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _addSubject(),
                decoration: const InputDecoration(
                  hintText: 'أضف مادة: رياضيات، علوم، إنجليزي…',
                  isDense: true,
                ),
              ),
            ),
            IconButton(
              onPressed: _addSubject,
              icon: Icon(Icons.add_circle_outline, color: c.accent),
            ),
          ],
        ),
        SettingGroup(
          children: [
            SettingRow(
              label: 'أيام المذاكرة',
              value: weekdaysLabel(_days),
              onTap: () async {
                final d = await pickWeekdays(
                  context,
                  initial: _days,
                  title: 'أيام المذاكرة',
                );
                if (d != null) setState(() => _days = d);
              },
            ),
            SettingRow(
              label: 'الوقت',
              value: _fixed ? fmtTime(_time) : _window.label,
              hint: _fixed ? 'وقت محدد تختاره أنت' : 'فترة مفضلة',
              onTap: () async {
                final w = await pickWhen(
                  context,
                  initial: WhenChoice(
                    window: _window,
                    exact: _fixed ? _time : null,
                  ),
                  windows: const [
                    Window.afterFajr,
                    Window.morning,
                    Window.afternoon,
                    Window.night,
                  ],
                  exactDefault: _time,
                );
                if (w == null) return;
                setState(() {
                  _fixed = w.isExact;
                  if (w.isExact) {
                    _time = w.exact!;
                  } else {
                    _window = w.window;
                  }
                });
              },
            ),
            SettingRow(
              label: 'مدة الجلسة',
              value: fmtDuration(_duration),
              onTap: () async {
                final v = await pickDurationRow(
                  context,
                  initial: _duration,
                  title: 'مدة الجلسة',
                  options: const [30, 45, 60, 90, 120],
                );
                if (v != null) setState(() => _duration = v);
              },
            ),
            if (_subjects.length > 1 && _days.isNotEmpty)
              SettingRow(
                label: 'توزيع المواد',
                value: _pinned == 0
                    ? 'بالدور'
                    : countOf(
                        _pinned,
                        'يوم ثابت',
                        'أيام ثابتة',
                        two: 'يومين ثابتة',
                      ),
                onTap: _pickPlan,
              ),
            SettingRow(
              label: 'المراجعة قبل الاختبار',
              value: _reviewLabel(_review),
              onTap: () async {
                final n = await pickOne<int>(
                  context,
                  title: 'أبدأ المراجعة قبل الاختبار بـ',
                  values: const [2, 3, 5, 7],
                  label: _reviewLabel,
                  selected: _review,
                );
                if (n != null) setState(() => _review = n);
              },
            ),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('قسّمها 25 دقيقة واستراحة 5'),
          subtitle: const Text('تظهر الخطوات داخل البطاقة'),
          value: _pomodoro,
          onChanged: (v) => setState(() => _pomodoro = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('توقف في العطل والإجازات'),
          value: _holidayOff,
          onChanged: (v) => setState(() => _holidayOff = v),
        ),
        const SizedBox(height: 4),
        Text(
          'الاختبارات والواجبات تضيفها من «مذاكرتي».',
          style: T.meta.copyWith(color: c.muted),
        ),
      ],
    );
  }
}

/// يفتح إعداد المذاكرة (يضيفه لو ما هو موجود).
Future<void> openStudySetup(BuildContext context, WidgetRef ref) async {
  final today = ref.read(todayProvider);
  final rule = studyRuleOf(ref.read(engineProvider), today);
  if (rule == null) return addOrEditLibraryEntry(context, ref, studyKey);
  final cfg = await editRuleConfig(
    context,
    rule.config,
    weekend: ref.read(appDataProvider).profile?.weekend ?? const {5, 6},
  );
  if (cfg == null || !context.mounted) return;
  await saveWithPreview(context, ref, rule, cfg, key: rule.key);
}

// ---------------------------------------------------------------------------
// إضافة اختبار أو واجب.
// ---------------------------------------------------------------------------

Widget _subjectPicker(
  List<String> subjects,
  TextEditingController ctl,
  StateSetter set,
) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    if (subjects.isNotEmpty) ...[
      ChoiceChips<String>(
        values: subjects,
        label: (s) => s,
        selected: (s) => s == ctl.text.trim(),
        onSelected: (s) => set(() => ctl.text = s),
      ),
      const SizedBox(height: 8),
    ],
    TextField(
      controller: ctl,
      onChanged: (_) => set(() {}),
      decoration: const InputDecoration(hintText: 'اسم المادة', isDense: true),
    ),
  ],
);

Widget dayButton(
  BuildContext context,
  String label,
  Day value,
  Day today,
  ValueChanged<Day> on,
) {
  final c = context.c;
  return InkWell(
    borderRadius: BorderRadius.circular(R.md),
    onTap: () async {
      final d = await pickDay(
        context,
        from: today,
        days: 365,
        initial: value,
        title: label,
      );
      if (d != null) on(d);
    },
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(R.md),
        border: Border.all(color: c.line),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: T.body.copyWith(color: c.ink2)),
          ),
          Text(
            fmtDayLong(value),
            style: T.body.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 6),
          Icon(Icons.calendar_today_outlined, size: 18, color: c.muted),
        ],
      ),
    ),
  );
}

Future<void> _deleteExam(WidgetRef ref, String id) async {
  final ctrl = ref.read(appDataProvider.notifier);
  final meta = ref.read(appDataProvider).meta;
  for (final k in meta.keys.toList()) {
    if (!k.startsWith('study.rev.')) continue;
    if (_json(meta[k])?['e'] != id) continue;
    final revId = k.substring('study.rev.'.length);
    await ctrl.deleteOneOff(revId);
    await ctrl.deleteMeta(k);
  }
  await ctrl.deleteOneOff(id);
  await ctrl.deleteMeta(examMetaKey(id));
  await ctrl.deleteMeta(beforeKeyForOneOff(id));
}

/// يحط جلسات مراجعة في الأيام اللي قبل الاختبار وما فيها مذاكرة.
Future<int> _addReviews(WidgetRef ref, StudyExam ex) async {
  final engine = ref.read(engineProvider);
  final today = ref.read(todayProvider);
  final rule = studyRuleOf(engine, today);
  final c = rule?.config;
  final cfg = c is FlexConfig ? c : null;
  final ctrl = ref.read(appDataProvider.notifier);
  var n = 0;
  for (var k = 1; k <= reviewDaysOf(cfg); k++) {
    final d = ex.date.add(-k);
    if (d.isBefore(today)) continue;
    final hasStudy =
        rule != null &&
        engine
            .day(d)
            .items
            .any((i) => i.ruleKey == rule.key && i.oneOffId == null);
    if (hasStudy) continue;
    final id = newId();
    await ctrl.addOneOff(
      OneOff(
        id: id,
        kind: OneOffKind.habitSession,
        title: 'مراجعة ${ex.subject}',
        date: d,
        duration: cfg?.duration ?? 45,
        window: cfg?.windows.firstOrNull ?? Window.afternoon,
        preferred: cfg?.preferred,
        habitKey: rule?.key,
        icon: 'course',
      ),
    );
    await ctrl.setMeta(
      revMetaKey(id),
      jsonEncode({'e': ex.o.id, 's': ex.subject}),
    );
    n++;
  }
  return n;
}

Future<void> showExamSheet(
  BuildContext context,
  WidgetRef ref, {
  StudyExam? edit,
}) async {
  final today = ref.read(todayProvider);
  final engine = ref.read(engineProvider);
  final subjects = subjectsOf(studyRuleOf(engine, today)?.config);
  final subject = TextEditingController(text: edit?.subject ?? '');
  final lessons = TextEditingController(text: edit?.lessons ?? '');
  var date = edit?.date ?? today.add(7);
  var time = edit?.o.start ?? 8 * 60;
  var before = edit == null
      ? 1
      : beforeDaysOf(
          ref.read(appDataProvider).meta,
          beforeKeyForOneOff(edit.o.id),
        );
  final key = GlobalKey();
  final result = await showAppSheet<String>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => FormSheet(
        title: edit == null ? 'اختبار جديد' : 'الاختبار',
        subtitle: 'نحط لك مراجعة قبله، ونذكّرك',
        saveLabel: 'احفظ',
        needs: [
          if (subject.text.trim().isEmpty)
            Need(key, 'المادة', action: 'اختر المادة'),
        ],
        onSave: subject.text.trim().isEmpty
            ? null
            : () => Navigator.pop(ctx, 'save'),
        trailing: edit == null
            ? null
            : IconButton(
                tooltip: 'احذف الاختبار',
                onPressed: () => Navigator.pop(ctx, 'delete'),
                icon: Icon(Icons.delete_outline, color: Colors.red.shade400),
              ),
        children: [
          FieldLabel('المادة', key: key),
          _subjectPicker(subjects, subject, set),
          SettingGroup(
            children: [
              SettingRow(
                label: 'يوم الاختبار',
                value: fmtDayLong(date),
                onTap: () async {
                  final d = await pickDay(
                    ctx,
                    from: today,
                    days: 365,
                    initial: date,
                    title: 'يوم الاختبار',
                  );
                  if (d != null) set(() => date = d);
                },
              ),
              SettingRow(
                label: 'الساعة',
                value: fmtTime(time),
                onTap: () async {
                  final t = await pickTime(ctx, initial: time, title: 'الساعة');
                  if (t != null) set(() => time = t);
                },
              ),
              RemindBeforeRow(
                value: before,
                onChanged: (v) => set(() => before = v),
              ),
            ],
          ),
          const FieldLabel('الدروس المطلوبة (اختياري)'),
          TextField(
            controller: lessons,
            decoration: const InputDecoration(
              hintText: 'مثل: الفصل 2 و3',
              isDense: true,
            ),
          ),
        ],
      ),
    ),
  );
  final s = subject.text.trim();
  final l = lessons.text.trim();
  Future<void>.delayed(const Duration(seconds: 1), () {
    subject.dispose();
    lessons.dispose();
  });
  if (result == null || !context.mounted) return;
  if (result == 'delete') {
    await _deleteExam(ref, edit!.o.id);
    if (context.mounted) toast(context, 'حذفنا الاختبار ومراجعاته');
    return;
  }
  final ctrl = ref.read(appDataProvider.notifier);
  if (edit != null) await _deleteExam(ref, edit.o.id);
  final id = newId();
  final o = OneOff(
    id: id,
    kind: OneOffKind.event,
    title: 'اختبار $s',
    date: date,
    start: time,
    duration: 60,
    icon: 'exam',
    note: l.isEmpty ? null : l,
  );
  await ctrl.addOneOff(o);
  await ctrl.setMeta(examMetaKey(id), jsonEncode({'s': s, 'l': l}));
  await setBeforeDays(ref, beforeKeyForOneOff(id), before);
  final n = await _addReviews(ref, StudyExam(o, s, l));
  if (context.mounted) {
    toast(
      context,
      n == 0
          ? 'انضاف الاختبار، وجلساتك قبله تصير مراجعة $s'
          : nums('انضاف الاختبار و$n جلسة مراجعة قبله'),
    );
  }
}

Future<void> showHomeworkSheet(
  BuildContext context,
  WidgetRef ref, {
  Homework? edit,
}) async {
  final today = ref.read(todayProvider);
  final subjects = subjectsOf(
    studyRuleOf(ref.read(engineProvider), today)?.config,
  );
  final subject = TextEditingController(text: edit?.subject ?? '');
  final what = TextEditingController(text: edit?.what ?? '');
  var due = edit?.due ?? today.next;
  final key = GlobalKey();
  final result = await showAppSheet<String>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => FormSheet(
        title: edit == null ? 'واجب جديد' : 'الواجب',
        subtitle: 'يظهر في يومك قبل التسليم بيوم',
        saveLabel: 'احفظ',
        needs: [
          if (subject.text.trim().isEmpty)
            Need(key, 'المادة', action: 'اختر المادة'),
        ],
        onSave: subject.text.trim().isEmpty
            ? null
            : () => Navigator.pop(ctx, 'save'),
        trailing: edit == null
            ? null
            : IconButton(
                tooltip: 'احذف الواجب',
                onPressed: () => Navigator.pop(ctx, 'delete'),
                icon: Icon(Icons.delete_outline, color: Colors.red.shade400),
              ),
        children: [
          FieldLabel('المادة', key: key),
          _subjectPicker(subjects, subject, set),
          const FieldLabel('وش الواجب؟ (اختياري)'),
          TextField(
            controller: what,
            decoration: const InputDecoration(
              hintText: 'مثل: حل تمارين صفحة 40',
              isDense: true,
            ),
          ),
          const FieldLabel('التسليم'),
          dayButton(ctx, 'يوم التسليم', due, today, (d) => set(() => due = d)),
        ],
      ),
    ),
  );
  final s = subject.text.trim();
  final w = what.text.trim();
  Future<void>.delayed(const Duration(seconds: 1), () {
    subject.dispose();
    what.dispose();
  });
  if (result == null || !context.mounted) return;
  final ctrl = ref.read(appDataProvider.notifier);
  if (edit != null) {
    await ctrl.deleteOneOff(edit.o.id);
    await ctrl.deleteMeta(hwMetaKey(edit.o.id));
  }
  if (result == 'delete') {
    if (context.mounted) toast(context, 'حذفنا الواجب');
    return;
  }
  final id = newId();
  final workDay = due.isAfter(today) ? due.add(-1) : due;
  await ctrl.addOneOff(
    OneOff(
      id: id,
      kind: OneOffKind.task,
      title: w.isEmpty ? 'واجب $s' : 'واجب $s: $w',
      date: workDay,
      duration: 30,
      window: Window.afternoon,
      icon: 'homework',
      note: 'التسليم ${fmtDayShort(due)}',
    ),
  );
  await ctrl.setMeta(
    hwMetaKey(id),
    jsonEncode({'s': s, 'w': w, 'due': due.key}),
  );
  if (context.mounted) {
    toast(context, 'انضاف الواجب ليوم ${fmtDayShort(workDay)}');
  }
}

// ---------------------------------------------------------------------------
// «مذاكرتي»: الخطة، الاختبارات، الواجبات، وأسبوعك.
// ---------------------------------------------------------------------------

class StudyHubPage extends ConsumerWidget {
  const StudyHubPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final data = ref.watch(appDataProvider);
    final engine = ref.watch(engineProvider);
    final today = ref.watch(todayProvider);
    final rule = studyRuleOf(engine, today);
    final cfg = rule?.config is FlexConfig ? rule!.config as FlexConfig : null;
    final subjects = subjectsOf(cfg);
    final exams = examsOf(data).where((e) => !e.date.isBefore(today)).toList();
    final hw = homeworkOf(data)
        .where((h) => !h.due.isBefore(today) || !_oneOffDone(engine, h.o))
        .toList();
    final sessions = studySessions(data);
    final weekStart = today.add(-((today.weekday - weekOrder.first + 7) % 7));
    final week = sessions.where((s) => !s.date.isBefore(weekStart)).toList();
    final bySubject = <String, int>{};
    for (final s in week) {
      bySubject[s.subject] = (bySubject[s.subject] ?? 0) + s.minutes;
    }
    final total = bySubject.values.fold(0, (a, b) => a + b);
    final maxMin = bySubject.values.fold(1, (a, b) => a > b ? a : b);

    Widget section(String t, {Widget? action}) => Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(t, style: T.section.copyWith(color: c.ink)),
          ),
          ?action,
        ],
      ),
    );

    String planLine(FlexConfig f) {
      final days = switch (f.recurrence) {
        Weekdays(:final days) => fmtWeekdays(days),
        TimesPerWeek(:final n) => nums('$n أيام بالأسبوع'),
        _ => '',
      };
      final when = f.preferred != null
          ? 'الساعة ${fmtTime(f.preferred!)}'
          : (f.windows.firstOrNull ?? Window.any).label;
      return nums('$days · $when · ${fmtDurShort(f.duration)}');
    }

    return Scaffold(
      appBar: AppBar(title: const Text('مذاكرتي')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          MCard(
            onTap: () => openStudySetup(context, ref),
            child: Row(
              children: [
                IconSquare(iconFor('course')),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        cfg == null ? 'جهّز مذاكرتك' : 'خطة المذاكرة',
                        style: T.cardTitle,
                      ),
                      Text(
                        cfg == null ? 'موادك، أيامك، ووقتك' : planLine(cfg),
                        style: T.meta.copyWith(color: c.muted),
                      ),
                      if (subjects.isNotEmpty)
                        Text(
                          subjects.join('، '),
                          style: T.meta.copyWith(color: c.ink2),
                        ),
                      if (cfg != null && subjects.isEmpty)
                        Text(
                          'أضف موادك عشان نوزّعها على أيامك',
                          style: T.meta.copyWith(color: c.accent),
                        ),
                    ],
                  ),
                ),
                EnterChevron(color: c.muted),
              ],
            ),
          ),
          section(
            'الاختبارات',
            action: TextButton.icon(
              onPressed: () => showExamSheet(context, ref),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('أضف اختبار'),
            ),
          ),
          if (exams.isEmpty)
            Text(
              'ما فيه اختبارات جاية. أضف اختبارك ونحط لك مراجعة قبله.',
              style: T.meta.copyWith(color: c.muted),
            ),
          for (final e in exams)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: MCard(
                onTap: () => showExamSheet(context, ref, edit: e),
                child: Row(
                  children: [
                    IconSquare(iconFor('exam')),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(e.subject, style: T.cardTitle),
                          Text(
                            nums(
                              '${fmtDayLong(e.date)}'
                              '${e.o.start == null ? '' : ' · ${fmtTime(e.o.start!)}'}',
                            ),
                            style: T.meta.copyWith(color: c.muted),
                          ),
                          if (e.lessons.isNotEmpty)
                            Text(
                              e.lessons,
                              style: T.meta.copyWith(color: c.ink2),
                            ),
                        ],
                      ),
                    ),
                    Text(
                      daysLeftLabel(e.date.difference(today)),
                      style: T.label.copyWith(
                        color: e.date.difference(today) <= 2
                            ? c.accent
                            : c.ink2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          section(
            'الواجبات',
            action: TextButton.icon(
              onPressed: () => showHomeworkSheet(context, ref),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('أضف واجب'),
            ),
          ),
          if (hw.isEmpty)
            Text(
              'ما عندك واجبات. أضف الواجب ويطلع لك قبل تسليمه بيوم.',
              style: T.meta.copyWith(color: c.muted),
            ),
          for (final h in hw)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: MCard(
                onTap: () => showHomeworkSheet(context, ref, edit: h),
                child: Row(
                  children: [
                    Icon(
                      _oneOffDone(engine, h.o)
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      color: _oneOffDone(engine, h.o) ? c.good : c.muted,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            h.what.isEmpty
                                ? h.subject
                                : '${h.subject}: ${h.what}',
                            style: T.cardTitle,
                          ),
                          Text(
                            'التسليم ${fmtDayLong(h.due)}',
                            style: T.meta.copyWith(color: c.muted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          section('أسبوعك'),
          if (bySubject.isEmpty)
            Text(
              'لما تضغط «تمّ» على جلسة وتضيف تفاصيلها، تشوف هنا وقتك لكل مادة.',
              style: T.meta.copyWith(color: c.muted),
            )
          else ...[
            Text(
              nums('${fmtDurShort(total)} مذاكرة هذا الأسبوع'),
              style: T.cardTitle,
            ),
            const SizedBox(height: 8),
            for (final e
                in (bySubject.entries.toList()
                  ..sort((a, b) => b.value.compareTo(a.value))))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    SizedBox(
                      width: 90,
                      child: Text(e.key, style: T.meta, maxLines: 1),
                    ),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: e.value / maxMin,
                          minHeight: 8,
                          backgroundColor: c.line,
                          color: c.accent,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      fmtDurShort(e.value),
                      style: T.meta.copyWith(color: c.ink2),
                    ),
                  ],
                ),
              ),
          ],
          if (sessions.isNotEmpty) ...[
            section('آخر جلساتك'),
            for (final s in sessions.take(8))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    SizedBox(
                      width: 64,
                      child: Text(
                        fmtDayShort(s.date),
                        style: T.meta.copyWith(color: c.muted),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        [
                          s.subject,
                          if (s.log != null && s.log!.lesson.isNotEmpty)
                            s.log!.lesson,
                          if (s.log?.level case final lv?
                              when lv >= 0 && lv < 3)
                            _levels[lv],
                        ].join(' · '),
                        style: T.meta,
                      ),
                    ),
                    Text(
                      s.minutes > 0 ? fmtDurShort(s.minutes) : '',
                      style: T.meta.copyWith(color: c.ink2),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// صف في «سجلّاتي» يفتح «مذاكرتي».
class StudyLogRow extends ConsumerWidget {
  const StudyLogRow({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final data = ref.watch(appDataProvider);
    if (studyRuleKeyOf(data) == null && examsOf(data).isEmpty) {
      return const SizedBox.shrink();
    }
    final sessions = studySessions(data);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: MCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        onTap: () => pushPage(context, const StudyHubPage()),
        child: Row(
          children: [
            IconSquare(iconFor('course')),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('مذاكرتي', style: T.cardTitle),
                  Text(
                    sessions.isEmpty
                        ? 'المواد والاختبارات والواجبات'
                        : nums(
                            '${sessions.length} جلسة · آخرها ${fmtDayShort(sessions.first.date)}',
                          ),
                    style: T.meta.copyWith(color: c.muted),
                  ),
                ],
              ),
            ),
            EnterChevron(color: c.muted),
          ],
        ),
      ),
    );
  }
}
