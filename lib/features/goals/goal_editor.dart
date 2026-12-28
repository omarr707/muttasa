import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/pickers.dart';
import '../../core/setting_row.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';

/// «قبل 15 مارس» مع السنة إذا غير السنة الحالية.
String fmtDue(Day d, Day today) => nums(
  'قبل ${d.day} ${arabicMonths[d.month - 1]}${d.year != today.year ? ' ${d.year}' : ''}',
);

/// يفتح محرر الهدف. [goal] = null لهدف جديد.
Future<void> openGoalEditor(BuildContext context, {Goal? goal}) =>
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => GoalEditor(goal: goal),
      ),
    );

class GoalEditor extends ConsumerStatefulWidget {
  const GoalEditor({super.key, this.goal});
  final Goal? goal;
  @override
  ConsumerState<GoalEditor> createState() => _GoalEditorState();
}

class _GoalEditorState extends ConsumerState<GoalEditor> {
  late final _title = TextEditingController(text: widget.goal?.title ?? '');
  final _titleKey = GlobalKey();
  final _targetKey = GlobalKey();
  final _titleFocus = FocusNode();
  final _targetFocus = FocusNode();
  late final _target = TextEditingController(
    text: widget.goal == null ? '' : '${widget.goal!.target}',
  );
  late final _unit = TextEditingController(text: widget.goal?.unit ?? 'مرة');
  late GoalMetric _metric = widget.goal?.metric ?? GoalMetric.books;
  late Day? _due = widget.goal?.due;
  late String? _link = widget.goal?.linkKey;
  int? _template;

  @override
  void dispose() {
    _titleFocus.dispose();
    _targetFocus.dispose();
    _title.dispose();
    _target.dispose();
    _unit.dispose();
    super.dispose();
  }

  void _applyTemplate(int i, Day today) {
    final t = goalTemplates[i];
    setState(() {
      _template = i;
      _title.text = t.title;
      _target.text = '${t.target}';
      _metric = t.metric;
      _due = today.add(t.days);
      _link = t.linkKey;
      if (t.unit != null) _unit.text = t.unit!;
    });
  }

  int? get _targetValue => int.tryParse(_target.text.trim());

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final engine = ref.watch(engineProvider);
    final currency = ref.watch(
      appDataProvider.select((d) => d.profile?.currency ?? 'ريال'),
    );
    final editing = widget.goal != null;
    final habits = engine
        .rulesOn(today, includePaused: true)
        .where(
          (r) =>
              r.config is FlexConfig &&
              (r.kind == RuleKind.habit || r.kind == RuleKind.quran),
        )
        .where(
          (r) =>
              _metric != GoalMetric.pages ||
              (r.config as FlexConfig).pages != null,
        )
        .toList();
    // العادة المختارة لم تعد متاحة؟ نختار الأولى.
    if (_metric.linkable &&
        _link != null &&
        !habits.any((r) => r.key == _link)) {
      _link = _metric == GoalMetric.books || habits.isEmpty
          ? null
          : habits.first.key;
    }
    final canSave =
        _title.text.trim().isNotEmpty &&
        (_targetValue ?? 0) > 0 &&
        (_metric != GoalMetric.pages && _metric != GoalMetric.sessions ||
            _link != null);

    final needs = <Need>[
      if (_title.text.trim().isEmpty)
        Need(_titleKey, 'اسم الهدف', focus: _titleFocus),
      if ((_targetValue ?? 0) <= 0)
        Need(_targetKey, 'الرقم المطلوب', focus: _targetFocus),
    ];
    return FormPage(
      title: editing ? 'عدّل الهدف' : 'هدف جديد',
      saveLabel: 'احفظ',
      needs: needs,
      onSave: canSave ? () => _save(today) : null,
      children: [
        if (!editing) ...[
          SettingGroup(
            children: [
              SettingRow(
                icon: Icons.lightbulb_outline,
                label: 'أفكار جاهزة',
                value: _template == null
                    ? 'اختر'
                    : goalTemplates[_template!].title,
                onTap: () async {
                  final i = await pickOne<int>(
                    context,
                    title: 'أفكار جاهزة',
                    values: [for (var i = 0; i < goalTemplates.length; i++) i],
                    label: (i) => nums(goalTemplates[i].title),
                    selected: _template,
                  );
                  if (i != null) _applyTemplate(i, today);
                },
              ),
            ],
          ),
        ],
        const FieldLabel('اسم الهدف'),
        TextField(
          key: _titleKey,
          focusNode: _titleFocus,
          controller: _title,
          decoration: const InputDecoration(
            hintText: 'مثلًا: أقرأ 12 كتاب هالسنة',
          ),
          onChanged: (_) => setState(() {}),
        ),
        const FieldLabel('الرقم المطلوب'),
        TextField(
          key: _targetKey,
          focusNode: _targetFocus,
          controller: _target,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            suffixText: _metric == GoalMetric.count
                ? _unit.text
                : (_metric == GoalMetric.money ? currency : _metric.unit),
          ),
          onChanged: (_) => setState(() {}),
        ),
        if (_metric == GoalMetric.count) ...[
          const FieldLabel('الوحدة'),
          TextField(
            controller: _unit,
            decoration: const InputDecoration(hintText: 'حديث، دورة، مرة'),
            onChanged: (_) => setState(() {}),
          ),
        ],
        SettingGroup(
          children: [
            SettingRow(
              label: 'نقيسه بـ',
              value: _metric.label,
              onTap: () async {
                final m = await pickOne<GoalMetric>(
                  context,
                  title: 'نقيسه بـ',
                  values: GoalMetric.pickable,
                  label: (m) => m.label,
                  selected: _metric,
                );
                if (m == null) return;
                setState(() {
                  _metric = m;
                  if (!m.linkable) _link = null;
                  if (m.linkable && m != GoalMetric.books && _link == null) {
                    _link = habits.isEmpty ? null : habits.first.key;
                  }
                });
              },
            ),
            SettingRow(
              label: 'موعده',
              value: _due == null ? 'بدون موعد' : fmtDue(_due!, today),
              hint: _due == null
                  ? 'نعرض كم باقي فقط'
                  : 'نقارن وين وصلت بوين المفروض تكون',
              onTap: () => _pickDue(today),
            ),
            if (_metric.linkable && habits.isNotEmpty)
              SettingRow(
                label: 'العادة اللي تغذيه',
                value:
                    habits
                        .where((r) => r.key == _link)
                        .map((r) => (r.config as FlexConfig).title)
                        .firstOrNull ??
                    'بدون',
                onTap: () async {
                  final k = await pickOne<String>(
                    context,
                    title: 'العادة اللي تغذيه',
                    values: [
                      if (_metric == GoalMetric.books) '',
                      for (final r in habits) r.key,
                    ],
                    label: (k) => k.isEmpty
                        ? 'بدون'
                        : (habits.firstWhere((r) => r.key == k).config
                                  as FlexConfig)
                              .title,
                    selected: _link ?? '',
                  );
                  if (k != null) setState(() => _link = k.isEmpty ? null : k);
                },
              ),
          ],
        ),
        if (_metric.linkable && habits.isEmpty) ...[
          const SizedBox(height: 8),
          Text(
            _metric == GoalMetric.pages
                ? 'أضف عادة فيها متابعة صفحات من «روتيني» ← المكتبة.'
                : 'أضف عادة من «روتيني» ← المكتبة أولًا.',
            style: TextStyle(color: c.warn),
          ),
        ],
        const SizedBox(height: 12),
        Text(switch (_metric) {
          GoalMetric.pages =>
            'تنحسب الصفحات اللي تسجلها في جلسات العادة من اليوم.',
          GoalMetric.books =>
            'كل ما تخلص كتاب اضغط «+${nums(1)}». العادة تبيّن لك وين تقرأ.',
          GoalMetric.sessions => 'تنحسب كل جلسة «تمت» للعادة من اليوم.',
          GoalMetric.money =>
            'ينحسب مجموع ما سجّلته من ادخار، من بطاقة يوم الراتب أو يدويًا.',
          _ => 'تسجّله بنفسك من بطاقة الهدف.',
        }, style: T.meta.copyWith(color: c.muted, fontSize: 12.5)),
        if (editing) ...[
          const SizedBox(height: 8),
          TextButton(
            onPressed: () async {
              await ref
                  .read(appDataProvider.notifier)
                  .deleteGoal(widget.goal!.id);
              if (context.mounted) Navigator.pop(context);
            },
            child: Text('احذف الهدف', style: TextStyle(color: c.warn)),
          ),
        ],
      ],
    );
  }

  /// موعد الهدف: بدون، اختصارات، أو تاريخ من التقويم.
  Future<void> _pickDue(Day today) async {
    final cur = _due?.difference(today);
    final v = await pickOne<int>(
      context,
      title: 'موعد الهدف',
      values: const [0, 30, 90, 180, 365, -1],
      label: (n) => switch (n) {
        0 => 'بدون موعد',
        30 => 'بعد شهر',
        90 => nums('بعد 3 أشهر'),
        180 => nums('بعد 6 أشهر'),
        365 => 'بعد سنة',
        _ => 'تاريخ ثاني',
      },
      selected: _due == null
          ? 0
          : (const [30, 90, 180, 365].contains(cur) ? cur : -1),
    );
    if (v == null || !mounted) return;
    if (v >= 0) {
      setState(() => _due = v == 0 ? null : today.add(v));
      return;
    }
    final d = await pickDay(
      context,
      from: today,
      last: today.add(365 * 5),
      initial: _due ?? today.add(90),
      title: 'موعد الهدف',
    );
    if (d != null) setState(() => _due = d);
  }

  Future<void> _save(Day today) async {
    final old = widget.goal;
    final g = Goal(
      id: old?.id ?? newId(),
      title: _title.text.trim(),
      metric: _metric,
      target: _targetValue!,
      start: old?.start ?? today,
      due: _due,
      unit: _metric == GoalMetric.count && _unit.text.trim().isNotEmpty
          ? _unit.text.trim()
          : null,
      linkKey: _metric.linkable ? _link : null,
      entries: old?.entries ?? const [],
    );
    await ref.read(appDataProvider.notifier).saveGoal(g);
    if (mounted) Navigator.pop(context);
  }
}
