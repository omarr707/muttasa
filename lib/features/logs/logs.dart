import 'dart:convert';

import 'package:schedule_core/schedule_core.dart';

import '../../data/library.dart';
import '../../data/repository.dart';
import '../car/car_model.dart';
import '../shop/shop_model.dart';
import '../day/meals.dart' show mealLogOf, snacksOf;
import '../health/ranges.dart';

// ---------------------------------------------------------------------------
// «السجلّات»: كل نشاط تسجّله (قراءة سكر أو ضغط، دواء، نوم، ماء، مؤقت،
// دوام، سيارة…) يصير سلسلة لها أعمدة بأوقات جدولك المعتمدة، وأيام.
// بدون أي تقييم طبي: أرقامك كما سجّلتها، تعرضها على طبيبك لو تبغى.
// ---------------------------------------------------------------------------

enum LogKind {
  /// رقم واحد (السكر).
  number,

  /// رقمان (الضغط: العالي/النازل).
  pair,

  /// مدة بالدقائق (النوم، المؤقتات، ساعات الدوام).
  minutes,

  /// عدد بالمرّات في اليوم (أكواب الماء).
  count,

  /// تمّ / ما تمّ، مع وقت التنفيذ (الدواء، الأذكار…).
  done,

  /// قيود حرّة (السيارة: عداد، تكلفة، مكان).
  entries,
}

class LogCol {
  const LogCol(this.id, this.label);
  final String id;
  final String label;
}

class LogPoint {
  const LogPoint({
    required this.date,
    required this.col,
    this.at,
    this.v,
    this.v2,
    this.text,
    this.missed = false,
    this.level,
    this.sub,
    this.itemKey,
  });
  final Day date;

  /// مفتاح العنصر لو التسجيل من بطاقة في يومي (يسمح بالتصحيح من صفحة السجل).
  final String? itemKey;
  final String col;

  /// دقيقة التنفيذ الفعلية.
  final int? at;
  final num? v;
  final num? v2;

  /// نص الخانة لو يختلف عن الرقم (سيارة، نوم…).
  final String? text;

  /// «فاتت» (دواء تخطّيته).
  final bool missed;

  /// وسم القراءة الصحية (منخفض/طبيعي/حدّي/مرتفع).
  final ReadingLevel? level;

  /// سياق قصير (صايم، بعد الأكل…).
  final String? sub;
}

class LogSeries {
  const LogSeries({
    required this.id,
    required this.title,
    required this.icon,
    required this.kind,
    required this.cols,
    required this.points,
    this.unit,
    this.group = 'other',
    this.health,
  });
  final String id;
  final String title;
  final String icon;
  final LogKind kind;
  final String? unit;

  /// للتجميع في «سجلّاتي»: health · meds · sleep · habits · work · car.
  final String group;
  final List<LogCol> cols;
  final List<LogPoint> points;

  /// نوع القياس الصحي لو السلسلة قراءة.
  final HealthCheckKind? health;

  List<LogPoint> between(Day from, Day to) => [
    for (final p in points)
      if (!p.date.isBefore(from) && !p.date.isAfter(to)) p,
  ];

  LogPoint? get last => points.isEmpty ? null : points.first;
}

/// إحصائيات الفترة: متوسط/أعلى/أقل بالأرقام، أو عدد الأيام.
class LogStats {
  const LogStats({
    required this.days,
    required this.count,
    this.avg,
    this.max,
    this.min,
    this.avg2,
    this.max2,
    this.min2,
    this.missed = 0,
  });
  final int days;
  final int count;
  final num? avg, max, min, avg2, max2, min2;
  final int missed;
}

LogStats statsOf(LogSeries s, List<LogPoint> pts, int rangeDays) {
  final ok = pts.where((p) => !p.missed).toList();
  final days = {for (final p in ok) p.date}.length;
  num? avg(Iterable<num> l) =>
      l.isEmpty ? null : l.reduce((a, b) => a + b) / l.length;
  num? mx(Iterable<num> l) =>
      l.isEmpty ? null : l.reduce((a, b) => a > b ? a : b);
  num? mn(Iterable<num> l) =>
      l.isEmpty ? null : l.reduce((a, b) => a < b ? a : b);
  Iterable<num> vals;
  switch (s.kind) {
    case LogKind.minutes || LogKind.count:
      // مجموع اليوم ثم المتوسط بين الأيام.
      final per = <Day, num>{};
      for (final p in ok) {
        per[p.date] = (per[p.date] ?? 0) + (p.v ?? 1);
      }
      vals = per.values;
    default:
      if (s.unit == 'صفحة') {
        // النطاق (من–إلى) كم صفحة هو، ومجموع اليوم: مو متوسط أرقام الصفحات.
        final per = <Day, num>{};
        for (final p in ok) {
          final a = amountOf(s, p);
          if (a != null) per[p.date] = (per[p.date] ?? 0) + a;
        }
        vals = per.values;
      } else {
        vals = [for (final p in ok) ?p.v];
      }
  }
  final v2 = s.unit == 'صفحة' ? const <num>[] : [for (final p in ok) ?p.v2];
  return LogStats(
    days: days,
    count: ok.length,
    avg: avg(vals),
    max: mx(vals),
    min: mn(vals),
    avg2: avg(v2),
    max2: mx(v2),
    min2: mn(v2),
    missed: pts.where((p) => p.missed).length,
  );
}

/// نص الرقم حسب نوع السلسلة.
String fmtLogValue(LogSeries s, num? v, [num? v2]) {
  if (v == null) return '—';
  return switch (s.kind) {
    LogKind.pair when v2 != null && s.unit == 'صفحة' => nums(
      '${v.round()} إلى ${v2.round()}',
    ),
    LogKind.pair when v2 != null && s.unit == 'كم' => nums(
      '${(v2 / 10).toStringAsFixed(1)} كم · ${fmtDurShort(v.round())}',
    ),
    LogKind.pair when v2 != null => nums('${v.round()}/${v2.round()}'),
    LogKind.minutes => fmtDurShort(v.round()),
    LogKind.count => nums('${v.round()}'),
    _ => nums(
      v is int || v == v.roundToDouble()
          ? '${v.round()}'
          : v.toStringAsFixed(1),
    ),
  };
}

/// نص الخانة في الجدول.
String cellText(LogSeries s, LogPoint p) {
  if (p.missed) return 'فاتت';
  if (p.text != null) return p.text!;
  return switch (s.kind) {
    LogKind.done || LogKind.count => p.at == null ? 'تمّ' : fmtTime(p.at!),
    _ => [
      fmtLogValue(s, p.v, p.v2),
      if (p.level != null) levelLabel(s.health!, p.level!),
    ].join(' · '),
  };
}

// ---------------------------------------------------------------------------
// بناء السلاسل من بياناتك
// ---------------------------------------------------------------------------

/// مفتاح السلسلة من مفتاح عنصر اليوم: «health:x#2» ← «health:x».
String seriesIdOfKey(String itemKey, {String? category}) {
  if (category == 'sleep' || itemKey == 'sleep') return 'sleep';
  if (category == 'work' || itemKey.startsWith('work')) return 'work';
  return itemKey.split('#').first;
}

String seriesIdOf(PlanItem i) => seriesIdOfKey(i.key, category: i.category);

/// الفئات اللي ما لها سجل (تذكير بس، أو لها مكان ثاني).
const _noLog = {
  'prayer',
  'meals',
  'contacts',
  'outings',
  'calendar',
  'tasks',
  'work',
  'sleep',
};

bool _skipKey(String k) =>
    k.startsWith('occasion') ||
    k.startsWith('kindMsg') ||
    k.startsWith('usTime') ||
    k.startsWith('loveTouch') ||
    k.startsWith('prayer:') ||
    k.startsWith('meal:') ||
    k.startsWith('quit') ||
    k == 'journal' ||
    k.startsWith('water');

String _groupOf(String id, String? category) {
  if (id.startsWith('med:')) return 'meds';
  if (category == 'health' || id.startsWith('health:')) return 'health';
  // الإضافات الجديدة لها قسمها في «سجلّاتي» بدل ما تذوب في «عاداتي».
  if (category == 'sport' ||
      id.startsWith('sport:') ||
      id == 'habit:sport' ||
      id == 'habit:walk') {
    return 'sport';
  }
  if (category == 'study' || id == 'habit:study') return 'study';
  if (category == 'care' || id.startsWith('care:')) return 'care';
  if (category == 'hobby' || id.startsWith('hobby:')) return 'hobby';
  if (category == 'carwash' || id == 'car:wash') return 'car';
  return 'habits';
}

/// كل السلاسل اللي فيها شي مسجّل.
List<LogSeries> allSeries(AppData data, {HealthLookup? health}) {
  final out = <LogSeries>[];
  final range = rangeContextOf(data);
  // 1) سجلات عناصر اليوم.
  final groups = <String, List<ItemLog>>{};
  // «جلسة إضافية» لعادة: تنحسب في سجل العادة نفسها (والتحدي معها).
  final sessions = {
    for (final o in data.oneOffs)
      if (o.kind == OneOffKind.habitSession && o.habitKey != null)
        o.itemKey: o.habitKey!,
  };
  for (final l in data.logs.values) {
    if (l.status != ItemStatus.done && l.status != ItemStatus.skipped) {
      continue;
    }
    // الأذكار فئتها «صلاة» بس لها سجلها (وتحديها)، مو مثل الفروض.
    if ((_noLog.contains(l.category) && !l.itemKey.startsWith('adhkar:')) ||
        _skipKey(l.itemKey)) {
      continue;
    }
    var id = seriesIdOfKey(l.itemKey, category: l.category);
    if (id == 'work' || id == 'sleep') continue;
    // جلسات المراجعة قبل الاختبار تنضم لسلسلة المذاكرة.
    if (id.startsWith('once:') &&
        data.meta.containsKey('study.rev.${id.substring(5)}')) {
      id = 'habit:study';
    }
    id = sessions[id] ?? id;
    (groups[id] ??= []).add(l);
  }
  for (final e in groups.entries) {
    final s = _itemSeries(
      e.key,
      e.value,
      health,
      unit:
          data.meta['log.unit.${e.key}'] ??
          (e.value.first.category == 'money'
              ? (data.profile?.currency ?? 'ريال')
              : null),
      range: range,
    );
    if (s != null) out.add(s);
  }
  // 2) الماء: باللتر في اليوم.
  final water = waterSeries(data);
  if (water.points.isNotEmpty) out.add(water);
  // 3) النوم.
  final sleep = sleepSeries(data.meta);
  if (sleep.points.isNotEmpty) out.add(sleep);
  // 3) الدوام.
  final work = workSeries(data);
  if (work.points.isNotEmpty) out.add(work);
  // 3ب) أدوية «صار شي»: كل اسم سلسلة.
  out.addAll(suddenMedSeries(data));
  // 3ج) ترك العادة، والصلاة لمن يتابعها، والتواصل.
  out.addAll(quitSeries(data));
  final prayer = prayerSeries(data);
  if (prayer.points.isNotEmpty) out.add(prayer);
  final contacts = contactsSeries(data);
  if (contacts.points.isNotEmpty) out.add(contacts);
  final food = mealsSeries(data);
  if (food.points.isNotEmpty) out.add(food);
  final mood = moodSeries(data.meta);
  if (mood.points.isNotEmpty) out.add(mood);
  final naps = napsSeries(data.meta);
  if (naps.points.isNotEmpty) out.add(naps);
  final drinks = drinksSeries(data.meta);
  if (drinks.points.isNotEmpty) out.add(drinks);
  final sudden = suddenSeries(data);
  if (sudden.points.isNotEmpty) out.add(sudden);
  // 4) السيارة.
  final car = carSeries(data.meta);
  if (car.points.isNotEmpty) out.add(car);
  // 5) التسوق والمصروف.
  final shop = shopSeries(data.meta);
  if (shop.points.isNotEmpty) out.add(shop);
  const order = [
    'health',
    'meds',
    'sleep',
    'sport',
    'study',
    'habits',
    'care',
    'hobby',
    'day',
    'work',
    'car',
    'shop',
  ];
  out.sort((a, b) {
    final c = order.indexOf(a.group).compareTo(order.indexOf(b.group));
    return c != 0 ? c : a.title.compareTo(b.title);
  });
  return out;
}

/// عناوين أوقات المتابعة الصحية من القاعدة: id ← أوقاتها المعتمدة.
typedef HealthLookup = HealthCheck? Function(String id);

LogSeries? _itemSeries(
  String id,
  List<ItemLog> logs,
  HealthLookup? health, {
  String? unit,
  RangeContext range = const RangeContext(),
}) {
  if (logs.isEmpty) return null;
  logs.sort((a, b) {
    final c = b.date.compareTo(a.date);
    return c != 0 ? c : (b.doneAt ?? 0).compareTo(a.doneAt ?? 0);
  });
  final latest = logs.first;
  final category = latest.category;
  final hk = id.startsWith('health:')
      ? health?.call(id.substring('health:'.length))
      : null;
  final hasSecs = logs.any((l) => (l.actualSeconds ?? 0) > 0);
  // قراءات الصحة، وكميات «كم قريت؟» والصفحات والادخار.
  final reading = logs.any((l) => l.value != null);
  // القاعدة انحذفت؟ نخمّن النوع من العنوان.
  final hkk =
      hk?.kind ??
      (category != 'health'
          ? null
          : latest.title?.contains('ضغط') == true
          ? HealthCheckKind.pressure
          : latest.title?.contains('سكر') == true
          ? HealthCheckKind.glucose
          : HealthCheckKind.other);
  // السكر: value2 سياق القياس، مو رقم ثاني.
  final twoNums = hkk == null
      ? logs.any((l) => l.value2 != null)
      : hkk == HealthCheckKind.pressure;
  // الدقائق: من المؤقت أو من «كم دقيقة؟».
  final minutesKind = hkk == null && (hasSecs || unit == 'دقيقة');
  final kind = minutesKind
      ? LogKind.minutes
      : reading
      ? (twoNums ? LogKind.pair : LogKind.number)
      : LogKind.done;
  // الأعمدة: لاحقة المفتاح (#1، #2…) بوقتها المعتمد.
  final colTimes = <String, int?>{};
  for (final l in logs) {
    final parts = l.itemKey.split('#');
    final col = parts.length > 1 ? parts.sublist(1).join('#') : '';
    colTimes.putIfAbsent(col, () => l.plannedStart);
  }
  if (hk != null) {
    for (var k = 0; k < hk.times.length; k++) {
      colTimes['${k + 1}'] = hk.times[k];
    }
  }
  final cols = colTimes.entries.toList()
    ..sort((a, b) => (a.value ?? 0).compareTo(b.value ?? 0));
  final colList = [
    for (final c in cols)
      LogCol(c.key, c.value == null ? 'الوقت' : fmtTime(c.value!)),
  ];
  final points = [
    for (final l in logs)
      LogPoint(
        date: l.date,
        itemKey: l.itemKey,
        col: l.itemKey.contains('#')
            ? l.itemKey.split('#').sublist(1).join('#')
            : '',
        at: l.doneAt,
        v: kind == LogKind.minutes
            ? ((l.actualSeconds ?? 0) > 0
                  ? ((l.actualSeconds ?? 0) / 60).round()
                  : (l.value ?? 0))
            : (reading
                  ? (hkk == null || l.value == null
                        ? l.value
                        : (hkk.scale == 1 ? l.value : l.value! / hkk.scale))
                  : null),
        v2: reading && twoNums ? l.value2 : null,
        missed: l.status == ItemStatus.skipped,
        level: hkk == null || l.value == null
            ? null
            : levelOf(
                hkk,
                hkk.scale == 1 ? l.value! : l.value! / hkk.scale,
                v2: hkk == HealthCheckKind.pressure ? l.value2 : null,
                glucose: hkk == HealthCheckKind.glucose
                    ? GlucoseContext.of(l.value2)
                    : null,
                ctx: range,
              ),
        sub: hkk == HealthCheckKind.glucose
            ? GlucoseContext.of(l.value2)?.label
            : null,
      ),
  ];
  // سجل قديم بلا عنوان: نأخذ أي عنوان سابق، وإلا اسم معروف للمفتاح.
  final title =
      hk?.title ??
      latest.title ??
      logs.map((l) => l.title).whereType<String>().firstOrNull ??
      keyTitle(id, category: category);
  final hkKind = hkk;
  return LogSeries(
    id: id,
    title: title,
    icon: hkKind?.icon ?? _iconGuess(id, category),
    kind: kind,
    unit:
        hkKind?.unit ??
        unit ??
        (category != 'health' && logs.any((l) => l.value2 != null)
            ? 'صفحة'
            : null),
    group: _groupOf(id, category),
    cols: colList,
    points: points,
    health: hkk,
  );
}

/// اسم مقروء لمفتاح عنصر ما وصلنا عنوانه (ما نعرض «quran:wird» أبدًا).
String keyTitle(String id, {String? category}) {
  const known = {
    'adhkar:morning': 'أذكار الصباح',
    'adhkar:evening': 'أذكار المساء',
    'adhkar:sleep': 'أذكار النوم',
  };
  final k = known[id] ?? _libraryOf(id)?.title;
  if (k != null) return k;
  final head = id.split(RegExp('[:#]')).first;
  return switch (head) {
    'adhkar' => 'الأذكار',
    'quran' => 'تلاوة القرآن',
    'savings' => 'الادخار',
    'habit' => 'عادة',
    'goal' => 'هدف',
    'reading' => 'القراءة',
    'sport' || 'gym' || 'walk' => 'الرياضة',
    'health' => 'متابعة صحية',
    'med' => 'دواء',
    'sudden' => 'شي صار',
    'once' || 'task' => 'مهمة',
    'contact' || 'call' => 'تواصل',
    'water' => 'الماء',
    'stand' => 'حركة',
    'breathe' => 'تمرين تنفّس',
    'move' => 'حركة',
    _ => switch (category) {
      'health' => 'متابعة صحية',
      'quran' => 'تلاوة القرآن',
      'contacts' => 'تواصل',
      'money' => 'الادخار',
      'family' => 'العائلة',
      'self' || 'growth' => 'تطوير الذات',
      'sport' => 'الرياضة',
      _ => id.contains(':') ? 'مهمة' : id,
    },
  };
}

/// عنصر المكتبة اللي جا منه السجل (عشان اسمه وأيقونته الصح).
LibraryEntry? _libraryOf(String id) {
  for (final e in libraryEntries) {
    if (e.key == id) return e;
  }
  return null;
}

String _iconGuess(String id, String? category) {
  if (id.startsWith('med:')) return 'pill';
  if (id == 'savings') return 'coin';
  final lib = _libraryOf(id);
  if (lib != null) return lib.icon;
  return switch (category) {
    'quran' => 'book',
    'mother' => 'walk',
    'money' => 'coin',
    'health' => 'health',
    _ => 'check',
  };
}

/// الماء: كم شربت كل يوم (لتر)، من سجل «water» اليومي.
LogSeries waterSeries(AppData data) {
  final pts = <LogPoint>[];
  for (final l in data.logs.values) {
    if (l.itemKey != 'water') continue;
    final ml = waterMl(l.value);
    if (ml <= 0) continue;
    pts.add(
      LogPoint(
        date: l.date,
        col: '',
        v: ml / 1000,
        text: nums(
          '${(ml / 1000).toStringAsFixed(ml % 1000 == 0 ? 0 : 2)} لتر',
        ),
      ),
    );
  }
  pts.sort((a, b) => b.date.compareTo(a.date));
  return LogSeries(
    id: 'water',
    title: 'الماء',
    icon: 'water',
    kind: LogKind.number,
    unit: 'لتر',
    group: 'habits',
    cols: const [LogCol('', 'اليوم')],
    points: pts,
  );
}

/// النوم: كل ليلة مدتها ومن متى لمتى.
LogSeries sleepSeries(Map<String, String> meta) {
  final pts = <LogPoint>[];
  for (final e in meta.entries) {
    if (!e.key.startsWith('sleep.n.')) continue;
    try {
      final j = jsonDecode(e.value) as Map<String, dynamic>;
      final s = DateTime.tryParse(j['s'] as String? ?? '');
      final en = DateTime.tryParse(j['e'] as String? ?? '');
      if (s == null || en == null) continue;
      final awake = (j['a'] as num?)?.toInt() ?? 0;
      final mins = (en.difference(s).inMinutes - awake).clamp(0, 16 * 60);
      final night = Day.parse(e.key.substring('sleep.n.'.length));
      pts.add(
        LogPoint(
          date: night,
          col: 'n',
          at: s.hour * 60 + s.minute,
          v: mins,
          text:
              '${fmtDurShort(mins)} · ${fmtRange(s.hour * 60 + s.minute, en.hour * 60 + en.minute)}',
        ),
      );
    } catch (_) {}
  }
  pts.sort((a, b) => b.date.compareTo(a.date));
  return LogSeries(
    id: 'sleep',
    title: 'النوم',
    icon: 'moon',
    kind: LogKind.minutes,
    group: 'sleep',
    cols: const [LogCol('n', 'الليل')],
    points: pts,
  );
}

/// الدوام: وصلت، طلعت، وكم ساعة فعلًا.
LogSeries workSeries(AppData data) {
  final arrive = <Day, int>{};
  final leave = <Day, int>{};
  for (final o in data.overrides.values) {
    if (o.start == null) continue;
    if (o.itemKey == workArriveKey) arrive[o.date] = o.start!;
    if (o.itemKey == workLeaveKey) leave[o.date] = o.start!;
  }
  final days = {...arrive.keys, ...leave.keys}.toList()
    ..sort((a, b) => b.compareTo(a));
  final pts = <LogPoint>[];
  for (final d in days) {
    final a = arrive[d];
    final l = leave[d];
    if (a != null) {
      pts.add(LogPoint(date: d, col: 'in', at: a, text: fmtTime(a)));
    }
    if (l != null) {
      pts.add(LogPoint(date: d, col: 'out', at: l, text: fmtTime(l)));
    }
    if (a != null && l != null) {
      final m = (l - a) % minutesPerDay;
      pts.add(LogPoint(date: d, col: 'h', v: m, text: fmtDurShort(m)));
    }
  }
  return LogSeries(
    id: 'work',
    title: 'ساعات الدوام',
    icon: 'laptop',
    kind: LogKind.minutes,
    group: 'work',
    cols: const [
      LogCol('in', 'وصلت'),
      LogCol('out', 'طلعت'),
      LogCol('h', 'الساعات'),
    ],
    points: pts,
  );
}

/// السيارة: كل قيد بعداده وتكلفته ومكانه.
LogSeries carSeries(Map<String, String> meta) {
  final pts = <LogPoint>[];
  for (final e in carLogOf(meta)) {
    pts.add(LogPoint(date: e.date, col: 'what', at: e.at, text: e.title));
    if (e.km != null) {
      pts.add(
        LogPoint(
          date: e.date,
          col: 'km',
          v: e.km,
          text: nums(fmtThousands(e.km!)),
        ),
      );
    }
    if (e.cost != null) {
      pts.add(
        LogPoint(
          date: e.date,
          col: 'cost',
          v: e.cost,
          text: nums('${fmtThousands(e.cost!)} ر.س'),
        ),
      );
    }
    if (e.place != null && e.place!.isNotEmpty) {
      pts.add(LogPoint(date: e.date, col: 'place', text: e.place));
    }
  }
  return LogSeries(
    id: 'car',
    title: carOf(meta)?.name ?? 'سيارتي',
    icon: 'car',
    kind: LogKind.entries,
    group: 'car',
    cols: const [
      LogCol('what', 'وش سوّيت'),
      LogCol('km', 'العداد'),
      LogCol('cost', 'التكلفة'),
      LogCol('place', 'المكان'),
    ],
    points: pts,
  );
}

/// التسوق: كل مشوار بقائمته ومبلغه، وحالة الميزانية وقتها.
LogSeries shopSeries(Map<String, String> meta) {
  final lists = {for (final l in shopListsOf(meta)) l.id: l};
  final spends = shopSpendsOf(meta);
  final pts = <LogPoint>[];
  for (final s in spends) {
    final l = lists[s.list];
    pts.add(
      LogPoint(
        date: s.date,
        col: 'what',
        at: s.minute,
        text: l?.title ?? 'تسوّق',
      ),
    );
    if (s.amount != null) {
      pts.add(
        LogPoint(
          date: s.date,
          col: 'cost',
          v: s.amount,
          text: money(s.amount!),
        ),
      );
    }
    if (l?.budget != null) {
      final spent = spentIn(l!, spends, s.date);
      pts.add(
        LogPoint(
          date: s.date,
          col: 'budget',
          v: spent,
          text: budgetText(spent, l.budget!),
        ),
      );
    }
  }
  return LogSeries(
    id: 'shop',
    title: 'تسوّق البيت',
    icon: 'cart',
    kind: LogKind.entries,
    group: 'shop',
    cols: const [
      LogCol('what', 'القائمة'),
      LogCol('cost', 'المبلغ'),
      LogCol('budget', 'الميزانية'),
    ],
    points: pts,
  );
}

/// ترك عادة: يوم بدون = ✓، والزلّة تنعرض «زلّة». الخاصة ما تطلع هنا.
List<LogSeries> quitSeries(AppData data) => [
  for (final q in data.quits)
    if (!q.isPrivate)
      LogSeries(
        id: 'quit:${q.id}',
        title: 'ترك ${q.title}',
        icon: 'quit',
        kind: LogKind.done,
        group: 'habits',
        cols: const [LogCol('', 'اليوم')],
        points: [
          for (final l in data.logs.values)
            if (l.itemKey == q.checkKey && l.status != ItemStatus.pending)
              LogPoint(
                date: l.date,
                itemKey: l.itemKey,
                col: '',
                text: l.status == ItemStatus.done ? 'بدون ✓' : 'زلّة',
                missed: l.status != ItemStatus.done,
              ),
        ]..sort((a, b) => b.date.compareTo(a.date)),
      ),
];

/// الصلاة: لمن يتابعها فقط (تنسجل بس لو فعّل التتبع). في وقتها ✓ أو قضاء.
LogSeries prayerSeries(AppData data) {
  const order = ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha'];
  final pts = <LogPoint>[];
  for (final l in data.logs.values) {
    if (!l.itemKey.startsWith('prayer:') || l.status != ItemStatus.done) {
      continue;
    }
    var name = l.itemKey.substring(7);
    if (name == 'jumuah') name = 'dhuhr';
    if (!order.contains(name)) continue;
    pts.add(
      LogPoint(
        date: l.date,
        itemKey: l.itemKey,
        col: name,
        at: l.doneAt,
        text: l.value == 1 ? 'ق' : '✓',
      ),
    );
  }
  pts.sort((a, b) => b.date.compareTo(a.date));
  return LogSeries(
    id: 'prayer',
    title: 'الصلاة',
    icon: 'prayer',
    kind: LogKind.done,
    group: 'habits',
    cols: [for (final n in order) LogCol(n, prayerTitles[n]!)],
    points: pts,
  );
}

Day? _tryDay(String s) {
  try {
    return Day.parse(s);
  } catch (_) {
    return null;
  }
}

/// نفس كلمات وجوه «راجع يومي».
const moodWords = ['صعب', 'متعب', 'عادي', 'حلو', 'رائع'];
const energyWords = ['تعبان', 'عادي', 'نشيط'];

/// المزاج والطاقة من «راجع يومي» (1–5).
LogSeries moodSeries(Map<String, String> meta) {
  final pts = <LogPoint>[];
  for (final e in meta.entries) {
    if (!e.key.startsWith('mood.') || e.key == 'mood.enabled') continue;
    final day = _tryDay(e.key.substring(5));
    final v = int.tryParse(e.value);
    if (day == null || v == null || v < 1 || v > 5) continue;
    final en = int.tryParse(meta['energy.${day.key}'] ?? '');
    pts.add(
      LogPoint(
        date: day,
        col: '',
        v: v,
        text: [
          moodWords[v - 1],
          if (en != null && en >= 1 && en <= 3) 'طاقة: ${energyWords[en - 1]}',
        ].join(' · '),
      ),
    );
  }
  pts.sort((a, b) => b.date.compareTo(a.date));
  return LogSeries(
    id: 'mood',
    title: 'المزاج',
    icon: 'mood',
    kind: LogKind.number,
    unit: 'من 5',
    group: 'habits',
    cols: const [LogCol('', 'اليوم')],
    points: pts,
  );
}

/// الأكل: الوجبات (وش أكلت وكم) والسناك، بدون سعرات.
LogSeries mealsSeries(AppData data) {
  const cols = [
    ('meal:breakfast', 'الفطور'),
    ('meal:lunch', 'الغداء'),
    ('meal:dinner', 'العشاء'),
    ('snack', 'سناك'),
  ];
  final pts = <LogPoint>[];
  for (final e in data.meta.entries) {
    final k = e.key;
    if (k.startsWith('meal.')) {
      final parts = k.split('.');
      if (parts.length < 3) continue;
      final day = _tryDay(parts[1]);
      final item = parts.sublist(2).join('.');
      if (day == null || !cols.any((c) => c.$1 == item)) continue;
      final m = mealLogOf(data.meta, day, item);
      if (m.isEmpty) continue;
      pts.add(LogPoint(date: day, col: item, text: m.summary));
    } else if (k.startsWith('snack.') && k != 'snack.enabled') {
      final day = _tryDay(k.substring(6));
      if (day == null) continue;
      for (final (m, t) in snacksOf(data.meta, day)) {
        pts.add(LogPoint(date: day, col: 'snack', at: m, text: t));
      }
    }
  }
  pts.sort((a, b) => b.date.compareTo(a.date));
  return LogSeries(
    id: 'food',
    title: 'الأكل',
    icon: 'meal',
    kind: LogKind.done,
    group: 'habits',
    cols: [for (final c in cols) LogCol(c.$1, c.$2)],
    points: pts,
  );
}

/// التواصل: كل اتصال أو رسالة أو زيارة أكّدتها.
LogSeries contactsSeries(AppData data) {
  final pts = <LogPoint>[
    for (final l in data.logs.values)
      if (l.category == 'contacts' && l.status == ItemStatus.done)
        LogPoint(
          date: l.date,
          itemKey: l.itemKey,
          col: '',
          at: l.doneAt,
          text: l.title ?? '✓',
        ),
  ]..sort((a, b) => b.date.compareTo(a.date));
  return LogSeries(
    id: 'contacts',
    title: 'التواصل',
    icon: 'call',
    kind: LogKind.done,
    group: 'habits',
    cols: const [LogCol('', 'مع مين')],
    points: pts,
  );
}

/// الأدوية اللي سجّلتها من «صار شي» بالاسم (عند الحاجة).
List<LogSeries> suddenMedSeries(AppData data) {
  final by = <String, List<LogPoint>>{};
  for (final o in data.oneOffs) {
    if (o.note != 'sudden:med' || !o.title.startsWith('دواء · ')) continue;
    final n = o.title.substring('دواء · '.length).trim();
    if (n.isEmpty) continue;
    (by[n] ??= []).add(LogPoint(date: o.date, col: '', at: o.start));
  }
  return [
    for (final e in by.entries)
      LogSeries(
        id: 'pmed:${e.key}',
        title: e.key,
        icon: 'pill',
        kind: LogKind.done,
        group: 'meds',
        cols: const [LogCol('', 'الوقت')],
        points: e.value,
      ),
  ];
}

/// سلسلة عنصر معيّن (حتى لو فاضية للحين).
LogSeries seriesFor(
  AppData data,
  String id, {
  required String title,
  String icon = 'check',
  HealthLookup? health,
}) {
  final found = allSeries(data, health: health).where((s) => s.id == id);
  if (found.isNotEmpty) return found.first;
  final hk = id.startsWith('health:')
      ? health?.call(id.substring('health:'.length))
      : null;
  return LogSeries(
    id: id,
    title: hk?.title ?? title,
    icon: hk?.kind.icon ?? icon,
    kind: hk?.kind.hasReading == true
        ? (hk!.kind == HealthCheckKind.pressure ? LogKind.pair : LogKind.number)
        : LogKind.done,
    unit: hk?.kind.unit,
    group: _groupOf(id, hk == null ? null : 'health'),
    cols: [
      if (hk != null)
        for (var k = 0; k < hk.times.length; k++)
          LogCol('${k + 1}', fmtTime(hk.times[k]))
      else
        const LogCol('', 'الوقت'),
    ],
    points: const [],
  );
}

/// هل للعنصر سجل يستاهل «افتح السجل»؟
bool hasLogPage(PlanItem i, AppData data) {
  final id = seriesIdOf(i);
  if (id == 'sleep' || id == 'work' || id == 'water') return true;
  if (i.category == 'health' || id.startsWith('med:')) return true;
  if (_noLog.contains(i.category) || _skipKey(i.key)) return false;
  return data.logs.values.any(
    (l) =>
        l.status == ItemStatus.done &&
        seriesIdOfKey(l.itemKey, category: l.category) == id,
  );
}

/// أطول سلسلة أيام متتالية فيها تسجيل.
int longestStreak(List<LogPoint> pts) {
  final days = {
    for (final p in pts)
      if (!p.missed) p.date,
  }.toList()..sort();
  var best = 0, run = 0;
  Day? prev;
  for (final d in days) {
    run = prev != null && prev.next == d ? run + 1 : 1;
    if (run > best) best = run;
    prev = d;
  }
  return best;
}

/// الكمية في النقطة: صفحات النطاق (من–إلى)، أو الرقم.
num? amountOf(LogSeries s, LogPoint p) {
  if (p.v == null) return null;
  if (s.kind == LogKind.pair && s.unit == 'صفحة' && p.v2 != null) {
    return p.v2! - p.v! + 1;
  }
  return p.v;
}

/// الرقم الكبير أعلى صفحة السجل: (الرقم، وصفه).
(String, String) headlineOf(LogSeries s, List<LogPoint> pts, int days) {
  final ok = pts.where((p) => !p.missed).toList();
  final dayCount = {for (final p in ok) p.date}.length;
  String n(num v) => nums(
    v is int || v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1),
  );
  if (s.id.startsWith('quit:')) {
    final clean = {for (final p in ok) p.date}.length;
    return (nums('$clean من $days'), 'يوم بدون');
  }
  if (s.id == 'mood') {
    final st = statsOf(s, ok, days);
    final a = st.avg;
    if (a == null) return ('—', 'المزاج');
    return (moodWords[(a.round() - 1).clamp(0, 4)], 'متوسط مزاجك');
  }
  // النوم والماء: المتوسط هو المفيد، مجموع الأسبوع ما يقول شي.
  if (s.id == 'sleep') {
    final a = statsOf(s, ok, days).avg;
    return (a == null ? '—' : fmtDurShort(a.round()), 'متوسط الليلة');
  }
  if (s.id == 'water') {
    final a = statsOf(s, ok, days).avg;
    return (a == null ? '—' : n(a), 'لتر، متوسط اليوم');
  }
  if (s.id == 'prayer') {
    return (nums('${ok.where((p) => p.text == '✓').length}'), 'صلاة في وقتها');
  }
  if (s.group == 'health' &&
      (s.kind == LogKind.number || s.kind == LogKind.pair)) {
    final st = statsOf(s, ok, days);
    return (fmtLogValue(s, st.avg, st.avg2), 'المتوسط · ${s.unit ?? ''}');
  }
  switch (s.kind) {
    case LogKind.minutes:
      final total = ok.fold<num>(0, (a, p) => a + (p.v ?? 0));
      return (fmtDurShort(total.round()), 'المجموع');
    case LogKind.number || LogKind.pair:
      final total = ok.fold<num>(0, (a, p) => a + (amountOf(s, p) ?? 0));
      if (total > 0 && s.unit != null) return (n(total), s.unit!);
      if (total > 0) return (n(total), 'المجموع');
      return (nums('$dayCount من $days'), 'يوم');
    default:
      return (nums('$dayCount من $days'), 'يوم سجّلت فيه');
  }
}

/// القيلولات اللي سجّلتها بـ«قيلولة» أو «بنام الحين» في النهار.
LogSeries napsSeries(Map<String, String> meta) {
  final pts = <LogPoint>[];
  for (final e in meta.entries) {
    if (!e.key.startsWith('naps.') || e.value.isEmpty) continue;
    final day = _tryDay(e.key.substring('naps.'.length));
    if (day == null) continue;
    try {
      for (final x in jsonDecode(e.value) as List) {
        final m = ((x as Map)['m'] as num).toInt();
        final s = DateTime.tryParse(x['s'] as String? ?? '');
        final at = s == null ? null : s.hour * 60 + s.minute;
        pts.add(
          LogPoint(
            date: day,
            col: 'nap',
            at: at,
            v: m,
            text: at == null
                ? fmtDurShort(m)
                : '${fmtDurShort(m)} · ${fmtRange(at, (at + m) % minutesPerDay)}',
          ),
        );
      }
    } catch (_) {}
  }
  pts.sort((a, b) => b.date.compareTo(a.date));
  return LogSeries(
    id: 'naps',
    title: 'القيلولة',
    icon: 'nap',
    kind: LogKind.minutes,
    group: 'sleep',
    cols: const [LogCol('nap', 'القيلولة')],
    points: pts,
  );
}

/// المشروبات غير الماء (قهوة، شاي، عصير…): كل كوب بوقته.
LogSeries drinksSeries(Map<String, String> meta) {
  const names = {
    'coffee': 'قهوة',
    'tea': 'شاي',
    'juice': 'عصير',
    'milk': 'حليب',
    'other': 'غيره',
  };
  final pts = <LogPoint>[];
  for (final e in meta.entries) {
    if (!e.key.startsWith('drink.') || e.value.isEmpty) continue;
    final day = _tryDay(e.key.substring('drink.'.length));
    if (day == null) continue;
    try {
      for (final x in jsonDecode(e.value) as List) {
        final t = (x as Map)['t'] as String;
        final col = names.containsKey(t) ? t : 'other';
        pts.add(
          LogPoint(
            date: day,
            col: col,
            at: (x['m'] as num).toInt(),
            v: (x['ml'] as num).toInt(),
            text: nums('${names[col]} ${(x['ml'] as num).toInt()} مل'),
          ),
        );
      }
    } catch (_) {}
  }
  pts.sort((a, b) => b.date.compareTo(a.date));
  return LogSeries(
    id: 'drinks',
    title: 'المشروبات',
    icon: 'coffee',
    kind: LogKind.done,
    group: 'habits',
    cols: [for (final e in names.entries) LogCol(e.key, e.value)],
    points: pts,
  );
}

/// اللي صار فجأة من «صار شي» (ضيوف، مشوار، اتصال…): وش ومتى وكم أخذ.
LogSeries suddenSeries(AppData data) {
  const cols = [
    ('guests', 'ضيوف'),
    ('errand', 'مشوار'),
    ('outing', 'طلعة'),
    ('visit', 'زيارة'),
    ('sport', 'رياضة'),
    ('appointment', 'موعد'),
    ('help', 'ساعدت أحد'),
    ('learn', 'درس أو محاضرة'),
    ('volunteer', 'عمل تطوعي'),
    ('work', 'شغل زيادة'),
    ('fun', 'ترفيه'),
    ('call', 'اتصال مهم'),
    ('car', 'السيارة'),
    ('tired', 'تعبان'),
    ('emergency', 'طارئ'),
    ('other', 'غيره'),
  ];
  final pts = <LogPoint>[];
  for (final o in data.oneOffs) {
    final note = o.note ?? '';
    if (!note.startsWith('sudden:')) continue;
    final t = note.substring('sudden:'.length);
    if (!cols.any((c) => c.$1 == t)) continue;
    pts.add(
      LogPoint(date: o.date, col: t, at: o.start, v: o.duration, text: o.title),
    );
  }
  pts.sort((a, b) {
    final c = b.date.compareTo(a.date);
    return c != 0 ? c : (b.at ?? 0).compareTo(a.at ?? 0);
  });
  return LogSeries(
    id: 'sudden',
    title: 'اللي صار فجأة',
    icon: 'bolt',
    kind: LogKind.done,
    group: 'day',
    cols: [for (final c in cols) LogCol(c.$1, c.$2)],
    points: pts,
  );
}
