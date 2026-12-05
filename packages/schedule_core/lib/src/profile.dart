import 'day.dart';
import 'motivation.dart';
import 'season.dart';

enum Religion { islam, none }

/// طرق حساب الصلاة المدعومة.
enum CalcMethod {
  ummAlQura('أم القرى'),
  dubai('الهيئة العامة للشؤون الإسلامية'),
  kuwait('وزارة الأوقاف الكويتية'),
  egyptian('الهيئة المصرية العامة للمساحة'),
  jordan('وزارة الأوقاف الأردنية'),
  muslimWorldLeague('رابطة العالم الإسلامي');

  const CalcMethod(this.label);
  final String label;
}

/// نمط النوم: بالليل (العادي)، حسب دوامي (بعد الوردية الليلية ينام
/// بالنهار)، أو على فترتين (يصحى بالليل شوي ويرجع ينام).
enum SleepPattern {
  night('بالليل'),
  shift('حسب دوامي'),
  split('على فترتين');

  const SleepPattern(this.label);
  final String label;
}

class UserProfile {
  const UserProfile({
    required this.name,
    required this.country,
    required this.city,
    required this.lat,
    required this.lng,
    required this.timezone,
    this.religion = Religion.islam,
    this.calcMethod = CalcMethod.ummAlQura,
    this.wake = 4 * 60 + 30,
    this.sleep = 22 * 60 + 30,
    required this.joinedAt,
    this.weekend = const {DateTime.friday, DateTime.saturday},
    this.hijriOffset = 0,
    this.currency = 'ريال',
    this.ageGroup,
    this.gender,
    this.roles = const {},
    this.wakeFajr,
    this.photo,
    this.sleepPattern = SleepPattern.night,
    this.shiftSleep = 7 * 60,
    this.splitAt = 3 * 60,
    this.splitAwake = 60,
  });

  final SleepPattern sleepPattern;

  /// بعد الوردية الليلية: كم ينام بالنهار (دقائق).
  final int shiftSleep;

  /// النوم على فترتين: متى تصحى بالليل، وكم تجلس صاحي.
  final int splitAt;
  final int splitAwake;

  /// الصحيان «مع الفجر»: دقائق قبل (سالب) أو بعد الفجر، ويتحرك يوميًا مع
  /// مدينتك. null = وقت ثابت ([wake]).
  final int? wakeFajr;

  /// صورة الملف الشخصي (مسار على الجهاز).
  final String? photo;

  /// اختياري: الفئة العمرية والجنس، لترتيب الاقتراحات فقط.
  final String? ageGroup;
  final String? gender;

  /// «وضعك الحالي» (اختيار متعدد): work, university, school, kids,
  /// freelance, pregnant, infant, retired.
  final Set<String> roles;

  /// الاسم (توقيع الرسائل).
  final String name;
  final String country;
  final String city;
  final double lat;
  final double lng;

  /// اسم IANA، مثل Asia/Riyadh.
  final String timezone;
  final Religion religion;
  final CalcMethod calcMethod;

  /// وقت الصحيان والنوم بالدقائق من منتصف الليل.
  final int wake;
  final int sleep;

  /// تاريخ ودقيقة الانضمام: ما قبلها في أول يوم «قبل انضمامك».
  final DateTime joinedAt;
  final Set<int> weekend;

  /// إزاحة ±1 يوم لبداية الشهر الهجري.
  final int hijriOffset;
  final String currency;

  Day get joinDay => Day.fromDateTime(joinedAt);
  int get joinMinute => joinedAt.hour * 60 + joinedAt.minute;
  bool get islam => religion == Religion.islam;

  UserProfile copyWith({
    String? name,
    String? country,
    String? city,
    double? lat,
    double? lng,
    String? timezone,
    Religion? religion,
    CalcMethod? calcMethod,
    int? wake,
    int? sleep,
    DateTime? joinedAt,
    Set<int>? weekend,
    int? hijriOffset,
    String? currency,
    String? ageGroup,
    String? gender,
    Set<String>? roles,
    int? Function()? wakeFajr,
    String? Function()? photo,
    SleepPattern? sleepPattern,
    int? shiftSleep,
    int? splitAt,
    int? splitAwake,
  }) => UserProfile(
    sleepPattern: sleepPattern ?? this.sleepPattern,
    shiftSleep: shiftSleep ?? this.shiftSleep,
    splitAt: splitAt ?? this.splitAt,
    splitAwake: splitAwake ?? this.splitAwake,
    wakeFajr: wakeFajr == null ? this.wakeFajr : wakeFajr(),
    photo: photo == null ? this.photo : photo(),
    name: name ?? this.name,
    country: country ?? this.country,
    city: city ?? this.city,
    lat: lat ?? this.lat,
    lng: lng ?? this.lng,
    timezone: timezone ?? this.timezone,
    religion: religion ?? this.religion,
    calcMethod: calcMethod ?? this.calcMethod,
    wake: wake ?? this.wake,
    sleep: sleep ?? this.sleep,
    joinedAt: joinedAt ?? this.joinedAt,
    weekend: weekend ?? this.weekend,
    hijriOffset: hijriOffset ?? this.hijriOffset,
    currency: currency ?? this.currency,
    ageGroup: ageGroup ?? this.ageGroup,
    gender: gender ?? this.gender,
    roles: roles ?? this.roles,
  );

  Map<String, Object?> toJson() => {
    'name': name,
    'country': country,
    'city': city,
    'lat': lat,
    'lng': lng,
    'timezone': timezone,
    'religion': religion.name,
    'calcMethod': calcMethod.name,
    'wake': wake,
    'sleep': sleep,
    'joinedAt': joinedAt.toIso8601String(),
    'weekend': (weekend.toList()..sort()),
    'hijriOffset': hijriOffset,
    'currency': currency,
    'ageGroup': ageGroup,
    'gender': gender,
    'roles': (roles.toList()..sort()),
    'wakeFajr': wakeFajr,
    'photo': photo,
    'sleepPattern': sleepPattern.name,
    'shiftSleep': shiftSleep,
    'splitAt': splitAt,
    'splitAwake': splitAwake,
  };

  factory UserProfile.fromJson(Map<String, Object?> j) => UserProfile(
    name: j['name']! as String,
    country: j['country']! as String,
    city: j['city']! as String,
    lat: (j['lat']! as num).toDouble(),
    lng: (j['lng']! as num).toDouble(),
    timezone: j['timezone']! as String,
    religion: Religion.values.byName((j['religion'] as String?) ?? 'islam'),
    calcMethod: CalcMethod.values.byName(
      (j['calcMethod'] as String?) ?? 'ummAlQura',
    ),
    wake: (j['wake'] as int?) ?? 270,
    sleep: (j['sleep'] as int?) ?? 1350,
    joinedAt: DateTime.parse(j['joinedAt']! as String),
    weekend: {
      ...((j['weekend'] as List?) ?? const [5, 6]).cast<int>(),
    },
    hijriOffset: (j['hijriOffset'] as int?) ?? 0,
    currency: (j['currency'] as String?) ?? 'ريال',
    ageGroup: j['ageGroup'] as String?,
    gender: j['gender'] as String?,
    roles: {...((j['roles'] as List?) ?? const []).cast<String>()},
    wakeFajr: j['wakeFajr'] as int?,
    photo: j['photo'] as String?,
    sleepPattern:
        SleepPattern.values.asNameMap()[j['sleepPattern']] ??
        SleepPattern.night,
    shiftSleep: (j['shiftSleep'] as int?) ?? 7 * 60,
    splitAt: (j['splitAt'] as int?) ?? 3 * 60,
    splitAwake: (j['splitAwake'] as int?) ?? 60,
  );
}

/// أنواع التنبيهات بالأولوية.
enum NotifyKind {
  prayer('الصلاة'),
  appointments('المواعيد'),
  routine('الروتين'),
  water('الماء'),

  /// العبارات التحفيزية والاقتراحات: أول ما يسقط إذا تعدّى الحد.
  suggestions('العبارات والاقتراحات');

  const NotifyKind(this.label);
  final String label;
}

/// حجم الخط في التطبيق.
enum FontSize {
  small('صغير', 0.9),
  medium('متوسط', 1.0),
  large('كبير', 1.15);

  const FontSize(this.label, this.factor);
  final String label;
  final double factor;
}

enum ThemePref {
  system('تلقائي'),
  light('فاتح'),
  dark('داكن');

  const ThemePref(this.label);
  final String label;
}

/// التاريخ في رأس «يومي».
enum HeaderDate {
  both('الاثنين معًا'),
  gregorian('ميلادي'),
  hijri('هجري');

  const HeaderDate(this.label);
  final String label;
}

class AppSettings {
  const AppSettings({
    this.optionalCapMinutes = 180,
    this.notifyEnabled = const {
      NotifyKind.prayer,
      NotifyKind.appointments,
      NotifyKind.routine,
      NotifyKind.water,
      NotifyKind.suggestions,
    },
    this.leadMinutes = 10,
    this.quietStart = 22 * 60 + 30,
    this.quietEnd = 6 * 60,
    this.dailyCap = 8,
    this.eveningReview = true,
    this.fontSize = FontSize.medium,
    this.arabicDigits = false,
    this.theme = ThemePref.system,
    this.headerDate = HeaderDate.both,
    this.showLines = true,
    this.compact = false,
    this.waterGoalMl = 2000,
    this.lastWaterMl = 250,
    this.fridaySheet = true,
    this.goalsEnabled = true,
    this.season = const SeasonSettings(),
    this.journal = true,
    this.sounds = true,
    this.haptics = true,
    this.motion = true,
    this.motivation = const MotivationSettings(),
    this.rewards = const RewardSettings(),
    this.remindOnly = const {'prayer', 'meal'},
    this.focus = const {},
  });

  /// تنبيه فقط: يذكّر بدون «تمّ» وما يدخل في الإنجاز (الصلوات والوجبات افتراضيًا).
  /// يطابق نوع العنصر ([ItemKind.name]) أو مفتاح قاعدته.
  final Set<String> remindOnly;

  /// اللي يدخل حلقة الإنجاز (3 إلى 5 يختارها المستخدم). فاضية = كل المحسوب.
  /// يطابق مفتاح القاعدة أو التصنيف أو النوع.
  final Set<String> focus;

  /// العبارات التحفيزية.
  final MotivationSettings motivation;

  /// «كافئ نفسك».
  final RewardSettings rewards;

  /// «تدوين» قبل النوم بـ 20 د: سؤال واحد، اختياري، ما يدخل في الإنجاز.
  final bool journal;

  /// المؤثرات: صوت قصير لـ «تمّ» والاكتمال والماء والوسام، واهتزاز خفيف،
  /// وحركات قصيرة. تسكت لحالها في الصلاة ووقت النوم.
  final bool sounds;
  final bool haptics;
  final bool motion;

  /// الحد اليومي للوقت الاختياري.
  final int optionalCapMinutes;
  final Set<NotifyKind> notifyEnabled;

  /// قبل العنصر بعدد دقائق. الصلاة والماء في وقتهما.
  final int leadMinutes;

  /// أوقات الهدوء: ما يقع فيها لا يُرسل (عدا الصلاة).
  final int quietStart;
  final int quietEnd;

  /// الحد اليومي للتنبيهات (عدا الصلاة).
  final int dailyCap;

  /// «راجع يومك» قبل وقت النوم بنصف ساعة.
  final bool eveningReview;

  // المظهر
  final FontSize fontSize;

  /// أرقام هندية «١٢٣» افتراضيًا.
  final bool arabicDigits;
  final ThemePref theme;
  final HeaderDate headerDate;

  /// عرض التذكيرات القصيرة كخطوط في الجدول.
  final bool showLines;

  /// بطاقات أقصر (٤٨).
  final bool compact;

  // الماء
  final int waterGoalMl;

  /// آخر كمية اختارها المستخدم.
  final int lastWaterMl;

  /// ورقة «جمعة مباركة» عند أول فتح كل جمعة.
  final bool fridaySheet;

  /// تبويب «أهدافي».
  final bool goalsEnabled;

  /// رمضان والعيد والصيام والعطل الرسمية.
  final SeasonSettings season;

  AppSettings copyWith({
    int? optionalCapMinutes,
    Set<NotifyKind>? notifyEnabled,
    int? leadMinutes,
    int? quietStart,
    int? quietEnd,
    int? dailyCap,
    bool? eveningReview,
    FontSize? fontSize,
    bool? arabicDigits,
    ThemePref? theme,
    HeaderDate? headerDate,
    bool? showLines,
    bool? compact,
    int? waterGoalMl,
    int? lastWaterMl,
    bool? fridaySheet,
    bool? goalsEnabled,
    SeasonSettings? season,
    bool? journal,
    bool? sounds,
    bool? haptics,
    bool? motion,
    MotivationSettings? motivation,
    RewardSettings? rewards,
    Set<String>? remindOnly,
    Set<String>? focus,
  }) => AppSettings(
    remindOnly: remindOnly ?? this.remindOnly,
    focus: focus ?? this.focus,
    motivation: motivation ?? this.motivation,
    rewards: rewards ?? this.rewards,
    journal: journal ?? this.journal,
    sounds: sounds ?? this.sounds,
    haptics: haptics ?? this.haptics,
    motion: motion ?? this.motion,
    optionalCapMinutes: optionalCapMinutes ?? this.optionalCapMinutes,
    notifyEnabled: notifyEnabled ?? this.notifyEnabled,
    leadMinutes: leadMinutes ?? this.leadMinutes,
    quietStart: quietStart ?? this.quietStart,
    quietEnd: quietEnd ?? this.quietEnd,
    dailyCap: dailyCap ?? this.dailyCap,
    eveningReview: eveningReview ?? this.eveningReview,
    fontSize: fontSize ?? this.fontSize,
    arabicDigits: arabicDigits ?? this.arabicDigits,
    theme: theme ?? this.theme,
    headerDate: headerDate ?? this.headerDate,
    showLines: showLines ?? this.showLines,
    compact: compact ?? this.compact,
    waterGoalMl: waterGoalMl ?? this.waterGoalMl,
    lastWaterMl: lastWaterMl ?? this.lastWaterMl,
    fridaySheet: fridaySheet ?? this.fridaySheet,
    goalsEnabled: goalsEnabled ?? this.goalsEnabled,
    season: season ?? this.season,
  );

  Map<String, Object?> toJson() => {
    'optionalCapMinutes': optionalCapMinutes,
    'notifyEnabled': notifyEnabled.map((k) => k.name).toList(),
    'leadMinutes': leadMinutes,
    'quietStart': quietStart,
    'quietEnd': quietEnd,
    'dailyCap': dailyCap,
    'eveningReview': eveningReview,
    'fontSize': fontSize.name,
    'digits': arabicDigits ? 'arabic' : 'latin',
    'theme': theme.name,
    'headerDate': headerDate.name,
    'showLines': showLines,
    'compact': compact,
    'waterGoalMl': waterGoalMl,
    'lastWaterMl': lastWaterMl,
    'fridaySheet': fridaySheet,
    'goalsEnabled': goalsEnabled,
    'season': season.toJson(),
    'journal': journal,
    'sounds': sounds,
    'haptics': haptics,
    'motion': motion,
    'motivation': motivation.toJson(),
    'rewards': rewards.toJson(),
    'remindOnly': remindOnly.toList(),
    'focus': focus.toList(),
  };

  factory AppSettings.fromJson(Map<String, Object?> j) => AppSettings(
    remindOnly: j['remindOnly'] is List
        ? {...(j['remindOnly'] as List).cast<String>()}
        : const {'prayer', 'meal'},
    focus: j['focus'] is List
        ? {...(j['focus'] as List).cast<String>()}
        : const {},
    journal: (j['journal'] as bool?) ?? true,
    sounds: (j['sounds'] as bool?) ?? true,
    haptics: (j['haptics'] as bool?) ?? true,
    motion: (j['motion'] as bool?) ?? true,
    motivation: MotivationSettings.fromJson(
      (j['motivation'] as Map?)?.cast<String, Object?>(),
    ),
    rewards: RewardSettings.fromJson(
      (j['rewards'] as Map?)?.cast<String, Object?>(),
    ),
    optionalCapMinutes: (j['optionalCapMinutes'] as int?) ?? 180,
    notifyEnabled: {
      ...((j['notifyEnabled'] as List?) ??
              NotifyKind.values.map((k) => k.name).toList())
          .map((n) => NotifyKind.values.byName(n as String)),
    },
    leadMinutes: (j['leadMinutes'] as int?) ?? 10,
    quietStart: (j['quietStart'] as int?) ?? 1350,
    quietEnd: (j['quietEnd'] as int?) ?? 360,
    dailyCap: (j['dailyCap'] as int?) ?? 8,
    eveningReview: (j['eveningReview'] as bool?) ?? true,
    fontSize: FontSize.values.byName((j['fontSize'] as String?) ?? 'medium'),
    // المفتاح القديم «arabicDigits» كان افتراضه الهندية؛ نتجاهله حتى يرجع الكل إلى 123.
    arabicDigits: j['digits'] == 'arabic',
    theme: ThemePref.values.byName((j['theme'] as String?) ?? 'system'),
    headerDate: HeaderDate.values.byName(
      (j['headerDate'] as String?) ?? 'both',
    ),
    showLines: (j['showLines'] as bool?) ?? true,
    compact: (j['compact'] as bool?) ?? false,
    waterGoalMl: (j['waterGoalMl'] as int?) ?? 2000,
    lastWaterMl: (j['lastWaterMl'] as int?) ?? 250,
    fridaySheet: (j['fridaySheet'] as bool?) ?? true,
    goalsEnabled: (j['goalsEnabled'] as bool?) ?? true,
    season: j['season'] == null
        ? const SeasonSettings()
        : SeasonSettings.fromJson(
            (j['season']! as Map).cast<String, Object?>(),
          ),
  );
}
