import 'day.dart';

/// صلة الشخص.
enum Relation {
  parent('الوالدين', 'أمي أو أبوي'),
  wife('زوجتي', 'زوجتي'),
  husband('زوجي', 'زوجي'),
  child('الأبناء', 'ابني أو بنتي'),
  sibling('الإخوان', 'أخ أو أخت'),
  family('أقارب', 'من الأقارب'),
  friend('صديق', 'صديق'),
  colleague('زميل', 'زميل'),
  neighbor('جار', 'جار');

  const Relation(this.label, this.chip);
  final String label;

  /// اسم الاختيار في «وش يكون لك؟».
  final String chip;

  bool get spouse => this == wife || this == husband;

  /// يعيشون معك عادة، فما نقترح لهم اتصالًا دوريًا.
  bool get household => spouse || this == child;
}

/// طرق التواصل الثلاث اللي يتوزّع عليها العدد.
enum ContactWay {
  call('اتصال', 'call'),
  message('رسالة', 'message'),
  visit('زيارة', 'visit');

  const ContactWay(this.label, this.icon);
  final String label;
  final String icon;
}

/// أوزان «وزّع لي» حسب العلاقة (من 100).
Map<ContactWay, int> relationWeights(Relation r) => switch (r) {
  Relation.parent => {
    ContactWay.visit: 45,
    ContactWay.call: 40,
    ContactWay.message: 15,
  },
  Relation.family || Relation.sibling => {
    ContactWay.call: 50,
    ContactWay.visit: 30,
    ContactWay.message: 20,
  },
  Relation.friend => {
    ContactWay.message: 50,
    ContactWay.call: 35,
    ContactWay.visit: 15,
  },
  Relation.colleague => {ContactWay.message: 70, ContactWay.call: 30},
  Relation.neighbor => {
    ContactWay.visit: 50,
    ContactWay.message: 30,
    ContactWay.call: 20,
  },
  _ => {ContactWay.message: 60, ContactWay.call: 40},
};

/// يقسم [n] مرة على الطرق المتاحة حسب الأوزان (أكبر باقٍ). الزيارة بحد
/// أقصى مرتين في الأسبوع، والزائد يروح للاتصال أو الرسالة.
Map<ContactWay, int> distributeWays(
  int n,
  Map<ContactWay, int> weights,
  Set<ContactWay> enabled, {
  bool weekly = true,
}) {
  final ks = [
    for (final w in ContactWay.values)
      if (enabled.contains(w) && (weights[w] ?? 0) > 0) w,
  ];
  final out = {for (final w in ContactWay.values) w: 0};
  if (n <= 0) return out;
  if (ks.isEmpty) {
    final first = enabled.isEmpty ? ContactWay.call : enabled.first;
    out[first] = n;
    return out;
  }
  final tot = ks.fold<int>(0, (a, k) => a + weights[k]!);
  final rem = <ContactWay, double>{};
  var used = 0;
  for (final k in ks) {
    final v = n * weights[k]! / tot;
    out[k] = v.floor();
    rem[k] = v - v.floor();
    used += out[k]!;
  }
  final order = [...ks]..sort((a, b) => rem[b]!.compareTo(rem[a]!));
  for (final k in order) {
    if (used >= n) break;
    out[k] = out[k]! + 1;
    used++;
  }
  if (weekly && out[ContactWay.visit]! > 2) {
    final extra = out[ContactWay.visit]! - 2;
    out[ContactWay.visit] = 2;
    final alt = enabled.contains(ContactWay.call)
        ? ContactWay.call
        : (enabled.contains(ContactWay.message)
              ? ContactWay.message
              : ContactWay.visit);
    out[alt] = out[alt]! + extra;
  }
  return out;
}

/// ترتيب الطرق في دورة واحدة: ما نكرر نفس الطريقة مرتين ورا بعض إذا فيه بديل.
List<ContactWay> wayPattern(Map<ContactWay, int> counts) {
  final left = {...counts};
  final total = left.values.fold<int>(0, (a, b) => a + b);
  final out = <ContactWay>[];
  ContactWay? last;
  for (var i = 0; i < total; i++) {
    final opts = [
      for (final w in ContactWay.values)
        if (left[w]! > 0) w,
    ]..sort((a, b) => left[b]!.compareTo(left[a]!));
    final pick = opts.firstWhere((w) => w != last, orElse: () => opts.first);
    out.add(pick);
    left[pick] = left[pick]! - 1;
    last = pick;
  }
  return out;
}

/// وحدة التكرار: يوم، أسبوع، شهر.
enum EveryUnit {
  day('يوم', 1),
  week('أسبوع', 7),
  month('شهر', 30);

  const EveryUnit(this.label, this.days);
  final String label;
  final int days;
}

/// كل كم نتواصل مع الشخص: «كل N يوم/أسبوع/شهر».
class ContactEvery {
  const ContactEvery(this.n, this.unit);
  const ContactEvery.daily() : n = 1, unit = EveryUnit.day;
  const ContactEvery.weekly() : n = 1, unit = EveryUnit.week;
  const ContactEvery.biweekly() : n = 2, unit = EveryUnit.week;
  const ContactEvery.monthly() : n = 1, unit = EveryUnit.month;

  final int n;
  final EveryUnit unit;

  /// الاختيارات الجاهزة في ورقة الشخص.
  static const presets = [
    ContactEvery(1, EveryUnit.day),
    ContactEvery(2, EveryUnit.day),
    ContactEvery(1, EveryUnit.week),
    ContactEvery(2, EveryUnit.week),
    ContactEvery(1, EveryUnit.month),
  ];

  int get days => (n.clamp(1, 365)) * unit.days;
  bool get isPreset => presets.contains(this);

  /// «كل يوم»، «كل يومين»، «كل 3 أيام»، «كل 11 يوم».
  String get label {
    if (n <= 1) return 'كل ${unit.label}';
    if (n == 2) {
      return switch (unit) {
        EveryUnit.day => 'كل يومين',
        EveryUnit.week => 'كل أسبوعين',
        EveryUnit.month => 'كل شهرين',
      };
    }
    final plural = switch (unit) {
      EveryUnit.day => 'أيام',
      EveryUnit.week => 'أسابيع',
      EveryUnit.month => 'شهور',
    };
    return 'كل $n ${n <= 10 ? plural : unit.label}';
  }

  /// تقريبًا كم مرة في الشهر.
  int get perMonth => (30 / days).round().clamp(1, 30);

  Map<String, Object?> toJson() => {'n': n, 'unit': unit.name};

  factory ContactEvery.fromJson(Object? j) {
    if (j is Map) {
      return ContactEvery(
        (j['n'] as int?) ?? 1,
        EveryUnit.values.byName((j['unit'] as String?) ?? 'week'),
      );
    }
    // الصيغة القديمة: weekly / biweekly / monthly.
    return switch (j) {
      'weekly' => const ContactEvery.weekly(),
      'monthly' => const ContactEvery.monthly(),
      _ => const ContactEvery.biweekly(),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is ContactEvery && other.n == n && other.unit == unit;
  @override
  int get hashCode => Object.hash(n, unit);
}

/// طريقة التواصل المفضلة.
enum ContactMethod {
  call('اتصال'),
  whatsapp('واتساب'),
  sms('رسالة'),
  visit('زيارة');

  const ContactMethod(this.label);
  final String label;
}

enum OccasionKind {
  birthday('عيد ميلاد', 'عيد ميلاده'),
  wedding('زواج', 'الزواج'),
  anniversary('ذكرى الزواج', 'ذكرى زواجكم'),
  other('مناسبة', 'المناسبة');

  const OccasionKind(this.label, this.phrase);
  final String label;

  /// «هنّئ سعد بـ…»
  final String phrase;
}

/// مناسبة لشخص: سنوية (عيد ميلاد) أو بتاريخ واحد (زواج).
class Occasion {
  const Occasion({
    required this.kind,
    required this.month,
    required this.day,
    this.year,
  });
  final OccasionKind kind;
  final int month;
  final int day;

  /// إن وُجدت فالمناسبة مرة واحدة في تلك السنة.
  final int? year;

  bool on(Day d) =>
      d.month == month && d.day == day && (year == null || d.year == year);

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'month': month,
    'day': day,
    'year': year,
  };

  factory Occasion.fromJson(Map<String, Object?> j) => Occasion(
    kind: OccasionKind.values.byName((j['kind'] as String?) ?? 'other'),
    month: j['month']! as int,
    day: j['day']! as int,
    year: j['year'] as int?,
  );
}

/// شخص في قائمة التواصل. نحفظ الاسم والرقم فقط.
class Person {
  const Person({
    required this.id,
    required this.name,
    this.phone,
    this.relation = Relation.family,
    this.freq = const ContactEvery.biweekly(),
    this.method = ContactMethod.call,
    this.pinned = false,
    this.occasions = const [],
    this.giftBudget,
    required this.addedAt,
    this.times = 1,
    this.ways,
    this.autoSplit = true,
    this.split = const {},
    this.visitDay,
    this.features = const {},
  });

  /// كم مرة في كل فترة [freq] (مثل 4 مرات كل أسبوع). صفر = بدون تواصل دوري.
  final int times;

  /// الطرق المتاحة. null = الطريقة القديمة [method] وحدها.
  final Set<ContactWay>? ways;

  /// «وزّع لي» حسب العلاقة، أو التوزيع اليدوي [split].
  final bool autoSplit;
  final Map<ContactWay, int> split;

  /// زيارة ثابتة كل أسبوع في هذا اليوم (DateTime.weekday).
  final int? visitDay;

  /// ميزات العائلة المفعّلة: usTime، kindMsg، outing، ...
  final Set<String> features;

  Set<ContactWay> get waysOrLegacy =>
      ways ??
      {
        switch (method) {
          ContactMethod.call => ContactWay.call,
          ContactMethod.visit => ContactWay.visit,
          _ => ContactWay.message,
        },
      };

  /// الزيارات الثابتة في الفترة (أسبوع = 1، شهر ≈ 4).
  int get lockedVisits => visitDay == null
      ? 0
      : (freq.unit == EveryUnit.month ? 4 * freq.n : (freq.days / 7).ceil());

  /// التوزيع على الطرق في فترة واحدة (بدون الزيارة الثابتة).
  Map<ContactWay, int> get distribution {
    final n = (times - lockedVisits).clamp(0, 60);
    final enabled = {...waysOrLegacy};
    if (visitDay != null) enabled.remove(ContactWay.visit);
    if (!autoSplit) {
      final m = {for (final w in ContactWay.values) w: 0};
      for (final e in split.entries) {
        if (enabled.contains(e.key)) m[e.key] = e.value;
      }
      return m;
    }
    return distributeWays(
      n,
      relationWeights(relation),
      enabled,
      weekly: freq.unit != EveryUnit.month,
    );
  }

  /// كل كم يوم مرة (بدون الزيارات الثابتة). null = ما فيه تواصل دوري.
  double? get interval {
    final n = distribution.values.fold<int>(0, (a, b) => a + b);
    if (n <= 0) return null;
    return freq.days / n;
  }

  /// «4 مرات كل أسبوع»، أو التكرار القديم.
  String get freqLabel {
    if (times <= 0) return 'بدون تواصل دوري';
    if (times == 1) return freq.label;
    final per = freq.n <= 1
        ? freq.unit.label
        : freq.label.replaceFirst('كل ', '');
    return '$times ${times <= 10 ? 'مرات' : 'مرة'} كل $per';
  }

  final String id;
  final String name;
  final String? phone;
  final Relation relation;
  final ContactEvery freq;
  final ContactMethod method;

  /// المثبّت يُقترح بتكراره الخاص خارج عدد الاقتراحات الأسبوعي.
  final bool pinned;
  final List<Occasion> occasions;

  /// ميزانية الهدية بالعملة المحلية، لاقتراح فكرة.
  final int? giftBudget;
  final Day addedAt;

  String get itemKey => 'contact:$id';
  String get initial => name.isEmpty ? '؟' : name.characters1;

  Person copyWith({
    String? name,
    String? phone,
    Relation? relation,
    ContactEvery? freq,
    ContactMethod? method,
    bool? pinned,
    List<Occasion>? occasions,
    int? giftBudget,
    bool clearBudget = false,
    int? times,
    Set<ContactWay>? ways,
    bool? autoSplit,
    Map<ContactWay, int>? split,
    int? visitDay,
    bool clearVisitDay = false,
    Set<String>? features,
  }) => Person(
    times: times ?? this.times,
    ways: ways ?? this.ways,
    autoSplit: autoSplit ?? this.autoSplit,
    split: split ?? this.split,
    visitDay: clearVisitDay ? null : (visitDay ?? this.visitDay),
    features: features ?? this.features,
    id: id,
    name: name ?? this.name,
    phone: phone ?? this.phone,
    relation: relation ?? this.relation,
    freq: freq ?? this.freq,
    method: method ?? this.method,
    pinned: pinned ?? this.pinned,
    occasions: occasions ?? this.occasions,
    giftBudget: clearBudget ? null : (giftBudget ?? this.giftBudget),
    addedAt: addedAt,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'phone': phone,
    'relation': relation.name,
    'freq': freq.toJson(),
    'method': method.name,
    'pinned': pinned,
    'occasions': occasions.map((o) => o.toJson()).toList(),
    'giftBudget': giftBudget,
    'addedAt': addedAt.key,
    'times': times,
    if (ways != null) 'ways': [for (final w in ways!) w.name],
    'autoSplit': autoSplit,
    'split': {for (final e in split.entries) e.key.name: e.value},
    'visitDay': visitDay,
    'features': features.toList()..sort(),
  };

  factory Person.fromJson(Map<String, Object?> j) => Person(
    id: j['id']! as String,
    name: j['name']! as String,
    phone: j['phone'] as String?,
    relation: Relation.values.byName((j['relation'] as String?) ?? 'family'),
    freq: ContactEvery.fromJson(j['freq']),
    method: ContactMethod.values.byName((j['method'] as String?) ?? 'call'),
    pinned: (j['pinned'] as bool?) ?? false,
    occasions: ((j['occasions'] as List?) ?? const [])
        .map((e) => Occasion.fromJson((e as Map).cast<String, Object?>()))
        .toList(),
    giftBudget: j['giftBudget'] as int?,
    addedAt: Day.parse(j['addedAt']! as String),
    times: (j['times'] as int?) ?? 1,
    ways: j['ways'] == null
        ? null
        : {
            for (final w in (j['ways']! as List).cast<String>())
              ContactWay.values.byName(w),
          },
    autoSplit: (j['autoSplit'] as bool?) ?? true,
    split: {
      for (final e in ((j['split'] as Map?) ?? const {}).entries)
        ContactWay.values.byName(e.key as String): e.value as int,
    },
    visitDay: j['visitDay'] as int?,
    features: {...((j['features'] as List?) ?? const []).cast<String>()},
  );
}

/// ميزات العائلة حسب العلاقة: (المفتاح، العنوان، الوصف، مفعّلة افتراضيًا).
List<(String, String, String, bool)> familyFeatures(Relation r) => switch (r) {
  Relation.wife || Relation.husband => [
    ('anniversary', 'ذكرى الزواج', 'تذكير قبلها بأسبوع مع فكرة هدية', true),
    ('usTime', 'وقت لنا', 'اقتراح كل أسبوع، مساء الخميس', true),
    ('kindMsg', 'رسالة لطيفة', 'مسودة مرة بالأسبوع، ترسلها أنت', true),
    (
      'loveTouch',
      'لفتة حب',
      'مرتين بالأسبوع: وردة بطريقك، أو اتصال تقول فيه كلمة حلوة',
      true,
    ),
    _surpriseFeature,
  ],
  Relation.child => [
    ('outing', 'طلعة عائلية', 'اقتراح كل أسبوع في الإجازة', true),
    ('birthday', 'عيد الميلاد', 'تهنئة في يومه', true),
  ],
  Relation.parent => [
    ('visit', 'زيارة البيت', 'ثابتة كل جمعة بعد العصر', true),
    ('dailyCall', 'اتصال يومي قصير', 'بدل 4 مرات بالأسبوع', false),
    _surpriseFeature,
  ],
  Relation.sibling => [('birthday', 'عيد الميلاد', 'تهنئة في يومه', true)],
  _ => const [],
};

const _surpriseFeature = (
  'surprise',
  'لفتة بدون مناسبة',
  'مرة بالشهر في يوم مفاجئ: هدية صغيرة أو طلعة',
  true,
);

/// يوم «اللفتة» في الشهر: ثابت للشخص والشهر، ويتغيّر كل شهر (5..24).
int surpriseDay(Person p, int year, int month) {
  var h = 2166136261;
  for (final c in '${p.id}|$year-$month'.codeUnits) {
    h = ((h ^ c) * 16777619) & 0x7fffffff;
  }
  return 5 + h % 20;
}

/// أفكار «لفتة بدون مناسبة»: (العنوان، التفاصيل). [female] = المستخدمة أنثى.
List<(String, String)> surpriseIdeas(Person p, {bool female = false}) {
  final n = p.name.trim();
  if (p.relation == Relation.wife) {
    return [
      ('هدية بدون مناسبة ل$n', 'عطر صغير أو ورد، وأنت راجع للبيت'),
      ('عشاء برّا مع $n', 'مكان جديد ما رحتوه قبل'),
      ('مشوار قهوة مع $n', 'بس أنتم الاثنين، بدون جوالات'),
      ('خذ ل$n شي تحبه', 'حلاها أو كتاب أو شي قالت عنه'),
    ];
  }
  if (p.relation == Relation.husband) {
    return [
      ('مفاجأة بدون مناسبة ل$n', 'عطر أو شي يحبه'),
      ('عشاء برّا مع $n', 'مكان جديد ما رحتوه قبل'),
      ('مشوار قهوة مع $n', 'بس أنتم الاثنين، بدون جوالات'),
      ('جهّزي ل$n أكلته المفضلة', 'بدون مناسبة'),
    ];
  }
  return [
    ('هدية بدون مناسبة ل$n', 'عطر أو بخور أو ورد'),
    ('غدا برّا مع $n', 'مطعم يحبه، أو مكان جديد'),
    (female ? 'خذي $n مشوار' : 'خذ $n مشوار', 'سوق أو بحر أو مكان يرتاح فيه'),
    (
      female ? 'جيبي ل$n شي يحبه' : 'جيب ل$n شي يحبه',
      female ? 'وأنتِ رايحة لهم' : 'وأنت رايح لهم',
    ),
  ];
}

/// قوالب «رسالة لطيفة»: شكر، شوق، دعاء.
List<String> kindMessages(Person p) {
  final first = p.name.trim();
  return [
    'يعطيك العافية يا $first على كل شي تسوينه، يومي أحلى فيك',
    'اشتقت لك من الصبح يا $first، الله لا يحرمني منك',
    'الله يحفظك يا $first ويسعدك ويجعل أيامك كلها خير',
  ];
}

/// وقت «لفتة حب»: في طريقك للبيت، أو وقت الاستراحة، أو بالليل.
enum LoveSlot { home, call, night }

/// «لفتة حب» للزوج أو الزوجة: (العنوان، الكلام المقترح، الوقت).
/// الكلام اقتراح يقوله المستخدم بأسلوبه، وما نرسل شي من نفسنا.
List<(String, String, LoveSlot)> loveTouches(Person p) {
  final n = p.name.trim();
  final her = p.relation == Relation.wife;
  return her
      ? [
          ('خذ معك وردة ل$n', 'وأنت راجع للبيت، وردة وحدة تكفي', LoveSlot.home),
          ('اتصل على $n دقيقة', 'قل لها: أحبك، وأفكر فيك', LoveSlot.call),
          ('خذ ل$n حلاها المفضل', 'في طريقك للبيت، بدون مناسبة', LoveSlot.home),
          ('اكتب ل$n ورقة صغيرة', 'وحطها في مكان تشوفه الصبح', LoveSlot.night),
          (
            'خذ ل$n قهوتها المفضلة',
            'وأنت راجع، وقل لها: جبتها لك',
            LoveSlot.home,
          ),
          ('اتصل على $n بدون سبب', 'قل لها: اشتقت لك، وبس', LoveSlot.call),
        ]
      : [
          ('جهّزي ل$n قهوته المفضلة', 'قبل يرجع للبيت', LoveSlot.home),
          ('اتصلي على $n دقيقة', 'قولي له: أحبك، وأفكر فيك', LoveSlot.call),
          ('اطلبي ل$n حلاه المفضل', 'مفاجأة بدون مناسبة', LoveSlot.home),
          (
            'اكتبي ل$n ورقة صغيرة',
            'وحطيها في مكان يشوفه الصبح',
            LoveSlot.night,
          ),
          ('استقبلي $n بكلمة حلوة', 'أول ما يدخل البيت', LoveSlot.home),
          ('اتصلي على $n بدون سبب', 'قولي له: اشتقت لك، وبس', LoveSlot.call),
        ];
}

extension on String {
  String get characters1 =>
      runes.isEmpty ? '' : String.fromCharCode(runes.first);
}

/// إعدادات قسم التواصل مع الناس.
class ContactsConfig {
  const ContactsConfig({
    this.enabled = false,
    this.maxPerDay = 2,
    this.calls = true,
    this.messages = true,
    this.occasions = true,
    this.gifts = true,
    this.windowStart = 19 * 60,
    this.windowEnd = 21 * 60,
    this.avoidWork = true,
    this.messagesAtWork = true,
    this.visitsWeekendOnly = true,
    this.excludedDays = const {},
    this.outings = defaultOutings,
  });

  /// الطلعات: خرجة الأصحاب وطلعة العائلة.
  final List<OutingConfig> outings;

  OutingConfig outing(OutingKind k) =>
      outings.where((o) => o.kind == k).firstOrNull ??
      defaultOutings.firstWhere((o) => o.kind == k);

  /// أيام الأسبوع (DateTime.weekday) التي لا نقترح فيها تواصلًا.
  final Set<int> excludedDays;

  final bool enabled;

  /// أقصى عدد اقتراحات تواصل في اليوم (غير اللي تكرارهم يومي).
  final int maxPerDay;
  final bool calls;
  final bool messages;
  final bool occasions;
  final bool gifts;

  /// وقت الاقتراحات: المساء ٧ إلى ٩ افتراضيًا.
  final int windowStart;
  final int windowEnd;
  final bool avoidWork;

  /// الرسائل القصيرة تنحط داخل الدوام (استراحة أو بين المهام)، والمكالمات
  /// والزيارات تبقى بعده. وقت البيت والنادي ما ينحط فيه شي لأنه محجوز.
  final bool messagesAtWork;
  final bool visitsWeekendOnly;

  bool get active => enabled;

  ContactsConfig copyWith({
    bool? enabled,
    int? maxPerDay,
    bool? calls,
    bool? messages,
    bool? occasions,
    bool? gifts,
    int? windowStart,
    int? windowEnd,
    bool? avoidWork,
    bool? messagesAtWork,
    bool? visitsWeekendOnly,
    Set<int>? excludedDays,
    List<OutingConfig>? outings,
  }) => ContactsConfig(
    enabled: enabled ?? this.enabled,
    maxPerDay: maxPerDay ?? this.maxPerDay,
    calls: calls ?? this.calls,
    messages: messages ?? this.messages,
    occasions: occasions ?? this.occasions,
    gifts: gifts ?? this.gifts,
    windowStart: windowStart ?? this.windowStart,
    windowEnd: windowEnd ?? this.windowEnd,
    avoidWork: avoidWork ?? this.avoidWork,
    messagesAtWork: messagesAtWork ?? this.messagesAtWork,
    visitsWeekendOnly: visitsWeekendOnly ?? this.visitsWeekendOnly,
    excludedDays: excludedDays ?? this.excludedDays,
    outings: outings ?? this.outings,
  );

  ContactsConfig withOuting(OutingConfig o) => copyWith(
    outings: [for (final k in OutingKind.values) k == o.kind ? o : outing(k)],
  );

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'maxPerDay': maxPerDay,
    'calls': calls,
    'messages': messages,
    'occasions': occasions,
    'gifts': gifts,
    'windowStart': windowStart,
    'windowEnd': windowEnd,
    'avoidWork': avoidWork,
    'messagesAtWork': messagesAtWork,
    'visitsWeekendOnly': visitsWeekendOnly,
    'excludedDays': excludedDays.toList()..sort(),
    'outings': outings.map((o) => o.toJson()).toList(),
  };

  factory ContactsConfig.fromJson(Map<String, Object?> j) => ContactsConfig(
    enabled: (j['enabled'] as bool?) ?? false,
    maxPerDay: (j['maxPerDay'] as int?) ?? 2,
    calls: (j['calls'] as bool?) ?? true,
    messages: (j['messages'] as bool?) ?? true,
    occasions: (j['occasions'] as bool?) ?? true,
    gifts: (j['gifts'] as bool?) ?? true,
    windowStart: (j['windowStart'] as int?) ?? 19 * 60,
    windowEnd: (j['windowEnd'] as int?) ?? 21 * 60,
    avoidWork: (j['avoidWork'] as bool?) ?? true,
    messagesAtWork: (j['messagesAtWork'] as bool?) ?? true,
    visitsWeekendOnly: (j['visitsWeekendOnly'] as bool?) ?? true,
    excludedDays: {...((j['excludedDays'] as List?) ?? const []).cast<int>()},
    outings: j['outings'] == null
        ? defaultOutings
        : [
            for (final o in j['outings']! as List)
              OutingConfig.fromJson((o as Map).cast<String, Object?>()),
          ],
  );
}

/// الافتراضات حسب العلاقة: التكرار والطريقة. المستخدم يغيّرها من ⚙ فقط إذا بغى.
(ContactEvery, ContactMethod) relationDefaults(Relation r) => switch (r) {
  Relation.parent => (const ContactEvery.weekly(), ContactMethod.call),
  Relation.sibling => (const ContactEvery.weekly(), ContactMethod.call),
  Relation.wife ||
  Relation.husband ||
  Relation.child => (const ContactEvery.weekly(), ContactMethod.whatsapp),
  Relation.family => (const ContactEvery.biweekly(), ContactMethod.call),
  Relation.friend => (const ContactEvery.biweekly(), ContactMethod.whatsapp),
  Relation.colleague => (const ContactEvery.monthly(), ContactMethod.whatsapp),
  Relation.neighbor => (const ContactEvery.monthly(), ContactMethod.visit),
};

/// العدد الافتراضي حسب العلاقة (مرات في فترة [relationDefaults]).
int relationTimes(Relation r) => switch (r) {
  Relation.parent => 4,
  Relation.wife || Relation.husband || Relation.child => 0,
  _ => 1,
};

/// هل عند الشخص مناسبة خلال [days] يوم من [from]؟
bool occasionSoon(Person p, Day from, {int days = 7}) {
  for (var i = 0; i <= days; i++) {
    final d = from.add(i);
    if (p.occasions.any((o) => o.on(d))) return true;
  }
  return false;
}

/// مسودة قصيرة حسب الوقت. لا تُرسل إلا من المستخدم.
String contactDraft(Person p, int minute) {
  final first = p.name.trim();
  final greet = minute >= 15 * 60 ? 'مسا الخير' : 'صباح الخير';
  return '$greet يا $first، وش أخبارك؟';
}

/// فكرة هدية بسيطة حسب المناسبة والميزانية.
String giftIdea(OccasionKind k, int budget) {
  final idea = switch (k) {
    OccasionKind.wedding => budget >= 300 ? 'طقم ضيافة' : 'بوكيه ورد وبطاقة',
    OccasionKind.birthday => budget >= 200 ? 'عطر' : 'كتاب أو كوب مميز',
    OccasionKind.anniversary =>
      budget >= 300 ? 'عشاء لكما أو عطر' : 'ورد وبطاقة بخط يدك',
    OccasionKind.other => 'هدية رمزية',
  };
  return idea;
}

/// قوالب الرسائل حسب العلاقة والوقت والمناسبة. المستخدم يختار ويعدّل.
List<String> messageTemplates(Person p, int minute, {OccasionKind? occasion}) {
  final first = p.name.trim();
  final greet = minute >= 15 * 60 ? 'مسا الخير' : 'صباح الخير';
  if (occasion != null) {
    return switch (occasion) {
      OccasionKind.birthday => [
        'كل عام وأنت بخير يا $first، عسى سنتك الجاية أحلى 🎉',
        'عيد ميلاد سعيد يا $first، الله يسعدك ويحقق اللي تتمناه',
      ],
      OccasionKind.wedding => [
        'ألف مبروك يا $first، الله يتمم لكم على خير ويجعله زواج مبارك',
        'مبروك الزواج يا $first، بارك الله لكما وبارك عليكما وجمع بينكما في خير',
      ],
      OccasionKind.anniversary => [
        'كل سنة وأنت معي يا $first، أحلى أيامي معك',
        'الحمد لله اللي جمعني فيك يا $first، عسى أيامنا كلها كذا',
      ],
      OccasionKind.other => [
        'مبروك يا $first، الله يتمم فرحتك',
        'أبارك لك يا $first، فرحت لك من قلب',
      ],
    };
  }
  return switch (p.relation) {
    Relation.wife || Relation.husband => kindMessages(p),
    Relation.family ||
    Relation.parent ||
    Relation.sibling ||
    Relation.child => [
      '$greet يا $first، وش أخبارك؟ اشتقت لك',
      'السلام عليكم يا $first، طمّني عنك وعن صحتك',
      'يا $first، وش رايك نجتمع هالأسبوع؟',
    ],
    Relation.friend => [
      '$greet يا $first، وش أخبارك؟',
      'يا $first، من زمان عنك! وش الجديد؟',
      'وش رايك نطلع قهوة هالأسبوع يا $first؟',
    ],
    Relation.colleague => [
      '$greet يا $first، عساك بخير؟',
      'السلام عليكم $first، كيف الشغل معك؟',
    ],
    Relation.neighbor => [
      '$greet يا $first، عساكم بخير؟',
      'السلام عليكم يا $first، إذا احتجت شي أنا موجود',
    ],
  };
}

/// نوع الطلعة: خرجة الأصحاب أو طلعة العائلة.
enum OutingKind {
  friends('خرجة الأصحاب', 'friends'),
  family('طلعة العائلة', 'family'),
  shopping('تسوق', 'shopping'),
  leisure('ترفيه', 'leisure'),
  cafe('مقهى', 'cafe');

  const OutingKind(this.label, this.icon);
  final String label;
  final String icon;
}

/// إعداد طلعة متكررة: الأيام والفترة والمدة والتكرار، ثابتة أو مقترحة،
/// ومع مين (تُحسب تواصلًا معهم إذا تمّت).
class OutingConfig {
  const OutingConfig({
    required this.kind,
    this.enabled = false,
    this.days = const {DateTime.thursday, DateTime.friday},
    this.windowStart = 19 * 60 + 30,
    this.windowEnd = 23 * 60,
    this.duration = 120,
    this.everyWeeks = 1,
    this.suggested = true,
    this.people = const [],
  });

  final OutingKind kind;
  final bool enabled;

  /// أيام الأسبوع المسموحة (DateTime.weekday).
  final Set<int> days;
  final int windowStart;
  final int windowEnd;
  final int duration;

  /// كل أسبوع، كل أسبوعين، أو كل 4 أسابيع (شهريًا).
  final int everyWeeks;

  /// مقترحة = تظهر «مقترحة» وتثبّتها بنفسك. ثابتة = تنحجز مباشرة.
  final bool suggested;
  final List<String> people;

  String get itemKey => 'outing:${kind.name}';

  String get frequencyLabel => switch (everyWeeks) {
    1 => 'أسبوعيًا',
    2 => 'كل أسبوعين',
    _ => 'شهريًا',
  };

  OutingConfig copyWith({
    bool? enabled,
    Set<int>? days,
    int? windowStart,
    int? windowEnd,
    int? duration,
    int? everyWeeks,
    bool? suggested,
    List<String>? people,
  }) => OutingConfig(
    kind: kind,
    enabled: enabled ?? this.enabled,
    days: days ?? this.days,
    windowStart: windowStart ?? this.windowStart,
    windowEnd: windowEnd ?? this.windowEnd,
    duration: duration ?? this.duration,
    everyWeeks: everyWeeks ?? this.everyWeeks,
    suggested: suggested ?? this.suggested,
    people: people ?? this.people,
  );

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'enabled': enabled,
    'days': days.toList()..sort(),
    'windowStart': windowStart,
    'windowEnd': windowEnd,
    'duration': duration,
    'everyWeeks': everyWeeks,
    'suggested': suggested,
    'people': people,
  };

  factory OutingConfig.fromJson(Map<String, Object?> j) => OutingConfig(
    kind: OutingKind.values.byName(j['kind']! as String),
    enabled: (j['enabled'] as bool?) ?? false,
    days: {
      ...((j['days'] as List?) ?? const [DateTime.thursday, DateTime.friday])
          .cast<int>(),
    },
    windowStart: (j['windowStart'] as int?) ?? 19 * 60 + 30,
    windowEnd: (j['windowEnd'] as int?) ?? 23 * 60,
    duration: (j['duration'] as int?) ?? 120,
    everyWeeks: (j['everyWeeks'] as int?) ?? 1,
    suggested: (j['suggested'] as bool?) ?? true,
    people: [...((j['people'] as List?) ?? const []).cast<String>()],
  );
}

/// الافتراض: الأصحاب كل أسبوعين الخميس، والعائلة كل أسبوع الجمعة عصرًا.
const defaultOutings = [
  OutingConfig(
    kind: OutingKind.friends,
    days: {DateTime.thursday},
    everyWeeks: 2,
  ),
  OutingConfig(
    kind: OutingKind.family,
    days: {DateTime.friday},
    windowStart: 16 * 60 + 30,
    windowEnd: 21 * 60 + 30,
  ),
  OutingConfig(
    kind: OutingKind.shopping,
    days: {DateTime.thursday, DateTime.saturday},
    everyWeeks: 2,
    duration: 90,
    windowStart: 19 * 60,
    windowEnd: 22 * 60 + 30,
  ),
  OutingConfig(
    kind: OutingKind.leisure,
    days: {DateTime.friday, DateTime.saturday},
    everyWeeks: 2,
    duration: 150,
    windowStart: 17 * 60,
    windowEnd: 23 * 60,
  ),
  OutingConfig(
    kind: OutingKind.cafe,
    days: {DateTime.wednesday, DateTime.thursday},
    duration: 60,
    windowStart: 19 * 60 + 30,
    windowEnd: 22 * 60 + 30,
  ),
];

/// «أمس»، «قبل يومين»، «قبل 5 أيام»، «قبل أسبوعين»، «قبل شهر».
String daysAgoLabel(int days) {
  if (days <= 0) return 'اليوم';
  if (days == 1) return 'أمس';
  if (days == 2) return 'قبل يومين';
  if (days <= 10) return 'قبل $days أيام';
  if (days < 14) return 'قبل $days يوم';
  if (days < 21) return 'قبل أسبوعين';
  if (days < 45) return 'قبل ${days ~/ 7} أسابيع';
  if (days < 60) return 'قبل شهر';
  return 'قبل ${days ~/ 30} شهور';
}
