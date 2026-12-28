import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../core/pickers.dart';
import '../../core/setting_row.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/plus.dart' show plusUnlockedProvider;
import '../../state/providers.dart';
import '../settings/plus_page.dart' show PlusBadge, requirePlus;
import 'exercise_art.dart';

// ---------------------------------------------------------------------------
// الرياضة: النوع ← الهدف والأيام ← تقسيم جاهز، ولكل يوم تركيزه وتمارينه.
// معلومات عامة فقط، بدون نصائح طبية.
// ---------------------------------------------------------------------------

class SportType {
  const SportType(this.id, this.label, this.icon, this.goals);
  final String id;
  final String label;
  final String icon;

  /// (المعرّف، الاسم) لكل هدف أو نشاط.
  final List<(String, String)> goals;
}

const sportTypes = [
  SportType('gym', 'النادي', 'sport', [
    ('general', 'لياقة عامة'),
    ('strength', 'قوة'),
    ('muscle', 'بناء عضل'),
    ('weight', 'نزول وزن'),
    ('upper', 'تركيز علوي'),
    ('lower', 'تركيز سفلي'),
  ]),
  SportType('home', 'البيت', 'sport', [
    ('general', 'لياقة عامة'),
    ('muscle', 'بناء عضل'),
    ('weight', 'نزول وزن'),
    ('upper', 'تركيز علوي'),
    ('lower', 'تركيز سفلي'),
  ]),
  SportType('cardio', 'كارديو', 'run', [
    ('general', 'لياقة عامة'),
    ('endurance', 'تحمّل'),
    ('weight', 'نزول وزن'),
  ]),
  SportType('swim', 'سباحة', 'swim', [
    ('general', 'لياقة عامة'),
    ('endurance', 'تحمّل'),
    ('technique', 'تقنية'),
  ]),
  SportType('outdoor', 'مغامرات برّا', 'hike', [
    ('hiking', 'هايكنق'),
    ('mountain', 'جبال'),
    ('dunes', 'طعس وكثبان'),
    ('ski', 'تزلّج'),
    ('bike', 'دراجة'),
  ]),
  SportType('team', 'جماعية', 'team', [
    ('football', 'كورة قدم'),
    ('basket', 'سلة'),
    ('volley', 'طائرة'),
    ('padel', 'بادل'),
    ('tennis', 'تنس'),
  ]),
  SportType('flex', 'مرونة', 'yoga', [
    ('flex', 'مرونة'),
    ('balance', 'توازن'),
    ('relax', 'استرخاء'),
  ]),
];

SportType sportTypeOf(String? id) =>
    sportTypes.firstWhere((t) => t.id == id, orElse: () => sportTypes.first);

/// يوم في الخطة: تركيزه وتمارينه (الاسم، الجرعة).
class SportDay {
  const SportDay(this.focus, this.items);
  final String focus;
  final List<(String, String)> items;
}

bool isSeniorAge(String? age) => age == '60+';
bool isYouthAge(String? age) => age == 'أقل من 18';

/// الجرعة حسب الهدف والعمر.
String _dose(String goal, String? age) {
  if (isSeniorAge(age)) return '2×10-12';
  if (isYouthAge(age)) return '2×12-15';
  return switch (goal) {
    'strength' => '4×5-8',
    'muscle' || 'upper' || 'lower' => '3×8-12',
    _ => '3×12-15',
  };
}

const _gym = {
  'fullA': [
    'سكوات بالبار',
    'بنش برس',
    'سحب أمامي',
    'رفعة رومانية',
    'ضغط أكتاف بالدمبل',
    'بلانك',
  ],
  'fullB': [
    'ليق برس',
    'تجديف بالدمبل',
    'صدر مائل بالدمبل',
    'طعنات (لانجز)',
    'شد كيبل للوجه',
    'رفع الركب معلّق',
  ],
  'upper': [
    'بنش برس',
    'تجديف بالبار',
    'ضغط أكتاف',
    'سحب أمامي',
    'باي بالدمبل',
    'تراي بالكيبل',
  ],
  'lower': [
    'سكوات',
    'رفعة رومانية',
    'ليق برس',
    'طعنات',
    'رفع سمانة',
    'بلانك جانبي',
  ],
  'push': [
    'بنش برس',
    'ضغط أكتاف',
    'صدر مائل بالدمبل',
    'رفرفة جانبية',
    'تراي بالكيبل',
  ],
  'pull': [
    'عقلة أو سحب أمامي',
    'تجديف بالبار',
    'تجديف كيبل',
    'شد للوجه',
    'باي بالبار',
  ],
  'legs': ['سكوات', 'رفعة رومانية', 'ليق برس', 'ثني الأرجل', 'رفع سمانة'],
};

const _home = {
  'fullA': ['سكوات', 'ضغط (بوش أب)', 'تجديف بالشنطة', 'جسر الأرداف', 'بلانك'],
  'fullB': [
    'طعنات',
    'ضغط مائل على الكنب',
    'سوبرمان',
    'صعود الكرسي',
    'تسلّق الجبل (ماونتن كلايمبر)',
  ],
  'upper': [
    'ضغط',
    'ضغط ضيّق',
    'تجديف بالشنطة',
    'ضغط أكتاف بقارورتين ماء',
    'بلانك مع لمس الكتف',
  ],
  'lower': [
    'سكوات',
    'طعنات خلفية',
    'جسر الأرداف',
    'سكوات بلغاري على الكنب',
    'رفع سمانة',
  ],
  'push': ['ضغط', 'ضغط مائل', 'ديبس على الكرسي', 'ضغط بايك للأكتاف'],
  'pull': ['تجديف بالمنشفة', 'سوبرمان', 'تجديف بالشنطة', 'Y-T-W على الأرض'],
  'legs': [
    'سكوات',
    'طعنات خلفية',
    'جسر الأرداف',
    'سكوات بلغاري على الكنب',
    'رفع سمانة',
  ],
};

const _focusName = {
  'fullA': 'جسم كامل (أ)',
  'fullB': 'جسم كامل (ب)',
  'upper': 'علوي',
  'lower': 'سفلي',
  'push': 'دفع: صدر وكتف وتراي',
  'pull': 'سحب: ظهر وباي',
  'legs': 'أرجل',
};

/// قالب التقسيم حسب عدد الأيام والهدف.
List<String> _strengthSplit(int n, String goal, String? age) {
  if (isSeniorAge(age) || isYouthAge(age)) {
    return [for (var i = 0; i < n; i++) i.isEven ? 'fullA' : 'fullB'];
  }
  if (goal == 'upper') {
    return switch (n) {
      <= 2 => ['upper', 'lower'].take(n).toList(),
      3 => ['upper', 'lower', 'upper'],
      4 => ['push', 'pull', 'legs', 'upper'],
      5 => ['push', 'pull', 'legs', 'upper', 'upper'],
      _ => ['push', 'pull', 'legs', 'push', 'pull', 'upper'],
    };
  }
  if (goal == 'lower') {
    return switch (n) {
      <= 2 => ['lower', 'upper'].take(n).toList(),
      3 => ['lower', 'upper', 'lower'],
      4 => ['lower', 'upper', 'lower', 'upper'],
      5 => ['legs', 'push', 'lower', 'pull', 'legs'],
      _ => ['legs', 'push', 'pull', 'lower', 'upper', 'legs'],
    };
  }
  return switch (n) {
    <= 3 => [for (var i = 0; i < n; i++) i.isEven ? 'fullA' : 'fullB'],
    4 => ['upper', 'lower', 'upper', 'lower'],
    5 => ['push', 'pull', 'legs', 'upper', 'lower'],
    _ => ['push', 'pull', 'legs', 'push', 'pull', 'legs'],
  };
}

/// الخطة الكاملة للأسبوع.
List<SportDay> sportSplit({
  required String type,
  required String goal,
  required int days,
  String? age,
}) {
  final n = days.clamp(1, 6);
  final senior = isSeniorAge(age);
  switch (type) {
    case 'gym' || 'home':
      final lib = type == 'gym' ? _gym : _home;
      final dose = _dose(goal, age);
      return [
        for (final f in _strengthSplit(n, goal, age))
          SportDay(_focusName[f]!, [
            ('إحماء', '5-10 د'),
            for (final e in lib[f]!) (e, dose),
            if (goal == 'weight') ('كارديو خفيف', '15 د'),
            if (senior) ('توازن: الوقوف على رجل', '30 ث لكل رجل'),
            ('تمدد', '5 د'),
          ]),
      ];
    case 'cardio':
      const plan = [
        SportDay('سهل طويل', [
          ('إحماء مشي', '5 د'),
          ('مشي سريع أو جري خفيف بنفَس مريح', 'معظم الجلسة'),
          ('تمدد', '5 د'),
        ]),
        SportDay('فترات (إنترفل)', [
          ('إحماء', '5 د'),
          ('سريع 30 ث ثم بطيء 90 ث', '8 مرات'),
          ('تهدئة', '5 د'),
        ]),
        SportDay('متوسط ثابت', [
          ('إحماء', '5 د'),
          ('سرعة متوسطة تقدر تتكلم فيها', 'معظم الجلسة'),
          ('تمدد', '5 د'),
        ]),
      ];
      return [
        for (var i = 0; i < n; i++)
          senior && i % 3 == 1 ? plan[0] : plan[i % 3],
      ];
    case 'swim':
      const plan = [
        SportDay('تقنية', [
          ('إحماء سباحة هادئة', '200 م'),
          ('ضربات الرجل باللوح', '4×50 م'),
          ('حرة مريحة مع تركيز على التنفس', '4×50 م'),
        ]),
        SportDay('تحمّل', [
          ('إحماء', '200 م'),
          ('سباحة متواصلة مريحة', 'معظم الجلسة'),
          ('تهدئة', '100 م'),
        ]),
        SportDay('فترات', [
          ('إحماء', '200 م'),
          ('50 م أسرع ثم راحة 30 ث', '8 مرات'),
          ('تهدئة', '100 م'),
        ]),
      ];
      return [for (var i = 0; i < n; i++) plan[i % 3]];
    case 'outdoor':
      final what = sportTypeOf(
        'outdoor',
      ).goals.firstWhere((g) => g.$1 == goal, orElse: () => ('', 'طلعة')).$2;
      return [
        SportDay(what, const [
          ('ماء يكفي ووجبة خفيفة', 'قبل الطلعة'),
          ('حذاء ولبس مناسب وواقي شمس', 'قبل الطلعة'),
          ('خبّر أحد بمسارك ووقت رجعتك', 'قبل الطلعة'),
          ('إحماء ومشي هادئ أول 10 دقائق', 'بالبداية'),
          ('تمدد', 'بعد ما ترجع'),
        ]),
      ];
    case 'team':
      final what = sportTypeOf('team').goals
          .firstWhere((g) => g.$1 == goal, orElse: () => ('', 'المباراة'))
          .$2;
      return [
        for (var i = 0; i < n; i++)
          i.isEven
              ? SportDay('$what: مباراة أو تمرين', const [
                  ('إحماء وجري خفيف', '10 د'),
                  ('اللعب', 'معظم الجلسة'),
                  ('تمدد', '5 د'),
                ])
              : const SportDay('لياقة ومهارات', [
                  ('جري متقطع', '6×30 ث'),
                  ('تمارين رشاقة وتغيير اتجاه', '10 د'),
                  ('سكوات وطعنات', '3×12'),
                  ('تمدد', '5 د'),
                ]),
      ];
    default:
      const plan = {
        'flex': SportDay('مرونة', [
          ('تمدد أوتار الركبة', '2×30 ث'),
          ('فتح الورك', '2×30 ث'),
          ('تمدد الصدر على الباب', '2×30 ث'),
          ('القط والجمل', '10 مرات'),
        ]),
        'balance': SportDay('توازن وثبات', [
          ('الوقوف على رجل', '3×30 ث'),
          ('المشي على خط', '2×10 خطوات'),
          ('جسر الأرداف', '2×12'),
          ('بلانك', '3×20 ث'),
        ]),
        'relax': SportDay('يوغا واسترخاء', [
          ('وضعية الطفل', '1 د'),
          ('الكوبرا', '3×20 ث'),
          ('لفّة الظهر وأنت مستلقي', '30 ث لكل جهة'),
          ('تنفّس بطيء', '3 د'),
        ]),
      };
      final order = [
        goal,
        ...['flex', 'balance', 'relax'].where((g) => g != goal),
      ];
      return [for (var i = 0; i < n; i++) plan[order[i % 3]]!];
  }
}

/// كم جلسة بالأسبوع في الإعداد.
int sportDaysOf(FlexConfig c) => switch (c.recurrence) {
  Daily() => 6,
  Weekdays(:final days) => days.length,
  TimesPerWeek(:final n) => n,
  _ => 1,
};

/// توصية منظمة الصحة العالمية العامة حسب الفئة العمرية (معلومة فقط).
String whoNote(String? age) {
  if (isYouthAge(age)) {
    return 'منظمة الصحة العالمية: لعمرك 60 دقيقة نشاط باليوم بالمتوسط، '
        'ومنها تقوية للعضل والعظم 3 أيام بالأسبوع.';
  }
  if (isSeniorAge(age)) {
    return 'منظمة الصحة العالمية: 150–300 دقيقة نشاط معتدل بالأسبوع، '
        'وتمارين توازن وقوة 3 أيام بالأسبوع.';
  }
  return 'منظمة الصحة العالمية: 150–300 دقيقة نشاط معتدل بالأسبوع '
      '(أو 75–150 قوي)، وتقوية العضل يومين على الأقل.';
}

/// تمرين اليوم: ترتيب هذي الجلسة بين جلسات الأسبوع يحدد يومها في الخطة.
SportDay? sportDayFor(
  ScheduleEngine engine,
  PlanItem item,
  Day d, {
  String? age,
}) {
  final rk = item.ruleKey;
  if (rk == null) return null;
  final rule = engine.rulesOn(d).where((r) => r.key == rk).firstOrNull;
  final c = rule?.config;
  if (c is! FlexConfig) return null;
  if (c.category != 'sport' && c.extra?['type'] == null) return null;
  final plan = sportSplit(
    type: (c.extra?['type'] as String?) ?? 'gym',
    goal: (c.extra?['goal'] as String?) ?? 'general',
    days: sportDaysOf(c),
    age: age,
  );
  if (plan.isEmpty) return null;
  final type = (c.extra?['type'] as String?) ?? 'gym';
  final weights = c.extra?['weights'] == true;
  // أول يوم في الأسبوع حسب ترتيب الأسبوع (السبت).
  final back = (d.weekday - weekOrder.first + 7) % 7;
  var idx = 0;
  for (var x = d.add(-back); x.isBefore(d); x = x.next) {
    idx += engine.day(x).items.where((i) => i.ruleKey == rk).length;
  }
  final today = engine.day(d).items.where((i) => i.ruleKey == rk).toList();
  idx += today.indexWhere((i) => i.key == item.key).clamp(0, 6);
  final day = plan[idx % plan.length];
  if ((type == 'gym' || type == 'home') && !weights) {
    return SportDay(day.focus, [
      for (final e in day.items) (e.$1, e.$2.contains('×') ? '' : e.$2),
    ]);
  }
  return day;
}

/// قسم «تمرين اليوم» داخل ورقة البطاقة.
class SportDayView extends StatelessWidget {
  const SportDayView({super.key, required this.day});
  final SportDay day;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('تمرين اليوم: ${day.focus}', style: T.cardTitle),
        const SizedBox(height: 6),
        for (final e in day.items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                if (poseOf(e.$1) case final pose?)
                  ExerciseArt(pose, size: 34)
                else
                  SizedBox(
                    width: 34,
                    child: Icon(Icons.circle, size: 6, color: c.muted),
                  ),
                const SizedBox(width: 10),
                Expanded(child: Text(e.$1, style: T.meta)),
                Text(nums(e.$2), style: T.meta.copyWith(color: c.muted)),
              ],
            ),
          ),
      ],
    );
  }
}

/// إعداد الرياضة: النوع ← الهدف ← الأيام والمدة ← معاينة الخطة.
class SportSetupPage extends ConsumerStatefulWidget {
  const SportSetupPage({super.key, required this.initial});
  final FlexConfig initial;
  @override
  ConsumerState<SportSetupPage> createState() => _SportSetupPageState();
}

class _SportSetupPageState extends ConsumerState<SportSetupPage> {
  late String _type = (widget.initial.extra?['type'] as String?) ?? 'gym';
  late String _goal = (widget.initial.extra?['goal'] as String?) ?? 'general';
  late int _days = sportDaysOf(widget.initial);
  late int _every = switch (widget.initial.recurrence) {
    EveryWeeks(:final n) => n,
    _ => 4,
  };
  late int _duration = widget.initial.duration;
  late Window _window = widget.initial.windows.isEmpty
      ? Window.afternoon
      : widget.initial.windows.first;
  late bool _weights = widget.initial.extra?['weights'] == true;

  SportType get _t => sportTypeOf(_type);
  bool get _outdoor => _type == 'outdoor';

  void _pickType(String id) => setState(() {
    _type = id;
    final goals = sportTypeOf(id).goals;
    if (!goals.any((g) => g.$1 == _goal)) _goal = goals.first.$1;
    if (id == 'outdoor') _duration = _duration < 120 ? 240 : _duration;
    if (id == 'flex' && _duration > 45) _duration = 20;
  });

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final age = ref.watch(appDataProvider.select((d) => d.profile?.ageGroup));
    final plan = sportSplit(
      type: _type,
      goal: _goal,
      days: _outdoor ? 1 : _days,
      age: age,
    );
    final weekly = _outdoor ? (_duration / _every).round() : _days * _duration;
    // خطة التمارين اليومية والأوزان من بلس. المجاني: النوع والأيام والمدة.
    final plus = ref.watch(plusUnlockedProvider);
    final title =
        widget.initial.title.trim().isEmpty ||
            sportTypes.any((t) => widget.initial.title == t.label) ||
            widget.initial.title == 'الرياضة'
        ? (_type == 'gym' ? 'الرياضة' : _t.label)
        : widget.initial.title;
    return FormPage(
      title: 'خطة الرياضة',
      saveLabel: 'احفظ الخطة',
      onSave: () => Navigator.pop(
        context,
        widget.initial.copyWith(
          title: title,
          icon: _t.icon,
          duration: _duration,
          windows: [_window],
          perDay: 1,
          recurrence: _outdoor
              ? EveryWeeks(
                  _every,
                  weekday: DateTime.friday,
                  from: switch (widget.initial.recurrence) {
                    EveryWeeks(:final from) => from,
                    _ => Day.fromDateTime(DateTime.now()),
                  },
                )
              : TimesPerWeek(_days),
          extra: {'type': _type, 'goal': _goal, if (_weights) 'weights': true},
        ),
      ),
      children: [
        const FieldLabel('وش نوع رياضتك؟'),
        OptionGrid(
          columns: 3,
          children: [
            for (final t in sportTypes)
              OptionTile(
                label: t.label,
                icon: iconFor(t.icon),
                selected: t.id == _type,
                onTap: () => _pickType(t.id),
              ),
          ],
        ),
        FieldLabel(
          _outdoor
              ? 'وش النشاط؟'
              : (_type == 'team' ? 'وش اللعبة؟' : 'وش هدفك؟'),
        ),
        ChoiceChips<String>(
          values: [for (final g in _t.goals) g.$1],
          label: (g) => _t.goals.firstWhere((x) => x.$1 == g).$2,
          selected: (g) => g == _goal,
          onSelected: (g) => setState(() => _goal = g),
        ),
        if (_outdoor) ...[
          const FieldLabel('كم مرة؟'),
          ChoiceChips<int>(
            values: const [1, 2, 4, 8],
            label: (n) => switch (n) {
              1 => 'كل أسبوع',
              2 => 'كل أسبوعين',
              4 => 'كل شهر',
              _ => 'كل شهرين',
            },
            selected: (n) => n == _every,
            onSelected: (n) => setState(() => _every = n),
          ),
        ] else ...[
          const FieldLabel('كم يوم بالأسبوع؟'),
          ChoiceChips<int>(
            values: const [1, 2, 3, 4, 5, 6],
            label: (n) => nums('$n'),
            selected: (n) => n == _days,
            onSelected: (n) => setState(() => _days = n),
          ),
        ],
        SettingGroup(
          children: [
            SettingRow(
              label: 'المدة',
              value: fmtDuration(_duration),
              onTap: () async {
                final v = await pickDurationRow(
                  context,
                  initial: _duration,
                  title: 'مدة الجلسة',
                  options: _outdoor
                      ? const [120, 180, 240, 360]
                      : const [20, 30, 45, 60, 90],
                );
                if (v != null) setState(() => _duration = v);
              },
            ),
            SettingRow(
              label: 'الوقت',
              value: _window.label,
              hint: 'فترة مفضلة، والتطبيق يختار وقت مناسب داخلها',
              onTap: () async {
                final w = await pickOne<Window>(
                  context,
                  title: 'الفترة المفضلة',
                  subtitle: 'التطبيق يختار وقت فاضي مناسب داخلها',
                  values: Window.values,
                  label: (w) => w.label,
                  selected: _window,
                );
                if (w != null) setState(() => _window = w);
              },
            ),
          ],
        ),
        if (_type == 'gym' || _type == 'home')
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('أتابع الجولات والأوزان'),
            subtitle: const Text(
              '3×10 جنب كل تمرين، وتسجّل وزنك من البطاقة (اختياري)',
            ),
            secondary: plus ? null : const PlusBadge(),
            value: _weights,
            onChanged: (v) {
              if (v && !requirePlus(context, ref)) return;
              setState(() => _weights = v);
            },
          ),
        const SizedBox(height: 12),
        Text(
          _outdoor ? 'قبل كل طلعة' : 'خطة أسبوعك',
          style: T.section.copyWith(color: c.ink),
        ),
        const SizedBox(height: 6),
        if (!plus)
          MCard(
            onTap: () => requirePlus(context, ref),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _outdoor
                        ? 'تجهيز كل طلعة خطوة بخطوة مع بلس'
                        : 'تمارين كل يوم حسب هدفك مع بلس',
                    style: T.meta.copyWith(color: c.ink2),
                  ),
                ),
                const PlusBadge(),
              ],
            ),
          ),
        for (var i = 0; i < (plus ? plan.length : 0); i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: MCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!_outdoor)
                    Text(
                      nums('اليوم ${i + 1}'),
                      style: T.meta.copyWith(color: c.muted),
                    ),
                  SportDayView(
                    day: (_type == 'gym' || _type == 'home') && !_weights
                        ? SportDay(plan[i].focus, [
                            for (final e in plan[i].items)
                              (e.$1, e.$2.contains('×') ? '' : e.$2),
                          ])
                        : plan[i],
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 4),
        Text(
          nums('${fmtDurShort(weekly)} بالأسبوع تقريبًا. ${whoNote(age)}'),
          style: T.meta.copyWith(color: c.muted),
        ),
        const SizedBox(height: 4),
        Text(
          'معلومات عامة وليست نصيحة طبية. لو عندك حالة صحية استشر طبيبك.',
          style: T.meta.copyWith(color: c.muted),
        ),
      ],
    );
  }
}
