import 'day.dart';
import 'engine.dart';
import 'goals.dart';
import 'plan.dart';
import 'progress.dart';
import 'quit.dart';
import 'records.dart';
import 'badges.dart' show quitMilestones;

// ---------------------------------------------------------------------------
// العبارات التحفيزية: تنبيه تلقائي كل يوم أو يومين، والعبارة حسب حالك.
// المكتبة داخل التطبيق الحين، وبعدين تُدار من لوحة تحكم لكل شخص.
// ---------------------------------------------------------------------------

enum PhraseFreq {
  daily('كل يوم'),
  everyOther('كل يومين'),
  twiceWeek('مرتين بالأسبوع');

  const PhraseFreq(this.label);
  final String label;
}

class MotivationSettings {
  const MotivationSettings({
    this.enabled = true,
    this.freq = PhraseFreq.daily,
    this.minute = 8 * 60 + 30,
  });
  final bool enabled;
  final PhraseFreq freq;

  /// وقت التنبيه (الافتراضي 8:30 ص).
  final int minute;

  MotivationSettings copyWith({bool? enabled, PhraseFreq? freq, int? minute}) =>
      MotivationSettings(
        enabled: enabled ?? this.enabled,
        freq: freq ?? this.freq,
        minute: minute ?? this.minute,
      );

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'freq': freq.name,
    'minute': minute,
  };
  factory MotivationSettings.fromJson(Map<String, Object?>? j) => j == null
      ? const MotivationSettings()
      : MotivationSettings(
          enabled: (j['enabled'] as bool?) ?? true,
          freq: PhraseFreq.values.asNameMap()[j['freq']] ?? PhraseFreq.daily,
          minute: (j['minute'] as int?) ?? 8 * 60 + 30,
        );
}

/// حالة المستخدم اللي تختار العبارة.
enum PhraseMood {
  /// أمس كان قوي (80% فأكثر).
  strong,

  /// أمس كان ضعيف (أقل من 40%).
  weak,

  /// بداية الأسبوع.
  weekStart,

  /// قريب من هدف (80% فأكثر).
  nearGoal,

  /// عادي.
  steady,
}

/// مكتبة العبارات. بدون مبالغة ولا لوم.
const phraseLibrary = <PhraseMood, List<String>>{
  PhraseMood.strong: [
    'أمس كان يوم حلو. كمّل على نفس الخطى',
    'التزامك أمس واضح. اليوم خطوة زيادة',
    'يوم قوي ورا يوم قوي، كذا تنبني العادة',
    'أنت ماشي صح. خلّ اليوم مثل أمس',
  ],
  PhraseMood.weak: [
    'أمس ما مشى مثل ما تبغى؟ عادي، اليوم صفحة جديدة',
    'ابدأ بشي صغير اليوم، والباقي يجي',
    'مو لازم يوم كامل. مهمة وحدة تكفي تبدأ فيها',
    'كل يوم فرصة. اختر أهم شي اليوم وابدأ فيه',
  ],
  PhraseMood.weekStart: [
    'أسبوع جديد. وش أهم شي تبغى تنجزه فيه؟',
    'بداية أسبوع، رتّب يومك وخلّ فيه وقت لنفسك',
    'أسبوع جديد وفرصة جديدة. خطوة خطوة',
  ],
  PhraseMood.nearGoal: [
    'باقي لك شوي على هدفك. لا توقف الحين',
    'قربت توصل. كمّل',
    'هدفك صار قريب. يوم أو يومين التزام وتوصل',
  ],
  PhraseMood.steady: [
    'رتّب يومك، وخلّ فيه وقت للناس اللي يهمّونك',
    'القليل الدائم أحسن من الكثير المنقطع',
    'خذ يومك بهدوء، مهمة ورا مهمة',
    'وقتك لك. وزّعه على اللي يهمّك',
    'ابدأ بالأهم، والباقي يمشي',
  ],
};

/// هل اليوم يوم عبارة؟
bool phraseDue(Day d, PhraseFreq f) => switch (f) {
  PhraseFreq.daily => true,
  PhraseFreq.everyOther => d.difference(const Day(2026, 1, 1)).isEven,
  PhraseFreq.twiceWeek =>
    d.weekday == DateTime.sunday || d.weekday == DateTime.wednesday,
};

/// عبارة ثابتة لليوم (ما تتغير كل ما فتحت التطبيق).
String phraseFor(PhraseMood m, Day d) {
  final list = phraseLibrary[m]!;
  return list[d.difference(const Day(2026, 1, 1)).abs() % list.length];
}

/// الحالة ليوم [d]: من إنجاز أمسه وقرب الأهداف وبداية الأسبوع.
PhraseMood moodFor(ScheduleEngine e, Day d, {List<Goal> goals = const []}) {
  for (final g in goals) {
    final s = e.goalStatus(g);
    if (s.state != GoalState.achieved && s.ratio >= .8) {
      return PhraseMood.nearGoal;
    }
  }
  if (d == d.weekStart) return PhraseMood.weekStart;
  final y = d.prev;
  if (!y.isBefore(e.input.profile.joinDay) && !y.isAfter(e.input.today)) {
    final p = dayProgress(e.day(y));
    if (p.total >= 3) {
      if (p.ratio >= .8) return PhraseMood.strong;
      if (p.ratio < .4) return PhraseMood.weak;
    }
  }
  return PhraseMood.steady;
}

// ---------------------------------------------------------------------------
// «كافئ نفسك»: التطبيق يقترح (المستخدم ما يكتب المكافآت).
// ---------------------------------------------------------------------------

enum RewardBudget {
  free('مجاني'),
  small('بسيط'),
  big('أكبر');

  const RewardBudget(this.label);
  final String label;
}

class RewardSettings {
  const RewardSettings({this.enabled = true, this.budget = RewardBudget.small});
  final bool enabled;

  /// أعلى ميزانية نقترحها.
  final RewardBudget budget;

  RewardSettings copyWith({bool? enabled, RewardBudget? budget}) =>
      RewardSettings(
        enabled: enabled ?? this.enabled,
        budget: budget ?? this.budget,
      );
  Map<String, Object?> toJson() => {'enabled': enabled, 'budget': budget.name};
  factory RewardSettings.fromJson(Map<String, Object?>? j) => j == null
      ? const RewardSettings()
      : RewardSettings(
          enabled: (j['enabled'] as bool?) ?? true,
          budget:
              RewardBudget.values.asNameMap()[j['budget']] ??
              RewardBudget.small,
        );
}

class RewardIdea {
  const RewardIdea(
    this.key,
    this.title,
    this.icon,
    this.budget,
    this.minutes, {
    this.food = false,
  });
  final String key;
  final String title;
  final String icon;
  final RewardBudget budget;
  final int minutes;

  /// أكل أو شرب: ما نقترحه وقت الصيام.
  final bool food;
}

const rewardIdeas = <RewardIdea>[
  RewardIdea('juice', 'عصير تحبه', 'juice', RewardBudget.small, 30, food: true),
  RewardIdea('walk', 'مشية في مكان تحبه', 'walk', RewardBudget.free, 45),
  RewardIdea('rest', 'ساعة راحة لك', 'rest', RewardBudget.free, 60),
  RewardIdea(
    'restaurant',
    'مطعمك المفضل',
    'restaurant',
    RewardBudget.big,
    90,
    food: true,
  ),
  RewardIdea('outing', 'طلعة قصيرة', 'outing', RewardBudget.big, 120),
  RewardIdea('book', 'كتاب جديد', 'book', RewardBudget.small, 30),
  RewardIdea(
    'dessert',
    'حلا تحبه',
    'dessert',
    RewardBudget.small,
    30,
    food: true,
  ),
  RewardIdea('game', 'العب لعبتك المفضلة', 'games', RewardBudget.free, 45),
  RewardIdea('movie', 'فيلم أو حلقة', 'movie', RewardBudget.free, 60),
  RewardIdea('buy', 'اشترِ شي تحبه', 'shopping', RewardBudget.small, 30),
  RewardIdea(
    'coffee',
    'قهوة من مكانك المفضل',
    'cafe',
    RewardBudget.small,
    30,
    food: true,
  ),
  RewardIdea(
    'tea',
    'كوب شاي على رواق',
    'cafe',
    RewardBudget.free,
    20,
    food: true,
  ),
  RewardIdea('shortwalk', 'مشية قصيرة', 'walk', RewardBudget.free, 15),
  RewardIdea('nophone', '10 دقايق بدون جوال', 'rest', RewardBudget.free, 10),
];

/// أفكار «خذ لك نفَس» لليوم الثقيل: خفيفة ومجانية أو بسيطة.
const _breatherKeys = ['coffee', 'tea', 'shortwalk', 'nophone', 'game'];

/// ثلاث أفكار حسب الميزانية، وبدون أكل وشرب إذا صايم. [seed] يدوّر
/// الاقتراحات (مثلًا رقم اليوم) عشان ما تتكرر نفسها.
List<RewardIdea> rewardOptions(
  RewardBudget budget, {
  required bool fasting,
  int seed = 0,
}) {
  final all = rewardIdeas
      .where((r) => r.budget.index <= budget.index)
      .where((r) => !fasting || !r.food)
      .toList();
  if (all.isEmpty) return all;
  final k = seed % all.length;
  return [...all.skip(k), ...all.take(k)].take(3).toList();
}

/// «خذ لك نفَس»: ثلاث أفكار خفيفة.
List<RewardIdea> breatherOptions({required bool fasting, int seed = 0}) {
  final all = [
    for (final k in _breatherKeys)
      ...rewardIdeas.where((r) => r.key == k && (!fasting || !r.food)),
  ];
  if (all.isEmpty) return all;
  final k = seed % all.length;
  return [...all.skip(k), ...all.take(k)].take(3).toList();
}

/// يوم أمس كان ثقيل (أقل من 40%)؟ مرة كل 3 أيام بالأكثر.
String? breatherTrigger(ScheduleEngine e, {required Day today, Day? last}) {
  if (last != null && today.difference(last) < 3) return null;
  final y = today.prev;
  if (y.isBefore(e.input.profile.joinDay)) return null;
  final p = dayProgress(e.day(y));
  if (p.total < 3 || p.ratio >= .4) return null;
  return 'أمس كان ثقيل، وهذا يصير';
}

enum RewardReason { streak, strongWeek, goal, quit }

class RewardTrigger {
  const RewardTrigger(this.reason, this.text, {this.key});
  final RewardReason reason;

  /// «التزمت بالمشي 7 أيام ورا بعض».
  final String text;

  /// القاعدة أو الهدف أو الخطة.
  final String? key;
}

/// هل يستاهل المستخدم مكافأة اليوم؟ مرة بالأسبوع بالأكثر.
RewardTrigger? rewardTrigger(
  ScheduleEngine e, {
  required Day today,
  List<Goal> goals = const [],
  List<QuitPlan> quits = const [],
  Day? lastReward,
}) {
  if (lastReward != null && today.difference(lastReward) < 7) return null;
  final join = e.input.profile.joinDay;

  // 1) ترك عادة: وصل مرحلة اليوم.
  for (final q in quits) {
    final pr = quitProgress(q, e.input.logs, today);
    if (quitMilestones.contains(pr.currentStreak)) {
      return RewardTrigger(
        RewardReason.quit,
        '${pr.currentStreak} يوم بدون ${q.title}',
        key: q.id,
      );
    }
  }

  // 2) هدف تحقق.
  for (final g in goals) {
    if (e.goalStatus(g).state == GoalState.achieved) {
      return RewardTrigger(
        RewardReason.goal,
        'وصلت هدفك: ${g.title}',
        key: g.id,
      );
    }
  }

  // 3) عادة 7 أيام ورا بعض (آخر 7 أيام كاملة قبل اليوم).
  if (today.difference(join) >= 7) {
    final plans = [for (var k = 1; k <= 7; k++) e.day(today.add(-k))];
    final first = plans.first.items.where(
      (i) => i.counted && i.ruleKey != null && i.kind != ItemKind.prayer,
    );
    for (final i in first) {
      final rk = i.ruleKey!;
      final all = plans.every(
        (p) => p.items.any(
          (x) =>
              x.ruleKey == rk &&
              (x.status == ItemStatus.done || x.status == ItemStatus.auto),
        ),
      );
      if (all) {
        return RewardTrigger(
          RewardReason.streak,
          'التزمت بـ «${i.title}» 7 أيام ورا بعض',
          key: rk,
        );
      }
    }
  }

  // 4) أسبوع 80% فأكثر (نقترحها أول الأسبوع عن الأسبوع اللي فات).
  if (today.difference(today.weekStart) <= 1) {
    final last = today.weekStart.add(-7);
    if (!last.isBefore(join)) {
      final p = weekProgress(e, last);
      if (p.total >= 10 && p.ratio >= .8) {
        return RewardTrigger(
          RewardReason.strongWeek,
          'أسبوعك اللي فات ${p.percent}%',
        );
      }
    }
  }
  return null;
}
