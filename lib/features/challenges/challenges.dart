import 'dart:convert';

import 'package:schedule_core/schedule_core.dart';

import '../../data/repository.dart';
import '../day/fast_sheet.dart' show fastBrokeOf, fastDoneKey;
import '../logs/logs.dart';

// ---------------------------------------------------------------------------
// «التحديات»: هدف قصير (أسبوع لشهر) على شي تسجّله أصلًا. ما فيه تسجيل خاص
// بالتحدي: اللي تسجّله من بطاقة يومي أو «صار شي» أو ورقة الماء ينحسب لحاله
// (سجّل مرة وحدة). «تمّ» بدون كمية = يوم كامل.
//
// ما يصير تحدي: الأدوية، القراءات الصحية، الأكل، المزاج، الدوام.
// القرآن والصلاة: تعاون بس، بدون ترتيب.
// ---------------------------------------------------------------------------

const challengesKey = 'challenges';

/// كيف ينحسب اليوم.
enum ChallengeMetric {
  /// سويتها اليوم؟
  days,

  /// كمية في اليوم (دقائق، صفحات، لتر، ساعات نوم، صلوات).
  amount,
}

/// وحدة الكمية.
enum ChallengeUnit {
  minutes('دقيقة', 'د'),
  pages('صفحة', 'صفحة', 'صفحات'),
  liters('لتر', 'لتر'),
  hours('ساعة', 'س'),
  prayers('صلاة', 'صلاة', 'صلوات');

  const ChallengeUnit(this.word, this.short, [this.few]);
  final String word;
  final String short;

  /// الجمع من 3 لين 10 (صلوات، صفحات)، لو له.
  final String? few;
}

/// مصدر التحدي: نشاط تسجّله في التطبيق.
class ChallengeSource {
  const ChallengeSource({
    required this.id,
    required this.title,
    required this.icon,
    this.unit,
    this.targets = const [],
    this.coopOnly = false,
    this.amountOnly = false,
  });

  /// معرّف سلسلة السجل (habit:walk، water، sleep، prayer، `quit:<id>`، fast).
  final String id;
  final String title;
  final String icon;

  /// لو له كمية.
  final ChallengeUnit? unit;
  final List<num> targets;

  /// تعاون بس (القرآن والصلاة).
  final bool coopOnly;

  /// ما له «سويتها؟» بدون رقم (الماء والنوم).
  final bool amountOnly;
}

/// نوع التحدي مع غيرك (المرحلة المشتركة).
enum ChallengeMode {
  solo,

  /// «نتشجّع سوا»: هدف واحد للكل.
  coop,

  /// «نتنافس»: كل واحد عدّه، بدون إحراج (الترتيب بالأيام بس).
  compete,
}

class Challenge {
  const Challenge({
    required this.id,
    required this.src,
    required this.title,
    required this.icon,
    required this.metric,
    required this.days,
    required this.goal,
    required this.start,
    this.target,
    this.unit,
    this.stopped,
    this.mode = ChallengeMode.solo,
    this.group,
  });

  final String id;
  final String src;
  final String title;
  final String icon;
  final ChallengeMetric metric;

  /// الكمية في اليوم بوحدة [unit].
  final num? target;
  final ChallengeUnit? unit;

  /// طول التحدي بالأيام.
  final int days;

  /// كم يوم لازم يتم عشان تفوز.
  final int goal;
  final Day start;

  /// أوقفته قبل نهايته.
  final Day? stopped;
  final ChallengeMode mode;

  /// معرّف المجموعة لو التحدي مشترك.
  final String? group;

  Day get end => start.add(days - 1);

  /// انتهى (خلصت أيامه أو أوقفته).
  bool overOn(Day today) => stopped != null || today.isAfter(end);

  /// وصف الهدف: «20 د مشي كل يوم» / «كل يوم».
  String get goalText {
    final per = metric == ChallengeMetric.amount && target != null
        ? '${unit?.few != null && target == target!.roundToDouble() ? countOf(target!.toInt(), unit!.short, unit!.few!) : '${_numText(target!)} ${unit?.short ?? ''}'} في اليوم'
        : 'كل يوم';
    final g = goal >= days ? '' : ' · $goal من ${daysCount(days)}';
    return nums('$per$g');
  }

  Challenge copyWith({Day? stopped, Day? start}) => Challenge(
    id: id,
    src: src,
    title: title,
    icon: icon,
    metric: metric,
    target: target,
    unit: unit,
    days: days,
    goal: goal,
    start: start ?? this.start,
    stopped: stopped ?? this.stopped,
    mode: mode,
    group: group,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'src': src,
    't': title,
    'i': icon,
    'm': metric.name,
    if (target != null) 'n': target,
    if (unit != null) 'u': unit!.name,
    'd': days,
    'g': goal,
    's': start.key,
    if (stopped != null) 'x': stopped!.key,
    if (mode != ChallengeMode.solo) 'mode': mode.name,
    if (group != null) 'grp': group,
  };

  factory Challenge.fromJson(Map<String, Object?> j) => Challenge(
    id: j['id']! as String,
    src: j['src']! as String,
    title: j['t'] as String? ?? '',
    icon: j['i'] as String? ?? 'star',
    metric: ChallengeMetric.values.asNameMap()[j['m']] ?? ChallengeMetric.days,
    target: j['n'] as num?,
    unit: ChallengeUnit.values.asNameMap()[j['u']],
    days: (j['d'] as num?)?.toInt() ?? 7,
    goal: (j['g'] as num?)?.toInt() ?? 7,
    start: Day.parse(j['s']! as String),
    stopped: j['x'] == null ? null : Day.parse(j['x']! as String),
    mode: ChallengeMode.values.asNameMap()[j['mode']] ?? ChallengeMode.solo,
    group: j['grp'] as String?,
  );
}

String _numText(num n) =>
    n == n.roundToDouble() ? n.toInt().toString() : n.toString();

List<Challenge> challengesOf(Map<String, String> meta) {
  final raw = meta[challengesKey];
  if (raw == null || raw.isEmpty) return const [];
  try {
    return [
      for (final e in jsonDecode(raw) as List)
        Challenge.fromJson((e as Map).cast<String, Object?>()),
    ];
  } catch (_) {
    return const [];
  }
}

String encodeChallenges(List<Challenge> list) =>
    jsonEncode([for (final c in list) c.toJson()]);

// ---------------------------------------------------------------------------
// المصادر: من روتينك أنت، مع الماء والنوم دائمًا.
// ---------------------------------------------------------------------------

/// عادات معروفة بكمية.
const _known = <String, ChallengeSource>{
  'habit:walk': ChallengeSource(
    id: 'habit:walk',
    title: 'المشي',
    icon: 'walk',
    unit: ChallengeUnit.minutes,
    targets: [10, 20, 30, 45],
  ),
  'habit:sport': ChallengeSource(
    id: 'habit:sport',
    title: 'الرياضة',
    icon: 'sport',
    unit: ChallengeUnit.minutes,
    targets: [20, 30, 45, 60],
  ),
  'habit:study': ChallengeSource(
    id: 'habit:study',
    title: 'المذاكرة',
    icon: 'school',
    unit: ChallengeUnit.minutes,
    targets: [30, 45, 60, 90],
  ),
  'habit:language': ChallengeSource(
    id: 'habit:language',
    title: 'تعلّم لغة',
    icon: 'language',
    unit: ChallengeUnit.minutes,
    targets: [10, 15, 20, 30],
  ),
  'habit:read': ChallengeSource(
    id: 'habit:read',
    title: 'القراءة',
    icon: 'book',
    unit: ChallengeUnit.pages,
    targets: [5, 10, 20, 30],
  ),
  'quran:wird': ChallengeSource(
    id: 'quran:wird',
    title: 'ورد القرآن',
    icon: 'book',
    unit: ChallengeUnit.pages,
    targets: [1, 2, 5, 10, 20],
    coopOnly: true,
  ),
};

const waterSource = ChallengeSource(
  id: 'water',
  title: 'الماء',
  icon: 'water',
  unit: ChallengeUnit.liters,
  targets: [1.5, 2, 2.5, 3],
  amountOnly: true,
);

const sleepSource = ChallengeSource(
  id: 'sleep',
  title: 'النوم',
  icon: 'moon',
  unit: ChallengeUnit.hours,
  targets: [6, 7, 8],
  amountOnly: true,
);

const prayerSource = ChallengeSource(
  id: 'prayer',
  title: 'الصلاة في وقتها',
  icon: 'prayer',
  unit: ChallengeUnit.prayers,
  targets: [3, 4, 5],
  coopOnly: true,
  amountOnly: true,
);

const fastSource = ChallengeSource(
  id: 'fast',
  title: 'الصيام المتقطع',
  icon: 'period',
);

/// من التحديات المعروفة، أو عادة كتبها المستخدم بنفسه؟ (عادته تطلع باسمها
/// زي ما كتبه، فنعرضها لحالها عشان يعرف إن الكل بيشوف الاسم).
bool isOwnSource(ChallengeSource s) =>
    !_known.containsKey(s.id) &&
    !s.id.startsWith('adhkar:') &&
    !const {'water', 'sleep', 'prayer', 'fast'}.contains(s.id);

/// فئات وعادات ما تصير تحدي.
const _noChallenge = {
  'meals',
  'outings',
  'work',
  'sleep',
  'prayer',
  'calendar',
  'contacts',
  'tasks',
  'health',
  'meds',
  'family',
};

/// المصادر المتاحة لك: من روتينك اللي شغّال اليوم، والماء والنوم دائمًا.
List<ChallengeSource> challengeSources(AppData data, Day today) {
  final out = <ChallengeSource>[];
  final seen = <String>{};
  void add(ChallengeSource s) {
    if (seen.add(s.id)) out.add(s);
  }

  for (final r in data.rules) {
    if (r.validTo != null && r.validTo!.isBefore(today)) continue;
    final cfg = r.config;
    switch (cfg) {
      case PrayersConfig(:final track):
        if (track != TrackMode.auto) add(prayerSource);
      case AdhkarConfig(:final morning, :final evening):
        if (morning) {
          add(
            const ChallengeSource(
              id: 'adhkar:morning',
              title: 'أذكار الصباح',
              icon: 'sun',
            ),
          );
        }
        if (evening) {
          add(
            const ChallengeSource(
              id: 'adhkar:evening',
              title: 'أذكار المساء',
              icon: 'moon',
            ),
          );
        }
      case FastingConfig():
        add(fastSource);
      case FlexConfig(:final title, :final icon, :final track, :final category):
        if (track == TrackMode.auto || _noChallenge.contains(category)) break;
        if (r.key.startsWith('meal') || r.key.startsWith('med')) break;
        final k = _known[r.key];
        if (k != null) {
          add(k);
        } else if (r.key.startsWith('quran')) {
          add(_known['quran:wird']!);
        } else {
          add(ChallengeSource(id: r.key, title: title, icon: icon));
        }
      default:
        break;
    }
  }
  for (final q in data.quits) {
    if (!q.active || q.isPrivate) continue;
    add(
      ChallengeSource(
        id: 'quit:${q.id}',
        title: 'ترك ${q.title}',
        icon: 'quit',
      ),
    );
  }
  add(waterSource);
  add(sleepSource);
  // المشي والقراءة حتى لو ما هي في روتينك: تنسجل من «صار شي».
  add(_known['habit:walk']!);
  add(_known['habit:read']!);
  return out;
}

ChallengeSource? sourceById(AppData data, Day today, String id) =>
    challengeSources(data, today).where((s) => s.id == id).firstOrNull ??
    _known[id];

// ---------------------------------------------------------------------------
// الحساب: من السجلات نفسها.
// ---------------------------------------------------------------------------

/// حالة يوم في التحدي.
enum DayMark { met, partial, missed, today, future }

class ChallengeProgress {
  const ChallengeProgress({
    required this.challenge,
    required this.marks,
    required this.amounts,
    required this.met,
    required this.streak,
    required this.todayIndex,
  });
  final Challenge challenge;

  /// علامة كل يوم من البداية للنهاية.
  final List<DayMark> marks;

  /// الكمية المسجّلة كل يوم (بوحدة التحدي) لو له كمية.
  final List<num?> amounts;
  final int met;

  /// كم يوم ورا بعض لين اليوم (اليوم يُحسب لو تمّ).
  final int streak;

  /// رقم اليوم في التحدي (-1 لو اليوم برّاه).
  final int todayIndex;

  int get dayNumber => todayIndex < 0 ? marks.length : todayIndex + 1;

  bool get won => met >= challenge.goal;

  /// باقي أيام تكفي توصل؟
  bool get reachable {
    final left = marks
        .where((m) => m == DayMark.today || m == DayMark.future)
        .length;
    return met + left >= challenge.goal;
  }

  /// اليوم تمّ؟
  bool get todayMet => todayIndex >= 0 && marks[todayIndex] == DayMark.met;

  /// آخر يوم ينسجّل تمّ؟ النوم ينعرف الصبح، فـ«اليوم» = ليلة أمس.
  bool get latestMet => challenge.src != 'sleep'
      ? todayMet
      : todayIndex > 0 && marks[todayIndex - 1] == DayMark.met;

  /// كمية اليوم.
  num? get todayAmount => todayIndex < 0 ? null : amounts[todayIndex];
}

/// ما يحتاج المحرّك إلا للصيام المتقطع.
typedef FastingLookup = bool? Function(Day d);

/// كمية كل يوم من سلسلة السجل: `null` = ما سجّلت شي، `double.infinity` =
/// «تمّ» بدون رقم (ينحسب كامل).
Map<Day, num> _dayAmounts(LogSeries s, ChallengeUnit? unit) {
  final out = <Day, num>{};
  for (final p in s.points) {
    if (p.missed) continue;
    num v;
    if (s.id == 'prayer') {
      // في وقتها بس، القضاء ما ينحسب.
      if (p.text != '✓') continue;
      v = 1;
    } else if (unit == null) {
      v = 1;
    } else if (unit == ChallengeUnit.hours) {
      v = (p.v ?? 0) / 60;
    } else if (unit == ChallengeUnit.pages && p.v2 != null && p.v != null) {
      v = (p.v2! - p.v! + 1).clamp(0, 604);
    } else {
      final n = p.v ?? 0;
      v = n <= 0 ? double.infinity : n;
    }
    out[p.date] = (out[p.date] ?? 0) + v;
  }
  return out;
}

/// كم مسجّل من نشاط [src] في يوم [d]. null = ولا شي. «تمّ» بدون رقم مع
/// وحدة = 0 (تمّ، بس ما نعرف كم).
num? amountOnDay(AppData data, String src, ChallengeUnit? unit, Day d) {
  final s = allSeries(data).where((s) => s.id == src).firstOrNull;
  if (s == null) return null;
  final v = _dayAmounts(s, unit)[d];
  return v == double.infinity ? 0 : v;
}

ChallengeProgress progressOf(
  Challenge c,
  AppData data,
  Day today, {
  Map<String, LogSeries>? series,
  FastingLookup? fasting,
}) {
  final all = series ?? {for (final s in allSeries(data)) s.id: s};
  final unit = c.metric == ChallengeMetric.amount ? c.unit : null;
  Map<Day, num> amounts = const {};
  if (c.src == 'fast') {
    amounts = {
      for (var i = 0; i < c.days; i++)
        // صام أقل من المطلوب = يوم ناقص، مو فايت.
        if (fastBrokeOf(data.meta, c.start.add(i)) != null)
          c.start.add(i): .5
        else if (data.meta.containsKey(fastDoneKey(c.start.add(i))) ||
            fasting?.call(c.start.add(i)) == true)
          c.start.add(i): 1,
    };
  } else {
    final s = all[c.src];
    if (s != null) amounts = _dayAmounts(s, unit);
  }
  final need = unit == null ? 1 : (c.target ?? 1);
  final marks = <DayMark>[];
  final vals = <num?>[];
  var met = 0;
  final last = c.stopped ?? c.end;
  for (var i = 0; i < c.days; i++) {
    final d = c.start.add(i);
    final v = amounts[d];
    vals.add(v == double.infinity ? need : v);
    final ok = v != null && v >= need - 1e-6;
    // الصيام: اليوم ما ينحسب لحاله لين يخلص، إلا لو قال «نفّذته».
    final fastPending =
        c.src == 'fast' && d == today && !data.meta.containsKey(fastDoneKey(d));
    if (ok && !fastPending && !d.isAfter(last) && !d.isAfter(today)) met++;
    if (d.isAfter(today) || d.isAfter(last)) {
      marks.add(DayMark.future);
    } else if (d == today) {
      marks.add(ok && !fastPending ? DayMark.met : DayMark.today);
    } else {
      marks.add(
        ok
            ? DayMark.met
            : (v != null && v > 0 ? DayMark.partial : DayMark.missed),
      );
    }
  }
  final ti = today.difference(c.start);
  final todayIndex = ti >= 0 && ti < c.days && !today.isAfter(last) ? ti : -1;
  var streak = 0;
  var idx = today.difference(c.start);
  if (idx >= c.days) idx = c.days - 1;
  if (idx >= 0 && marks[idx] != DayMark.met) idx--;
  for (var i = idx; i >= 0 && marks[i] == DayMark.met; i--) {
    streak++;
  }
  return ChallengeProgress(
    challenge: c,
    marks: marks,
    amounts: vals,
    met: met,
    streak: streak,
    todayIndex: todayIndex,
  );
}

/// تمّ يوم [d] في التحدي؟
bool dayMet(ChallengeProgress p, Day d) {
  final i = d.difference(p.challenge.start);
  if (i < 0 || i >= p.marks.length) return false;
  return p.marks[i] == DayMark.met;
}

/// السطر اللي يطلع بعد التسجيل: التحديات اللي تمّ يومها بهالتسجيل.
List<String> challengeNewsOf(
  AppData before,
  AppData after,
  Day today, {
  FastingLookup? fasting,
}) {
  final list = challengesOf(after.meta).where((c) => !c.overOn(today));
  if (list.isEmpty) return const [];
  final sb = {for (final s in allSeries(before)) s.id: s};
  final sa = {for (final s in allSeries(after)) s.id: s};
  final out = <String>[];
  for (final c in list) {
    if (today.isBefore(c.start)) continue;
    final b = progressOf(c, before, today, series: sb, fasting: fasting);
    final a = progressOf(c, after, today, series: sa, fasting: fasting);
    if (!dayMet(b, today) && dayMet(a, today)) {
      out.add(
        a.won && !b.won
            ? 'فزت بتحدي ${c.title} 🎉'
            : nums('تحدي ${c.title}: ${a.met} من ${c.goal} ✓'),
      );
    }
  }
  return out;
}
