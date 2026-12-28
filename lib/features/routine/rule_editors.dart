import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/pickers.dart';
import '../../core/setting_row.dart';
import '../../core/icons.dart';
import '../meds/meds.dart' show MedsScreen;
import 'sport_plan.dart' show SportSetupPage;
import 'study.dart' show StudySetupPage, isStudyConfig;
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../settings/settings_screen.dart' show PrayerTimesPage, pushPage;
import '../../state/providers.dart';
import '../../core/app_sheet.dart';

/// يفتح محرر القاعدة المناسب ويعيد الإعداد الجديد، أو null عند الإلغاء.
Future<RuleConfig?> editRuleConfig(
  BuildContext context,
  RuleConfig initial, {
  Set<int> weekend = const {5, 6},
}) {
  final Widget page = switch (initial) {
    WorkConfig() => _WorkEditor(initial: initial, weekend: weekend),
    KidConfig() => _KidEditor(initial: initial, weekend: weekend),
    ClassConfig() => _ClassEditor(initial: initial),
    FlexConfig(:final companion) when companion => FastListenPage(
      listen: initial,
      listenFirst: true,
      lockMode: true,
    ),
    FlexConfig(:final category, :final icon, :final title)
        when category == 'sport' || (icon == 'sport' && title == 'الرياضة') =>
      SportSetupPage(initial: initial),
    FlexConfig() when isStudyConfig(initial) => StudySetupPage(
      initial: initial,
    ),
    FlexConfig() => _FlexEditor(initial: initial),
    PrayersConfig() => _PrayersEditor(initial: initial),
    AdhkarConfig() => _AdhkarEditor(initial: initial),
    RemindersConfig() => _RemindersEditor(initial: initial),
    SavingsConfig() => _SavingsEditor(initial: initial),
    HealthConfig() => _HealthEditor(initial: initial),
    MotherConfig() => _MotherEditor(initial: initial),
    FastingConfig() => FastingEditor(initial: initial),
    MedsConfig() => const MedsScreen(),
  };
  return Navigator.of(context).push<RuleConfig>(
    MaterialPageRoute(builder: (_) => page, fullscreenDialog: true),
  );
}

Set<int> workdays(Set<int> weekend) => {
  for (final d in weekOrder)
    if (!weekend.contains(d)) d,
};

class _EditorScaffold extends StatelessWidget {
  const _EditorScaffold({
    required this.title,
    required this.children,
    required this.onSave,
    this.canSave = true,
    this.needs = const [],
  });
  final String title;
  final List<Widget> children;
  final VoidCallback onSave;
  final bool canSave;
  final List<Need> needs;

  /// زر «احفظ» ثابت فوق الكيبورد، ويوديك للناقص.
  @override
  Widget build(BuildContext context) => FormPage(
    title: title,
    saveLabel: 'احفظ',
    onSave: canSave ? onSave : null,
    needs: needs,
    children: children,
  );
}

// ---------------------------------------------------------------------------
// الدوام: نمط جاهز، ولكل يوم فترة، والاستراحة فجوة متاحة.
// ---------------------------------------------------------------------------

class _WorkEditor extends StatefulWidget {
  const _WorkEditor({required this.initial, required this.weekend});
  final WorkConfig initial;
  final Set<int> weekend;
  @override
  State<_WorkEditor> createState() => _WorkEditorState();
}

class _WorkEditorState extends State<_WorkEditor> {
  late WorkPattern _pattern = widget.initial.pattern;
  late Map<int, WorkPeriod> _days = {
    for (final e in widget.initial.days.entries)
      if (e.value.isNotEmpty) e.key: e.value.first,
  };
  late bool _same =
      _days.values.map((p) => '${p.start}-${p.end}').toSet().length <= 1;
  late WorkPeriod _base =
      _days.values.firstOrNull ??
      const WorkPeriod(450, 960, breakStart: 720, breakEnd: 750);
  late bool _break = _base.hasBreak;
  late bool _flexible = widget.initial.flexible;
  late int _flexMinutes = widget.initial.flexMinutes;
  late int _arriveFrom = widget.initial.arriveFrom;
  late int _arriveTo = widget.initial.arriveTo;
  late int _flexBreak = widget.initial.breakMinutes;
  late CommuteMode _commute = widget.initial.commute;
  late int _commuteTo = widget.initial.commuteTo;
  late int _commuteBack = widget.initial.commuteBack;
  late bool _follow = widget.initial.leaveFollowsArrive;

  void _applyPattern(WorkPattern p) {
    final base = switch (p) {
      WorkPattern.morning => const WorkPeriod(
        450,
        960,
        breakStart: 720,
        breakEnd: 750,
      ),
      WorkPattern.evening => const WorkPeriod(
        14 * 60,
        22 * 60,
        breakStart: 18 * 60,
        breakEnd: 18 * 60 + 30,
      ),
      WorkPattern.night => const WorkPeriod(22 * 60, 6 * 60),
      WorkPattern.custom => _base,
    };
    setState(() {
      _pattern = p;
      _base = base;
      _break = base.hasBreak;
      final ds = _days.isEmpty ? workdays(widget.weekend) : _days.keys.toSet();
      _days = {for (final d in ds) d: base};
      _same = true;
    });
  }

  WorkPeriod _withBreak(WorkPeriod p) => WorkPeriod(
    p.start,
    p.end,
    breakStart: _break ? (_base.breakStart ?? p.start + 240) : null,
    breakEnd: _break ? (_base.breakEnd ?? p.start + 270) : null,
  );

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return _EditorScaffold(
      title: 'الدوام',
      canSave: _days.isNotEmpty,
      onSave: () => Navigator.pop(
        context,
        WorkConfig(
          title: widget.initial.title,
          pattern: _pattern,
          days: {
            for (final e in _days.entries)
              e.key: [_withBreak(_same ? _base : e.value)],
          },
          flexible: _flexible,
          flexMinutes: _flexMinutes,
          arriveFrom: _arriveFrom,
          arriveTo: _arriveTo,
          breakMinutes: _flexBreak,
          commute: _commute,
          commuteTo: _commute == CommuteMode.none ? 0 : _commuteTo,
          commuteBack: _commute == CommuteMode.none ? 0 : _commuteBack,
          leaveFollowsArrive: !_flexible && _follow,
        ),
      ),
      children: [
        SettingGroup(
          children: [
            SettingRow(
              label: 'نوع الدوام',
              value: _flexible ? 'مرن' : 'ثابت',
              hint: _flexible ? 'توصل بين وقتين وتكمل ساعاتك' : null,
              onTap: () async {
                final v = await pickOne<bool>(
                  context,
                  title: 'نوع الدوام',
                  subtitle: 'الثابت له وقت بداية ونهاية، والمرن توصل بين وقتين',
                  values: const [false, true],
                  label: (v) => v ? 'مرن' : 'ثابت',
                  selected: _flexible,
                );
                if (v != null) setState(() => _flexible = v);
              },
            ),
            if (!_flexible)
              SettingRow(
                label: 'النمط',
                value: _pattern.label,
                onTap: () async {
                  final v = await pickOne<WorkPattern>(
                    context,
                    title: 'النمط',
                    values: WorkPattern.values,
                    label: (p) => p.label,
                    selected: _pattern,
                  );
                  if (v != null) _applyPattern(v);
                },
              ),
            SettingRow(
              label: 'أيام الدوام',
              value: weekdaysLabel(_days.keys.toSet()),
              onTap: () async {
                final v = await pickWeekdays(
                  context,
                  initial: _days.keys.toSet(),
                  title: 'أيام الدوام',
                );
                if (v != null) {
                  setState(
                    () => _days = {for (final d in v) d: _days[d] ?? _base},
                  );
                }
              },
            ),
            if (!_flexible)
              SettingRow(
                label: 'لو تأخرت',
                value: _follow ? 'الخروج يتبع وصولك' : 'الخروج ثابت',
                hint: _follow
                    ? 'لو وصلت متأخر، تطلع متأخر بنفس الفرق'
                    : 'تطلع على وقتك مهما وصلت',
                onTap: () async {
                  final v = await pickOne<bool>(
                    context,
                    title: 'لو تأخرت أو بكّرت',
                    subtitle:
                        'تكمل ساعاتك من وقت ما تضغط «داومت»، أو تطلع على وقتك',
                    values: const [true, false],
                    label: (v) => v ? 'الخروج يتبع وصولي' : 'الخروج ثابت',
                    selected: _follow,
                  );
                  if (v != null) setState(() => _follow = v);
                },
              ),
          ],
        ),
        if (_flexible) ..._flexFields(c) else ..._fixedFields(c),
        ..._commuteFields(c),
      ],
    );
  }

  static const _commuteMinutes = [10, 15, 20, 30, 45, 60];

  List<Widget> _commuteFields(MColors c) => [
    SettingGroup(
      children: [
        SettingRow(
          label: 'كيف تروح؟',
          value: _commute.label,
          onTap: () async {
            final m = await pickOne<CommuteMode>(
              context,
              title: 'كيف تروح؟',
              values: const [
                CommuteMode.drive,
                CommuteMode.ride,
                CommuteMode.walk,
                CommuteMode.none,
              ],
              label: (m) => m.label,
              selected: _commute,
            );
            if (m == null) return;
            setState(() {
              _commute = m;
              if (m != CommuteMode.none) {
                if (_commuteTo == 0) _commuteTo = 20;
                if (_commuteBack == 0) _commuteBack = _commuteTo;
              }
            });
          },
        ),
        if (_commute != CommuteMode.none) ...[
          SettingRow(
            label: 'الطريق للدوام',
            value: fmtDuration(_commuteTo),
            onTap: () async {
              final m = await pickDurationRow(
                context,
                initial: _commuteTo,
                title: 'كم ياخذ الطريق للدوام؟',
                options: _commuteMinutes,
              );
              if (m == null) return;
              setState(() {
                if (_commuteBack == _commuteTo) _commuteBack = m;
                _commuteTo = m;
              });
            },
          ),
          SettingRow(
            label: 'والرجعة',
            value: fmtDuration(_commuteBack),
            onTap: () async {
              final m = await pickDurationRow(
                context,
                initial: _commuteBack,
                title: 'كم تاخذ الرجعة؟',
                options: _commuteMinutes,
              );
              if (m != null) setState(() => _commuteBack = m);
            },
          ),
        ],
      ],
    ),
    if (_commute != CommuteMode.none)
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          'نحجز الطريق قبل الدوام وبعده، وننبهك «اطلع الحين» على الوقت.',
          style: TextStyle(color: c.muted, fontSize: 12),
        ),
      ),
  ];

  List<Widget> _flexFields(MColors c) => [
    SettingGroup(
      children: [
        SettingRow(
          label: 'ساعات الدوام',
          value: nums('${_flexMinutes ~/ 60} ساعات باليوم'),
          onTap: () async {
            final m = await pickOne<int>(
              context,
              title: 'ساعات الدوام باليوم',
              values: const [360, 420, 480, 540, 600],
              label: (m) => nums('${m ~/ 60} ساعات'),
              selected: _flexMinutes,
            );
            if (m != null) setState(() => _flexMinutes = m);
          },
        ),
        SettingRow(
          label: 'الاستراحة',
          value: _flexBreak == 0 ? 'بدون' : fmtDuration(_flexBreak),
          hint: 'ما تنحسب من الساعات',
          onTap: () async {
            final m = await pickOne<int>(
              context,
              title: 'الاستراحة',
              subtitle: 'الاستراحة ما تنحسب من الساعات',
              values: const [0, 15, 30, 60],
              label: (m) => m == 0 ? 'بدون' : fmtDuration(m),
              selected: _flexBreak,
            );
            if (m != null) setState(() => _flexBreak = m);
          },
        ),
      ],
    ),
    const FieldLabel('توصل عادةً بين'),
    TimeRangeField(
      compact: true,
      start: _arriveFrom,
      end: _arriveTo,
      onChanged: (s, e) => setState(() {
        _arriveFrom = s;
        _arriveTo = e;
      }),
    ),
    Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(
        'قبل ما توصل نحجز الدوام على وقتك المعتاد (نتعلمه من آخر أسبوعين). '
        'تضغط «وصلت» ويتحسب وقت طلعتك.',
        style: TextStyle(color: c.muted, fontSize: 12),
      ),
    ),
  ];

  List<Widget> _fixedFields(MColors c) => [
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('نفس الوقت لكل الأيام'),
      value: _same,
      onChanged: (v) => setState(() {
        _same = v;
        _pattern = WorkPattern.custom;
      }),
    ),
    if (_same) ...[
      TimeRangeField(
        compact: true,
        start: _base.start,
        end: _base.end,
        onChanged: (s, e) => setState(
          () => _base = WorkPeriod(
            s,
            e,
            breakStart: _base.breakStart,
            breakEnd: _base.breakEnd,
          ),
        ),
      ),
    ] else
      for (final d in weekOrder.where(_days.containsKey)) ...[
        FieldLabel(arabicWeekdays[d]!),
        TimeRangeField(
          compact: true,
          start: _days[d]!.start,
          end: _days[d]!.end,
          onChanged: (s, e) => setState(() => _days[d] = WorkPeriod(s, e)),
        ),
      ],
    if ((_same ? _base : _days.values.firstOrNull)?.crossesMidnight ?? false)
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          'الوردية تعبر منتصف الليل. ننام بعدها 7 ساعات تبدأ بعد نصف ساعة من نهايتها.',
          style: TextStyle(color: c.ink2, fontSize: 12.5),
        ),
      ),
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('استراحة'),
      subtitle: const Text('فجوة متاحة داخل الدوام، نحط فيها أشياء قصيرة'),
      value: _break,
      onChanged: (v) => setState(() {
        _break = v;
        if (v && !_base.hasBreak) {
          _base = WorkPeriod(
            _base.start,
            _base.end,
            breakStart: _base.start + 270,
            breakEnd: _base.start + 300,
          );
        }
      }),
    ),
    if (_break)
      TimeRangeField(
        compact: true,
        start: _base.breakStart ?? 720,
        end: _base.breakEnd ?? 750,
        onChanged: (s, e) => setState(
          () => _base = WorkPeriod(
            _base.start,
            _base.end,
            breakStart: s,
            breakEnd: e,
          ),
        ),
      ),
    Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(
        'الدوام يحجز الوقت فقط. الحضور اختياري وخارج نسبة الإنجاز.',
        style: TextStyle(color: c.muted, fontSize: 12),
      ),
    ),
  ];
}

// ---------------------------------------------------------------------------
// توصيل واستلام
// ---------------------------------------------------------------------------

class _KidEditor extends StatefulWidget {
  const _KidEditor({required this.initial, required this.weekend});
  final KidConfig initial;
  final Set<int> weekend;
  @override
  State<_KidEditor> createState() => _KidEditorState();
}

class _KidEditorState extends State<_KidEditor> {
  late final _name = TextEditingController(text: widget.initial.child);
  late final _place = TextEditingController(text: widget.initial.place ?? '');
  late Set<int> _days = widget.initial.days.isEmpty
      ? workdays(widget.weekend)
      : widget.initial.days.keys.toSet();
  late int? _drop =
      widget.initial.days.values.firstOrNull?.drop ??
      (widget.initial.days.isEmpty ? 6 * 60 + 45 : null);
  late int? _pick =
      widget.initial.days.values.firstOrNull?.pick ??
      (widget.initial.days.isEmpty ? 13 * 60 : null);
  late int _trip = widget.initial.trip;

  @override
  void dispose() {
    _name.dispose();
    _place.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _EditorScaffold(
    title: 'توصيل واستلام',
    canSave:
        _name.text.trim().isNotEmpty &&
        _days.isNotEmpty &&
        (_drop != null || _pick != null),
    onSave: () => Navigator.pop(
      context,
      KidConfig(
        child: _name.text.trim(),
        place: _place.text.trim().isEmpty ? null : _place.text.trim(),
        trip: _trip,
        days: {for (final d in _days) d: KidDay(drop: _drop, pick: _pick)},
      ),
    ),
    children: [
      const FieldLabel('اسم الطفل'),
      TextField(
        controller: _name,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(hintText: 'مثل: سلمى'),
      ),
      const FieldLabel('المدرسة أو المكان (اختياري)'),
      TextField(controller: _place),
      const SizedBox(height: 12),
      SettingGroup(
        children: [
          SettingRow(
            label: 'الأيام',
            value: weekdaysLabel(_days),
            onTap: () async {
              final v = await pickWeekdays(context, initial: _days);
              if (v != null) setState(() => _days = v);
            },
          ),
          SettingRow(
            label: 'التوصيل',
            value: _drop == null ? 'بدون' : fmtTime(_drop!),
            onTap: () async {
              final v = await pickOptionalTime(
                context,
                title: 'التوصيل',
                onLabel: 'أوصّله',
                initial: _drop,
                fallback: 6 * 60 + 45,
              );
              if (v != null) setState(() => _drop = v.t);
            },
          ),
          SettingRow(
            label: 'الاستلام',
            value: _pick == null ? 'بدون' : fmtTime(_pick!),
            onTap: () async {
              final v = await pickOptionalTime(
                context,
                title: 'الاستلام',
                onLabel: 'أستلمه',
                initial: _pick,
                fallback: 13 * 60,
              );
              if (v != null) setState(() => _pick = v.t);
            },
          ),
          SettingRow(
            label: 'مدة المشوار',
            value: fmtDuration(_trip),
            onTap: () async {
              final v = await pickDurationRow(
                context,
                title: 'مدة المشوار',
                initial: _trip,
                options: const [10, 15, 20, 30, 45, 60],
              );
              if (v != null) setState(() => _trip = v);
            },
          ),
        ],
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// حصة أو نادٍ أو دورة
// ---------------------------------------------------------------------------

class _ClassEditor extends StatefulWidget {
  const _ClassEditor({required this.initial});
  final ClassConfig initial;
  @override
  State<_ClassEditor> createState() => _ClassEditorState();
}

class _ClassEditorState extends State<_ClassEditor> {
  late final _title = TextEditingController(text: widget.initial.title);
  late final _who = TextEditingController(text: widget.initial.who);
  late final _place = TextEditingController(text: widget.initial.place ?? '');
  late CommitmentType _type = widget.initial.type;
  late Set<int> _days = widget.initial.slots.isNotEmpty
      ? widget.initial.slots.keys.toSet()
      : widget.initial.weekdays;
  late int _start = widget.initial.start;
  late int _end = widget.initial.end;

  /// «نفس الوقت كل الأيام» أو فترات لكل يوم (ولو أكثر من فترة).
  late bool _same = widget.initial.slots.isEmpty;
  late final Map<int, List<Slot>> _slots = {
    for (final e in widget.initial.slots.entries) e.key: [...e.value],
  };

  @override
  void dispose() {
    _title.dispose();
    _who.dispose();
    _place.dispose();
    super.dispose();
  }

  List<Slot> _daySlots(int d) => _slots[d] ??= [Slot(_start, _end)];

  bool get _valid {
    if (_title.text.trim().isEmpty || _days.isEmpty) return false;
    if (_same) return _end > _start;
    return _days.every((d) => _daySlots(d).every((s) => s.end > s.start));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return _EditorScaffold(
      title: 'التزام',
      canSave: _valid,
      onSave: () => Navigator.pop(
        context,
        ClassConfig(
          title: _title.text.trim(),
          who: _who.text.trim().isEmpty ? 'أنا' : _who.text.trim(),
          weekdays: _days,
          start: _same ? _start : _daySlots(_days.first).first.start,
          end: _same ? _end : _daySlots(_days.first).first.end,
          place: _place.text.trim().isEmpty ? null : _place.text.trim(),
          type: _type,
          slots: _same
              ? const {}
              : {
                  for (final d in _days)
                    d: ([..._daySlots(d)]
                      ..sort((a, b) => a.start.compareTo(b.start))),
                },
        ),
      ),
      children: [
        const SizedBox(height: 4),
        SettingGroup(
          children: [
            SettingRow(
              label: 'النوع',
              value: _type.label,
              onTap: () async {
                final t = await pickOne<CommitmentType>(
                  context,
                  title: 'النوع',
                  values: CommitmentType.values,
                  label: (t) => t.label,
                  selected: _type,
                );
                if (t == null) return;
                setState(() {
                  final wasDefault =
                      _title.text.trim().isEmpty ||
                      CommitmentType.values.any(
                        (x) => x.defaultTitle == _title.text.trim(),
                      );
                  _type = t;
                  if (wasDefault) _title.text = t.defaultTitle;
                });
              },
            ),
          ],
        ),
        const FieldLabel('الاسم'),
        TextField(
          controller: _title,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: 'مثل: محاضرات الجامعة، نادي، دورة إنجليزي',
          ),
        ),
        const FieldLabel('لمن؟'),
        TextField(
          controller: _who,
          decoration: const InputDecoration(hintText: 'أنا، أو اسم الطفل'),
        ),
        const FieldLabel('المكان أو الرابط (اختياري)'),
        TextField(controller: _place),
        const SizedBox(height: 12),
        SettingGroup(
          children: [
            SettingRow(
              label: 'الأيام',
              value: weekdaysLabel(_days),
              onTap: () async {
                final v = await pickWeekdays(context, initial: _days);
                if (v != null) setState(() => _days = v);
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('نفس الوقت كل الأيام'),
          subtitle: const Text('أطفها لو كل يوم له وقت، أو فيه أكثر من فترة'),
          value: _same,
          onChanged: (v) => setState(() => _same = v),
        ),
        if (_same) ...[
          TimeRangeField(
            start: _start,
            end: _end,
            onChanged: (s, e) => setState(() {
              _start = s;
              _end = e;
            }),
          ),
        ] else
          for (final d in weekOrder.where(_days.contains)) ...[
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 4),
              child: Text(
                arabicWeekdays[d]!,
                style: T.label.copyWith(color: c.muted),
              ),
            ),
            for (var k = 0; k < _daySlots(d).length; k++)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: TimeRangeField(
                        compact: true,
                        start: _daySlots(d)[k].start,
                        end: _daySlots(d)[k].end,
                        onChanged: (s, e) =>
                            setState(() => _slots[d]![k] = Slot(s, e)),
                      ),
                    ),
                    if (k > 0)
                      IconButton(
                        tooltip: 'احذف الفترة',
                        onPressed: () => setState(() => _slots[d]!.removeAt(k)),
                        icon: Icon(Icons.close, color: c.muted),
                      ),
                  ],
                ),
              ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => setState(() {
                  final last = _daySlots(d).last;
                  _slots[d]!.add(
                    Slot(last.end + 15, (last.end + 75).clamp(0, 1439)),
                  );
                }),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('فترة ثانية'),
              ),
            ),
          ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// عادة أو ورد أو وجبة
// ---------------------------------------------------------------------------

enum _RecType { daily, weekdays, perWeek, everyWeeks }

class _FlexEditor extends StatefulWidget {
  const _FlexEditor({required this.initial});
  final FlexConfig initial;
  @override
  State<_FlexEditor> createState() => _FlexEditorState();
}

class _FlexEditorState extends State<_FlexEditor> {
  late final _title = TextEditingController(text: widget.initial.title);
  late final _book = TextEditingController(text: widget.initial.book ?? '');
  late int _duration = widget.initial.duration;
  late _RecType _rec = switch (widget.initial.recurrence) {
    Weekdays() => _RecType.weekdays,
    TimesPerWeek() => _RecType.perWeek,
    EveryWeeks() => _RecType.everyWeeks,
    _ => _RecType.daily,
  };
  late int _everyN = switch (widget.initial.recurrence) {
    EveryWeeks(:final n) => n,
    _ => 2,
  };
  late int _everyWd = switch (widget.initial.recurrence) {
    EveryWeeks(:final weekday) => weekday,
    _ => DateTime.saturday,
  };
  late final _price = TextEditingController(
    text: widget.initial.price == null ? '' : '${widget.initial.price}',
  );
  late final _project = TextEditingController(
    text: widget.initial.subtitle ?? '',
  );
  bool get _isHobby => widget.initial.category == 'hobby';
  late Set<int> _days = switch (widget.initial.recurrence) {
    Weekdays(:final days) => days,
    _ => {...weekOrder},
  };
  late int _n = switch (widget.initial.recurrence) {
    TimesPerWeek(:final n) => n,
    _ => 3,
  };
  late int _perDay = widget.initial.perDay;
  late final List<Window> _windows = [...widget.initial.windows];
  late int? _preferred = widget.initial.preferred;
  late TrackMode _track = widget.initial.track;
  late bool _optional = widget.initial.optional;
  late int? _pages = widget.initial.pages;
  late int _startPage = widget.initial.startPage ?? 1;
  late String _icon = widget.initial.icon;
  late Day? _khatmaBy = widget.initial.khatmaBy;
  late bool _asFrame = widget.initial.asFrame;
  late bool _quiet = widget.initial.quiet;
  late bool _companion = widget.initial.companion;
  late final List<FrameStep> _steps = [...widget.initial.steps];
  final _titleKey = GlobalKey();
  final _titleFocus = FocusNode();

  @override
  void dispose() {
    _title.dispose();
    _titleFocus.dispose();
    _book.dispose();
    _price.dispose();
    _project.dispose();
    super.dispose();
  }

  int? get _priceValue {
    final v = int.tryParse(toLatinDigits(_price.text.trim()));
    return v == null || v <= 0 ? null : v;
  }

  Future<void> _addStep() async {
    final name = TextEditingController();
    var mins = 10;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('خطوة جديدة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: name,
                autofocus: true,
                decoration: const InputDecoration(hintText: 'مثل: تمدد'),
              ),
              const SizedBox(height: 12),
              DurationPicker(
                value: mins,
                options: const [5, 10, 15, 20, 30, 45],
                onChanged: (v) => set(() => mins = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('أضف'),
            ),
          ],
        ),
      ),
    );
    final t = name.text.trim();
    name.dispose();
    if (ok == true && t.isNotEmpty) {
      setState(() => _steps.add(FrameStep(t, mins)));
    }
  }

  double _monthlyTimes() {
    final perWeek = switch (_rec) {
      _RecType.daily => 7.0,
      _RecType.weekdays => _days.length.toDouble(),
      _RecType.perWeek => _n.toDouble(),
      _RecType.everyWeeks => 1 / _everyN,
    };
    return perWeek * _perDay * 30 / 7;
  }

  Window _w(int i) =>
      _windows.isEmpty ? Window.any : _windows[i.clamp(0, _windows.length - 1)];

  String _recLabel() => switch (_rec) {
    _RecType.daily => 'كل يوم',
    _RecType.weekdays =>
      _days.length == 7
          ? 'كل يوم'
          : [
              for (final d in weekOrder)
                if (_days.contains(d)) arabicWeekdays[d]!,
            ].join('، '),
    _RecType.perWeek => nums('$_n ${_n == 1 ? 'مرة' : 'مرات'} بالأسبوع'),
    _RecType.everyWeeks =>
      '${_everyLabel(_everyN)} · ${arabicWeekdays[_everyWd]}',
  };

  static String _everyLabel(int n) => switch (n) {
    1 => 'كل أسبوع',
    2 => 'كل أسبوعين',
    4 => 'كل شهر',
    8 => 'كل شهرين',
    13 => 'كل 3 شهور',
    _ => nums('كل $n أسابيع'),
  };

  /// ورقة التكرار: «أيام محددة» بس تكشف الأيام، و«عدد بالأسبوع» تكشف العدد.
  Future<void> _pickRec() async {
    final v = await editInSheet<(_RecType, Set<int>, int, int, int)>(
      context,
      title: 'التكرار',
      initial: (_rec, _days, _n, _everyN, _everyWd),
      canSave: (v) => v.$1 != _RecType.weekdays || v.$2.isNotEmpty,
      builder: (ctx, v, set) {
        final c = ctx.c;
        final (rec, days, n, every, wd) = v;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ChoiceChips<_RecType>(
              values: _RecType.values,
              label: (r) => switch (r) {
                _RecType.daily => 'كل يوم',
                _RecType.weekdays => 'أيام محددة',
                _RecType.perWeek => 'عدد مرات بالأسبوع',
                _RecType.everyWeeks => 'كل كم أسبوع',
              },
              selected: (r) => r == rec,
              onSelected: (r) => set((r, days, n, every, wd)),
            ),
            if (rec == _RecType.weekdays) ...[
              const FieldLabel('الأيام'),
              WeekdayPicker(
                selected: days,
                onChanged: (s) => set((rec, s, n, every, wd)),
              ),
            ],
            if (rec == _RecType.perWeek) ...[
              const FieldLabel('كم مرة بالأسبوع؟'),
              ChoiceChips<int>(
                values: const [1, 2, 3, 4, 5, 6],
                label: (k) => nums('$k'),
                selected: (k) => k == n,
                onSelected: (k) => set((rec, days, k, every, wd)),
              ),
              const SizedBox(height: 6),
              Text(
                'نوزّعها على الأسبوع ونختار الأيام اللي فيها مكان.',
                style: TextStyle(color: c.muted, fontSize: 12),
              ),
            ],
            if (rec == _RecType.everyWeeks) ...[
              const FieldLabel('كل كم؟'),
              ChoiceChips<int>(
                values: const [1, 2, 3, 4, 6, 8, 13],
                label: _everyLabel,
                selected: (k) => k == every,
                onSelected: (k) => set((rec, days, n, k, wd)),
              ),
              const FieldLabel('في يوم'),
              ChoiceChips<int>(
                values: weekOrder,
                label: (d) => arabicWeekdays[d]!,
                selected: (d) => d == wd,
                onSelected: (d) => set((rec, days, n, every, d)),
              ),
            ],
          ],
        );
      },
    );
    if (v == null) return;
    setState(() {
      _rec = v.$1;
      _days = v.$2;
      _n = v.$3;
      _everyN = v.$4;
      _everyWd = v.$5;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final isMeal = widget.initial.kind == RuleKind.meal;
    final isQuran = widget.initial.kind == RuleKind.quran;
    return _EditorScaffold(
      title: _title.text.isEmpty ? 'عادة جديدة' : _title.text,
      canSave:
          _title.text.trim().isNotEmpty &&
          (_rec != _RecType.weekdays || _days.isNotEmpty),
      needs: [
        if (_title.text.trim().isEmpty)
          Need(_titleKey, 'الاسم', focus: _titleFocus),
      ],
      onSave: () => Navigator.pop(
        context,
        FlexConfig(
          kind: widget.initial.kind,
          title: _title.text.trim(),
          subtitle: _isHobby
              ? (_project.text.trim().isEmpty ? null : _project.text.trim())
              : widget.initial.subtitle,
          icon: _icon,
          recurrence: switch (_rec) {
            _RecType.daily => const Daily(),
            _RecType.weekdays => Weekdays(_days),
            _RecType.perWeek => TimesPerWeek(_n),
            _RecType.everyWeeks => EveryWeeks(
              _everyN,
              weekday: _everyWd,
              from: switch (widget.initial.recurrence) {
                EveryWeeks(:final from, :final n, :final weekday)
                    when n == _everyN && weekday == _everyWd =>
                  from,
                _ => Day.fromDateTime(DateTime.now()),
              },
            ),
          },
          duration: _duration,
          windows: [for (var i = 0; i < _perDay; i++) _w(i)],
          preferred: _preferred,
          perDay: _perDay,
          track: _track,
          optional: _optional,
          counted: widget.initial.counted,
          category: widget.initial.category,
          pages: _pages,
          book: _pages == null
              ? null
              : (_book.text.trim().isEmpty ? null : _book.text.trim()),
          startPage: _pages == null ? null : _startPage,
          khatmaBy: isQuran && _pages != null ? _khatmaBy : null,
          asFrame: _asFrame && _duration >= 45,
          quiet: _quiet,
          steps: _asFrame ? _steps : const [],
          companion: _companion && !_asFrame,
          host: widget.initial.host,
          price: _priceValue,
          extra: widget.initial.extra,
        ),
      ),
      children: [
        const FieldLabel('الاسم'),
        TextField(
          key: _titleKey,
          focusNode: _titleFocus,
          controller: _title,
          autofocus: _title.text.isEmpty,
          onChanged: (_) => setState(() {}),
        ),
        // صفوف تعرض القيمة، واللمسة تفتح ورقة الاختيار (umar 2026-12-28).
        SettingGroup(
          children: [
            SettingRow(label: 'التكرار', value: _recLabel(), onTap: _pickRec),
            SettingRow(
              label: 'المدة',
              value: fmtDuration(_duration),
              onTap: () async {
                final v = await pickDurationRow(
                  context,
                  initial: _duration,
                  title: 'مدة الجلسة',
                );
                if (v != null) setState(() => _duration = v);
              },
            ),
            for (var i = 0; i < _perDay; i++)
              Builder(
                builder: (_) {
                  final when = WhenChoice(
                    window: _w(i),
                    exact: i == 0 ? _preferred : null,
                  );
                  return SettingRow(
                    label: _perDay == 1 ? 'الوقت' : 'وقت الجلسة ${i + 1}',
                    value: when.label,
                    hint: when.hint,
                    onTap: () async {
                      final v = await pickWhen(context, initial: when);
                      if (v == null) return;
                      setState(() {
                        while (_windows.length <= i) {
                          _windows.add(
                            _windows.isEmpty ? Window.any : _windows.last,
                          );
                        }
                        _windows[i] = v.isExact ? Window.any : v.window;
                        if (i == 0) _preferred = v.exact;
                      });
                    },
                  );
                },
              ),
          ],
        ),
        if (_isHobby) ...[
          const FieldLabel('مشروعك الصغير (اختياري)'),
          TextField(
            controller: _project,
            decoration: const InputDecoration(
              hintText: 'مثل: 30 صورة لحيّك في شهر',
            ),
          ),
        ],
        MoreOptions(
          summary: 'السعر، الأيقونة، عدد الجلسات، التسجيل',
          children: [
            if (!isMeal && !isQuran) ...[
              const FieldLabel('السعر للمرة (اختياري)'),
              TextField(
                controller: _price,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  suffixText: 'ر.س',
                  hintText: 'مثل الحلاق أو غسيل السيارة',
                  helperText: _priceValue == null
                      ? 'نجمعه في «تكلفة روتيني» بالشهر'
                      : nums(
                          'تقريبًا ${(_priceValue! * _monthlyTimes()).round()} ر.س بالشهر',
                        ),
                ),
              ),
            ],
            if (!isMeal && !isQuran) ...[
              const FieldLabel('الأيقونة'),
              Wrap(
                spacing: 6,
                children: [
                  for (final ic in pickableIcons)
                    IconButton.filledTonal(
                      isSelected: ic == _icon,
                      onPressed: () => setState(() => _icon = ic),
                      icon: Icon(iconFor(ic)),
                    ),
                ],
              ),
            ],
            if (!isMeal) ...[
              const FieldLabel('جلسات باليوم'),
              ChoiceChips<int>(
                values: const [1, 2, 3],
                label: (n) => '$n',
                selected: (n) => n == _perDay,
                onSelected: (n) => setState(() => _perDay = n),
              ),
            ],
            if (!isMeal) ...[
              const FieldLabel('طريقة التسجيل'),
              ChoiceChips<TrackMode>(
                values: const [
                  TrackMode.confirm,
                  TrackMode.start,
                  TrackMode.autocount,
                ],
                label: (t) => switch (t) {
                  TrackMode.confirm => 'تأكيد سريع',
                  TrackMode.start => 'مؤقت «ابدأ»',
                  _ => 'تُحسب ما لم أستثنها',
                },
                selected: (t) => t == _track,
                onSelected: (t) => setState(() => _track = t),
              ),
              if (!isQuran && _duration >= 45) ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.crop_free),
                  title: const Text('اجعله إطار'),
                  subtitle: const Text('تشوف خطواته داخله في يومي'),
                  value: _asFrame,
                  onChanged: (v) => setState(() {
                    _asFrame = v;
                    if (v && _steps.isEmpty) {
                      final (steps, quiet) = framePreset(_icon, _title.text);
                      _steps.addAll(steps);
                      if (quiet) _quiet = true;
                    }
                  }),
                ),
                if (_asFrame) ...[
                  for (var k = 0; k < _steps.length; k++)
                    Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        12,
                        2,
                        4,
                        2,
                      ),
                      decoration: BoxDecoration(
                        color: c.card,
                        borderRadius: BorderRadius.circular(R.md),
                        border: Border.all(color: c.line),
                      ),
                      child: Row(
                        children: [
                          Expanded(child: Text(_steps[k].title)),
                          Text(
                            fmtDurShort(_steps[k].minutes),
                            style: TextStyle(color: c.muted, fontSize: 12),
                          ),
                          if (k > 0)
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'قبل',
                              onPressed: () => setState(() {
                                final s = _steps.removeAt(k);
                                _steps.insert(k - 1, s);
                              }),
                              icon: const Icon(Icons.arrow_upward, size: 18),
                            ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'احذف',
                            onPressed: () => setState(() => _steps.removeAt(k)),
                            icon: const Icon(Icons.close, size: 18),
                          ),
                        ],
                      ),
                    ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: _addStep,
                      icon: const Icon(Icons.add),
                      label: const Text('أضف خطوة'),
                    ),
                  ),
                  Text(
                    'مجموع الخطوات ${fmtDurShort(_steps.fold(0, (a, s) => a + s.minutes))} من ${fmtDurShort(_duration)}. الباقي وقت حر داخل الإطار.',
                    style: TextStyle(color: c.muted, fontSize: 12),
                  ),
                ],
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.notifications_paused_outlined),
                  title: const Text('وقت هادي'),
                  subtitle: const Text('بدون تواصل ولا تذكيرات خفيفة داخله'),
                  value: _quiet,
                  onChanged: (v) => setState(() => _quiet = v),
                ),
              ],
              if (widget.initial.kind == RuleKind.habit && !_asFrame)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.headphones_outlined),
                  title: const Text('مصاحب'),
                  subtitle: const Text(
                    'يمشي مع نشاط ثاني (استماع أثناء الدوام أو المشي)، ما يحجز وقت ويطلع شريط جنب الجدول',
                  ),
                  value: _companion,
                  onChanged: (v) => setState(() => _companion = v),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('وقت اختياري'),
                subtitle: const Text(
                  'يدخل في الحد اليومي للوقت الاختياري، فلا يزدحم يومك',
                ),
                value: _optional,
                onChanged: (v) => setState(() => _optional = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('أتابع الصفحات'),
                value: _pages != null,
                onChanged: (v) =>
                    setState(() => _pages = v ? (isQuran ? 4 : 20) : null),
              ),
              if (_pages != null && isQuran) ...[
                const FieldLabel('النوع'),
                ChoiceChips<bool>(
                  values: const [false, true],
                  label: (k) => k ? 'ختمة بموعد' : 'ورد ثابت',
                  selected: (k) => k == (_khatmaBy != null),
                  onSelected: (k) => setState(
                    () => _khatmaBy = k
                        ? (_khatmaBy ??
                              Day.fromDateTime(DateTime.now()).add(60))
                        : null,
                  ),
                ),
                if (_khatmaBy != null) ...[
                  const FieldLabel('أختم قبل'),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: SmallButton(
                      icon: Icons.event_outlined,
                      label: fmtDayLong(_khatmaBy!),
                      onTap: () async {
                        final today = Day.fromDateTime(DateTime.now());
                        final d = await pickDay(
                          context,
                          from: today,
                          first: today.next,
                          last: today.add(800),
                          initial: _khatmaBy,
                          title: 'موعد الختمة',
                        );
                        if (d != null) setState(() => _khatmaBy = d);
                      },
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    nums(
                      'نقسم المتبقي من ${604 - _startPage + 1} صفحة على أيام القراءة، ونعيد الحساب كل ما سجّلت.',
                    ),
                    style: TextStyle(color: c.muted, fontSize: 12),
                  ),
                ],
              ],
              if (_pages != null && _khatmaBy == null) ...[
                const FieldLabel('صفحات اليوم'),
                ChoiceChips<int>(
                  values: isQuran
                      ? const [1, 2, 4, 6, 10, 20]
                      : const [5, 10, 20, 30, 50],
                  label: (n) => '$n',
                  selected: (n) => n == _pages,
                  onSelected: (n) => setState(() => _pages = n),
                ),
                if (!isQuran) ...[
                  const FieldLabel('اسم الكتاب'),
                  TextField(
                    controller: _book,
                    decoration: const InputDecoration(hintText: 'كتابك الحالي'),
                  ),
                ],
                const FieldLabel('أبدأ من صفحة'),
                Row(
                  children: [
                    IconButton(
                      onPressed: () => setState(() => _startPage++),
                      icon: const Icon(Icons.add_circle_outline),
                    ),
                    Text(
                      '$_startPage',
                      style: const TextStyle(
                        fontFamily: fontDisplay,
                        fontSize: 17,
                      ),
                    ),
                    IconButton(
                      onPressed: _startPage > 1
                          ? () => setState(() => _startPage--)
                          : null,
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                  ],
                ),
              ],
            ],
          ],
        ),
      ],
    );
  }
}

class _PrayersEditor extends ConsumerStatefulWidget {
  const _PrayersEditor({required this.initial});
  final PrayersConfig initial;
  @override
  ConsumerState<_PrayersEditor> createState() => _PrayersEditorState();
}

class _PrayersEditorState extends ConsumerState<_PrayersEditor> {
  late final _place = TextEditingController(text: widget.initial.place);
  late TrackMode _track = widget.initial.track;
  late final Set<String> _sunnah = widget.initial.sunnah.toSet();
  late final Map<String, int> _iqama = {...widget.initial.iqama};
  late int _prayerMin = widget.initial.prayerMinutes;
  late int _fridayMin = widget.initial.fridayMinutes;
  late bool _holdNext = widget.initial.holdNext;
  static const _all = ['fajr', 'dhuhr', 'maghrib', 'isha', 'witr'];
  static const _five = [
    ('fajr', 'الفجر'),
    ('dhuhr', 'الظهر'),
    ('asr', 'العصر'),
    ('maghrib', 'المغرب'),
    ('isha', 'العشاء'),
  ];

  Widget _stepper(int v, ValueChanged<int> set, {int min = 0, int max = 60}) {
    final c = context.c;
    Widget b(IconData i, int d) => IconButton(
      visualDensity: VisualDensity.compact,
      icon: Icon(i, size: 18, color: c.accent),
      onPressed: (v + d < min || v + d > max) ? null : () => set(v + d),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        b(Icons.remove, -5),
        SizedBox(
          width: 44,
          child: Text(
            '${nums(v)} د',
            textAlign: TextAlign.center,
            style: T.label.copyWith(fontSize: 13),
          ),
        ),
        b(Icons.add, 5),
      ],
    );
  }

  static String _trackLabel(TrackMode t) =>
      t == TrackMode.confirm ? 'تأكيد سريع' : 'تُحسب ما لم أستثنها';

  static const _labels = {
    'fajr': ('سنة الفجر', 'ركعتان قبل الصلاة'),
    'dhuhr': ('سنة الظهر', 'أربع قبلها وركعتان بعدها، وسنة الجمعة يوم الجمعة'),
    'maghrib': ('سنة المغرب', 'ركعتان بعد الصلاة'),
    'isha': ('سنة العشاء', 'ركعتان بعد الصلاة'),
    'witr': ('الوتر', 'داخل بطاقة العشاء'),
  };

  @override
  void dispose() {
    _place.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final pr = ref.watch(engineProvider).prayersFor(today);
    final friday = today.weekday == DateTime.friday;
    final times = [
      ('الفجر', pr.fajr),
      ('الشروق', pr.sunrise),
      (friday ? 'الجمعة' : 'الظهر', pr.dhuhr),
      ('العصر', pr.asr),
      ('المغرب', pr.maghrib),
      ('العشاء', pr.isha),
    ];
    final country = ref.watch(
      appDataProvider.select((d) => d.profile?.country ?? 'SA'),
    );
    return _EditorScaffold(
      title: 'الصلوات',
      onSave: () => Navigator.pop(
        context,
        widget.initial.copyWith(
          place: _place.text.trim(),
          track: _track,
          sunnah: [
            for (final k in _all)
              if (_sunnah.contains(k)) k,
          ],
          iqama: _iqama,
          prayerMinutes: _prayerMin,
          fridayMinutes: _fridayMin,
          holdNext: _holdNext,
        ),
      ),
      children: [
        const SizedBox(height: 8),
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.9,
          children: [
            for (final (n, m) in times)
              Container(
                decoration: BoxDecoration(
                  color: c.bg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: c.line),
                ),
                alignment: Alignment.center,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(n, style: TextStyle(fontSize: 12, color: c.muted)),
                    Text(
                      fmtTime(m),
                      style: const TextStyle(
                        fontFamily: fontDisplay,
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        // الوقت وطريقة الحساب مكانها الإعدادات؛ رابط مباشر بدل جملة.
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => pushPage(context, const PrayerTimesPage()),
            icon: const Icon(Icons.schedule, size: 16),
            label: const Text('المواقيت وطريقة الحساب'),
          ),
        ),
        const SizedBox(height: 4),
        SettingGroup(
          children: [
            SettingRow(
              label: 'بين الأذان والإقامة',
              value: _iqama.isEmpty ? 'حسب بلدك' : 'مخصص',
              hint: 'الكتلة في جدولك = الأذان + الانتظار + الصلاة',
              onTap: () async {
                final v = await editInSheet<Map<String, int>>(
                  context,
                  title: 'بين الأذان والإقامة',
                  subtitle: 'الافتراضي حسب بلدك، وتقدر تغيّره',
                  initial: {
                    for (final (k, _) in _five)
                      k: _iqama[k] ?? iqamaDefault(k, country),
                  },
                  builder: (ctx, m, put) => Column(
                    children: [
                      for (final (k, label) in _five)
                        Row(
                          children: [
                            Expanded(child: Text(label, style: T.body)),
                            _stepper(m[k]!, (x) => put({...m, k: x})),
                          ],
                        ),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton(
                          onPressed: () => put({
                            for (final (k, _) in _five)
                              k: iqamaDefault(k, country),
                          }),
                          child: const Text('رجّع الافتراضي'),
                        ),
                      ),
                    ],
                  ),
                );
                if (v == null) return;
                setState(() {
                  _iqama
                    ..clear()
                    ..addAll({
                      for (final e in v.entries)
                        if (e.value != iqamaDefault(e.key, country))
                          e.key: e.value,
                    });
                });
              },
            ),
            SettingRow(
              label: 'مدة الصلاة نفسها',
              value: fmtDuration(_prayerMin),
              onTap: () async {
                final v = await pickDurationRow(
                  context,
                  title: 'مدة الصلاة نفسها',
                  initial: _prayerMin,
                  options: const [5, 10, 15, 20, 30],
                );
                if (v != null) setState(() => _prayerMin = v);
              },
            ),
            SettingRow(
              label: 'الجمعة (خطبة وصلاة)',
              value: fmtDuration(_fridayMin),
              onTap: () async {
                final v = await pickDurationRow(
                  context,
                  title: 'الجمعة (خطبة وصلاة)',
                  initial: _fridayMin,
                  options: const [30, 45, 60, 75, 90],
                );
                if (v != null) setState(() => _fridayMin = v);
              },
            ),
            SettingRow(
              label: 'السنن الرواتب',
              value: _sunnah.isEmpty
                  ? 'متوقفة'
                  : nums('${_sunnah.length} من ${_all.length}'),
              hint: 'بنود داخل بطاقة الصلاة، خارج نسبة الإنجاز',
              onTap: () async {
                final v = await editInSheet<Set<String>>(
                  context,
                  title: 'السنن الرواتب',
                  subtitle:
                      'تظهر داخل بطاقة الصلاة نفسها، ولا تدخل في نسبة الإنجاز',
                  initial: {..._sunnah},
                  builder: (ctx, set, put) => Column(
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('فعّل السنن الرواتب'),
                        value: set.isNotEmpty,
                        onChanged: (on) => put(
                          on ? _all.where((k) => k != 'witr').toSet() : {},
                        ),
                      ),
                      if (set.isNotEmpty)
                        for (final k in _all)
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(_labels[k]!.$1),
                            subtitle: Text(_labels[k]!.$2),
                            value: set.contains(k),
                            onChanged: (x) => put(
                              x == true ? {...set, k} : ({...set}..remove(k)),
                            ),
                          ),
                    ],
                  ),
                );
                if (v == null) return;
                setState(() {
                  _sunnah
                    ..clear()
                    ..addAll(v);
                });
              },
            ),
            SettingRow(
              label: 'طريقة التسجيل',
              value: _trackLabel(_track),
              onTap: () async {
                final t = await pickOne<TrackMode>(
                  context,
                  title: 'طريقة التسجيل',
                  values: const [TrackMode.confirm, TrackMode.autocount],
                  label: _trackLabel,
                  selected: _track,
                );
                if (t != null) setState(() => _track = t);
              },
            ),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('لا تبدأ اللي بعدها قبل ما تخلص الصلاة'),
          value: _holdNext,
          onChanged: (v) => setState(() => _holdNext = v),
        ),
        const FieldLabel('وين تصلي عادة؟ (اختياري)'),
        TextField(controller: _place),
      ],
    );
  }
}

class _AdhkarEditor extends StatefulWidget {
  const _AdhkarEditor({required this.initial});
  final AdhkarConfig initial;
  @override
  State<_AdhkarEditor> createState() => _AdhkarEditorState();
}

class _AdhkarEditorState extends State<_AdhkarEditor> {
  late bool _m = widget.initial.morning;
  late bool _e = widget.initial.evening;
  late int _min = widget.initial.minutes;
  @override
  Widget build(BuildContext context) => _EditorScaffold(
    title: 'الأذكار',
    canSave: _m || _e,
    onSave: () => Navigator.pop(
      context,
      AdhkarConfig(morning: _m, evening: _e, minutes: _min),
    ),
    children: [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('أذكار الصباح'),
        subtitle: const Text('بعد الفجر'),
        value: _m,
        onChanged: (v) => setState(() => _m = v),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('أذكار المساء'),
        subtitle: const Text('بعد المغرب'),
        value: _e,
        onChanged: (v) => setState(() => _e = v),
      ),
      const FieldLabel('المدة'),
      DurationPicker(
        value: _min,
        options: const [5, 10, 15, 20, 30, 45],
        maxMinutes: 2 * 60,
        onChanged: (v) => setState(() => _min = v),
      ),
    ],
  );
}

class _RemindersEditor extends StatefulWidget {
  const _RemindersEditor({required this.initial});
  final RemindersConfig initial;
  @override
  State<_RemindersEditor> createState() => _RemindersEditorState();
}

/// الماء والحركة والتنفّس: لكل عادة أيامها وعدد تذكيراتها، منفصلة عن الدوام.
class _RemindersEditorState extends State<_RemindersEditor> {
  late RemindersConfig _c = widget.initial;

  void _set(RemindersConfig c) => setState(() => _c = c);

  Widget _section(String title, String sub, bool on, ValueChanged<bool> f) =>
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title, style: T.cardTitle),
        subtitle: Text(sub),
        value: on,
        onChanged: f,
      );

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget label(String t) => Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 6),
      child: Text(t, style: T.label.copyWith(color: c.muted)),
    );
    return _EditorScaffold(
      title: 'الماء والحركة والتنفّس',
      onSave: () => Navigator.pop(context, _c),
      children: [
        Text(
          'تظهر كل يوم تختاره، في الدوام والإجازة، وأوقاتها تتماشى مع يومك. ما تنحسب في الإنجاز.',
          style: TextStyle(color: c.ink2),
        ),
        const SizedBox(height: 8),
        _section(
          'الماء',
          'أكواب الشرب فقط',
          _c.water,
          (v) => _set(_c.copyWith(water: v)),
        ),
        if (_c.water) ...[
          label('هدفك اليومي'),
          ChoiceChips<int>(
            values: const [4, 6, 8, 10, 12],
            label: (n) => nums('$n أكواب'),
            selected: (n) => n == _c.cups,
            onSelected: (n) => _set(_c.copyWith(cups: n)),
          ),
          label('كم تذكير؟'),
          ChoiceChips<int?>(
            values: const [null, 2, 4, 6],
            label: (n) => n == null ? 'بعدد الأكواب' : nums('$n'),
            selected: (n) => n == _c.waterAlerts,
            onSelected: (n) => _set(
              n == null
                  ? _c.copyWith(clearAlerts: true)
                  : _c.copyWith(waterAlerts: n),
            ),
          ),
          label('الأيام'),
          WeekdayPicker(
            selected: _c.waterDays,
            onChanged: (d) => _set(_c.copyWith(waterDays: d)),
          ),
        ],
        const Divider(height: 28),
        _section(
          'تمرين حركة قصير',
          'دقيقتين حركة خفيفة تكسر الجلوس',
          _c.stand,
          (v) => _set(_c.copyWith(stand: v)),
        ),
        if (_c.stand) ...[
          label('كل كم؟'),
          ChoiceChips<int>(
            values: const [60, 90, 120, 180],
            label: (m) => 'كل ${fmtDuration(m)}',
            selected: (m) => m == _c.standEvery,
            onSelected: (m) => _set(_c.copyWith(standEvery: m)),
          ),
          label('الأيام'),
          WeekdayPicker(
            selected: _c.standDays,
            onChanged: (d) => _set(_c.copyWith(standDays: d)),
          ),
        ],
        const Divider(height: 28),
        _section(
          'تمرين التنفّس',
          'دقيقة شهيق وزفير، تتبع فيها الزهرة',
          _c.breathe,
          (v) => _set(_c.copyWith(breathe: v)),
        ),
        if (_c.breathe) ...[
          label('متى؟ (تقدر تختار أكثر من وقت)'),
          ChoiceChips<BreatheSlot>(
            values: BreatheSlot.values,
            label: (b) => b.label,
            selected: _c.breatheSlots.contains,
            onSelected: (b) {
              final next = _c.breatheSlots.contains(b)
                  ? ({..._c.breatheSlots}..remove(b))
                  : {..._c.breatheSlots, b};
              if (next.isNotEmpty) _set(_c.copyWith(breatheSlots: next));
            },
          ),
          label('مدة الجلسة'),
          ChoiceChips<int>(
            values: const [1, 3, 5],
            label: (m) => fmtDuration(m),
            selected: (m) => m == _c.breatheMinutes,
            onSelected: (m) => _set(_c.copyWith(breatheMinutes: m)),
          ),
          label('الأيام'),
          WeekdayPicker(
            selected: _c.breatheDays,
            onChanged: (d) => _set(_c.copyWith(breatheDays: d)),
          ),
        ],
      ],
    );
  }
}

class _SavingsEditor extends StatefulWidget {
  const _SavingsEditor({required this.initial});
  final SavingsConfig initial;
  @override
  State<_SavingsEditor> createState() => _SavingsEditorState();
}

class _SavingsEditorState extends State<_SavingsEditor> {
  late int _payDay = widget.initial.payDay;
  late int _monthly = widget.initial.monthly;
  late int? _target = widget.initial.target;
  late Day? _by = widget.initial.targetBy;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return _EditorScaffold(
      title: 'الادخار',
      onSave: () => Navigator.pop(
        context,
        SavingsConfig(
          payDay: _payDay,
          monthly: _monthly,
          target: _target,
          targetBy: _target == null ? null : _by,
        ),
      ),
      children: [
        Text(
          'نذكّرك يوم الراتب تحط المبلغ على جنب، وتسجّل كم ادّخرت بنفسك. ما نربط حسابك البنكي ولا نعطي نصائح استثمار.',
          style: TextStyle(color: c.ink2),
        ),
        const FieldLabel('يوم الراتب من الشهر'),
        ChoiceChips<int>(
          values: const [1, 10, 15, 25, 26, 27, 28, 31],
          label: (d) => d == 31 ? nums('آخر يوم') : nums('$d'),
          selected: (d) => d == _payDay,
          onSelected: (d) => setState(() => _payDay = d),
        ),
        const FieldLabel('المبلغ الشهري'),
        ChoiceChips<int>(
          values: const [200, 300, 500, 1000, 2000, 3000],
          label: (v) => nums(fmtThousands(v)),
          selected: (v) => v == _monthly,
          onSelected: (v) => setState(() => _monthly = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('هدف ادخار'),
          subtitle: const Text('يظهر في «أهدافي» مع حالته'),
          value: _target != null,
          onChanged: (v) => setState(() => _target = v ? 10000 : null),
        ),
        if (_target != null) ...[
          ChoiceChips<int>(
            values: const [5000, 10000, 20000, 50000],
            label: (v) => nums(fmtThousands(v)),
            selected: (v) => v == _target,
            onSelected: (v) => setState(() => _target = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('بموعد'),
            value: _by != null,
            onChanged: (v) => setState(
              () => _by = v ? Day.fromDateTime(DateTime.now()).add(365) : null,
            ),
          ),
          if (_by != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: SmallButton(
                icon: Icons.event_outlined,
                label: fmtDayLong(_by!),
                onTap: () async {
                  final today = Day.fromDateTime(DateTime.now());
                  final d = await pickDay(
                    context,
                    from: today,
                    last: today.add(3650),
                    initial: _by,
                    title: 'لين متى؟',
                  );
                  if (d != null) setState(() => _by = d);
                },
              ),
            ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// صحتي والحمل والطفل: تذكير وتسجيل فقط، بلا نصائح علاجية.
// ---------------------------------------------------------------------------

class _Disclaimer extends StatelessWidget {
  const _Disclaimer(this.text);
  final String text;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.amberSoft,
        borderRadius: BorderRadius.circular(R.md),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 18, color: c.amber),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: T.meta.copyWith(color: c.ink)),
          ),
        ],
      ),
    );
  }
}

class _HealthEditor extends StatefulWidget {
  const _HealthEditor({required this.initial});
  final HealthConfig initial;
  @override
  State<_HealthEditor> createState() => _HealthEditorState();
}

class _HealthEditorState extends State<_HealthEditor> {
  late final List<HealthCheck> _checks = [...widget.initial.checks];

  Future<void> _edit([int? index]) async {
    final cur = index == null ? null : _checks[index];
    final res = await showAppSheet<HealthCheck>(
      useRootNavigator: true,
      context: context,
      isScrollControlled: true,
      builder: (_) => _HealthCheckSheet(initial: cur),
    );
    if (res == null) return;
    setState(() {
      if (index == null) {
        _checks.add(res);
      } else {
        _checks[index] = res;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return _EditorScaffold(
      title: 'صحتي',
      onSave: () => Navigator.pop(context, HealthConfig(checks: [..._checks])),
      children: [
        const _Disclaimer(
          'التطبيق يذكّرك ويسجّل قراءاتك فقط، وما يعطي نصيحة طبية. أوقات القياس والدواء حسب كلام طبيبك.',
        ),
        for (var k = 0; k < _checks.length; k++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: MCard(
              onTap: () => _edit(k),
              child: Row(
                children: [
                  Icon(iconFor(_checks[k].kind.icon), color: c.ink),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_checks[k].title, style: T.cardTitle),
                        Text(
                          nums(
                            [
                              ..._checks[k].times.map(fmtTime),
                              fmtWeekdays(_checks[k].days),
                            ].join(' · '),
                          ),
                          style: T.meta.copyWith(color: c.muted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'احذف',
                    onPressed: () => setState(() => _checks.removeAt(k)),
                    icon: Icon(Icons.delete_outline, color: c.muted),
                  ),
                ],
              ),
            ),
          ),
        PillButton(
          label: '+ أضف متابعة',
          soft: true,
          expand: true,
          onPressed: () => _edit(),
        ),
      ],
    );
  }
}

class _HealthCheckSheet extends StatefulWidget {
  const _HealthCheckSheet({this.initial});
  final HealthCheck? initial;
  @override
  State<_HealthCheckSheet> createState() => _HealthCheckSheetState();
}

class _HealthCheckSheetState extends State<_HealthCheckSheet> {
  late HealthCheckKind _kind = widget.initial?.kind ?? HealthCheckKind.glucose;
  late final _title = TextEditingController(
    text: widget.initial?.title ?? HealthCheckKind.glucose.label,
  );
  late List<int> _times = [...?widget.initial?.times];
  late Set<int> _days = widget.initial?.days ?? allWeekdays;

  @override
  void initState() {
    super.initState();
    if (_times.isEmpty) _times = [7 * 60, 21 * 60];
  }

  @override
  void dispose() {
    _title.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  final _titleKey = GlobalKey();
  final _titleFocus = FocusNode();
  final _daysKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    return FormSheet(
      title: 'متابعة صحية',
      saveLabel: 'احفظ',
      needs: [
        if (_title.text.trim().isEmpty)
          Need(_titleKey, 'الاسم', focus: _titleFocus),
        if (_days.isEmpty) Need(_daysKey, 'الأيام'),
      ],
      onSave: () => Navigator.pop(
        context,
        HealthCheck(
          id: widget.initial?.id ?? newId().substring(0, 8),
          kind: _kind,
          title: _title.text.trim(),
          times: [..._times]..sort(),
          days: _days,
        ),
      ),
      children: [
        SettingGroup(
          children: [
            SettingRow(
              label: 'وش تتابع؟',
              value: _kind.label,
              onTap: () async {
                final k = await pickOne<HealthCheckKind>(
                  context,
                  title: 'وش تتابع؟',
                  values: HealthCheckKind.values,
                  label: (k) => k.label,
                  selected: _kind,
                );
                if (k == null) return;
                setState(() {
                  if (HealthCheckKind.values.any(
                    (x) => x.label == _title.text.trim(),
                  )) {
                    _title.text = k.label;
                  }
                  _kind = k;
                });
              },
            ),
            SettingRow(
              key: _daysKey,
              label: 'الأيام',
              value: weekdaysLabel(_days),
              onTap: () async {
                final d = await pickWeekdays(context, initial: _days);
                if (d != null) setState(() => _days = d);
              },
            ),
          ],
        ),
        const FieldLabel('الاسم'),
        TextField(
          key: _titleKey,
          focusNode: _titleFocus,
          controller: _title,
          onChanged: (_) => setState(() {}),
        ),
        const FieldLabel('الأوقات (حسب كلام طبيبك)'),
        for (var k = 0; k < _times.length; k++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                Expanded(
                  child: TimeField(
                    label: 'المرة ${nums(k + 1)}',
                    value: _times[k],
                    onChanged: (v) => setState(() => _times[k] = v),
                  ),
                ),
                if (_times.length > 1)
                  IconButton(
                    tooltip: 'احذف الوقت',
                    onPressed: () => setState(() => _times.removeAt(k)),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
          ),
        if (_times.length < 6)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => setState(
                () => _times.add((_times.last + 180) % minutesPerDay),
              ),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('وقت ثاني'),
            ),
          ),
      ],
    );
  }
}

class _MotherEditor extends StatefulWidget {
  const _MotherEditor({required this.initial});
  final MotherConfig initial;
  @override
  State<_MotherEditor> createState() => _MotherEditorState();
}

class _MotherEditorState extends State<_MotherEditor> {
  late MotherConfig _m = widget.initial;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final born = _m.babyBorn;
    final months = born == null
        ? null
        : (Day.fromDateTime(DateTime.now()).difference(born) / 30.4).floor();
    return _EditorScaffold(
      title: 'الحمل والطفل',
      onSave: () => Navigator.pop(context, _m),
      children: [
        const _Disclaimer(
          'تذكيرات بسيطة وتسجيل فقط. أي نشاط أو تغيير استشيري فيه طبيبتك. مواعيد المتابعة أضيفيها من زر «+».',
        ),
        Segmented<MotherStage>(
          values: MotherStage.values,
          labels: [for (final s in MotherStage.values) s.label],
          selected: _m.stage,
          onChanged: (s) => setState(() => _m = _m.copyWith(stage: s)),
        ),
        const SizedBox(height: 12),
        if (_m.stage == MotherStage.pregnant) ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('مشي خفيف'),
            subtitle: const Text('إذا وافقت عليه طبيبتك'),
            value: _m.walk,
            onChanged: (v) => setState(() => _m = _m.copyWith(walk: v)),
          ),
          if (_m.walk)
            DurationPicker(
              value: _m.walkMinutes,
              options: const [10, 15, 20, 30, 45, 60],
              maxMinutes: 2 * 60,
              onChanged: (v) =>
                  setState(() => _m = _m.copyWith(walkMinutes: v)),
            ),
        ] else ...[
          SettingsRow(
            icon: Icons.cake_outlined,
            title: 'تاريخ ولادة الطفل',
            value: born == null
                ? 'اختر'
                : nums('${born.day}/${born.month}/${born.year}'),
            onTap: () async {
              final today = Day.fromDateTime(DateTime.now());
              final d = await pickDay(
                context,
                from: today,
                first: today.add(-730),
                last: today,
                initial: _m.babyBorn ?? today.add(-30),
                title: 'متى انولد؟',
              );
              if (d != null) setState(() => _m = _m.copyWith(babyBorn: d));
            },
          ),
          if (months != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                months < 1
                    ? 'عمر طفلك أقل من شهر'
                    : 'عمر طفلك ${nums(months)} ${months <= 10 ? 'أشهر' : 'شهرًا'}',
                style: T.meta.copyWith(color: c.muted),
              ),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('تذكير الرضعات'),
            subtitle: const Text('خط خفيف في يومك، وتسجّلين الرضعة بلمسة'),
            value: _m.feeds,
            onChanged: (v) => setState(() => _m = _m.copyWith(feeds: v)),
          ),
          if (_m.feeds)
            ChoiceChips<int>(
              values: const [120, 150, 180, 240],
              label: (v) => 'كل ${fmtDuration(v)}',
              selected: (v) => v == _m.feedEvery,
              onSelected: (v) => setState(() => _m = _m.copyWith(feedEvery: v)),
            ),
        ],
      ],
    );
  }
}

/// خطوات جاهزة حسب نوع النشاط، و«هادي» لوقت الأهل.
(List<FrameStep>, bool) framePreset(String icon, String title) {
  bool has(List<String> w) => w.any(title.contains);
  if ({'sport', 'walk', 'gym'}.contains(icon) ||
      has(['نادي', 'رياض', 'تمرين', 'جيم'])) {
    return (
      const [
        FrameStep('إحماء', 10),
        FrameStep('تمرين', 30),
        FrameStep('كارديو', 20),
        FrameStep('تمدد', 10),
      ],
      false,
    );
  }
  if ({'study', 'school', 'book'}.contains(icon) || has(['مذاكر', 'دراس'])) {
    return (
      const [
        FrameStep('جلسة مذاكرة', 25),
        FrameStep('استراحة', 5),
        FrameStep('جلسة مذاكرة', 25),
        FrameStep('مراجعة', 5),
      ],
      false,
    );
  }
  if ({'family', 'friends', 'home', 'kids', 'visit'}.contains(icon) ||
      has(['أهل', 'عائل', 'أطفال', 'عيال'])) {
    return (
      const [FrameStep('عشاء', 30), FrameStep('سوالف أو طلعة قصيرة', 30)],
      true,
    );
  }
  return (const [], false);
}

// ---------------------------------------------------------------------------
// الصيام المتقطع
// ---------------------------------------------------------------------------

class FastingEditor extends StatelessWidget {
  const FastingEditor({super.key, required this.initial});
  final FastingConfig initial;
  @override
  Widget build(BuildContext context) =>
      FastListenPage(fasting: initial, lockMode: true);
}

/// «صيام أو استماع»: ورقة وحدة بتبويبين. ترجع FastingConfig أو FlexConfig.
class FastListenPage extends StatefulWidget {
  const FastListenPage({
    super.key,
    this.fasting,
    this.listen,
    this.listenFirst = false,
    this.lockMode = false,
  });
  final FastingConfig? fasting;
  final FlexConfig? listen;
  final bool listenFirst;

  /// تعديل واحد منهم فقط (من «روتيني»).
  final bool lockMode;
  @override
  State<FastListenPage> createState() => _FastListenPageState();
}

class _FastListenPageState extends State<FastListenPage> {
  late bool _listen = widget.listenFirst;
  late FastingConfig _f = widget.fasting ?? const FastingConfig();
  late bool _everyDay = _f.weekdays.length == 7;
  late final _name = TextEditingController(text: widget.listen?.title ?? '');
  late String? _host = widget.listen?.host ?? 'work';
  late int _minutes = widget.listen?.duration ?? 45;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    if (!_listen) {
      Navigator.pop(context, _f);
      return;
    }
    final base =
        widget.listen ??
        const FlexConfig(
          kind: RuleKind.habit,
          title: '',
          icon: 'headphones',
          duration: 45,
          companion: true,
        );
    Navigator.pop(
      context,
      base.copyWith(
        title: _name.text.trim(),
        duration: _minutes,
        companion: true,
        host: _host,
        clearHost: _host == null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return _EditorScaffold(
      title: widget.lockMode
          ? (_listen ? 'الاستماع' : 'الصيام المتقطع')
          : 'صيام أو استماع',
      canSave: _listen ? _name.text.trim().isNotEmpty : _f.weekdays.isNotEmpty,
      onSave: _save,
      children: [
        if (!widget.lockMode) ...[
          const SizedBox(height: 8),
          Segmented<bool>(
            values: const [false, true],
            labels: const ['صيام متقطع', 'استماع'],
            selected: _listen,
            onChanged: (v) => setState(() => _listen = v),
          ),
        ],
        if (_listen) ..._listenFields(c) else ..._fastFields(c),
      ],
    );
  }

  List<Widget> _fastFields(MColors c) => [
    const _Disclaimer(
      'تنظيم أوقات فقط، بدون نصائح طبية. لو عندك حالة صحية استشر طبيبك.',
    ),
    const FieldLabel('النظام'),
    Segmented<FastPattern>(
      values: FastPattern.values,
      labels: [for (final p in FastPattern.values) nums(p.label)],
      selected: _f.pattern,
      onChanged: (p) => setState(() => _f = _f.copyWith(pattern: p)),
    ),
    const FieldLabel('نافذة الأكل'),
    TimeField(
      label: 'أول وجبة',
      value: _f.firstMeal,
      onChanged: (m) => setState(() => _f = _f.copyWith(firstMeal: m)),
    ),
    if (_f.pattern == FastPattern.custom)
      TimeField(
        label: 'آخر وجبة تخلص',
        value: _f.lastMeal % minutesPerDay,
        onChanged: (m) => setState(() => _f = _f.copyWith(customLast: m)),
      ),
    Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        nums(
          'آخر وجبة تخلص ${fmtTime(_f.lastMeal % minutesPerDay)} (صيام ${_f.label}). '
          'الوجبات تنحط داخل النافذة، والفطور يتشال في أيام الصيام.',
        ),
        style: TextStyle(color: c.ink2, fontSize: 12.5),
      ),
    ),
    const FieldLabel('الأيام'),
    Segmented<bool>(
      values: const [true, false],
      labels: const ['كل يوم', 'أيام محددة'],
      selected: _everyDay,
      onChanged: (v) => setState(() {
        _everyDay = v;
        if (v) _f = _f.copyWith(weekdays: {1, 2, 3, 4, 5, 6, 7});
      }),
    ),
    if (!_everyDay) ...[
      const SizedBox(height: 8),
      WeekdayPicker(
        selected: _f.weekdays,
        onChanged: (s) => setState(() => _f = _f.copyWith(weekdays: s)),
      ),
    ],
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('تنبيه «بدأ صيامك» و«تقدر تفطر»'),
      subtitle: const Text('وتنبيه قبل نهاية نافذة الأكل بنص ساعة'),
      value: _f.notify,
      onChanged: (v) => setState(() => _f = _f.copyWith(notify: v)),
    ),
    Text(
      'الماء مسموح وقت الصيام، وتذكيراته تكمل عادي. ما يشتغل في رمضان (له جدوله).',
      style: TextStyle(color: c.muted, fontSize: 12),
    ),
  ];

  List<Widget> _listenFields(MColors c) => [
    const FieldLabel('وش تسمع؟'),
    TextField(
      controller: _name,
      onChanged: (_) => setState(() {}),
      decoration: const InputDecoration(
        hintText: 'بودكاست، كتاب صوتي، أو اسمه',
      ),
    ),
    const FieldLabel('مع أي نشاط؟'),
    ChoiceChips<String?>(
      values: const ['work', 'commute', 'walk', null],
      label: (h) => switch (h) {
        'work' => 'الدوام',
        'commute' => 'الطريق',
        'walk' => 'المشي',
        _ => 'أي وقت',
      },
      selected: (h) => h == _host,
      onSelected: (h) => setState(() => _host = h),
    ),
    const FieldLabel('المدة'),
    DurationPicker(
      value: _minutes,
      options: const [20, 30, 45, 60, 90, 120],
      maxMinutes: 4 * 60,
      onChanged: (m) => setState(() => _minutes = m),
    ),
    Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(
        'ما يحجز وقت. يطلع شريط جنب النشاط، وتسجله «تمّ» مرة وحدة.',
        style: TextStyle(color: c.muted, fontSize: 12),
      ),
    ),
  ];
}
