import 'day.dart';
import 'prayer.dart';
import 'records.dart';
import 'rules.dart';
import 'season.dart';

/// نوع العنصر المولّد، يحدد شكل البطاقة وإجراءها.
enum ItemKind {
  prayer,
  adhkar,
  quran,
  habit,
  meal,
  work,
  kid,
  klass,
  task,
  period,
  event,
  contact,
  savings,
}

/// عنصر واحد في خطة اليوم.
class PlanItem {
  const PlanItem({
    required this.key,
    this.ruleKey,
    required this.kind,
    required this.title,
    this.subtitle,
    this.icon = 'star',
    required this.start,
    required this.end,
    required this.fixed,
    required this.counted,
    this.optional = false,
    required this.track,
    this.status = ItemStatus.pending,
    this.doneAt,
    this.category = 'other',
    this.isExtra = false,
    this.manual = false,
    this.outsideWindow = false,
    this.workBreak,
    this.pagesFrom,
    this.pagesTo,
    this.book,
    this.carriedFrom,
    this.oneOffId,
    this.window,
    this.log,
    this.subs = const [],
    this.personId,
    this.partner = false,
    this.source,
    this.asFrame = false,
    this.quiet = false,
    this.estimated = false,
    this.companion = false,
    this.iqamaAt,
  });

  /// دوام مرن قبل «وصلت»: الوقت تقديري.
  final bool estimated;

  /// مصاحب (استماع…): ما يحجز وقت ويظهر كشريط جانبي.
  final bool companion;

  /// الصلاة: وقت الإقامة (الأذان = start، والنهاية بعد الصلاة).
  final int? iqamaAt;

  /// نشاط اختار المستخدم يخليه إطار (خطواته في [subs]).
  final bool asFrame;

  /// «وقت هادي»: ما ينحط داخله تواصل ولا تذكيرات خفيفة.
  final bool quiet;

  /// المفتاح الثابت (date, itemKey) مثل habit:read#2 أو prayer:fajr.
  final String key;
  final String? ruleKey;
  final ItemKind kind;
  final String title;
  final String? subtitle;
  final String icon;
  final int start;
  final int end;

  /// الثابت لا يحرّكه المحرك أبدًا.
  final bool fixed;
  final bool counted;
  final bool optional;
  final TrackMode track;
  final ItemStatus status;
  final int? doneAt;
  final String category;

  /// جلسة إضافية: تدخل العدّ فقط عندما تتم.
  final bool isExtra;

  /// له تعديل يدوي لهذا اليوم.
  final bool manual;

  /// وُضع خارج النافذة المفضلة لأنها ممتلئة.
  final bool outsideWindow;
  final Span? workBreak;
  final int? pagesFrom;
  final int? pagesTo;
  final String? book;
  final Day? carriedFrom;
  final String? oneOffId;
  final Window? window;
  final ItemLog? log;

  /// بنود فرعية داخل البطاقة (السنن الرواتب). لا تدخل في نسبة الإنجاز.
  final List<SubItem> subs;

  /// لبطاقات التواصل: الشخص المقترح.
  final String? personId;

  /// مشوار على الشريك اليوم: للعلم فقط، لا يحجز وقتًا ولا يُحسب.
  final bool partner;

  /// مصدر الموعد المستورد (Google أو Apple…). null = ليس مستوردًا.
  final String? source;

  int get duration => end - start;
  Span get span => Span(start, end);

  bool get isDoneLike => status == ItemStatus.done || status == ItemStatus.auto;
  bool get isClosed =>
      isDoneLike ||
      status == ItemStatus.notDone ||
      status == ItemStatus.skipped ||
      status == ItemStatus.postponed ||
      status == ItemStatus.preJoin;

  /// يدخل في مقام الإنجاز؟
  bool get inDenominator {
    if (!counted) return false;
    if (status == ItemStatus.skipped ||
        status == ItemStatus.postponed ||
        status == ItemStatus.preJoin) {
      return false;
    }
    if (isExtra && !isDoneLike) return false;
    return true;
  }

  PlanItem copyWith({
    int? start,
    int? end,
    ItemStatus? status,
    bool? manual,
    ItemLog? log,
    bool? counted,
    TrackMode? track,
  }) => PlanItem(
    key: key,
    ruleKey: ruleKey,
    kind: kind,
    title: title,
    subtitle: subtitle,
    icon: icon,
    start: start ?? this.start,
    end: end ?? this.end,
    fixed: fixed,
    counted: counted ?? this.counted,
    optional: optional,
    track: track ?? this.track,
    status: status ?? this.status,
    doneAt: doneAt,
    category: category,
    isExtra: isExtra,
    manual: manual ?? this.manual,
    outsideWindow: outsideWindow,
    workBreak: workBreak,
    pagesFrom: pagesFrom,
    pagesTo: pagesTo,
    book: book,
    carriedFrom: carriedFrom,
    oneOffId: oneOffId,
    window: window,
    log: log ?? this.log,
    subs: subs,
    personId: personId,
    partner: partner,
    source: source,
    asFrame: asFrame,
    quiet: quiet,
    estimated: estimated,
    companion: companion,
    iqamaAt: iqamaAt,
  );

  @override
  String toString() => '$key[$start-$end ${status.name}]';
}

/// بند فرعي يُسجَّل بمفتاحه الخاص.
class SubItem {
  const SubItem({
    required this.key,
    required this.title,
    required this.detail,
    this.done = false,
    this.minutes,
  });
  final String key;
  final String title;
  final String detail;
  final bool done;

  /// خطوة داخل إطار: مدتها. الخطوات تتوزع بالترتيب من بداية الإطار.
  final int? minutes;
}

enum LineKind { water, stand, breathe, custom, sleep, med, commute }

/// مفتاح سطر الطريق: `commute:to:drive` أو `commute:back:ride`.
String commuteLineKey(bool to, CommuteMode m) =>
    'commute:${to ? 'to' : 'back'}:${m.name}';

/// سطر «بكرة: …» لموعد مهم بكرة (يظهر بعد العشاء).
String tomorrowLineKey(String oneOffId) => 'tomorrow#$oneOffId';
bool isTomorrowLine(String key) => key.startsWith('tomorrow#');

/// الخطوط الخفيفة: لا تحجز وقتًا ولا تُحسب.
class ReminderLine {
  const ReminderLine({
    required this.key,
    required this.kind,
    required this.minute,
    required this.title,
    this.done = false,
    this.skipped = false,
    this.subtitle,
    this.sound,
    this.important = false,
    this.renag = false,
    this.hideName = false,
  });
  final String key;
  final LineKind kind;
  final int minute;
  final String title;
  final bool done;

  /// «تخطيت» (الدواء): خلص بدون ما ينعد.
  final bool skipped;
  final String? subtitle;

  /// ملف صوت التنبيه (الدواء)، أو null للافتراضي.
  final String? sound;

  /// ما يسكت مع النوم المؤقت والقيلولة.
  final bool important;

  /// الدواء: تذكير ثاني بعد 10 د، وإخفاء الاسم في القفل.
  final bool renag;
  final bool hideName;

  ReminderLine at(int m) => ReminderLine(
    key: key,
    kind: kind,
    minute: m,
    title: title,
    done: done,
    skipped: skipped,
    subtitle: subtitle,
    sound: sound,
    important: important,
    renag: renag,
    hideName: hideName,
  );
}

/// تداخل بين ثابتين: يظهر شريطًا «عدّل هذا أو ذاك».
class Conflict {
  const Conflict(this.a, this.b);
  final PlanItem a;
  final PlanItem b;
}

enum UnplacedReason {
  noTime('ما لقينا لها وقت'),
  cap('وصلت حد وقتك الاختياري');

  const UnplacedReason(this.label);
  final String label;
}

class Unplaced {
  const Unplaced(
    this.key,
    this.title,
    this.reason, {
    this.ruleKey,
    this.duration = 0,
  });
  final String key;
  final String title;
  final UnplacedReason reason;
  final String? ruleKey;
  final int duration;
}

/// سبب حجز فترة.
enum BusyKind { sleep, work, fixed, flex }

class Busy {
  const Busy(this.span, this.kind, this.label, {this.key});
  final Span span;
  final BusyKind kind;
  final String label;
  final String? key;
}

enum RailKind { fast, listen }

/// شريط جانبي جنب الجدول: ما يحجز وقت.
class SideRail {
  const SideRail({
    required this.kind,
    required this.start,
    required this.end,
    required this.title,
    this.detail,
    this.itemKey,
  });
  final RailKind kind;
  final int start;
  final int end;
  final String title;
  final String? detail;

  /// للمصاحب: مفتاح العنصر.
  final String? itemKey;
}

/// خطة يوم كاملة: نتيجة المحرك.
class DayPlan {
  DayPlan({
    required this.date,
    required this.items,
    required this.lines,
    required this.conflicts,
    required this.unplaced,
    required this.busy,
    required this.prayers,
    required this.wake,
    required this.bedtime,
    this.workOff = false,
    this.context,
    this.allDay = const [],
    this.rails = const [],
  });

  /// الأشرطة الجانبية: الصيام المتقطع والأنشطة المصاحبة.
  final List<SideRail> rails;

  final Day date;

  /// مرتبة بوقت البداية.
  final List<PlanItem> items;
  final List<ReminderLine> lines;
  final List<Conflict> conflicts;
  final List<Unplaced> unplaced;

  /// كل الفترات المحجوزة (نوم، دوام خارج الاستراحة، ثابت، مرن موضوع).
  final List<Busy> busy;
  final DayPrayers prayers;
  final int wake;
  final int bedtime;
  final bool workOff;

  /// سياق اليوم: الهجري، رمضان، العيد، الوضع، العطلة.
  final DayContext? context;

  /// مواعيد التقويم طوال اليوم: تظهر في رأس اليوم ولا تحجز وقتًا.
  final List<String> allDay;

  PlanItem? byKey(String key) {
    for (final i in items) {
      if (i.key == key) return i;
    }
    return null;
  }

  bool hasKey(String key) => items.any((i) => i.key == key);
}
