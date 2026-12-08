part of 'rules.dart';

// ---------------------------------------------------------------------------
// «أدويتي»: تذكير وتسجيل فقط، بدون أي نصيحة طبية. الجرعة نص يكتبه
// المستخدم كما هو، والوقت مربوط بيومه (الريق، الوجبات، النوم) أو ساعة ثابتة.
// كل دواء يطلع سطرًا خفيفًا في وقته ولا يدخل حلقة الإنجاز.
// ---------------------------------------------------------------------------

enum MedForm {
  pill('حبة', 'pill'),
  capsule('كبسولة', 'pill'),
  injection('إبرة', 'injection'),
  drops('قطرة', 'drops'),
  syrup('شراب', 'syrup'),
  inhaler('بخاخ', 'inhaler'),
  supplement('مكمّل', 'pill');

  const MedForm(this.label, this.icon);
  final String label;
  final String icon;
}

enum MedFreq {
  daily('كل يوم'),
  days('أيام محددة'),
  weekly('أسبوعيًا'),
  monthly('شهريًا'),
  everyN('كل كم يوم'),
  asNeeded('عند الحاجة');

  const MedFreq(this.label);
  final String label;
}

/// ربط وقت الدواء بيومك.
enum MedAnchor {
  wake('على الريق'),
  breakfast('مع الفطور'),
  lunch('بعد الغداء'),
  dinner('مع العشاء'),
  bed('قبل النوم'),
  fixed('ساعة ثابتة');

  const MedAnchor(this.label);
  final String label;
}

class MedTime {
  const MedTime(this.anchor, [this.minute]);
  final MedAnchor anchor;

  /// للساعة الثابتة فقط: دقيقة من منتصف الليل.
  final int? minute;

  Map<String, Object?> toJson() => {
    'a': anchor.name,
    if (minute != null) 'm': minute,
  };
  factory MedTime.fromJson(Map<String, Object?> j) => MedTime(
    MedAnchor.values.asNameMap()[j['a']] ?? MedAnchor.fixed,
    (j['m'] as num?)?.toInt(),
  );
}

/// أصوات تنبيه الدواء (ملفات داخل التطبيق: الآيفون ما يسمح بغيرها).
enum MedTone {
  bell('جرس ناعم', 'med_bell'),
  tap('نقرتين', 'med_tap'),
  calm('هادي', 'med_calm'),
  clear('واضح', 'med_clear'),
  alarm('منبّه قصير', 'med_alarm'),
  system('صوت الجوال', null);

  const MedTone(this.label, this.file);
  final String label;

  /// اسم الملف بدون امتداد (wav)، أو null لصوت النظام.
  final String? file;
}

class Med {
  const Med({
    required this.id,
    required this.name,
    this.form = MedForm.pill,
    this.dose = '',
    this.freq = MedFreq.daily,
    this.days = allWeekdays,
    this.monthDay = 1,
    this.everyN = 2,
    required this.start,
    this.end,
    this.times = const [MedTime(MedAnchor.breakfast)],
    this.tone = MedTone.bell,
    this.renag = true,
    this.important = false,
    this.hideName = false,
    this.stock,
    this.paused = false,
  });

  final String id;
  final String name;
  final MedForm form;

  /// الجرعة كما كتبها المستخدم: «حبة»، «10 وحدات».
  final String dose;
  final MedFreq freq;

  /// للأيام المحددة والأسبوعي (1=الإثنين … 7=الأحد).
  final Set<int> days;

  /// للشهري: يوم الشهر (لو الشهر أقصر: آخر يوم).
  final int monthDay;

  /// لـ«كل كم يوم»: يُعد من [start].
  final int everyN;
  final Day start;

  /// آخر يوم (كورس). null = مستمر.
  final Day? end;
  final List<MedTime> times;
  final MedTone tone;

  /// تذكير ثاني بعد 10 د إذا ما سجّلت.
  final bool renag;

  /// «مهم»: ما يسكت مع النوم المؤقت والقيلولة، ومستوى انتباه أعلى.
  final bool important;

  /// القفل يقول «وقت دوائك» بدل الاسم.
  final bool hideName;

  /// الباقي عندك (اختياري). ينقص مع كل «أخذته».
  final int? stock;
  final bool paused;

  bool get scheduled => freq != MedFreq.asNeeded;

  /// هل له موعد في [d]؟
  bool dueOn(Day d) {
    if (paused || !scheduled) return false;
    if (d.isBefore(start)) return false;
    if (end != null && d.isAfter(end!)) return false;
    switch (freq) {
      case MedFreq.daily:
        return true;
      case MedFreq.days:
      case MedFreq.weekly:
        return days.contains(d.weekday);
      case MedFreq.monthly:
        final last = DateTime(d.year, d.month + 1, 0).day;
        return d.day == (monthDay > last ? last : monthDay);
      case MedFreq.everyN:
        final n = everyN < 1 ? 1 : everyN;
        return d.difference(start) % n == 0;
      case MedFreq.asNeeded:
        return false;
    }
  }

  /// وصف مختصر: «كل يوم · مع الفطور».
  String get summary {
    final when = times.map((t) => t.anchor.label).toSet().join(' و');
    final how = switch (freq) {
      MedFreq.daily => 'كل يوم',
      MedFreq.days => 'أيام محددة',
      MedFreq.weekly => 'أسبوعيًا',
      MedFreq.monthly => 'شهريًا يوم $monthDay',
      MedFreq.everyN => 'كل $everyN أيام',
      MedFreq.asNeeded => 'عند الحاجة',
    };
    return scheduled ? '$how · $when' : how;
  }

  Med copyWith({
    String? name,
    MedForm? form,
    String? dose,
    MedFreq? freq,
    Set<int>? days,
    int? monthDay,
    int? everyN,
    Day? start,
    Day? end,
    bool clearEnd = false,
    List<MedTime>? times,
    MedTone? tone,
    bool? renag,
    bool? important,
    bool? hideName,
    int? stock,
    bool clearStock = false,
    bool? paused,
  }) => Med(
    id: id,
    name: name ?? this.name,
    form: form ?? this.form,
    dose: dose ?? this.dose,
    freq: freq ?? this.freq,
    days: days ?? this.days,
    monthDay: monthDay ?? this.monthDay,
    everyN: everyN ?? this.everyN,
    start: start ?? this.start,
    end: clearEnd ? null : (end ?? this.end),
    times: times ?? this.times,
    tone: tone ?? this.tone,
    renag: renag ?? this.renag,
    important: important ?? this.important,
    hideName: hideName ?? this.hideName,
    stock: clearStock ? null : (stock ?? this.stock),
    paused: paused ?? this.paused,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'form': form.name,
    'dose': dose,
    'freq': freq.name,
    'days': (days.toList()..sort()),
    'monthDay': monthDay,
    'everyN': everyN,
    'start': start.key,
    'end': end?.key,
    'times': [for (final t in times) t.toJson()],
    'tone': tone.name,
    'renag': renag,
    'important': important,
    'hideName': hideName,
    'stock': stock,
    'paused': paused,
  };

  factory Med.fromJson(Map<String, Object?> j) => Med(
    id: j['id']! as String,
    name: j['name']! as String,
    form: MedForm.values.asNameMap()[j['form']] ?? MedForm.pill,
    dose: (j['dose'] as String?) ?? '',
    freq: MedFreq.values.asNameMap()[j['freq']] ?? MedFreq.daily,
    days: j['days'] == null
        ? allWeekdays
        : {...(j['days']! as List).cast<int>()},
    monthDay: (j['monthDay'] as num?)?.toInt() ?? 1,
    everyN: (j['everyN'] as num?)?.toInt() ?? 2,
    start: Day.parse(j['start']! as String),
    end: j['end'] == null ? null : Day.parse(j['end']! as String),
    times: [
      for (final t in (j['times'] as List?) ?? const [])
        MedTime.fromJson((t as Map).cast<String, Object?>()),
    ],
    tone: MedTone.values.asNameMap()[j['tone']] ?? MedTone.bell,
    renag: (j['renag'] as bool?) ?? true,
    important: (j['important'] as bool?) ?? false,
    hideName: (j['hideName'] as bool?) ?? false,
    stock: (j['stock'] as num?)?.toInt(),
    paused: (j['paused'] as bool?) ?? false,
  );
}

class MedsConfig extends RuleConfig {
  const MedsConfig({this.meds = const []});
  final List<Med> meds;
  @override
  RuleKind get kind => RuleKind.meds;
  @override
  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'meds': [for (final m in meds) m.toJson()],
  };
  factory MedsConfig.fromJson(Map<String, Object?> j) => MedsConfig(
    meds: [
      for (final m in (j['meds'] as List?) ?? const [])
        Med.fromJson((m as Map).cast<String, Object?>()),
    ],
  );
}

/// مفتاح سطر الدواء في اليوم: `med:<id>#<n>`.
String medLineKey(String id, int n) => 'med:$id#$n';

/// معرّف الدواء من مفتاح السطر، أو null.
String? medIdOf(String key) {
  if (!key.startsWith('med:')) return null;
  final h = key.indexOf('#');
  return key.substring(4, h < 0 ? key.length : h);
}
