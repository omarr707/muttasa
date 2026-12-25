import 'day.dart';
import 'format.dart' show g;
import 'notifications.dart';
import 'profile.dart' show NotifyKind;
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
  /// الافتراضي: ما نرسل إلا إذا غبت عن التطبيق (بعد يومين، ثم 5، ثم 10).
  away('لما أغيب بس'),
  daily('كل يوم'),
  everyOther('كل يومين'),
  twiceWeek('مرتين بالأسبوع');

  const PhraseFreq(this.label);
  final String label;
}

class MotivationSettings {
  const MotivationSettings({
    this.enabled = true,
    this.freq = PhraseFreq.away,
    this.minute = 20 * 60,
  });
  final bool enabled;
  final PhraseFreq freq;

  /// وقت التنبيه (الافتراضي 8 م: بعد الدوام وقبل النوم).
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
    'v': 2,
  };
  factory MotivationSettings.fromJson(Map<String, Object?>? j) => j == null
      ? const MotivationSettings()
      : MotivationSettings(
          enabled: (j['enabled'] as bool?) ?? true,
          // النسخة 2: كل الناس ينتقلون مرة وحدة لـ«لما أغيب بس».
          freq: j['v'] == 2
              ? PhraseFreq.values.asNameMap()[j['freq']] ?? PhraseFreq.away
              : PhraseFreq.away,
          minute: j['v'] == 2 ? (j['minute'] as int?) ?? 20 * 60 : 20 * 60,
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
Map<PhraseMood, List<String>> get phraseLibrary => {
  PhraseMood.strong: [
    g(
      'أمس كان يوم حلو. كمّل على نفس الخطى',
      'أمس كان يوم حلو. كمّلي على نفس الخطى',
    ),
    'التزامك أمس واضح. اليوم خطوة زيادة',
    'يوم قوي ورا يوم قوي، كذا تنبني العادة',
    g('أنت ماشي صح. خلّ اليوم مثل أمس', 'أنتِ ماشية صح. خلّي اليوم مثل أمس'),
  ],
  PhraseMood.weak: [
    g(
      'أمس ما مشى مثل ما تبغى؟ عادي، اليوم صفحة جديدة',
      'أمس ما مشى مثل ما تبغين؟ عادي، اليوم صفحة جديدة',
    ),
    g('ابدأ بشي صغير اليوم، والباقي يجي', 'ابدئي بشي صغير اليوم، والباقي يجي'),
    g(
      'مو لازم يوم كامل. مهمة وحدة تكفي تبدأ فيها',
      'مو لازم يوم كامل. مهمة وحدة تكفي تبدئين فيها',
    ),
    g(
      'كل يوم فرصة. اختر أهم شي اليوم وابدأ فيه',
      'كل يوم فرصة. اختاري أهم شي اليوم وابدئي فيه',
    ),
  ],
  PhraseMood.weekStart: [
    g(
      'أسبوع جديد. وش أهم شي تبغى تنجزه فيه؟',
      'أسبوع جديد. وش أهم شي تبغين تنجزينه فيه؟',
    ),
    g(
      'بداية أسبوع، رتّب يومك وخلّ فيه وقت لنفسك',
      'بداية أسبوع، رتّبي يومك وخلّي فيه وقت لنفسك',
    ),
    'أسبوع جديد وفرصة جديدة. خطوة خطوة',
  ],
  PhraseMood.nearGoal: [
    g(
      'باقي لك شوي على هدفك. لا توقف الحين',
      'باقي لك شوي على هدفك. لا توقفين الحين',
    ),
    g('قربت توصل. كمّل', 'قربتي توصلين. كمّلي'),
    g(
      'هدفك صار قريب. يوم أو يومين التزام وتوصل',
      'هدفك صار قريب. يوم أو يومين التزام وتوصلين',
    ),
  ],
  PhraseMood.steady: [
    g(
      'رتّب يومك، وخلّ فيه وقت للناس اللي يهمّونك',
      'رتّبي يومك، وخلّي فيه وقت للناس اللي يهمّونك',
    ),
    'القليل الدائم أحسن من الكثير المنقطع',
    g('خذ يومك بهدوء، مهمة ورا مهمة', 'خذي يومك بهدوء، مهمة ورا مهمة'),
    g('وقتك لك. وزّعه على اللي يهمّك', 'وقتك لك. وزّعيه على اللي يهمّك'),
    g('ابدأ بالأهم، والباقي يمشي', 'ابدئي بالأهم، والباقي يمشي'),
  ],
};

/// هل اليوم يوم عبارة؟
bool phraseDue(Day d, PhraseFreq f) => switch (f) {
  PhraseFreq.away => false,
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
  for (final goal in goals) {
    if (e.goalStatus(goal).state == GoalState.achieved) {
      return RewardTrigger(
        RewardReason.goal,
        g('وصلت هدفك: ${goal.title}', 'وصلتي هدفك: ${goal.title}'),
        key: goal.id,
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
          g(
            'التزمت بـ «${i.title}» 7 أيام ورا بعض',
            'التزمتي بـ «${i.title}» 7 أيام ورا بعض',
          ),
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

/// بعد كم يوم من آخر فتح للتطبيق نرسل «وحشتنا»، ثم نوقف.
const comebackDays = [2, 5, 10];

/// رسالة الغياب: مربوطة بعادة أو هدف إذا فيه، وإلا حكمة قصيرة.
/// [n] ترتيب الرسالة (0، 1، 2) عشان ما تتكرر نفس الجملة.
String comebackText({required int n, String? habit, String? goal}) {
  final wisdom = [
    g(
      'القليل الدائم خير من الكثير المنقطع. ابدأ اليوم بخطوة وحدة.',
      'القليل الدائم خير من الكثير المنقطع. ابدئي اليوم بخطوة وحدة.',
    ),
    g(
      'ما فات ما يرجع، بس اليوم كله لك. وش أول شي بتسويه؟',
      'ما فات ما يرجع، بس اليوم كله لك. وش أول شي بتسوينه؟',
    ),
    g(
      'ابدأ من مكانك، بخطوة صغيرة. يومك ينتظرك في مُتَّسَع.',
      'ابدئي من مكانك، بخطوة صغيرة. يومك ينتظرك في مُتَّسَع.',
    ),
  ];
  if (n == 0 && habit != null) {
    return 'خطوة صغيرة اليوم أحسن من ولا شي. «$habit» ينتظرك.';
  }
  if (n == 1 && goal != null) {
    return g(
      'هدفك «$goal» أقرب مما تتوقع. افتح وشوف وين وصلت.',
      'هدفك «$goal» أقرب مما تتوقعين. افتحي وشوفي وين وصلتي.',
    );
  }
  return wisdom[n % wisdom.length];
}

/// تنبيه الغياب ليوم [d] لو هو بعد آخر فتح بيومين أو 5 أو 10.
PlannedNotification? comebackNotification(
  MotivationSettings m,
  Day d, {
  required Day? lastOpen,
  String? habit,
  String? goal,
}) {
  if (!m.enabled || m.freq != PhraseFreq.away || lastOpen == null) return null;
  final n = comebackDays.indexOf(d.difference(lastOpen));
  if (n < 0) return null;
  return PlannedNotification(
    id: notificationId(d, 'comeback'),
    date: d,
    minute: m.minute,
    kind: NotifyKind.suggestions,
    itemKey: 'comeback',
    title: 'مُتَّسَع',
    body: comebackText(n: n, habit: habit, goal: goal),
    suggestion: true,
  );
}
