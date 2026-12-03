import 'day.dart';
import 'records.dart';

/// «ترك عادة»: خطة صغيرة تعيش داخل اليوم. لا نصائح طبية، تذكير وتسجيل فقط.
/// الكلمة «سيئة» لا تظهر، والزلّة لا تصفّر العداد.
enum QuitKind {
  smoking('التدخين', 'smoke_free', 'سجائر، فيب، شيشة'),
  sleep('السهر', 'bedtime', 'النوم المتأخر'),
  phone('الجوال والسوشيال', 'smartphone', 'التمرير، المقاطع القصيرة'),
  sugar('الأكل والسكر', 'cookie', 'حلويات، مشروبات غازية'),
  spending('المصاريف', 'payments', 'شراء اندفاعي، توصيل'),
  private('عادة خاصة', 'lock', 'اسم محايد وقفل'),
  custom('عادة من عندك', 'flag', '');

  const QuitKind(this.label, this.icon, this.hint);
  final String label;
  final String icon;
  final String hint;

  /// «بدون تدخين»، «بدون سهر»…
  String get cleanLabel => switch (this) {
    QuitKind.smoking => 'بدون تدخين',
    QuitKind.sleep => 'نمت بدري',
    QuitKind.phone => 'ضمن الحد',
    QuitKind.sugar => 'بدون سكر زايد',
    QuitKind.spending => 'بدون شراء اندفاعي',
    QuitKind.private || QuitKind.custom => 'يوم نظيف',
  };
}

/// مراحل الخطة: مراحل لا درجات.
enum QuitStage {
  start('بداية', 30, 'تجربة أولى تحس فيها بالفرق'),
  steady('ثبات', 90, 'تغطي المتوسط وتزيد عليه'),
  free('تحرّر', 180, 'لمن يبغى يقفل الباب نهائيًا');

  const QuitStage(this.label, this.days, this.hint);
  final String label;
  final int days;
  final String hint;
}

/// التدخين: تخفيف تدريجي أو يوم إقلاع.
enum QuitMethod {
  taper('تخفيف تدريجي'),
  quitDay('يوم إقلاع');

  const QuitMethod(this.label);
  final String label;
}

/// متى تجي الرغبة غالبًا، والبديل الافتراضي لها.
enum CravingTime {
  wake('بعد الصحيان', 'اشرب كوب ماء', 'water'),
  coffee('مع القهوة', 'كوب ماء أول', 'coffee'),
  lunch('بعد الغداء', 'مشي خفيف 5 دقائق', 'walk'),
  afterWork('بعد الدوام', 'مشي 5 دقائق', 'walk'),
  friends('مع الربع', 'خلّ يدك مشغولة', 'friends'),
  bed('قبل النوم', 'تنفّس دقيقتين', 'breathe'),
  stress('وقت التوتر', 'تنفّس', 'breathe');

  const CravingTime(this.label, this.alt, this.icon);
  final String label;
  final String alt;
  final String icon;
}

/// وقت رغبة واحد وبديله. [minute] يغلب الحساب التلقائي إذا وُجد.
class Craving {
  const Craving({required this.when, this.alt, this.minute});
  final CravingTime when;
  final String? alt;
  final int? minute;

  String get altText => (alt == null || alt!.trim().isEmpty) ? when.alt : alt!;

  Map<String, Object?> toJson() => {
    'when': when.name,
    'alt': alt,
    'minute': minute,
  };

  factory Craving.fromJson(Map<String, Object?> j) => Craving(
    when: CravingTime.values.byName(j['when']! as String),
    alt: j['alt'] as String?,
    minute: j['minute'] as int?,
  );
}

/// خطة ترك عادة.
class QuitPlan {
  const QuitPlan({
    required this.id,
    required this.kind,
    this.name,
    required this.startDay,
    this.stage = QuitStage.steady,
    this.method = QuitMethod.taper,
    this.perDay = 0,
    this.packPrice = 0,
    this.packSize = 20,
    this.quitDay,
    this.cravings = const [],
    this.active = true,
    this.ease = 0,
    this.limit = 0,
  });

  final String id;
  final QuitKind kind;

  /// الاسم الظاهر. للعادة الخاصة اسم محايد مثل «حماية البصر».
  final String? name;
  final Day startDay;
  final QuitStage stage;
  final QuitMethod method;

  /// كم مرة في اليوم قبل الخطة (سجائر في اليوم مثلًا).
  final int perDay;

  /// سعر العلبة، لحساب التوفير.
  final int packPrice;
  final int packSize;

  /// يوم الإقلاع (لطريقة «يوم إقلاع»).
  final Day? quitDay;
  final List<Craving> cravings;
  final bool active;

  /// كم أسبوعًا رجعنا في التخفيف («خفّف الخطة هالأسبوع»).
  final int ease;

  /// حد يومي يسجّله المستخدم بنفسه (ساعات الجوال مثلًا). صفر = بدون حد.
  final int limit;

  bool get isPrivate => kind == QuitKind.private;
  String get title =>
      (name == null || name!.trim().isEmpty) ? kind.label : name!.trim();

  /// مفتاح تسجيل اليوم: نظيف (تمّ) أو زلّة (ما تمّ).
  String get checkKey => 'quit:$id';

  /// عداد «رغبة قاومتها» في اليوم.
  String get urgeKey => 'quiturge:$id';

  int dayNumber(Day d) => d.difference(startDay) + 1;

  /// المرحلة الحالية: أول مرحلة ما خلصت.
  QuitStage stageOn(Day d) {
    final n = dayNumber(d);
    for (final s in QuitStage.values) {
      if (n <= s.days) return s;
    }
    return QuitStage.free;
  }

  /// حد اليوم في التخفيف التدريجي: 75٪ ثم 50٪ ثم 25٪ ثم صفر، أسبوع لكل خطوة.
  /// [easeWeeks] يرجع خطوة لو المستخدم طلب «خفّف الخطة».
  int targetOn(Day d, {int? easeWeeks}) {
    final back = easeWeeks ?? ease;
    if (kind != QuitKind.smoking || perDay <= 0) return 0;
    if (method == QuitMethod.quitDay) {
      final q = quitDay ?? startDay;
      return d.isBefore(q) ? perDay : 0;
    }
    final week = (d.difference(startDay) ~/ 7 - back).clamp(0, 99);
    const steps = [75, 50, 25, 0];
    final pct = week < steps.length ? steps[week] : 0;
    return (perDay * pct / 100).round();
  }

  QuitPlan copyWith({
    String? name,
    QuitStage? stage,
    QuitMethod? method,
    int? perDay,
    int? packPrice,
    Day? quitDay,
    List<Craving>? cravings,
    bool? active,
    int? ease,
    int? limit,
  }) => QuitPlan(
    id: id,
    kind: kind,
    name: name ?? this.name,
    startDay: startDay,
    stage: stage ?? this.stage,
    method: method ?? this.method,
    perDay: perDay ?? this.perDay,
    packPrice: packPrice ?? this.packPrice,
    packSize: packSize,
    quitDay: quitDay ?? this.quitDay,
    cravings: cravings ?? this.cravings,
    active: active ?? this.active,
    ease: ease ?? this.ease,
    limit: limit ?? this.limit,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'name': name,
    'startDay': startDay.key,
    'stage': stage.name,
    'method': method.name,
    'perDay': perDay,
    'packPrice': packPrice,
    'packSize': packSize,
    'quitDay': quitDay?.key,
    'cravings': cravings.map((c) => c.toJson()).toList(),
    'active': active,
    'ease': ease,
    'limit': limit,
  };

  factory QuitPlan.fromJson(Map<String, Object?> j) => QuitPlan(
    id: j['id']! as String,
    kind: QuitKind.values.byName(j['kind']! as String),
    name: j['name'] as String?,
    startDay: Day.parse(j['startDay']! as String),
    stage: QuitStage.values.byName((j['stage'] as String?) ?? 'steady'),
    method: QuitMethod.values.byName((j['method'] as String?) ?? 'taper'),
    perDay: (j['perDay'] as int?) ?? 0,
    packPrice: (j['packPrice'] as int?) ?? 0,
    packSize: (j['packSize'] as int?) ?? 20,
    quitDay: j['quitDay'] == null ? null : Day.parse(j['quitDay']! as String),
    cravings: [
      for (final c in (j['cravings'] as List?) ?? const [])
        Craving.fromJson((c as Map).cast<String, Object?>()),
    ],
    active: (j['active'] as bool?) ?? true,
    ease: (j['ease'] as int?) ?? 0,
    limit: (j['limit'] as int?) ?? 0,
  );
}

/// ملخص التقدم. لا تصفير: الزلّة تضيف يومًا للمجموع ولا تمسح ما قبلها.
class QuitProgress {
  const QuitProgress({
    required this.clean,
    required this.slips,
    required this.elapsed,
    required this.bestStreak,
    required this.currentStreak,
    required this.urges,
    required this.saved,
    required this.dayNumber,
    required this.stage,
    required this.checkedToday,
  });

  /// أيام نظيفة مسجّلة.
  final int clean;
  final int slips;

  /// الأيام اللي مضت من الخطة (لليوم إذا سجّله).
  final int elapsed;
  final int bestStreak;
  final int currentStreak;
  final int urges;

  /// التوفير التقريبي بالعملة (للتدخين).
  final int saved;
  final int dayNumber;
  final QuitStage stage;

  /// null = ما سجّل اليوم، true = نظيف، false = زلّة.
  final bool? checkedToday;
}

/// يحسب التقدم من السجلات حتى [today].
QuitProgress quitProgress(QuitPlan p, Map<String, ItemLog> logs, Day today) {
  var clean = 0, slips = 0, best = 0, run = 0, urges = 0, smokedOnSlips = 0;
  var days = 0;
  bool? todayState;
  for (var d = p.startDay; !d.isAfter(today); d = d.next) {
    final l = logs[recordKey(d, p.checkKey)];
    urges += (logs[recordKey(d, p.urgeKey)]?.value ?? 0);
    final isToday = d == today;
    if (l == null) {
      // يوم ماضٍ بلا تسجيل: ما نحسبه زلّة ولا نظيف، ويقطع السلسلة.
      if (!isToday) {
        days++;
        run = 0;
      }
      continue;
    }
    days++;
    if (l.status == ItemStatus.done) {
      clean++;
      run++;
      if (run > best) best = run;
      if (isToday) todayState = true;
    } else {
      slips++;
      run = 0;
      smokedOnSlips += l.value ?? 1;
      if (isToday) todayState = false;
    }
  }
  var saved = 0;
  if (p.kind == QuitKind.smoking && p.perDay > 0 && p.packPrice > 0) {
    final avoided = (clean + slips) * p.perDay - smokedOnSlips;
    saved = (avoided.clamp(0, 1 << 30) * p.packPrice / p.packSize).round();
  }
  return QuitProgress(
    clean: clean,
    slips: slips,
    elapsed: days,
    bestStreak: best,
    currentStreak: run,
    urges: urges,
    saved: saved,
    dayNumber: p.dayNumber(today),
    stage: p.stageOn(today),
    checkedToday: todayState,
  );
}

/// وقت الرغبة بالدقائق من يوم المستخدم. «وقت التوتر» ما له وقت.
int? cravingMinute(
  Craving c, {
  required int wake,
  required int bedtime,
  int? workEnd,
  int? lunch,
}) {
  if (c.minute != null) return c.minute;
  return switch (c.when) {
    CravingTime.wake => wake + 15,
    CravingTime.coffee => wake + 75,
    CravingTime.lunch => (lunch ?? 13 * 60) + 40,
    CravingTime.afterWork => (workEnd ?? 17 * 60) + 20,
    CravingTime.friends => 21 * 60,
    CravingTime.bed => bedtime - 20,
    CravingTime.stress => null,
  };
}

/// سطر بديل في «يومي». اختياري ولا يدخل نسبة الإنجاز.
class QuitLine {
  const QuitLine({
    required this.key,
    required this.planId,
    required this.minute,
    required this.title,
    required this.icon,
  });
  final String key;
  final String planId;
  final int minute;
  final String title;
  final String icon;
}

/// بدائل اليوم لكل الخطط الفعّالة. العادة الخاصة تظهر باسم «وقت الهدوء».
List<QuitLine> quitLines(
  List<QuitPlan> plans,
  Day d, {
  required int wake,
  required int bedtime,
  int? workEnd,
  int? lunch,
}) {
  final out = <QuitLine>[];
  for (final p in plans) {
    if (!p.active || d.isBefore(p.startDay)) continue;
    for (final c in p.cravings) {
      final m = cravingMinute(
        c,
        wake: wake,
        bedtime: bedtime,
        workEnd: workEnd,
        lunch: lunch,
      );
      if (m == null) continue;
      out.add(
        QuitLine(
          key: 'quitalt:${p.id}:${c.when.name}',
          planId: p.id,
          minute: m.clamp(0, 1439),
          title: p.isPrivate
              ? 'وقت الهدوء · ${c.altText}'
              : '${c.when.label}: ${c.altText}',
          icon: p.isPrivate ? 'breathe' : c.when.icon,
        ),
      );
    }
  }
  out.sort((a, b) => a.minute.compareTo(b.minute));
  return out;
}
