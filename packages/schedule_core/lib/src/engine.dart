import 'contacts.dart';
import 'moves.dart';
import 'partner.dart';
import 'season.dart';
import 'day.dart';
import 'format.dart';
import 'prayer.dart';
import 'plan.dart';
import 'profile.dart';
import 'records.dart';
import 'recurrence.dart';
import 'rules.dart';

/// كل ما يحتاجه المحرك. لا شيء من Flutter ولا القاعدة.
class EngineInput {
  EngineInput({
    required this.profile,
    this.settings = const AppSettings(),
    required this.rules,
    this.oneOffs = const [],
    this.overrides = const {},
    this.carries = const [],
    this.logs = const {},
    this.people = const [],
    this.contacts = const ContactsConfig(),
    this.modes = const [],
    this.holidays = const [],
    this.partner = const PartnerShare(),
    this.imported = const [],
    this.contactSwaps = const {},
    required this.prayers,
    required this.today,
    required this.nowMinute,
  });

  final UserProfile profile;
  final AppSettings settings;
  final List<Rule> rules;
  final List<OneOff> oneOffs;

  /// بمفتاح [recordKey].
  final Map<String, DayOverride> overrides;
  final List<CarryOver> carries;

  /// بمفتاح [recordKey].
  final Map<String, ItemLog> logs;

  /// قائمة التواصل وإعداداتها.
  final List<Person> people;
  final ContactsConfig contacts;

  /// الأوضاع: إجازة، سفر، إيقاف مؤقت.
  final List<LifeMode> modes;

  /// المناسبات الوطنية والعطل لدولة المستخدم.
  final List<Holiday> holidays;

  /// مشاركة مشاوير الأولاد مع الزوج أو الزوجة.
  final PartnerShare partner;

  /// مواعيد التقويم المستوردة (قراءة فقط).
  final List<ImportedEvent> imported;

  /// تبديل طريقة التواصل من البطاقة، بمفتاح [recordKey].
  final Map<String, ContactWay> contactSwaps;

  /// مواقيت اليوم. لمن اختار «بدون» دين تُستخدم مراسٍ محايدة.
  final DayPrayers Function(Day) prayers;
  final Day today;
  final int nowMinute;

  EngineInput copyWith({
    List<Rule>? rules,
    Map<String, DayOverride>? overrides,
    Map<String, ItemLog>? logs,
    List<CarryOver>? carries,
    List<OneOff>? oneOffs,
    UserProfile? profile,
    AppSettings? settings,
    Day? today,
    int? nowMinute,
  }) => EngineInput(
    profile: profile ?? this.profile,
    settings: settings ?? this.settings,
    rules: rules ?? this.rules,
    oneOffs: oneOffs ?? this.oneOffs,
    overrides: overrides ?? this.overrides,
    carries: carries ?? this.carries,
    logs: logs ?? this.logs,
    people: people,
    contacts: contacts,
    modes: modes,
    holidays: holidays,
    partner: partner,
    imported: imported,
    contactSwaps: contactSwaps,
    prayers: prayers,
    today: today ?? this.today,
    nowMinute: nowMinute ?? this.nowMinute,
  );
}

const _step = 5;

/// مفاتيح «وصلت» و«طلعت» للدوام المرن (تعديلات اليوم).
const workArriveKey = 'work#arrive';

/// «أخّر نوم الليلة»: تجاوز ليوم السهرة (start = وقت الاختيار).
const lateNightKey = 'late#ok';

/// تعديل الصيام المتقطع ليوم: off = بدون صيام، start = بداية الأكل.
const fastingKey = 'fasting';
const workLeaveKey = 'work#leave';

/// صفحات المصحف.
const mushafPages = 604;

/// ألقاب الصلوات ومددها في الجدول.
const prayerTitles = {
  'fajr': 'صلاة الفجر',
  'dhuhr': 'صلاة الظهر',
  'jumuah': 'صلاة الجمعة',
  'asr': 'صلاة العصر',
  'maghrib': 'صلاة المغرب',
  'isha': 'صلاة العشاء',
};

/// المحرك: دالة نقية. نفس المدخلات تعطي نفس اليوم دائمًا.
class ScheduleEngine {
  ScheduleEngine(this.input);

  final EngineInput input;
  final _dayCache = <Day, DayPlan>{};
  final _baseCache = <Day, DayPlan>{};
  final _weekCache = <Day, Map<String, Set<Day>>>{};
  final _contactCache = <Day, Map<Day, List<Person>>>{};
  final _ctxCache = <Day, DayContext>{};

  UserProfile get _p => input.profile;

  DayPlan day(Day d) =>
      _dayCache.putIfAbsent(d, () => _generate(d, withWeekly: true));

  List<DayPlan> week(Day anyDay) {
    final ws = anyDay.weekStart;
    return [for (var i = 0; i < 7; i++) day(ws.add(i))];
  }

  // ---------------------------------------------------------------------------
  // القواعد السارية
  // ---------------------------------------------------------------------------

  /// النسخة السارية من كل قاعدة في يوم [d]، غير الموقوفة.
  late final List<Rule> _rulesByStart = [...input.rules]
    ..sort((a, b) => a.validFrom.compareTo(b.validFrom));

  List<Rule> rulesOn(Day d, {bool includePaused = false}) {
    final byKey = <String, Rule>{};
    // قاعدتين بنفس المفتاح: الأحدث بدايةً تغلب (ما يعتمد على ترتيب التخزين).
    for (final r in _rulesByStart) {
      if (!r.activeOn(d)) continue;
      if (!includePaused && r.pausedOn(d)) continue;
      byKey[r.key] = r;
    }
    final list = byKey.values.toList()..sort((a, b) => a.key.compareTo(b.key));
    return list;
  }

  T? _ruleOfKind<T extends RuleConfig>(List<Rule> rules) {
    for (final r in rules) {
      if (r.config is T) return r.config as T;
    }
    return null;
  }

  /// سياق اليوم: الهجري، رمضان، العيد، الصيام، الوضع، العطلة.
  DayContext contextFor(Day d) => _ctxCache.putIfAbsent(
    d,
    () => dayContext(
      d,
      profile: _p,
      season: input.settings.season,
      modes: input.modes,
      holidays: input.holidays,
    ),
  );

  SeasonSettings get _season => input.settings.season;

  DayPrayers prayersFor(Day d) {
    if (!_p.islam) return DayPrayers.neutral;
    final pr = input.prayers(d);
    final ctx = contextFor(d);
    final method = ctx.mode?.calcMethod ?? _p.calcMethod;
    // أم القرى: العشاء بعد المغرب بـ 90 دقيقة، ونجعلها 120 في رمضان.
    if (ctx.ramadan && method == CalcMethod.ummAlQura) {
      return DayPrayers(
        fajr: pr.fajr,
        sunrise: pr.sunrise,
        dhuhr: pr.dhuhr,
        asr: pr.asr,
        maghrib: pr.maghrib,
        isha: pr.maghrib + 120,
      );
    }
    return pr;
  }

  /// وقت الصحيان ليوم: ثابت، أو «مع الفجر» ± دقائق.
  int wakeOn(Day d) {
    final off = _p.wakeFajr;
    if (off == null) return _p.wake;
    return (prayersFor(d).fajr + off).clamp(0, minutesPerDay - 60);
  }

  /// وقت نوم مقترح يضمن 7 ساعات (+ ربع ساعة تهدئة) قبل صحيان [d].
  int suggestedBedtime(Day d) => (wakeOn(d) - 7 * 60 - 15) % minutesPerDay;

  int get bedtime {
    final s = _p.sleep;
    return s >= _p.wake ? s : s + minutesPerDay;
  }

  /// وقت النوم ليوم بعينه: لرمضان وقت نوم خاص، والسهرة تأخّره.
  int bedtimeOn(Day d) => lateNightOn(d)?.bed ?? _baseBedOn(d);

  int _baseBedOn(Day d) {
    if (!contextFor(d).ramadan) return bedtime;
    final s = _season.ramadanSleep;
    return s >= _p.wake ? s : s + minutesPerDay;
  }

  /// طلعة ثابتة (أو ثبّتها اليوم) وقتها يعدّي موعد النوم: سهرة.
  /// ترجع (البداية، النهاية) والنهاية ممكن بعد نص الليل.
  (int, int)? lateOuting(OutingConfig o, Day d) {
    if (outingDay(o, d) != d) return null;
    final start = o.windowStart;
    final end = o.windowEnd <= start
        ? o.windowEnd + minutesPerDay
        : o.windowEnd;
    if (end <= _baseBedOn(d)) return null;
    if (o.suggested && _override(d, o.itemKey)?.start == null) return null;
    final s = _override(d, o.itemKey)?.start ?? start;
    // يوم فيه دوام وقت الطلعة (مسائي أو ليلي): مو سهرة، تبقى اقتراح عادي.
    final work = _ruleOfKind<WorkConfig>(rulesOn(d));
    if (work != null && _override(d, 'work')?.off != true) {
      for (final p in workPeriodsOn(d, work)) {
        final pe = p.crossesMidnight ? p.end + minutesPerDay : p.end;
        if (p.start < end && s < pe) return null;
      }
    }
    return (s, end);
  }

  /// السهرة المطبّقة: المناسبة أو الموعد لمرة وحدة يأخّر النوم المعروض بس
  /// لو اخترت «أخّر نوم الليلة» ([lateNightKey] في ذاك اليوم). اللي صار
  /// فعلًا («صار شي») وخرجة الأصحاب الثابتة يأخّرونه لحالهم.
  /// غير كذا يبقى نومك كما هو ويطلع تنبيه تعارض ([lateConflictOn]).
  /// (umar 2026-12-28)
  ({int bed, int end, String title})? lateNightOn(Day d) {
    final opted = _override(d, lateNightKey);
    if (opted != null && !opted.off) return _lateNight(d);
    return _lateNight(d, suddenOnly: true);
  }

  /// شي مخطط يعدّي وقت نومك وما اخترت تأخير النوم: للتنبيه بس.
  ({int bed, int end, String title})? lateConflictOn(Day d) {
    final applied = lateNightOn(d);
    final all = _lateNight(d);
    if (all == null) return null;
    if (applied != null && applied.end >= all.end) return null;
    return all;
  }

  /// السهرة: مناسبة أو طلعة أو مشوار يعدّي موعد النوم، فالنوم بعده.
  /// لو تخلص قريب من الفجر: تصلي الفجر وتنام.
  ({int bed, int end, String title})? _lateNight(
    Day d, {
    bool suddenOnly = false,
  }) {
    final base = _baseBedOn(d);
    int? end;
    String? title;
    void consider(int s, int e, String t) {
      // الشي اللي يبدأ الصبح الباكر مو سهرة.
      if (s < 12 * 60 || e <= base) return;
      final cap = base + 10 * 60;
      final x = e > cap ? cap : e;
      if (end == null || x > end!) {
        end = x;
        title = t;
      }
    }

    for (final o in input.oneOffs) {
      if (o.date != d || o.kind == OneOffKind.reminder || o.start == null) {
        continue;
      }
      if (_override(d, o.itemKey)?.off == true) continue;
      if (suddenOnly && !(o.note ?? '').startsWith('sudden')) continue;
      final at = _oneOffStart(d, o)!;
      consider(at, at + o.duration, o.title);
    }
    for (final o in input.contacts.outings) {
      final late = lateOuting(o, d);
      if (late == null || _override(d, o.itemKey)?.off == true) continue;
      consider(late.$1, late.$2, o.kind.label);
    }
    if (end == null) return null;
    var bed = end! + 15;
    if (_p.islam) {
      final fajr = prayersFor(d.next).fajr + minutesPerDay;
      if (end! >= fajr - 90 && end! < fajr + 20) bed = fajr + 25;
    }
    return (bed: ((bed + 4) ~/ 5) * 5, end: end!, title: title!);
  }

  /// فترات الدوام ليوم [d] بعد المواسم والأوضاع. فارغة = لا دوام.
  List<WorkPeriod> workPeriodsOn(Day d, WorkConfig work) {
    final ctx = contextFor(d);
    if (ctx.workOff) return const [];
    final periods = work.days[d.weekday] ?? const [];
    if (periods.isEmpty) return periods;
    if (work.flexible) return [flexPeriodOn(d, work)];
    if (ctx.ramadan && _season.ramadanWork) {
      // الوردية الليلية تبقى كما هي، والباقي يأخذ دوام رمضان.
      final night = periods.where((p) => p.crossesMidnight).toList();
      if (night.isNotEmpty) return night;
      return _actual(d, [
        WorkPeriod(_season.ramadanWorkStart, _season.ramadanWorkEnd),
      ], follow: work.leaveFollowsArrive);
    }
    return _actual(d, periods, follow: work.leaveFollowsArrive);
  }

  /// الدوام الثابت مع «وصلت» و«طلعت» الفعلية: الوصول يحرّك البداية،
  /// والطلعة تحرّك النهاية. الاستراحة تبقى إذا ظلّت داخل الفترة.
  /// [follow]: الخروج يتبع الوصول (نفس عدد الساعات من وقت ما وصلت).
  List<WorkPeriod> _actual(
    Day d,
    List<WorkPeriod> periods, {
    bool follow = false,
  }) {
    final a = _override(d, workArriveKey)?.start;
    final l = _override(d, workLeaveKey)?.start;
    if ((a == null && l == null) || periods.isEmpty) return periods;
    final first = periods.first;
    final last = periods.last;
    WorkPeriod fit(WorkPeriod p, int start, int end) {
      final keep = p.hasBreak && p.breakStart! >= start && p.breakEnd! <= end;
      return WorkPeriod(
        start,
        end,
        breakStart: keep ? p.breakStart : null,
        breakEnd: keep ? p.breakEnd : null,
      );
    }

    final out = [...periods];
    if (a != null && !first.crossesMidnight) {
      if (follow && periods.length == 1) {
        final len = first.end - first.start;
        final start = a.clamp(0, minutesPerDay - len - 1);
        // الاستراحة تبقى على وقتها لو ظلّت داخل الدوام.
        out[0] = fit(first, start, start + len);
      } else {
        final end = first.end;
        out[0] = fit(first, a.clamp(0, end - 15), end);
      }
    }
    if (l != null && !last.crossesMidnight) {
      final p = out.last;
      out[out.length - 1] = fit(
        p,
        p.start,
        l.clamp(p.start + 15, minutesPerDay - 1),
      );
    }
    return out;
  }

  /// الصيام المتقطع ليوم [d] (null = ما فيه). رمضان يغطّي عليه.
  FastingConfig? fastingOn(Day d) {
    final f = _ruleOfKind<FastingConfig>(rulesOn(d));
    if (f == null || !f.weekdays.contains(d.weekday)) return null;
    if (contextFor(d).fasting) return null;
    // تعديل اليوم بس: بدون صيام، أو وقت الأكل مقدّم/مأخّر.
    final ov = _override(d, fastingKey);
    if (ov?.off == true) return null;
    final s = ov?.start;
    if (s == null || s == f.firstMeal) return f;
    final shift = s - f.firstMeal;
    return f.copyWith(
      firstMeal: s,
      customLast: f.customLast == null ? null : f.customLast! + shift,
    );
  }

  /// وقت الوصول المعتاد للدوام المرن: متوسط آخر أسبوعين، وإلا نص نطاق الوصول.
  int usualArrival(Day d, WorkConfig w) {
    final xs = <int>[];
    for (var k = 1; k <= 14; k++) {
      final a = _override(d.add(-k), workArriveKey)?.start;
      if (a != null) xs.add(a);
    }
    final m = xs.isEmpty
        ? (w.arriveFrom + w.arriveTo) ~/ 2
        : xs.reduce((a, b) => a + b) ~/ xs.length;
    return (m / 5).round() * 5;
  }

  /// وصل اليوم؟ (دوام مرن).
  int? arrivedAt(Day d) => _override(d, workArriveKey)?.start;

  /// فترة الدوام المرن ليوم: من «وصلت» (أو التقدير) + الساعات + الاستراحة.
  WorkPeriod flexPeriodOn(Day d, WorkConfig w) {
    final start = arrivedAt(d) ?? usualArrival(d, w);
    var end = start + w.flexMinutes + w.breakMinutes;
    final left = _override(d, workLeaveKey)?.start;
    if (left != null && left > start) end = left;
    end = end.clamp(start + 15, minutesPerDay - 1);
    int? bs;
    int? be;
    if (w.breakMinutes > 0) {
      bs = ((start + w.flexMinutes ~/ 2) / 5).round() * 5;
      be = bs + w.breakMinutes;
      if (be >= end) {
        bs = null;
        be = null;
      }
    }
    return WorkPeriod(start, end, breakStart: bs, breakEnd: be);
  }

  /// الصحيان بعد سهرة: نفس مدة نومك المعتادة من وقت النوم الجديد،
  /// وقبل الدوام (والطريق) أو أي موعد ثابت بنص ساعة على الأقل.
  int _lateWake(Day d, int lateBed, int normalWake) {
    final usual = (normalWake + minutesPerDay - _baseBedOn(d.prev)).clamp(
      6 * 60,
      9 * 60,
    );
    var w = lateBed + usual;
    if (w <= normalWake) return normalWake;
    var cap = 13 * 60;
    final work = _ruleOfKind<WorkConfig>(rulesOn(d));
    if (work != null && _override(d, 'work')?.off != true) {
      final ps = workPeriodsOn(d, work);
      if (ps.isNotEmpty) {
        final c = ps.first.start - (work.hasCommute ? work.commuteTo : 0) - 45;
        if (c < cap) cap = c;
      }
    }
    for (final o in input.oneOffs) {
      if (o.date != d || o.start == null || o.kind == OneOffKind.reminder) {
        continue;
      }
      final at = _oneOffStart(d, o)!;
      if (at >= normalWake && at - 45 < cap) cap = at - 45;
    }
    if (w > cap) w = cap;
    return w < normalWake ? normalWake : (w ~/ 5) * 5;
  }

  /// نهاية وردية الأمس إن عبرت منتصف الليل.
  int? _nightTail(Day d) {
    final y = d.prev;
    if (_override(y, 'work')?.off == true) return null;
    final work = _ruleOfKind<WorkConfig>(rulesOn(y));
    if (work == null) return null;
    final periods = workPeriodsOn(y, work);
    for (final p in periods) {
      if (p.crossesMidnight && p.end > 0) return p.end;
    }
    return null;
  }

  String _flexWorkSubtitle(Day d, WorkConfig w, WorkPeriod p) {
    final hours = fmtDuration(w.flexMinutes);
    if (arrivedAt(d) == null) return 'تقديري · $hours';
    if (_override(d, workLeaveKey) != null) {
      return 'وصلت ${fmtTime(p.start)} · طلعت ${fmtTime(p.end)}';
    }
    return 'وصلت ${fmtTime(p.start)} · تطلع ${fmtTime(p.end)}';
  }

  String? _fixedWorkSubtitle(Day d, bool hasBreak) {
    final a = arrivedAt(d);
    final l = _override(d, workLeaveKey)?.start;
    final parts = [
      if (a != null) 'وصلت ${fmtTime(a)}',
      if (l != null) 'طلعت ${fmtTime(l)}',
    ];
    if (parts.isNotEmpty) return parts.join(' · ');
    return hasBreak ? 'الاستراحة داخلها وقت متاح' : null;
  }

  DayOverride? _override(Day d, String key) =>
      input.overrides[recordKey(d, key)];
  ItemLog? _log(Day d, String key) => input.logs[recordKey(d, key)];

  // ---------------------------------------------------------------------------
  // التوليد
  // ---------------------------------------------------------------------------

  DayPlan _generate(Day d, {required bool withWeekly}) {
    if (!withWeekly) {
      final cached = _baseCache[d];
      if (cached != null) return cached;
    }
    final rules = rulesOn(d);
    final ctx = contextFor(d);
    final pr = prayersFor(d);
    // في الصيام ينتهي النوم قبل الفجر بساعة على الأقل (للسحور).
    final lastTen =
        ctx.ramadan && _season.lastTen && (ctx.hijri?.day ?? 0) >= 21;
    final suhoorLead = _season.suhoorBefore.clamp(30, 60) + (lastTen ? 45 : 15);
    final baseWake = wakeOn(d);
    final nightWake = ctx.fasting && pr.fajr - suhoorLead < baseWake
        ? (pr.fajr - suhoorLead).clamp(0, minutesPerDay)
        : baseWake;
    // بعد وردية ليلية يبدأ اليوم من صحيان نوم النهار، فالنوافذ تبدأ منه.
    final tail = _nightTail(d);
    // سهرة أمس: النوم تأخّر، فالصحيان يتأخّر بنفس مدة نومك (قبل دوامك).
    final late = tail == null ? lateNightOn(d.prev) : null;
    final lateTail = late == null ? null : late.end - minutesPerDay;
    final wake = tail != null
        ? tail + 30 + _p.shiftSleep.clamp(3 * 60, 10 * 60)
        : late == null
        ? nightWake
        : _lateWake(d, late.bed - minutesPerDay, nightWake);
    final bed = bedtimeOn(d);
    final busy = <Busy>[];
    final fixed = <PlanItem>[];
    final items = <PlanItem>[];
    final lines = <ReminderLine>[];
    final unplaced = <Unplaced>[];

    // 1) النوم المحجوز.
    int dayWake = wake;
    if (tail != null) {
      // بعد الوردية الليلية: نوم النهار بالمدة اللي تختارها.
      final sleepStart = tail + 30;
      final sleepLen = _p.shiftSleep.clamp(3 * 60, 10 * 60);
      busy.add(
        Busy(
          Span(sleepStart, sleepStart + sleepLen),
          BusyKind.sleep,
          'نوم النهار',
        ),
      );
      dayWake = sleepStart + sleepLen;
      fixed.add(
        PlanItem(
          key: 'work#tail',
          ruleKey: 'work',
          kind: ItemKind.work,
          title: 'الدوام',
          subtitle: 'ذيل وردية أمس',
          icon: 'work',
          start: 0,
          end: tail,
          fixed: true,
          counted: false,
          track: TrackMode.auto,
          category: 'work',
        ),
      );
      busy.add(Busy(Span(0, tail), BusyKind.work, 'الدوام', key: 'work#tail'));
    } else if (_p.sleepPattern == SleepPattern.split &&
        _p.splitAt > 30 &&
        _p.splitAt + _p.splitAwake + 30 < wake) {
      // على فترتين: نوم، ثم صاحي شوي، ثم نوم لين الصحيان.
      busy.add(Busy(Span(0, _p.splitAt), BusyKind.sleep, 'الفترة الأولى'));
      busy.add(
        Busy(
          Span(_p.splitAt + _p.splitAwake, wake),
          BusyKind.sleep,
          'الفترة الثانية',
        ),
      );
    } else {
      busy.add(Busy(Span(0, wake), BusyKind.sleep, 'وقت النوم'));
    }

    // 2) الدوام.
    final workOff = _override(d, 'work')?.off == true;
    final work = _ruleOfKind<WorkConfig>(rules);
    var nightShiftTonight = false;
    if (work != null && !workOff) {
      final periods = workPeriodsOn(d, work);
      for (var i = 0; i < periods.length; i++) {
        final p = periods[i];
        final end = p.crossesMidnight ? minutesPerDay : p.end;
        if (p.crossesMidnight) nightShiftTonight = true;
        final brk = p.hasBreak ? Span(p.breakStart!, p.breakEnd!) : null;
        fixed.add(
          PlanItem(
            key: 'work#$i',
            ruleKey: 'work',
            kind: ItemKind.work,
            title: work.title,
            subtitle: work.flexible
                ? _flexWorkSubtitle(d, work, p)
                : _fixedWorkSubtitle(d, brk != null),
            icon: 'work',
            estimated: work.flexible && arrivedAt(d) == null,
            start: p.start,
            end: end,
            fixed: true,
            counted: false,
            track: TrackMode.auto,
            category: 'work',
            workBreak: brk,
          ),
        );
        if (brk != null) {
          busy.add(
            Busy(
              Span(p.start, brk.start),
              BusyKind.work,
              work.title,
              key: 'work#$i',
            ),
          );
          busy.add(
            Busy(Span(brk.end, end), BusyKind.work, work.title, key: 'work#$i'),
          );
        } else {
          busy.add(
            Busy(Span(p.start, end), BusyKind.work, work.title, key: 'work#$i'),
          );
        }
      }
    }
    // الطريق: قبل أول فترة وبعد آخر فترة. يحجز الوقت ويطلع سطر خفيف.
    int? commuteStart;
    if (work != null && !workOff && work.hasCommute) {
      final periods = workPeriodsOn(d, work);
      if (periods.isNotEmpty) {
        final first = periods.first.start;
        final last = periods.last;
        if (work.commuteTo > 0 && first - work.commuteTo >= 0) {
          commuteStart = first - work.commuteTo;
          busy.add(Busy(Span(commuteStart, first), BusyKind.fixed, 'الطريق'));
          lines.add(
            ReminderLine(
              key: commuteLineKey(true, work.commute),
              kind: LineKind.commute,
              minute: commuteStart,
              title: 'الطريق للدوام',
              subtitle: '${work.commuteTo}',
              done:
                  arrivedAt(d) != null ||
                  _log(d, commuteLineKey(true, work.commute))?.status ==
                      ItemStatus.done,
            ),
          );
        }
        final back = last.end + work.commuteBack;
        if (work.commuteBack > 0 &&
            !last.crossesMidnight &&
            back <= minutesPerDay) {
          busy.add(Busy(Span(last.end, back), BusyKind.fixed, 'الطريق'));
          lines.add(
            ReminderLine(
              key: commuteLineKey(false, work.commute),
              kind: LineKind.commute,
              minute: last.end,
              title: 'الطريق للبيت',
              subtitle: '${work.commuteBack}',
              done:
                  _log(d, commuteLineKey(false, work.commute))?.status ==
                  ItemStatus.done,
            ),
          );
        }
      }
    }
    if (!nightShiftTonight && bed + 15 < minutesPerDay) {
      busy.add(
        Busy(Span(bed + 15, minutesPerDay), BusyKind.sleep, 'وقت النوم'),
      );
    }

    bool inWork(int s, int e) =>
        busy.any((b) => b.kind == BusyKind.work && b.span.overlapsRange(s, e));

    // 3) الصلوات.
    final prayersRule = _p.islam ? _ruleOfKind<PrayersConfig>(rules) : null;
    if (prayersRule != null) {
      final friday = d.weekday == DateTime.friday;
      // الكتلة = الأذان + انتظار الإقامة + مدة الصلاة، فما ننتقل للمهمة
      // التالية مع الأذان.
      final pm = prayersRule.prayerMinutes;
      int iq(String n) => prayersRule.iqamaFor(n, _p.country);
      final list = <(String, int, int)>[
        ('fajr', pr.fajr, pr.fajr + iq('fajr') + pm),
        friday
            ? (
                'jumuah',
                pr.dhuhr - 20,
                pr.dhuhr - 20 + prayersRule.fridayMinutes,
              )
            : ('dhuhr', pr.dhuhr, pr.dhuhr + iq('dhuhr') + pm),
        ('asr', pr.asr, pr.asr + iq('asr') + pm),
        ('maghrib', pr.maghrib, pr.maghrib + iq('maghrib') + pm),
        ('isha', pr.isha, pr.isha + iq('isha') + pm),
      ];
      final sun = prayersRule.sunnah.toSet();
      List<SubItem> subsFor(String name) {
        final ids = <(String, String, String)>[
          if (name == 'jumuah' && sun.contains('dhuhr'))
            ('jumuah', 'سنة الجمعة', 'ركعتان أو أربع بعد الصلاة'),
          if (sun.contains(name)) ...sunnahOf[name]!,
          if (name == 'isha' && sun.contains('witr')) ...sunnahOf['witr']!,
        ];
        return [
          for (final (id, t, dt) in ids)
            SubItem(
              key: 'sunnah:$id',
              title: t,
              detail: dt,
              done: _log(d, 'sunnah:$id')?.status == ItemStatus.done,
            ),
        ];
      }

      for (final (name, s, e) in list) {
        final atWork = name == 'dhuhr' && inWork(s, e);
        fixed.add(
          PlanItem(
            key: 'prayer:$name',
            ruleKey: 'prayers',
            kind: ItemKind.prayer,
            title: prayerTitles[name]!,
            subtitle: atWork
                ? 'مصلى العمل'
                : (prayersRule.place.isEmpty ? null : prayersRule.place),
            iqamaAt: name == 'jumuah' ? null : s + iq(name),
            icon: 'prayer',
            start: s,
            end: e,
            fixed: true,
            counted: true,
            track: prayersRule.track,
            category: 'prayer',
            subs: subsFor(name),
          ),
        );
      }
      if (ctx.ramadan && _season.taraweeh) {
        fixed.add(
          PlanItem(
            key: 'prayer:taraweeh',
            ruleKey: 'prayers',
            kind: ItemKind.prayer,
            title: 'صلاة التراويح',
            subtitle: _season.taraweehPlace.label,
            icon: 'prayer',
            start: pr.isha + iq('isha') + pm,
            end: pr.isha + iq('isha') + pm + 60,
            fixed: true,
            counted: true,
            track: prayersRule.track,
            category: 'prayer',
          ),
        );
      }
      final eid = ctx.eid;
      if (eid != null && eid.first) {
        fixed.add(
          PlanItem(
            key: 'prayer:eid',
            ruleKey: 'prayers',
            kind: ItemKind.prayer,
            title: 'صلاة العيد',
            subtitle: eid.kind.label,
            icon: 'prayer',
            start: pr.sunrise + 20,
            end: pr.sunrise + 60,
            fixed: true,
            counted: true,
            track: prayersRule.track,
            category: 'prayer',
          ),
        );
      }
    }

    // الإفطار مع أذان المغرب في أيام الصيام: تمر وماء، خارج النسبة.
    if (ctx.fasting) {
      fixed.add(
        PlanItem(
          key: 'iftar',
          kind: ItemKind.meal,
          title: 'الإفطار',
          subtitle: 'تمر وماء مع الأذان',
          icon: 'meal',
          start: pr.maghrib,
          end: pr.maghrib + 8,
          fixed: true,
          counted: false,
          track: TrackMode.auto,
          category: 'meals',
        ),
      );
    }

    // مواعيد التقويم المستوردة: ثابتة وخارج النسبة.
    final allDay = <String>[];
    for (final e in input.imported.where((e) => e.date == d)) {
      if (e.allDay) {
        allDay.add(e.title);
        continue;
      }
      fixed.add(
        PlanItem(
          key: e.itemKey,
          kind: ItemKind.event,
          title: e.title,
          subtitle: e.calendar == null || e.calendar!.isEmpty
              ? e.source
              : '${e.source} · ${e.calendar}',
          icon: 'event',
          start: e.start!,
          end: e.end! <= e.start! ? e.start! + 30 : e.end!,
          fixed: true,
          counted: false,
          track: TrackMode.auto,
          category: 'calendar',
          source: e.source,
        ),
      );
    }

    // 4) الأولاد والحصص. مشاوير الشريك للعلم فقط: لا تحجز وقتًا ولا تُحسب.
    final info = <PlanItem>[];
    for (final r in rules) {
      final c = r.config;
      if (c is KidConfig) {
        if (ctx.schoolOff) continue;
        final kd = c.days[d.weekday];
        if (kd == null) continue;
        for (final (what, label, at) in [
          ('drop', 'توصيل', kd.drop),
          ('pick', 'استلام', kd.pick),
        ]) {
          if (at == null) continue;
          final item = _kidItem(r, c, what, '$label ${c.child}', at);
          if (_partnerRun(d, item.key)) {
            info.add(_asPartner(item));
          } else {
            fixed.add(item);
          }
        }
      } else if (c is HealthConfig) {
        for (final h in c.checks) {
          if (!h.days.contains(d.weekday)) continue;
          final times = [...h.times]..sort();
          for (var k = 0; k < times.length; k++) {
            fixed.add(
              PlanItem(
                key: 'health:${h.id}#${k + 1}',
                ruleKey: r.key,
                kind: ItemKind.task,
                title: h.title,
                subtitle: h.kind.hasReading
                    ? g('سجّل القراءة', 'سجّلي القراءة')
                    : null,
                icon: h.kind.icon,
                start: times[k],
                end: times[k] + 5,
                fixed: true,
                counted: true,
                track: TrackMode.confirm,
                category: 'health',
              ),
            );
          }
        }
      } else if (c is ClassConfig) {
        if (ctx.classesOff) continue;
        final slots = c.slotsOn(d.weekday);
        for (var k = 0; k < slots.length; k++) {
          final sl = slots[k];
          fixed.add(
            PlanItem(
              key: k == 0 ? r.key : '${r.key}#${k + 1}',
              ruleKey: r.key,
              kind: ItemKind.klass,
              title: c.title,
              subtitle: [
                if (c.who != 'أنا') c.who,
                if (c.place != null && c.place!.isNotEmpty) c.place!,
              ].join(' · '),
              icon: c.type.icon,
              start: sl.start,
              end: sl.end,
              fixed: true,
              counted: true,
              track: TrackMode.confirm,
              category: 'fixed',
            ),
          );
        }
      }
    }

    // 5) ما أضافه المستخدم بوقت.
    final todaysOneOffs = input.oneOffs.where((o) => o.date == d).toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    for (final o in todaysOneOffs) {
      if (o.kind == OneOffKind.reminder) {
        lines.add(
          ReminderLine(
            key: o.itemKey,
            kind: LineKind.custom,
            minute: o.start ?? wake + 60,
            title: o.title,
            done: _log(d, o.itemKey)?.status == ItemStatus.done,
          ),
        );
        continue;
      }
      if (o.start == null) continue;
      fixed.add(_oneOffItem(o, _oneOffStart(d, o)!));
    }

    // تعديل «اليوم فقط» على الثابت: إلغاء (off).
    fixed.removeWhere(
      (i) => i.kind != ItemKind.work && _override(d, i.key)?.off == true,
    );
    info.removeWhere((i) => _override(d, i.key)?.off == true);

    // 6) فحص الثابت.
    final conflicts = <Conflict>[];
    for (var i = 0; i < fixed.length; i++) {
      for (var j = i + 1; j < fixed.length; j++) {
        final a = fixed[i], b = fixed[j];
        if (!_conflictPair(a, b)) continue;
        if (_overlapsOutsideBreak(a, b)) conflicts.add(Conflict(a, b));
      }
    }
    for (final f in fixed) {
      if (f.kind == ItemKind.work) continue;
      busy.add(Busy(f.span, BusyKind.fixed, f.title, key: f.key));
    }
    items.addAll(fixed);
    items.addAll(info);
    // ذيل سهرة أمس بعد نص الليل: يطلع أول اليوم بدل النوم.
    if (late != null && lateTail != null && lateTail > 0) {
      items.add(
        PlanItem(
          key: 'late#tail',
          ruleKey: 'late',
          kind: ItemKind.event,
          title: late.title,
          subtitle: 'سهرة أمس · تنام ${fmtTime(late.bed - minutesPerDay)}',
          icon: 'moon',
          start: 0,
          end: lateTail,
          fixed: true,
          counted: false,
          track: TrackMode.auto,
          category: 'events',
        ),
      );
    }

    // 7) المرن بالترتيب.
    final queue = <_Flex>[];
    final adhkar = _p.islam ? _ruleOfKind<AdhkarConfig>(rules) : null;
    if (adhkar != null && adhkar.morning) {
      queue.add(
        _Flex(
          key: 'adhkar:morning',
          ruleKey: 'adhkar',
          kind: ItemKind.adhkar,
          title: 'أذكار الصباح',
          icon: 'sun',
          duration: adhkar.minutes,
          window: Window.afterFajr,
          preferred: pr.fajr + 20,
          track: TrackMode.confirm,
          category: 'prayer',
          subtitle: '${adhkar.minutes} دقائق',
        ),
      );
    }
    // الورد ثم العادات حسب الترتيب في الوثيقة.
    final flexRules = rules.where((r) => r.config is FlexConfig).toList();
    for (final r in flexRules.where((r) => r.kind == RuleKind.quran)) {
      queue.addAll(_flexFromRule(d, r, r.config as FlexConfig, withWeekly));
    }
    if (adhkar != null && adhkar.evening) {
      queue.add(
        _Flex(
          key: 'adhkar:evening',
          ruleKey: 'adhkar',
          kind: ItemKind.adhkar,
          title: 'أذكار المساء',
          icon: 'moon',
          duration: adhkar.minutes,
          window: Window.afternoon,
          preferred: pr.maghrib + 15,
          track: TrackMode.confirm,
          category: 'prayer',
          subtitle: '${adhkar.minutes} دقائق',
        ),
      );
    }
    final meals = flexRules.where((r) => r.kind == RuleKind.meal).toList();
    final fast = ctx.fasting ? null : fastingOn(d);
    if (ctx.fasting) {
      // السحور والإفطار بدل الوجبات.
      if (meals.isNotEmpty) {
        queue.add(
          _Flex(
            key: 'meal:suhoor',
            kind: ItemKind.meal,
            title: 'السحور',
            subtitle: 'قبل الفجر بـ ${_season.suhoorBefore} د',
            icon: 'moon',
            duration: 30,
            window: Window.any,
            span: Span(
              (pr.fajr - _season.suhoorBefore - 15).clamp(0, minutesPerDay),
              pr.fajr - 5,
            ),
            preferred: pr.fajr - _season.suhoorBefore,
            track: TrackMode.auto,
            counted: false,
            category: 'meals',
          ),
        );
        queue.add(
          _Flex(
            key: 'meal:iftar',
            kind: ItemKind.meal,
            title: 'وجبة الإفطار',
            subtitle: 'بعد صلاة المغرب',
            icon: 'meal',
            duration: 30,
            window: Window.any,
            span: Span(
              pr.maghrib + 15,
              (pr.maghrib + 120).clamp(0, minutesPerDay),
            ),
            preferred: pr.maghrib + 20,
            track: TrackMode.auto,
            counted: false,
            category: 'meals',
          ),
        );
      }
      if (ctx.ramadan) queue.addAll(_ramadanFlex(d, ctx, pr, wake, bed));
    } else {
      final mealFlex = <_Flex>[
        for (final r in meals)
          ..._flexFromRule(d, r, r.config as FlexConfig, withWeekly),
      ];
      if (fast != null) {
        // الفطور يتشال في أيام الصيام، والباقي داخل نافذة الأكل.
        if (mealFlex.length > 1) {
          mealFlex.removeWhere((f) => f.key == 'meal:breakfast');
        }
        final ew = fast.eatWindow;
        // ترتيبها الطبيعي باليوم (الفطور ثم الغداء ثم العشاء).
        int natural(_Flex f) =>
            f.preferred ??
            switch (f.window) {
              Window.afterFajr => 6 * 60,
              Window.morning => 8 * 60,
              Window.any => 13 * 60,
              Window.afternoon => 16 * 60,
              Window.night => 20 * 60,
            };
        mealFlex.sort((a, b) => natural(a).compareTo(natural(b)));
        final n = mealFlex.length;
        for (var k = 0; k < n; k++) {
          final f = mealFlex[k];
          f.span = Span(ew.start, ew.end.clamp(ew.start, minutesPerDay));
          f.window = Window.any;
          // نافذة الأكل ضيقة: الوجبة تقدر تكون وقت الدوام (استراحة)،
          // ولو ما فيه مكان أبدًا ما تطلع كـ«ما لقت وقت».
          f.overWork = true;
          // بس الدوام آخر خيار: الاستراحة أو قبل/بعد الدوام أول.
          f.workLast = true;
          f.fallback = f.span;
          f.dropIfNoRoom = true;
          f.preferred = n == 1
              ? ew.start
              : ew.start + ((ew.end - f.duration - ew.start) * k ~/ (n - 1));
          f.nearest = true;
          // الاسم حسب مكانها في نافذة الأكل، مو حسب وقتها المعتاد
          // (ما يصير «العشاء» الساعة 12 الظهر).
          if (n > 1) {
            f.retitle = k == 0
                ? 'أول وجبة'
                : (k == n - 1 ? 'آخر وجبة' : 'وجبة');
            f.resubtitle = k == 0
                ? 'تفتح صيامك · ${f.title}'
                : (k == n - 1
                      ? 'قبل ما يبدأ صيامك ${fmtTime(ew.end % minutesPerDay)}'
                      : f.title);
          }
        }
      }
      if (fast == null) {
        // الغداء في استراحة الدوام لو تكفي.
        final brk = fixed
            .where((i) => i.kind == ItemKind.work && i.workBreak != null)
            .map((i) => i.workBreak!)
            .where((b) => b.end - b.start >= 20)
            .firstOrNull;
        if (brk != null) {
          for (final f in mealFlex.where((f) => f.key == 'meal:lunch')) {
            if (brk.end - brk.start >= f.duration) f.preferred = brk.start;
          }
        }
      }
      queue.addAll(mealFlex);
    }
    // العيد: معايدة الأهل في أول يوم، وزيارات العيد في باقي أيامه.
    final eid = ctx.eid;
    if (eid != null) {
      queue.add(
        _Flex(
          key: 'eid:visits',
          kind: ItemKind.contact,
          title: eid.first ? 'معايدة الأهل' : 'زيارات العيد',
          subtitle: '${eid.kind.label} · رسائل واتصالات وزيارات',
          icon: 'gift',
          duration: eid.first ? 120 : 90,
          window: Window.any,
          span: Span(pr.sunrise + 70, (22 * 60).clamp(0, bed)),
          preferred: eid.first ? pr.sunrise + 80 : 16 * 60,
          track: TrackMode.confirm,
          category: 'contacts',
        ),
      );
    }
    // زكاة الفطر من 27 رمضان حتى تُسجّل.
    if (ctx.ramadan && (ctx.hijri?.day ?? 0) >= 27 && !_zakatDoneBefore(d)) {
      queue.add(
        _Flex(
          key: 'zakat',
          kind: ItemKind.task,
          title: 'زكاة الفطر',
          subtitle: 'قبل صلاة العيد',
          icon: 'coin',
          duration: 10,
          window: Window.any,
          span: Span(10 * 60, 22 * 60),
          preferred: 20 * 60,
          track: TrackMode.confirm,
          category: 'tasks',
        ),
      );
    }
    for (final o in todaysOneOffs.where(
      (o) => o.start == null && o.kind != OneOffKind.reminder,
    )) {
      final contact = o.kind == OneOffKind.contact;
      queue.add(
        _Flex(
          key: o.itemKey,
          kind: o.kind == OneOffKind.habitSession
              ? ItemKind.habit
              : (contact ? ItemKind.contact : ItemKind.task),
          ruleKey: o.habitKey,
          title: o.title,
          subtitle: o.note,
          icon:
              o.icon ??
              (o.kind == OneOffKind.habitSession
                  ? 'star'
                  : (contact ? 'call' : 'check')),
          duration: o.duration,
          window: o.window,
          preferred: o.preferred,
          track: TrackMode.confirm,
          category: o.kind == OneOffKind.habitSession
              ? 'habits'
              : (contact ? 'contacts' : 'tasks'),
          isExtra: o.kind == OneOffKind.habitSession,
          oneOffId: o.id,
          personId: o.personId,
        ),
      );
    }
    for (final c in input.carries.where((c) => c.toDate == d)) {
      queue.add(
        _Flex(
          key: c.newKey,
          kind: ItemKind.task,
          title: c.title,
          subtitle: 'مؤجلة من ${c.fromDate.day}/${c.fromDate.month}',
          icon: 'check',
          duration: c.duration,
          window: Window.any,
          preferred: c.start,
          lockedStart: c.start,
          track: TrackMode.confirm,
          category: 'tasks',
          counted: c.counted,
          carriedFrom: c.fromDate,
        ),
      );
    }
    for (final r in flexRules.where((r) => r.kind == RuleKind.habit)) {
      queue.addAll(_flexFromRule(d, r, r.config as FlexConfig, withWeekly));
    }
    {
      final m = _ruleOfKind<MotherConfig>(rules);
      if (m != null && m.stage == MotherStage.pregnant && m.walk) {
        queue.add(
          _Flex(
            key: 'mother:walk',
            ruleKey: 'mother',
            kind: ItemKind.habit,
            title: 'مشي خفيف',
            subtitle: 'بخطوة مريحة',
            icon: 'walk',
            duration: m.walkMinutes,
            window: Window.afternoon,
            track: TrackMode.confirm,
            category: 'mother',
          ),
        );
      }
    }
    // الطلعة قبل اقتراحات التواصل: أطول وأصعب في إيجاد مكان.
    if (withWeekly) queue.addAll(_outingFlex(d, dayWake, bed));
    if (withWeekly) queue.addAll(_contactFlex(d, pr, dayWake, bed, busy));
    final savings = _ruleOfKind<SavingsConfig>(rules);
    if (savings != null && savings.isPayDay(d)) {
      queue.add(
        _Flex(
          key: 'savings',
          ruleKey: 'savings',
          kind: ItemKind.savings,
          title: 'ادّخر من راتبك',
          subtitle: 'يوم الراتب · المخطط ${savings.monthly} ${_p.currency}',
          icon: 'coin',
          duration: 5,
          window: Window.night,
          preferred: 20 * 60 + 30,
          track: TrackMode.confirm,
          category: 'money',
        ),
      );
    }

    // الإيقاف المؤقت: يبقى الثابت والوجبات فقط.
    if (ctx.paused) queue.removeWhere((f) => f.kind != ItemKind.meal);
    // في الصيام: الاقتراحات (والمشي والرياضة في رمضان) بعد الإفطار.
    if (ctx.fasting) {
      final after = Span(
        pr.maghrib + 30,
        bed.clamp(pr.maghrib + 30, minutesPerDay),
      );
      for (final f in queue) {
        final suggestion = f.isExtra && f.category == 'contacts';
        final active =
            ctx.ramadan &&
            _season.lateOutings &&
            (f.ruleKey == 'habit:walk' ||
                f.ruleKey == 'habit:sport' ||
                f.icon == 'walk' ||
                f.icon == 'sport');
        if (!suggestion && !active) continue;
        final base = f.span ?? windowSpan(f.window, pr, dayWake, bed);
        final s0 = base.start > after.start ? base.start : after.start;
        f.span = Span(s0, after.end > s0 ? after.end : s0);
        f.window = Window.any;
      }
    }

    // المقفل أولًا (تعديل اليوم، ثم الوقت المخطط المسجّل)، ثم الباقي بالترتيب.
    for (final f in queue) {
      final ov = _override(d, f.key);
      final log = _log(d, f.key);
      if (ov?.off == true) {
        f.dropped = true;
        continue;
      }
      f.lockedStart =
          ov?.start ??
          f.lockedStart ??
          log?.plannedStart ??
          (log?.isFinal == true ? log?.doneAt : null);
      f.manual = ov?.start != null;
    }
    var optionalUsed = 0;
    final placed = <_Flex, int>{};
    final windowMissed = <_Flex>{};
    for (final f in queue.where((f) => !f.dropped && f.lockedStart != null)) {
      final s = f.lockedStart!;
      placed[f] = s;
      if (f.companion) continue;
      busy.add(
        Busy(Span(s, s + f.duration), BusyKind.flex, f.title, key: f.key),
      );
      if (f.optional) optionalUsed += f.duration;
    }
    // المصاحب آخر شي، عشان يلقى النشاط اللي يمشي معه (المشي مثلًا).
    final open = queue.where((f) => !f.dropped && f.lockedStart == null);
    for (final f in [
      ...open.where((f) => !f.companion),
      ...open.where((f) => f.companion),
    ]) {
      if (f.optional &&
          optionalUsed + f.duration > input.settings.optionalCapMinutes) {
        unplaced.add(
          Unplaced(
            f.key,
            f.title,
            UnplacedReason.cap,
            ruleKey: f.ruleKey,
            duration: f.duration,
          ),
        );
        continue;
      }
      final w = f.span ?? windowSpan(f.window, pr, dayWake, bed);
      if (f.companion) {
        // المصاحب يمشي مع الدوام أو أي نشاط: يكفي إنه في وقت صحيان.
        final awake = [
          for (final b in busy)
            if (b.kind == BusyKind.sleep) b,
        ];
        final workSpans =
            busy
                .where((b) => b.kind == BusyKind.work)
                .map((b) => b.span)
                .toList()
              ..sort((a, b) => a.start.compareTo(b.start));
        final walk = placed.entries
            .where((e) => e.key.icon == 'walk' && !e.key.companion)
            .map((e) => Span(e.value, e.value + e.key.duration))
            .firstOrNull;
        final firstWork = workSpans.firstOrNull;
        final hostStart = switch (f.host) {
          'work' => firstWork?.start,
          // الطريق: قبل الدوام مباشرة (أو بعده لو ما فيه وقت قبل).
          'commute' =>
            commuteStart ??
                (firstWork == null
                    ? null
                    : (firstWork.start - f.duration >= dayWake
                          ? firstWork.start - f.duration
                          : workSpans.last.end)),
          'walk' => walk?.start,
          _ => firstWork?.start,
        };
        if (f.host != null && hostStart != null) {
          placed[f] = hostStart;
          continue;
        }
        final t0 =
            _search(awake, f.duration, w, f.preferred ?? hostStart) ??
            _search(
              awake,
              f.duration,
              windowSpan(Window.any, pr, dayWake, bed),
              hostStart,
            );
        if (t0 != null) placed[f] = t0;
        continue;
      }
      // رسالة داخل الدوام: الدوام نفسه ما يمنع، بس الصلاة والمهام تمنع.
      var t = f.workLast
          ? _search(busy, f.duration, w, f.preferred, nearest: f.nearest)
          : null;
      // خارج الدوام بس لاصقة بوجبة ثانية؟ الأكل وقت الدوام أحسن من وجبتين ورا بعض.
      if (t != null && f.workLast) {
        final s0 = t;
        final crowded = placed.entries.any(
          (e) =>
              e.key.kind == ItemKind.meal &&
              e.key != f &&
              (s0 - e.value).abs() < 60 + f.duration,
        );
        // بعيدة عن وقتها (مثل أول وجبة 10 الصبح تطلع 4 العصر): كلها بالدوام.
        final far = f.preferred != null && (s0 - f.preferred!).abs() > 90;
        if (crowded || far) t = null;
      }
      t ??= _search(
        f.overWork
            ? [
                for (final b in busy)
                  if (b.kind != BusyKind.work) b,
              ]
            : busy,
        f.duration,
        w,
        f.preferred,
        nearest: f.nearest,
      );
      if (t == null && f.overWork) {
        // ما لقى مكان داخل الدوام: يرجع لوقته المعتاد.
        final fb = f.fallback ?? windowSpan(f.window, pr, dayWake, bed);
        t = _search(busy, f.duration, fb, fb.start);
      }
      // الاقتراح يسكت إن ما لقى وقت، فالأقل أفضل من الحشو.
      if (t == null && f.key.startsWith('outing:')) {
        // الطلعة ما تختفي: تظهر تحت «تحتاج موعدًا» مع يوم بديل.
        unplaced.add(
          Unplaced(f.key, f.title, UnplacedReason.noTime, duration: f.duration),
        );
        continue;
      }
      if (t == null && f.span != null && f.isExtra) continue;
      if (t == null && f.dropIfNoRoom) continue;
      if (t == null && f.window != Window.any) {
        t = _search(
          busy,
          f.duration,
          windowSpan(Window.any, pr, dayWake, bed),
          f.preferred,
        );
        if (t != null) windowMissed.add(f);
      }
      if (t == null) {
        unplaced.add(
          Unplaced(
            f.key,
            f.title,
            UnplacedReason.noTime,
            ruleKey: f.ruleKey,
            duration: f.duration,
          ),
        );
        continue;
      }
      placed[f] = t;
      busy.add(
        Busy(Span(t, t + f.duration), BusyKind.flex, f.title, key: f.key),
      );
      if (f.optional) optionalUsed += f.duration;
    }
    for (final e in placed.entries) {
      final f = e.key;
      items.add(
        PlanItem(
          key: f.key,
          ruleKey: f.ruleKey,
          kind: f.kind,
          title: f.retitle ?? f.title,
          subtitle: f.resubtitle ?? f.subtitle,
          icon: f.icon,
          start: e.value,
          end: e.value + f.duration,
          fixed: false,
          counted: f.counted,
          optional: f.optional,
          track: f.track,
          category: f.category,
          isExtra: f.isExtra,
          manual: f.manual,
          outsideWindow: windowMissed.contains(f),
          pagesFrom: f.pagesFrom,
          pagesTo: f.pagesTo,
          book: f.book,
          carriedFrom: f.carriedFrom,
          oneOffId: f.oneOffId,
          window: f.window,
          personId: f.personId,
          asFrame: f.asFrame,
          companion: f.companion,
          // وقت الأهل والطلعات هادي تلقائيًا.
          quiet:
              f.quiet || f.category == 'outings' || f.key.startsWith('usTime:'),
          subs: [
            for (var k = 0; k < f.steps.length; k++)
              SubItem(
                key: '${f.key}#s$k',
                title: f.steps[k].title,
                detail: '${f.steps[k].minutes} د',
                minutes: f.steps[k].minutes,
                done: _log(d, '${f.key}#s$k')?.status == ItemStatus.done,
              ),
          ],
        ),
      );
    }

    // 8) الحالات.
    final withStatus = [for (final i in items) _withStatus(d, i)]
      ..sort(
        (a, b) => a.start != b.start
            ? a.start.compareTo(b.start)
            : a.key.compareTo(b.key),
      );

    // 9) الخطوط الخفيفة.
    final reminders = _ruleOfKind<RemindersConfig>(rules);
    if (reminders != null) {
      lines.addAll(
        _reminderLines(
          d,
          reminders,
          withStatus,
          busy,
          pr,
          dayWake,
          bed,
          fasting: ctx.fasting,
        ),
      );
    }
    final mother = _ruleOfKind<MotherConfig>(rules);
    if (mother != null && mother.stage == MotherStage.infant && mother.feeds) {
      final every = mother.feedEvery.clamp(60, 360);
      var n = 0;
      for (var t = dayWake + 30; t < bed.clamp(0, minutesPerDay); t += every) {
        n++;
        final key = 'feed#$n';
        lines.add(
          ReminderLine(
            key: key,
            kind: LineKind.custom,
            minute: (t ~/ 5) * 5,
            title: 'رضعة',
            done: _log(d, key)?.status == ItemStatus.done,
          ),
        );
      }
    }
    // الأدوية: سطر لكل موعد، مربوط بوجباتك أو ساعة ثابتة.
    final meds = _ruleOfKind<MedsConfig>(rules);
    if (meds != null) {
      int? mealAt(List<String> keys, {bool end = false}) {
        for (final k in keys) {
          final m = withStatus.where((i) => i.key == k).firstOrNull;
          if (m != null) return end ? m.end : m.start;
        }
        return null;
      }

      final fastToday = fastingOn(d);
      final firstMealAt = withStatus
          .where((i) => i.kind == ItemKind.meal)
          .map((i) => i.start)
          .fold<int?>(null, (a, b) => a == null || b < a ? b : a);
      // دواء «مع الأكل» ما ينحط وقت الصيام المتقطع لو الوجبة ما انحطت.
      int eatClamp(int m) {
        final f = fastToday;
        if (f == null) return m;
        final last = (f.lastMeal - 15).clamp(f.firstMeal, minutesPerDay - 1);
        return m.clamp(f.firstMeal, last);
      }

      int at(MedTime t) => switch (t.anchor) {
        MedAnchor.wake => dayWake + 5,
        // في الصيام المتقطع ما فيه فطور: دواء «مع الفطور» يصير مع أول وجبة.
        MedAnchor.breakfast =>
          mealAt(['meal:breakfast', 'meal:suhoor']) ??
              (fastToday == null
                  ? dayWake + 30
                  : firstMealAt ?? fastToday.firstMeal),
        MedAnchor.lunch =>
          mealAt(['meal:lunch', 'meal:iftar'], end: true) ?? eatClamp(14 * 60),
        MedAnchor.dinner =>
          mealAt(['meal:dinner', 'meal:iftar']) ?? eatClamp(20 * 60),
        MedAnchor.bed => (bed < minutesPerDay ? bed : minutesPerDay) - 15,
        MedAnchor.fixed => t.minute ?? 9 * 60,
      };
      for (final m in meds.meds) {
        if (!m.dueOn(d)) continue;
        final mins = [for (final t in m.times) at(t)]..sort();
        for (var k = 0; k < mins.length; k++) {
          final key = medLineKey(m.id, k + 1);
          final st = _log(d, key)?.status;
          lines.add(
            ReminderLine(
              key: key,
              kind: LineKind.med,
              minute: mins[k].clamp(0, minutesPerDay - 1),
              title: m.name,
              subtitle: m.dose.isEmpty ? m.form.label : m.dose,
              done: st == ItemStatus.done,
              skipped: st == ItemStatus.skipped,
              sound: m.tone.file,
              important: m.important,
              renag: m.renag,
              hideName: m.hideName,
            ),
          );
        }
      }
    }
    // «بكرة»: سطر بعد العشاء للمواعيد المهمة بكرة (مناسبة، اختبار، موعد
    // بوقت). مو للروتين. ✕ يسجّله منجز فينشال.
    {
      final tomorrow = d.add(1);
      final lastMin = (bed < minutesPerDay ? bed : minutesPerDay) - 30;
      final isha = prayersFor(d).isha + 25;
      final at = isha < lastMin ? isha : lastMin;
      for (final o in input.oneOffs) {
        if (o.date != tomorrow ||
            o.kind != OneOffKind.event ||
            o.parent != null) {
          continue;
        }
        final key = tomorrowLineKey(o.id);
        if (_log(d, key) != null) continue;
        lines.add(
          ReminderLine(
            key: key,
            kind: LineKind.custom,
            minute: at,
            title: 'بكرة: ${o.title}',
            subtitle: [
              if (o.start != null) fmtTime(o.start!),
              if ((o.note ?? '').trim().isNotEmpty) o.note!.trim(),
            ].join(' · '),
          ),
        );
      }
    }
    // التدوين: سؤال واحد قبل النوم بـ 20 د. اختياري وما يدخل في الإنجاز.
    if (input.settings.journal && bed < minutesPerDay && !nightShiftTonight) {
      lines.add(
        ReminderLine(
          key: 'journal',
          kind: LineKind.custom,
          minute: bed - 20,
          title: 'تدوين',
          done: _log(d, 'journal')?.status == ItemStatus.done,
        ),
      );
    }
    if (bed < minutesPerDay && !nightShiftTonight) {
      lines.add(
        ReminderLine(
          key: 'sleep',
          kind: LineKind.sleep,
          minute: bed,
          title: 'وقت النوم',
        ),
      );
    }
    // «وقت هادي»: الماء والحركة والتنفس تنتقل لبعده، أو تنشال لو ما بقى وقت.
    final quiet = items.where((i) => i.quiet).toList();
    if (quiet.isNotEmpty) {
      const light = {LineKind.water, LineKind.stand, LineKind.breathe};
      final moved = <ReminderLine>[];
      for (final l in lines) {
        final q = light.contains(l.kind)
            ? quiet
                  .where((i) => l.minute >= i.start && l.minute < i.end)
                  .firstOrNull
            : null;
        if (q == null) {
          moved.add(l);
        } else if (q.end + 5 < bed - 20) {
          moved.add(l.at(q.end + 5));
        }
      }
      lines
        ..clear()
        ..addAll(moved);
    }
    // الأشرطة الجانبية والتنبيهات المرتبطة.
    final rails = <SideRail>[];
    if (fast != null) {
      final ew = fast.eatWindow;
      final lastEnd = bed.clamp(0, minutesPerDay);
      if (ew.start > dayWake) {
        rails.add(
          SideRail(
            kind: RailKind.fast,
            start: dayWake,
            end: ew.start,
            title: 'صيام',
            detail:
                'صيام ${fast.label} · تقدر تاكل من ${fmtTime(ew.start)}. الماء عادي.',
          ),
        );
      }
      if (ew.end < lastEnd) {
        rails.add(
          SideRail(
            kind: RailKind.fast,
            start: ew.end,
            end: lastEnd,
            title: 'صيام',
            detail:
                'يبدأ صيامك ${fmtTime(ew.end)} لين ${fmtTime(fast.firstMeal)} بكرة.',
          ),
        );
      }
      if (fast.notify) {
        void add(String key, int m, String t) {
          if (m <= dayWake || m >= lastEnd) return;
          lines.add(
            ReminderLine(
              key: key,
              kind: LineKind.custom,
              minute: m,
              title: t,
              done: _log(d, key)?.status == ItemStatus.done,
            ),
          );
        }

        add('fast:open', ew.start, 'تقدر تفطر');
        add('fast:close', ew.end - 30, 'باقي نص ساعة على نافذة الأكل');
        add('fast:start', ew.end, 'بدأ صيامك');
      }
    }
    for (final i in withStatus.where((i) => i.companion)) {
      rails.add(
        SideRail(
          kind: RailKind.listen,
          start: i.start,
          end: i.end,
          title: i.title,
          detail: '${i.title} · ${fmtDuration(i.duration)}',
          itemKey: i.key,
        ),
      );
    }
    // الدوام المرن: تنبيه قبل الطلعة بربع ساعة.
    if (work != null && work.flexible && arrivedAt(d) != null) {
      final w = withStatus.where((i) => i.kind == ItemKind.work).firstOrNull;
      if (w != null && _override(d, workLeaveKey) == null) {
        lines.add(
          ReminderLine(
            key: 'work:leave',
            kind: LineKind.custom,
            minute: w.end - 15,
            title: 'تطلع ${fmtTime(w.end)}',
            done: _log(d, 'work:leave')?.status == ItemStatus.done,
          ),
        );
      }
    }
    lines.sort((a, b) => a.minute.compareTo(b.minute));

    final plan = DayPlan(
      rails: rails,
      date: d,
      items: [for (final i in withStatus) _tracking(i)],
      lines: lines,
      conflicts: conflicts,
      unplaced: unplaced,
      busy: busy,
      prayers: pr,
      wake: dayWake,
      bedtime: bed,
      workOff: workOff,
      context: ctx,
      allDay: allDay,
    );
    if (!withWeekly) _baseCache[d] = plan;
    return plan;
  }

  /// التنبيه فقط والحلقة المختارة: يقرر وش يسأل «تمّ» ووش يدخل الإنجاز.
  PlanItem _tracking(PlanItem i) {
    final st = input.settings;
    final rk = i.ruleKey;
    if (st.remindOnly.contains(i.kind.name) ||
        (rk != null && st.remindOnly.contains(rk))) {
      return i.copyWith(counted: false);
    }
    final inFocus =
        st.focus.contains(i.category) ||
        st.focus.contains(i.kind.name) ||
        (rk != null && st.focus.contains(rk));
    if (st.focus.isNotEmpty && i.counted && !inFocus) {
      return i.copyWith(counted: false);
    }
    return i;
  }

  bool _conflictPair(PlanItem a, PlanItem b) {
    // الصلاة داخل الدوام ليست تعارضًا: «مصلى العمل».
    final kinds = {a.kind, b.kind};
    if (kinds.contains(ItemKind.prayer) && kinds.contains(ItemKind.work)) {
      return false;
    }
    if (a.kind == ItemKind.work && b.kind == ItemKind.work) return false;
    // الإفطار مع الأذان قبل صلاة المغرب: ليس تعارضًا.
    if (a.key == 'iftar' || b.key == 'iftar') return false;
    return a.span.overlaps(b.span);
  }

  bool _overlapsOutsideBreak(PlanItem a, PlanItem b) {
    PlanItem? w;
    PlanItem? o;
    if (a.kind == ItemKind.work) {
      w = a;
      o = b;
    } else if (b.kind == ItemKind.work) {
      w = b;
      o = a;
    }
    if (w == null || w.workBreak == null) return true;
    final br = w.workBreak!;
    // داخل الاستراحة تمامًا = متاح.
    return !(o!.start >= br.start && o.end <= br.end);
  }

  PlanItem _kidItem(Rule r, KidConfig c, String what, String title, int at) =>
      PlanItem(
        key: '${r.key}:$what',
        ruleKey: r.key,
        kind: ItemKind.kid,
        title: title,
        subtitle: c.place,
        icon: 'kid',
        start: at,
        end: at + c.trip,
        fixed: true,
        counted: true,
        track: TrackMode.confirm,
        category: 'fixed',
      );

  /// هل المشوار على الشريك اليوم؟ تبديل اليوم يغلب الإعداد الدائم.
  bool _partnerRun(Day d, String key) {
    if (!input.partner.active) return false;
    final who = _override(d, key)?.who;
    if (who != null) return who == 'partner';
    return input.partner.partnerOn(key, d);
  }

  PlanItem _asPartner(PlanItem i) => PlanItem(
    key: i.key,
    ruleKey: i.ruleKey,
    kind: i.kind,
    title: i.title,
    subtitle: 'على ${input.partner.name} اليوم',
    icon: i.icon,
    start: i.start,
    end: i.end,
    fixed: true,
    counted: false,
    track: TrackMode.auto,
    category: i.category,
    partner: true,
  );

  bool _zakatDoneBefore(Day d) {
    for (var x = d.prev; d.difference(x) <= 4; x = x.prev) {
      if (_log(x, 'zakat')?.status == ItemStatus.done) return true;
    }
    return false;
  }

  /// وقت اللي أضفته بنفسك: لو نقلته («غيّر الوقت»، «رتّبها») ياخذ الجديد.
  int? _oneOffStart(Day d, OneOff o) =>
      o.start == null ? null : _override(d, o.itemKey)?.start ?? o.start;

  PlanItem _oneOffItem(OneOff o, int start) {
    final kind = switch (o.kind) {
      OneOffKind.period => ItemKind.period,
      OneOffKind.event => ItemKind.event,
      OneOffKind.habitSession => ItemKind.habit,
      OneOffKind.contact => ItemKind.contact,
      _ => ItemKind.task,
    };
    final counted =
        o.kind == OneOffKind.task ||
        o.kind == OneOffKind.habitSession ||
        o.kind == OneOffKind.contact;
    return PlanItem(
      key: o.itemKey,
      ruleKey: o.habitKey,
      kind: kind,
      title: o.title,
      subtitle: o.note,
      icon:
          o.icon ??
          switch (kind) {
            ItemKind.event => 'event',
            ItemKind.period => 'period',
            ItemKind.contact => 'call',
            _ => 'check',
          },
      start: start,
      end: start + o.duration,
      fixed: true,
      counted: counted,
      track: counted ? TrackMode.confirm : TrackMode.auto,
      category: switch (o.kind) {
        OneOffKind.habitSession => 'habits',
        OneOffKind.contact => 'contacts',
        _ => 'tasks',
      },
      isExtra: o.kind == OneOffKind.habitSession,
      oneOffId: o.id,
      personId: o.personId,
    );
  }

  /// الجلسات المطلوبة اليوم من قاعدة مرنة.
  List<_Flex> _flexFromRule(Day d, Rule r, FlexConfig c, bool withWeekly) {
    final rec = c.recurrence;
    final due = switch (rec) {
      Daily() => true,
      Weekdays(:final days) => days.contains(d.weekday),
      Once(:final date) => date == d,
      EveryWeeks() => rec.dueOn(d),
      TimesPerWeek() =>
        withWeekly && (weekPlan(d)[r.key]?.contains(d) ?? false),
    };
    if (!due) return const [];
    // المذاكرة تتوقف مع العطل والإجازة (إلا لو اختار يكمّل).
    if (c.category == 'study' &&
        c.extra?['holidayOff'] != false &&
        contextFor(d).schoolOff) {
      return const [];
    }
    final perDay = c.perDay.clamp(1, 3);
    final pages = c.isKhatma ? khatmaPagesOn(d, r) : c.pages;
    if (c.isKhatma && pages == 0) return const []; // تمّت الختمة.
    final pagesPerSession = pages == null ? null : (pages / perDay).ceil();
    final duration = c.isKhatma
        ? (((pagesPerSession! * 2.5) / 5).round() * 5).clamp(10, 120)
        : c.duration;
    final subtitle = c.isKhatma
        ? 'ختمة قبل ${c.khatmaBy!.day} ${arabicMonths[c.khatmaBy!.month - 1]}'
        : c.subtitle;
    return [
      for (var i = 0; i < perDay; i++)
        _Flex(
            key: perDay == 1 ? r.key : '${r.key}#${i + 1}',
            ruleKey: r.key,
            kind: switch (c.kind) {
              RuleKind.quran => ItemKind.quran,
              RuleKind.meal => ItemKind.meal,
              _ => ItemKind.habit,
            },
            // «العشاء» تلتبس بصلاة العشاء: نقول «وجبة العشاء».
            title: c.kind == RuleKind.meal && c.title == 'العشاء'
                ? 'وجبة العشاء'
                : c.title,
            subtitle: subtitle,
            icon: c.icon,
            duration: duration,
            window: c.windowFor(i),
            preferred: i == 0 ? c.preferred : null,
            track: c.track,
            optional: c.optional,
            counted: c.counted,
            category: c.category,
            pagesFrom: _pagesFrom(d, r, c, i, pagesPerSession),
            pagesTo: pagesPerSession == null
                ? null
                : _pagesFrom(d, r, c, i, pagesPerSession)! +
                      pagesPerSession -
                      1,
            book: c.book,
          )
          ..asFrame = c.asFrame && duration >= 45
          ..quiet = c.quiet
          ..steps = c.asFrame ? c.steps : const []
          ..companion = c.companion
          ..host = c.host,
    ];
  }

  /// آخر صفحة مسجّلة لقاعدة قبل يوم [d] (أو صفحة البداية - 1).
  int lastPageBefore(Day d, Rule r) {
    final c = r.config as FlexConfig;
    var last = (c.startPage ?? 1) - 1;
    for (final l in input.logs.values) {
      if (l.itemKey != r.key && !l.itemKey.startsWith('${r.key}#')) continue;
      if (!l.date.isBefore(d)) continue;
      if (l.value2 != null && l.value2! > last) last = l.value2!;
    }
    return last;
  }

  /// ختمة: صفحات يوم [d] = المتبقي ÷ أيام القراءة الباقية حتى موعد الختم.
  /// تتعدل تلقائيًا مع كل تسجيل، وتبقى ثابتة داخل اليوم نفسه.
  int khatmaPagesOn(Day d, Rule r) {
    final c = r.config as FlexConfig;
    final rem = mushafPages - lastPageBefore(d, r);
    if (rem <= 0) return 0;
    final by = c.khatmaBy!;
    var n = 0.0;
    for (var x = d; !x.isAfter(by) && n < 1000; x = x.next) {
      n += switch (c.recurrence) {
        Daily() => 1,
        Weekdays(:final days) => days.contains(x.weekday) ? 1 : 0,
        TimesPerWeek(n: final k) => k / 7,
        Once(:final date) => date == x ? 1 : 0,
        EveryWeeks(n: final k) => 1 / (7 * k),
      };
    }
    if (n < 1) n = 1;
    return (rem / n).ceil();
  }

  /// صفحة البداية: آخر صفحة مسجّلة + 1، أو صفحة البداية في القاعدة.
  int? _pagesFrom(Day d, Rule r, FlexConfig c, int session, int? perSession) {
    if (perSession == null) return null;
    var last = (c.startPage ?? 1) - 1;
    for (final l in input.logs.values) {
      if (l.itemKey != r.key && !l.itemKey.startsWith('${r.key}#')) continue;
      if (!l.date.isBefore(d) &&
          !(l.date == d && _sessionIndex(l.itemKey) < session)) {
        continue;
      }
      if (l.value2 != null && l.value2! > last) last = l.value2!;
    }
    return last + 1;
  }

  int _sessionIndex(String key) {
    final i = key.lastIndexOf('#');
    return i < 0 ? 0 : (int.tryParse(key.substring(i + 1)) ?? 1) - 1;
  }

  PlanItem _withStatus(Day d, PlanItem i) {
    final log = _log(d, i.key);
    ItemStatus status;
    if (log != null && log.status != ItemStatus.pending) {
      status = log.status;
    } else if (d.isBefore(_p.joinDay) ||
        (d == _p.joinDay && i.end <= _p.joinMinute)) {
      status = ItemStatus.preJoin;
    } else if (i.track == TrackMode.auto) {
      status = d.isBefore(input.today) ? ItemStatus.auto : ItemStatus.pending;
    } else if (d.isBefore(input.today)) {
      status = i.track == TrackMode.autocount
          ? ItemStatus.auto
          : ItemStatus.missed;
    } else {
      status = ItemStatus.pending;
    }
    return PlanItem(
      key: i.key,
      ruleKey: i.ruleKey,
      kind: i.kind,
      title: i.title,
      subtitle: i.subtitle,
      icon: i.icon,
      start: i.start,
      end: i.end,
      fixed: i.fixed,
      counted: i.counted,
      optional: i.optional,
      track: i.track,
      status: status,
      doneAt: log?.doneAt,
      category: i.category,
      isExtra: i.isExtra,
      manual: i.manual,
      outsideWindow: i.outsideWindow,
      workBreak: i.workBreak,
      pagesFrom: i.pagesFrom,
      pagesTo: i.pagesTo,
      book: i.book,
      carriedFrom: i.carriedFrom,
      oneOffId: i.oneOffId,
      window: i.window,
      log: log,
      subs: i.subs,
      personId: i.personId,
      partner: i.partner,
      source: i.source,
      asFrame: i.asFrame,
      quiet: i.quiet,
      estimated: i.estimated,
      companion: i.companion,
      iqamaAt: i.iqamaAt,
    );
  }

  // ---------------------------------------------------------------------------
  // النوافذ والبحث
  // ---------------------------------------------------------------------------

  static Span windowSpan(Window w, DayPrayers pr, int wake, int bed) {
    final end = bed.clamp(0, minutesPerDay);
    switch (w) {
      case Window.afterFajr:
        return Span(
          pr.fajr + 20,
          (pr.sunrise + 120 > wake + 120 ? pr.sunrise + 120 : wake + 120).clamp(
            0,
            end,
          ),
        );
      case Window.morning:
        return Span(wake, pr.dhuhr.clamp(wake, end));
      case Window.afternoon:
        return Span(pr.asr, pr.isha.clamp(pr.asr, end));
      case Window.night:
        return Span(pr.isha, end < pr.isha ? pr.isha : end);
      case Window.any:
        return Span(wake, end);
    }
  }

  static bool isFree(List<Busy> busy, int s, int e, {String? ignoreKey}) {
    if (s < 0 || e > minutesPerDay) return false;
    for (final b in busy) {
      if (ignoreKey != null && b.key == ignoreKey) continue;
      if (b.span.overlapsRange(s, e)) return false;
    }
    return true;
  }

  /// البحث بخطوة 5 دقائق: من الوقت المفضل داخل النافذة، ثم من أول النافذة.
  static int? _search(
    List<Busy> busy,
    int dur,
    Span w,
    int? preferred, {
    bool nearest = false,
  }) {
    // نافذة مقلوبة (مثلًا الصباح كله داخل نوم النهار بعد الوردية).
    if (w.end <= w.start) return null;
    int align(int m) => ((m + _step - 1) ~/ _step) * _step;
    final ws = align(w.start);
    final pref = preferred == null
        ? ws
        : align(preferred.clamp(w.start, w.end));
    if (nearest) {
      // الأقرب للوقت المفضل، قبله أو بعده.
      for (var k = 0; ; k++) {
        final after = pref + k * _step;
        final before = pref - k * _step;
        if (after + dur > w.end && before < ws) break;
        if (after + dur <= w.end && isFree(busy, after, after + dur)) {
          return after;
        }
        if (k > 0 && before >= ws && isFree(busy, before, before + dur)) {
          return before;
        }
      }
      return null;
    }
    for (var t = pref; t + dur <= w.end; t += _step) {
      if (isFree(busy, t, t + dur)) return t;
    }
    for (var t = ws; t < pref && t + dur <= w.end; t += _step) {
      if (isFree(busy, t, t + dur)) return t;
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // مخطط الأسبوع: أيام «عدد بالأسبوع»
  // ---------------------------------------------------------------------------

  /// لكل قاعدة «عدد بالأسبوع»: الأيام المختارة في أسبوع [d].
  Map<String, Set<Day>> weekPlan(Day d) {
    final ws = d.weekStart;
    final cached = _weekCache[ws];
    if (cached != null) return cached;
    final result = <String, Set<Day>>{};
    _weekCache[ws] = result; // يمنع التكرار أثناء الحساب.
    final keys = <String>{};
    for (var i = 0; i < 7; i++) {
      for (final r in rulesOn(ws.add(i))) {
        if (r.config is FlexConfig &&
            (r.config as FlexConfig).recurrence is TimesPerWeek) {
          keys.add(r.key);
        }
      }
    }
    for (final key in keys.toList()..sort()) {
      Rule? ruleOn(Day day) {
        for (final r in rulesOn(day)) {
          if (r.key == key) return r;
        }
        return null;
      }

      // نأخذ عدد الجلسات من أول نسخة سارية في الأسبوع.
      Rule? first;
      for (var i = 0; i < 7 && first == null; i++) {
        first = ruleOn(ws.add(i));
      }
      final c = first!.config as FlexConfig;
      final n = (c.recurrence as TimesPerWeek).n;
      final chosen = <Day>{};
      var prev = -1;
      for (final idx in spreadOverWeek(n)) {
        var startIdx = idx > prev ? idx : prev + 1;
        if (startIdx > 6) break;
        int? pick;
        for (var k = startIdx; k <= 6; k++) {
          final day = ws.add(k);
          final r = ruleOn(day);
          if (r == null) continue;
          final rc = r.config as FlexConfig;
          // الأيام المسجّلة كمنجزة تُحترم كما هي.
          final base = _generate(day, withWeekly: false);
          final w = windowSpan(
            rc.windowFor(0),
            base.prayers,
            base.wake,
            base.bedtime,
          );
          if (_search(base.busy, rc.duration, w, null) != null ||
              _search(
                    base.busy,
                    rc.duration,
                    windowSpan(
                      Window.any,
                      base.prayers,
                      base.wake,
                      base.bedtime,
                    ),
                    null,
                  ) !=
                  null) {
            pick = k;
            break;
          }
        }
        pick ??= startIdx;
        if (ruleOn(ws.add(pick)) == null) continue;
        chosen.add(ws.add(pick));
        prev = pick;
      }
      result[key] = chosen;
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // رمضان: النوم والورد والعشر الأواخر
  // ---------------------------------------------------------------------------

  List<_Flex> _ramadanFlex(
    Day d,
    DayContext ctx,
    DayPrayers pr,
    int wake,
    int bed,
  ) {
    final s = _season;
    final out = <_Flex>[];
    final end = bed.clamp(0, minutesPerDay);
    final hd = ctx.hijri?.day ?? 1;
    // النوم: القيلولة في المقسّم، أو النوم بعد الفجر.
    final work = _ruleOfKind<WorkConfig>(rulesOn(d));
    final periods = work == null
        ? const <WorkPeriod>[]
        : workPeriodsOn(d, work);
    if (s.ramadanSleepMode == RamadanSleep.split) {
      // بدون دوام: بعد الظهر بساعة (الجمعة بعد الصلاة).
      final after = periods.isEmpty ? pr.dhuhr + 60 : periods.last.end + 20;
      out.add(
        _Flex(
          key: 'ramadan:nap',
          kind: ItemKind.habit,
          title: 'قيلولة',
          subtitle: 'رمضان · ساعة',
          icon: 'sleep',
          duration: 60,
          window: Window.any,
          span: Span(
            after.clamp(wake, end),
            (pr.maghrib - 60).clamp(wake, end),
          ),
          preferred: after,
          track: TrackMode.auto,
          counted: false,
          category: 'sleep',
        ),
      );
    } else if (s.ramadanSleepMode == RamadanSleep.fajr) {
      final start = pr.fajr + 30;
      final limit = periods.isEmpty ? 11 * 60 : periods.first.start - 45;
      // نترك نص ساعة للأذكار والورد بعد الفجر، ونخلي الموعد يتحرك داخل الفترة.
      final dur = (limit - start - 30).clamp(0, 210);
      if (dur >= 60) {
        out.add(
          _Flex(
            key: 'ramadan:morningSleep',
            kind: ItemKind.habit,
            title: 'النوم بعد الفجر',
            subtitle: 'رمضان',
            icon: 'sleep',
            duration: dur,
            window: Window.any,
            span: Span(start, limit),
            preferred: start,
            track: TrackMode.auto,
            counted: false,
            category: 'sleep',
          ),
        );
      }
    }
    // ورد القرآن: جزء لكل ختمة في اليوم، يتوزّع في الوقت الفاضي.
    if (s.khatmas > 0) {
      final juz = ((hd - 1) * s.khatmas) % 30 + 1;
      out.add(
        _Flex(
          key: 'ramadan:quran',
          kind: ItemKind.quran,
          title: 'ورد القرآن',
          subtitle: s.khatmas == 1
              ? 'جزء $juz من 30'
              : '${s.khatmas} أجزاء · من جزء $juz',
          icon: 'quran',
          duration: 30 * s.khatmas.clamp(1, 3),
          window: Window.any,
          span: Span(wake, end),
          preferred: (pr.asr + 30).clamp(wake, end),
          track: TrackMode.confirm,
          category: 'quran',
        ),
      );
    }
    // العشر الأواخر: قيام الليل قبل السحور.
    if (s.lastTen && hd >= 21) {
      final at = pr.fajr - s.suhoorBefore - 30;
      out.add(
        _Flex(
          key: 'ramadan:qiyam',
          kind: ItemKind.prayer,
          title: 'قيام الليل',
          subtitle: 'العشر الأواخر',
          icon: 'moon',
          duration: 30,
          window: Window.any,
          span: Span(
            wake.clamp(0, minutesPerDay),
            (pr.fajr - 10).clamp(0, minutesPerDay),
          ),
          preferred: at.clamp(wake, minutesPerDay),
          track: TrackMode.confirm,
          category: 'prayer',
        ),
      );
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // التواصل مع الناس
  // ---------------------------------------------------------------------------

  /// توزيع الأسبوع: من يُقترح في أي يوم. ثابت طوال الأسبوع لأنه لا يقرأ
  /// إلا السجلات التي قبل بدايته. والطريقة لكل مرة في [contactWay].
  Map<Day, List<Person>> contactWeek(Day anyDay) {
    final ws = anyDay.weekStart;
    final cached = _contactCache[ws];
    if (cached != null) return cached;
    final c = input.contacts;
    final out = <Day, List<Person>>{};
    _contactCache[ws] = out;
    if (!c.active || input.people.isEmpty || !(c.calls || c.messages)) {
      return out;
    }
    final last = <String, Day>{};
    for (final l in input.logs.values) {
      if (!l.itemKey.startsWith('contact:')) continue;
      if (l.status != ItemStatus.done || !l.date.isBefore(ws)) continue;
      final pid = l.itemKey.substring(8);
      final prev = last[pid];
      if (prev == null || l.date.isAfter(prev)) last[pid] = l.date;
    }
    // اقتراح ما انسجّل يُحسب فرصة: الشخص كل أسبوعين ما يرجع الأسبوع
    // الجاي لو تجاهلته، ينتظر دوره.
    Day? suggested(Person p) {
      final iv = p.interval ?? 0;
      if (iv < 7 || ws.isBefore(_p.joinDay.weekStart.add(7))) return null;
      for (var k = 1; k <= (iv / 7).ceil(); k++) {
        final prev = ws.add(-7 * k);
        if (prev.isBefore(_p.joinDay.weekStart)) break;
        final week = contactWeek(prev);
        for (var i = 6; i >= 0; i--) {
          if (week[prev.add(i)]?.any((x) => x.id == p.id) ?? false) {
            return prev.add(i);
          }
        }
      }
      return null;
    }

    Day lastOf(Person p) {
      final done = last[p.id];
      final seen = suggested(p);
      if (done == null) {
        // أول مرة: نوزّع اللي تكرارهم أسبوعين أو أكثر على الأسابيع بدل ما
        // يجون كلهم نفس الأسبوع (أغلبهم ينضافون نفس اليوم).
        final iv = (p.interval ?? 7).round();
        final weeks = (iv / 7).floor();
        final idx = input.people.indexOf(p);
        final shift = weeks > 1 ? (idx % weeks) * 7 : 0;
        return seen ?? p.addedAt.add(-iv + shift);
      }
      return seen != null && seen.isAfter(done) ? seen : done;
    }

    var allowed = [
      for (var i = 0; i < 7; i++)
        if (!c.excludedDays.contains(ws.add(i).weekday)) i,
    ];
    if (allowed.isEmpty) allowed = [for (var i = 0; i < 7; i++) i];
    void put(Day d, Person p) {
      final l = out.putIfAbsent(d, () => []);
      if (!l.any((x) => x.id == p.id)) l.add(p);
    }

    bool isWeekend(Day d) => _p.weekend.contains(d.weekday);

    // حد اليوم يشمل الكل (الوالدين وغيرهم)، والوالدين معًا يُحسبون بطاقة
    // وحدة لأنهم يندمجون في يومهم. الزيارة الثابتة ما تُحسب.
    final cap = c.maxPerDay.clamp(1, 10);
    final fixed = <String>{};
    String unit(Person p) => _parentPair.contains(p.id) ? 'parents' : p.id;
    bool room(Day d, Person p) {
      final l = out[d] ?? const <Person>[];
      if (l.any((x) => unit(x) == unit(p))) return true;
      final units = {
        for (final x in l)
          if (!fixed.contains('${d.key}:${x.id}')) unit(x),
      };
      return units.length < cap;
    }

    // الزيارة الثابتة: نفس اليوم كل أسبوع.
    for (final p in input.people) {
      final vd = p.visitDay;
      if (vd == null || p.times <= 0) continue;
      final d = ws.add((vd - ws.weekday + 7) % 7);
      put(d, p);
      fixed.add('${d.key}:${p.id}');
      _wayCache['${d.key}:${p.id}'] = ContactWay.visit;
    }

    // التكرار القصير (أقل من أسبوع): كل [interval] يوم من آخر تواصل.
    final short = input.people.where((p) => (p.interval ?? 99) < 7).toList();
    for (final p in short) {
      final iv = p.interval!;
      var t = lastOf(p).difference(ws) + iv;
      if (t < 0) t = 0;
      final days = <int>[];
      while (t < 7) {
        var k = t.round();
        while (k < 7 &&
            (!allowed.contains(k) ||
                (!(out[ws.add(k)]?.any((x) => x.id == p.id) ?? false) &&
                    !room(ws.add(k), p)))) {
          k++;
        }
        if (k >= 7) break;
        final d = ws.add(k);
        if (!(out[d]?.any((x) => x.id == p.id) ?? false)) {
          put(d, p);
          days.add(k);
        }
        t = k + iv;
      }
      _assignWays(p, ws, days, isWeekend, c.visitsWeekendOnly);
    }

    // الباقي: مرة في الأسبوع إذا حان موعده، بالأولوية: مناسبة خلال أسبوع
    // ثم الأطول بدون تواصل. ونوزّعهم بحد أقصى في اليوم.
    int every(Person p) => p.interval!.round();
    bool soon(Person p) => occasionSoon(p, ws, days: 6);
    bool due(Person p) =>
        soon(p) || !lastOf(p).add(every(p)).isAfter(ws.add(6));
    int byStale(Person a, Person b) {
      final o = (soon(b) ? 1 : 0) - (soon(a) ? 1 : 0);
      if (o != 0) return o;
      final x = lastOf(a).compareTo(lastOf(b));
      return x != 0 ? x : a.name.compareTo(b.name);
    }

    final all =
        input.people.where((p) => (p.interval ?? 0) >= 7 && due(p)).toList()
          ..sort(byStale);
    // الزيارات في عطلة نهاية الأسبوع فقط (إذا الخيار مفعّل).
    bool weekendVisit(Person p) =>
        _wayAt(p, ws) == ContactWay.visit && c.visitsWeekendOnly;
    final visits = all.where(weekendVisit).toList();
    final chosen = all.where((p) => !weekendVisit(p)).toList();
    final weekendDays = [
      for (final i in allowed)
        if (isWeekend(ws.add(i))) ws.add(i),
    ];
    for (var k = 0; k < visits.length; k++) {
      final day = weekendDays.isEmpty
          ? ws.add(6)
          : weekendDays[k % weekendDays.length];
      put(day, visits[k]);
      _wayCache['${day.key}:${visits[k].id}'] = ContactWay.visit;
    }
    final n = chosen.length;
    final len = allowed.length;
    for (var k = 0; k < n; k++) {
      final p = chosen[k];
      // أقرب يوم يحسب من آخر تواصل فعلي فقط، مو من اقتراح تجاهلته.
      final done = last[p.id];
      final earliest = soon(p) || done == null
          ? 0
          : done.add(every(p)).difference(ws).clamp(0, 6);
      final idx = ((k * len + len ~/ 2) ~/ n).clamp(0, len - 1);
      int? slot;
      for (var j = 0; j < len; j++) {
        final cand = allowed[(idx + j) % len];
        if (cand >= earliest && room(ws.add(cand), p)) {
          slot = cand;
          break;
        }
      }
      if (slot == null) continue;
      final d = ws.add(slot);
      put(d, p);
      _wayCache['${d.key}:${p.id}'] = _wayAt(p, ws);
    }
    return out;
  }

  final _wayCache = <String, ContactWay>{};

  /// الأم والأب (إذا الاثنين في القائمة): يندمجون في بطاقة وحدة لما يجون
  /// نفس اليوم بنفس الطريقة (اتصال أو زيارة).
  late final Set<String> _parentPair = () {
    final ps = [
      for (final p in input.people)
        if (p.relation == Relation.parent && p.times > 0) p.id,
    ];
    return ps.length == 2 ? ps.toSet() : const <String>{};
  }();

  /// آخر تواصل مسجّل مع الشخص قبل [d].
  Day? lastContact(Person p, Day d) {
    Day? last;
    for (final l in input.logs.values) {
      if (l.itemKey != p.itemKey || l.status != ItemStatus.done) continue;
      if (!l.date.isBefore(d)) continue;
      if (last == null || l.date.isAfter(last)) last = l.date;
    }
    return last;
  }

  /// الطريقة حسب الدورة: رقم المرة منذ الإضافة على نمط التوزيع.
  ContactWay _wayAt(Person p, Day d) {
    final pattern = wayPattern(p.distribution);
    if (pattern.isEmpty) return p.waysOrLegacy.first;
    final iv = p.interval ?? 7;
    final idx = (d.difference(p.addedAt) / iv).round();
    return pattern[idx % pattern.length];
  }

  void _assignWays(
    Person p,
    Day ws,
    List<int> days,
    bool Function(Day) isWeekend,
    bool weekendOnly,
  ) {
    final ways = [for (final k in days) _wayAt(p, ws.add(k))];
    if (weekendOnly) {
      // الزيارة تروح لأقرب يوم عطلة من أيام الشخص، وإلا تصير اتصالًا.
      for (var i = 0; i < ways.length; i++) {
        if (ways[i] != ContactWay.visit || isWeekend(ws.add(days[i]))) continue;
        final j = [
          for (var x = 0; x < days.length; x++)
            if (isWeekend(ws.add(days[x])) && ways[x] != ContactWay.visit) x,
        ].firstOrNull;
        if (j != null) {
          ways[i] = ways[j];
          ways[j] = ContactWay.visit;
        } else {
          ways[i] = p.waysOrLegacy.contains(ContactWay.call)
              ? ContactWay.call
              : ContactWay.message;
        }
      }
    }
    for (var i = 0; i < days.length; i++) {
      _wayCache['${ws.add(days[i]).key}:${p.id}'] = ways[i];
    }
  }

  /// طريقة التواصل مع [p] في يوم [d]، بعد تبديل المستخدم إن وُجد.
  ContactWay contactWay(Person p, Day d) {
    contactWeek(d);
    final sw = input.contactSwaps[recordKey(d, p.itemKey)];
    if (sw != null) return sw;
    return _wayCache['${d.key}:${p.id}'] ?? _wayAt(p, d);
  }

  /// يوم الطلعة في أسبوعها: أول يوم مسموح في الأسبوع، كل [everyWeeks] أسبوع
  /// بدءًا من أسبوع التسجيل.
  Day? outingDay(OutingConfig o, Day anyDay) {
    if (!o.enabled || o.days.isEmpty) return null;
    final ws = anyDay.weekStart;
    final weeks = ws.difference(_p.joinDay.weekStart) ~/ 7;
    if (weeks < 0 || weeks % o.everyWeeks.clamp(1, 8) != 0) return null;
    for (var i = 0; i < 7; i++) {
      if (o.days.contains(ws.add(i).weekday)) return ws.add(i);
    }
    return null;
  }

  List<_Flex> _outingFlex(Day d, int wake, int bed) {
    final out = <_Flex>[];
    for (final o in input.contacts.outings) {
      if (outingDay(o, d) != d) continue;
      final names = [
        for (final id in o.people)
          ...input.people.where((p) => p.id == id).map((p) => p.name),
      ];
      final end = bed.clamp(0, minutesPerDay);
      final late = lateOuting(o, d);
      // الصيام المتقطع: لو الطلعة بعد نافذة الأكل، نقولها على البطاقة.
      final fast = fastingOn(d);
      final inFast =
          fast != null &&
          (o.windowStart >= fast.lastMeal || o.windowEnd <= fast.firstMeal);
      final sub = [
        if (names.isNotEmpty) 'مع ${names.join('، ')}',
        if (inFast) 'وقت صيامك المتقطع',
      ].join(' · ');
      out.add(
        _Flex(
          key: o.itemKey,
          kind: ItemKind.event,
          title: o.kind.label,
          subtitle: sub.isEmpty ? null : sub,
          icon: o.kind.icon,
          duration: late == null ? o.duration : late.$2 - late.$1,
          window: Window.night,
          span: Span(
            o.windowStart.clamp(wake, end),
            // نهاية بعد نص الليل (مقترحة): لين موعد النوم.
            (o.windowEnd <= o.windowStart ? minutesPerDay : o.windowEnd).clamp(
              wake,
              end,
            ),
          ),
          preferred: o.windowStart,
          track: TrackMode.confirm,
          category: 'outings',
          isExtra: true,
          // السهرة: محجوزة من بدايتها لآخرها، والنوم بعدها.
          lockedStart: late?.$1,
        ),
      );
    }
    return out;
  }

  List<_Flex> _contactFlex(
    Day d,
    DayPrayers pr,
    int wake,
    int bed,
    List<Busy> busy,
  ) {
    final c = input.contacts;
    if (!c.enabled) return const [];
    final out = <_Flex>[];
    // أطول فترة دوام اليوم: الرسائل تنحط داخلها لو المستخدم سمح.
    Span? work;
    if (c.messagesAtWork) {
      // الفترات (والاستراحة بينها جزء من الدوام)، بدون ذيل وردية أمس.
      final parts = [
        for (final b in busy)
          if (b.kind == BusyKind.work && b.key != 'work#tail') b.span,
      ];
      if (parts.isNotEmpty) {
        work = Span(
          parts.map((x) => x.start).reduce((a, b) => a < b ? a : b),
          parts.map((x) => x.end).reduce((a, b) => a > b ? a : b),
        );
      }
    }
    // نص الدوام وبعده شوي: بعيد عن أوله (التركيز) وعن آخره (الزحمة).
    _Flex atWork(_Flex f) {
      if (work == null || work.length < 120) return f;
      f.fallback = f.span;
      f.span = Span(work.start + 60, work.end - 30);
      f.preferred = work.start + (work.length * 0.55).round();
      f.overWork = true;
      return f;
    }

    final win = Span(
      c.windowStart.clamp(wake, bed.clamp(0, minutesPerDay)),
      c.windowEnd.clamp(wake, bed.clamp(0, minutesPerDay)),
    );
    ContactWay wayOf(Person p) {
      var way = contactWay(p, d);
      if (way == ContactWay.call && !c.calls) way = ContactWay.message;
      if (way == ContactWay.message && !c.messages) way = ContactWay.call;
      return way;
    }

    // الوالدين نفس اليوم بنفس الطريقة (اتصال أو زيارة): بطاقة وحدة.
    final today = [...contactWeek(d)[d] ?? const <Person>[]];
    final pair = [
      for (final p in today)
        if (_parentPair.contains(p.id)) p,
    ];
    Person? partner;
    if (pair.length == 2 &&
        wayOf(pair[0]) == wayOf(pair[1]) &&
        wayOf(pair[0]) != ContactWay.message) {
      partner = pair[1];
      today.remove(partner);
    }
    for (final p in today) {
      final way = wayOf(p);
      final both = partner != null && p.id == pair[0].id;
      final name = both ? '${p.name} و${partner.name}' : p.name;
      final key = both ? 'contact:${p.id}+${partner.id}' : p.itemKey;
      final last = lastContact(p, d);
      final ago = last == null ? null : d.difference(last);
      final sub = both
          ? p.relation.label
          : ago == null
          ? '${p.relation.label} · أول مرة'
          : '${p.relation.label} · آخر تواصل ${daysAgoLabel(ago)}';
      if (way == ContactWay.visit) {
        final end = bed.clamp(0, minutesPerDay);
        final fixedVisit = p.visitDay == d.weekday;
        out.add(
          _Flex(
            key: key,
            kind: ItemKind.contact,
            title: 'زُر $name',
            subtitle: fixedVisit ? 'زيارة ثابتة · ${p.relation.label}' : sub,
            icon: 'visit',
            duration: 60,
            window: Window.afternoon,
            span: Span(
              (fixedVisit ? pr.asr + 20 : 16 * 60).clamp(wake, end),
              end,
            ),
            preferred: fixedVisit
                ? (pr.asr + 30).clamp(wake, end)
                : c.windowStart.clamp(wake, end),
            track: TrackMode.confirm,
            category: 'contacts',
            isExtra: true,
            personId: p.id,
          ),
        );
        continue;
      }
      final call = way == ContactWay.call;
      final flex = _Flex(
        key: key,
        kind: ItemKind.contact,
        title: call
            ? g('اتصل ب$name', 'اتصلي ب$name')
            : g('أرسل إلى ${p.name}', 'أرسلي إلى ${p.name}'),
        subtitle: call ? sub : contactDraft(p, c.windowStart),
        icon: call ? 'call' : 'message',
        duration: call ? 15 : 5,
        window: Window.night,
        span: win,
        preferred: win.start,
        track: TrackMode.confirm,
        category: 'contacts',
        isExtra: true,
        personId: p.id,
      );
      out.add(call ? flex : atWork(flex));
    }
    // ميزات العائلة: «وقت لنا» مساء الخميس، و«رسالة لطيفة» مرة بالأسبوع.
    for (final p in input.people.where((p) => p.relation.spouse)) {
      if (p.features.contains('usTime') && d.weekday == DateTime.thursday) {
        final end = bed.clamp(0, minutesPerDay);
        out.add(
          _Flex(
            key: 'usTime:${p.id}',
            kind: ItemKind.event,
            title: 'وقت لنا',
            subtitle: 'مع ${p.name}',
            icon: 'friends',
            duration: 90,
            window: Window.night,
            span: Span((19 * 60).clamp(wake, end), end),
            preferred: (20 * 60).clamp(wake, end),
            track: TrackMode.confirm,
            category: 'outings',
            isExtra: true,
            personId: p.id,
          ),
        );
      }
      if (p.features.contains('kindMsg') && d.weekday == DateTime.monday) {
        out.add(
          atWork(
            _Flex(
              key: 'kindMsg:${p.id}',
              kind: ItemKind.contact,
              title: 'رسالة لطيفة إلى ${p.name}',
              subtitle: kindMessages(p)[d.difference(p.addedAt).abs() ~/ 7 % 3],
              icon: 'message',
              duration: 5,
              window: Window.any,
              span: Span(wake, bed.clamp(0, minutesPerDay)),
              preferred: (13 * 60).clamp(wake, bed.clamp(0, minutesPerDay)),
              track: TrackMode.confirm,
              category: 'contacts',
              isExtra: true,
              personId: p.id,
            ),
          ),
        );
      }
    }
    // «لفتة بدون مناسبة»: مرة بالشهر، يوم مفاجئ ثابت للشخص، والفكرة تتغيّر.
    for (final p in input.people.where(
      (p) =>
          (p.relation.spouse || p.relation == Relation.parent) &&
          p.features.contains('surprise'),
    )) {
      if (d.day != surpriseDay(p, d.year, d.month)) continue;
      final ideas = surpriseIdeas(p, female: _p.gender == 'female');
      final t = ideas[(d.year * 12 + d.month) % ideas.length];
      final end = bed.clamp(0, minutesPerDay);
      final workEnds = [
        for (final b in busy)
          if (b.kind == BusyKind.work && b.key != 'work#tail') b.span.end,
      ];
      final from = workEnds.isEmpty
          ? (16 * 60).clamp(wake, end)
          : workEnds.reduce((a, b) => a > b ? a : b).clamp(wake, end);
      out.add(
        _Flex(
          key: 'surprise:${p.id}',
          kind: ItemKind.contact,
          title: t.$1,
          subtitle: p.giftBudget == null
              ? t.$2
              : '${t.$2} · حوالي ${p.giftBudget} ر.س',
          icon: 'gift',
          duration: 15,
          window: Window.any,
          span: Span(from, end),
          preferred: from,
          track: TrackMode.confirm,
          category: 'contacts',
          isExtra: true,
          personId: p.id,
        ),
      );
    }
    // «لفتة حب»: مرتين بالأسبوع (الأحد والأربعاء)، تتنقل بين الأفكار.
    for (final p in input.people.where(
      (p) => p.relation.spouse && p.features.contains('loveTouch'),
    )) {
      final sunday = d.weekday == DateTime.sunday;
      if (!sunday && d.weekday != DateTime.wednesday) continue;
      final all = loveTouches(p);
      final week = d.difference(p.addedAt).abs() ~/ 7;
      final pool = [
        for (final t in all)
          if ((t.$3 == LoveSlot.home) == sunday) t,
      ];
      final t = pool[week % pool.length];
      final end = bed.clamp(0, minutesPerDay);
      // آخر الدوام = طريق البيت؛ بدون دوام: العصر.
      final workEnds = [
        for (final b in busy)
          if (b.kind == BusyKind.work && b.key != 'work#tail') b.span.end,
      ];
      final workEnd = workEnds.isEmpty
          ? null
          : workEnds.reduce((a, b) => a > b ? a : b);
      final call = t.$3 == LoveSlot.call;
      final (Span span, int pref) = switch (t.$3) {
        LoveSlot.home =>
          workEnd != null && workEnd < end
              ? (Span(workEnd, end), workEnd)
              : (
                  Span((16 * 60).clamp(wake, end), end),
                  (17 * 60).clamp(wake, end),
                ),
        LoveSlot.call => (
          Span((12 * 60).clamp(wake, end), end),
          (13 * 60).clamp(wake, end),
        ),
        LoveSlot.night => (
          Span((20 * 60).clamp(wake, end), end),
          (end - 45).clamp(wake, end),
        ),
      };
      final f = _Flex(
        key: 'loveTouch:${p.id}',
        kind: ItemKind.contact,
        title: t.$1,
        subtitle: t.$2,
        icon: call ? 'call' : 'love',
        duration: call ? 5 : 10,
        window: Window.any,
        span: span,
        preferred: pref,
        track: TrackMode.confirm,
        category: 'contacts',
        isExtra: true,
        personId: p.id,
      );
      out.add(call ? atWork(f) : f);
    }
    if (c.occasions) {
      for (final p in input.people) {
        for (final o in p.occasions.where(
          (o) => o.kind == OccasionKind.anniversary && o.on(d.add(7)),
        )) {
          final gift = p.giftBudget != null
              ? 'فكرة هدية ${p.giftBudget} ر.س · ${giftIdea(o.kind, p.giftBudget!)}'
              : 'فكّر بهدية أو طلعة';
          out.add(
            _Flex(
              key: 'occasionSoon:${p.id}:${o.kind.name}',
              kind: ItemKind.contact,
              title: 'ذكرى زواجكم بعد أسبوع',
              subtitle: gift,
              icon: 'gift',
              duration: 10,
              window: Window.any,
              span: Span(wake, bed.clamp(0, minutesPerDay)),
              preferred: (20 * 60).clamp(wake, bed.clamp(0, minutesPerDay)),
              track: TrackMode.confirm,
              category: 'contacts',
              isExtra: true,
              personId: p.id,
            ),
          );
        }
        for (final o in p.occasions.where((o) => o.on(d))) {
          final gift = c.gifts && p.giftBudget != null
              ? 'فكرة هدية ${p.giftBudget} ر.س · ${giftIdea(o.kind, p.giftBudget!)}'
              : o.kind.label;
          out.add(
            _Flex(
              key: 'occasion:${p.id}:${o.kind.name}',
              kind: ItemKind.contact,
              title: 'هنّئ ${p.name} ب${o.kind.phrase}',
              subtitle: gift,
              icon: 'gift',
              duration: 10,
              window: Window.morning,
              span: Span(wake, bed.clamp(0, minutesPerDay)),
              preferred: wake + 60 > 10 * 60 ? wake + 60 : 10 * 60,
              track: TrackMode.confirm,
              category: 'contacts',
              isExtra: true,
              personId: p.id,
            ),
          );
        }
      }
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // التذكيرات القصيرة
  // ---------------------------------------------------------------------------

  List<ReminderLine> _reminderLines(
    Day d,
    RemindersConfig c,
    List<PlanItem> items,
    List<Busy> busy,
    DayPrayers pr,
    int wake,
    int bed, {
    bool fasting = false,
  }) {
    final out = <ReminderLine>[];
    final end = bed.clamp(0, minutesPerDay);
    if (c.water && c.cups > 0 && c.waterDays.contains(d.weekday)) {
      // في الصيام: الماء بعد الإفطار فقط.
      final from = fasting ? pr.maghrib : wake;
      // مرتبطة بالوجبات والاستراحة، ثم توزيع على الفراغات الكبيرة. لا «كوب كل ساعة».
      // أول كوب على الريق مع الصحيان.
      final anchors = <int>{fasting ? pr.maghrib + 20 : ((wake + 4) ~/ 5) * 5};
      for (final i in items) {
        if (i.kind == ItemKind.meal) anchors.add(i.end + 10);
        if (i.workBreak != null && !fasting) {
          anchors.add(i.workBreak!.start + 5);
        }
      }
      var times = <int>[];
      if (fasting) {
        // في الصيام: بعد الإفطار، بعد العشاء، قبل النوم، ومع السحور.
        times = [
          pr.maghrib + 20,
          pr.maghrib + 90,
          pr.isha + 100,
          end - 45,
          if (pr.fajr - 40 > wake) pr.fajr - 40,
        ].map((m) => (m ~/ 5) * 5).toSet().toList()..sort();
      }
      for (final m
          in (anchors
              .where((m) => !fasting && m >= from && m < end - 30)
              .toList()
            ..sort())) {
        // مرسيان متقاربان يصيران تذكيرًا واحدًا.
        if (times.isEmpty || m - times.last >= 20) times.add(m);
      }
      while (!fasting && times.length < c.alerts && times.length < 16) {
        // أكبر فجوة بين المراسي.
        final pts = [from, ...times, end - 30];
        var bestGap = 0, bestAt = -1;
        for (var i = 1; i < pts.length; i++) {
          final g = pts[i] - pts[i - 1];
          if (g > bestGap) {
            bestGap = g;
            bestAt = pts[i - 1] + g ~/ 2;
          }
        }
        if (bestGap < (fasting ? 25 : 40)) break;
        times.add((bestAt ~/ 5) * 5);
        times.sort();
      }
      times = times.take(c.alerts).toList();
      final drank = waterMl(_log(d, 'water')?.value);
      final per = (input.settings.waterGoalMl / c.cups).round().clamp(1, 5000);
      final cupsDone = drank ~/ per;
      for (var i = 0; i < times.length; i++) {
        // التذكير يُعد منجزًا إذا وصل الشرب لحصته من الهدف.
        final need = ((i + 1) * c.cups / times.length).ceil();
        out.add(
          ReminderLine(
            key: 'water#${i + 1}',
            kind: LineKind.water,
            minute: times[i],
            title: i == 0 && !fasting && times[i] <= wake + 10
                ? 'كوب ماء على الريق'
                : g('اشرب ماء', 'اشربي ماء'),
            done: cupsDone >= need,
          ),
        );
      }
    }
    // نقطة فاضية قريبة من [t]: لو وقعت داخل موعد (غير الدوام) ننقلها لبعده.
    int freeNear(int t) {
      for (var k = 0; k < 6; k++) {
        final hit = items
            .where(
              (i) =>
                  i.kind != ItemKind.work &&
                  i.status == ItemStatus.pending &&
                  i.start <= t &&
                  i.end > t,
            )
            .firstOrNull;
        if (hit == null) return t;
        t = hit.end + 5;
      }
      return t;
    }

    // نقطة فاضية بعد الاستراحة لو وقعت داخلها (تنتقل بدل ما تنشال).
    int outOfBreak(int t) {
      for (final i in items) {
        final br = i.workBreak;
        if (br != null && br.contains(t)) return br.end + 5;
      }
      return t;
    }

    int place(int t) => (freeNear(outOfBreak(freeNear(t))) ~/ 5) * 5;

    // الدوام اليوم (إن وجد): لنص الدوام.
    final work = items.where((i) => i.kind == ItemKind.work).firstOrNull;

    if (c.stand && c.standDays.contains(d.weekday) && !fasting) {
      // الحركة على مدار اليقظة كل [standEvery] تقريبًا. لو جت في صلاة أو
      // موعد أو استراحة تنتقل لبعدها، ما تنشال.
      final every = c.standEvery.clamp(45, 240);
      var n = 0;
      int? last;
      for (var t = wake + 90; t < end - 60 && n < 10; t += every) {
        final m = place(t);
        if (m >= end - 45) continue;
        if (last != null && m - last < 40) continue;
        last = m;
        n++;
        final key = 'stand#$n';
        out.add(
          ReminderLine(
            key: key,
            kind: LineKind.stand,
            minute: m,
            title: 'تمرين حركة قصير',
            done: _log(d, key)?.status == ItemStatus.done,
          ),
        );
      }
    }
    final breatheTitle = c.breatheMinutes == 1
        ? 'تمرين تنفّس · دقيقة'
        : 'تمرين تنفّس · ${c.breatheMinutes} دقائق';
    if (c.breathe && c.breatheDays.contains(d.weekday)) {
      for (final slot in BreatheSlot.values) {
        if (!c.breatheSlots.contains(slot)) continue;
        final raw = switch (slot) {
          BreatheSlot.morning => wake + 45,
          // نص الدوام، أو نص اليوم لو ما فيه دوام.
          BreatheSlot.midday =>
            work != null && work.end > work.start
                ? (work.start + work.end) ~/ 2
                : (wake + end) ~/ 2,
          BreatheSlot.afternoon => pr.asr + 45,
          BreatheSlot.night => end - 40,
        };
        final at = place(raw);
        if (at <= wake || at >= end) continue;
        out.add(
          ReminderLine(
            key: slot.key,
            kind: LineKind.breathe,
            minute: at,
            title: breatheTitle,
            done: _log(d, slot.key)?.status == ItemStatus.done,
          ),
        );
      }
    }

    // قاعدة التوزيع: ما تمر ساعتين من اليقظة بدون أي شي (عنصر أو تذكير).
    // الفراغ يتعبّى بحركة أو تنفّس بالتناوب، حسب المفعّل.
    final canStand = c.stand && c.standDays.contains(d.weekday) && !fasting;
    final canBreathe = c.breathe && c.breatheDays.contains(d.weekday);
    if ((canStand || canBreathe) && !fasting) {
      var f = 0;
      for (var guard = 0; guard < 8; guard++) {
        final pts = <int>{
          wake,
          end - 30,
          for (final l in out) l.minute,
          for (final i in items)
            if (i.kind != ItemKind.work && i.start >= wake && i.start < end)
              i.start,
          for (final i in items)
            if (i.kind != ItemKind.work && i.end > wake && i.end < end) i.end,
        }.toList()..sort();
        var gap = 0, at = -1;
        for (var i = 1; i < pts.length; i++) {
          final g = pts[i] - pts[i - 1];
          if (g > gap) {
            gap = g;
            at = pts[i - 1] + g ~/ 2;
          }
        }
        if (gap <= 120 || at < 0) break;
        final m = place(at);
        if (m <= wake || m >= end - 30) break;
        f++;
        final useStand = canStand && (!canBreathe || f.isOdd);
        final key = useStand ? 'stand#f$f' : 'breathe#f$f';
        out.add(
          ReminderLine(
            key: key,
            kind: useStand ? LineKind.stand : LineKind.breathe,
            minute: m,
            title: useStand ? 'تمرين حركة قصير' : breatheTitle,
            done: _log(d, key)?.status == ItemStatus.done,
          ),
        );
      }
    }

    // تذكيران خفيفان ما يجون ورا بعض بأقل من 20 د (الماء له الأولوية).
    out.sort((a, b) => a.minute.compareTo(b.minute));
    for (var i = 1; i < out.length; i++) {
      final prev = out[i - 1].minute;
      if (out[i].minute - prev < 20 && out[i].kind != LineKind.water) {
        final m = prev + 20;
        if (m < end) {
          final l = out[i];
          out[i] = ReminderLine(
            key: l.key,
            kind: l.kind,
            minute: m,
            title: l.title,
            done: l.done,
          );
        }
      }
    }
    out.sort((a, b) => a.minute.compareTo(b.minute));
    // كل جلسة حركة موضوع مختلف، وداخل الدوام حركات مكتبية هادئة.
    final works = items.where((i) => i.kind == ItemKind.work).toList();
    bool inWork(int m) => works.any(
      (w) => w.end > w.start ? m >= w.start && m < w.end : m >= w.start,
    );
    final standIdx = [
      for (var i = 0; i < out.length; i++)
        if (out[i].kind == LineKind.stand) i,
    ];
    final themes = moveThemesFor(d, [
      for (final i in standIdx) inWork(out[i].minute),
    ]);
    for (var k = 0; k < standIdx.length; k++) {
      final l = out[standIdx[k]];
      final work = inWork(l.minute);
      out[standIdx[k]] = ReminderLine(
        key: l.key,
        kind: l.kind,
        minute: l.minute,
        title: work ? 'حركة مكتبية قصيرة' : 'تمرين حركة قصير',
        subtitle: moveSubtitle(themes[k], atWork: work),
        done: l.done,
      );
    }
    return out;
  }
}

/// كمية الماء بالمل. النسخ القديمة كانت تحفظ عدد الأكواب.
int waterMl(int? v) {
  if (v == null) return 0;
  return v <= 20 ? v * 250 : v;
}

extension on ItemLog {
  bool get isFinal => status == ItemStatus.done || status == ItemStatus.notDone;
}

class _Flex {
  _Flex({
    required this.key,
    this.ruleKey,
    required this.kind,
    required this.title,
    this.subtitle,
    required this.icon,
    required this.duration,
    required this.window,
    this.preferred,
    this.lockedStart,
    required this.track,
    this.optional = false,
    this.counted = true,
    required this.category,
    this.isExtra = false,
    this.pagesFrom,
    this.pagesTo,
    this.book,
    this.carriedFrom,
    this.oneOffId,
    this.span,
    this.personId,
  });

  /// يقدر ينحط فوق فترة الدوام (رسالة قصيرة).
  bool overWork = false;

  /// مع [overWork]: جرّب خارج الدوام أول، والدوام آخر خيار.
  bool workLast = false;

  /// مصاحب: ما يحجز وقت، وينحط فوق الدوام أو غيره.
  bool companion = false;
  String? host;

  /// إطار بخطوات، و«وقت هادي».
  bool asFrame = false;
  bool quiet = false;
  List<FrameStep> steps = const [];

  /// المكان البديل لو ما لقى داخل الدوام.
  Span? fallback;

  /// يسكت لو ما لقى وقت (وجبات الصيام خارج نافذة الأكل).
  bool dropIfNoRoom = false;

  /// لو وقته المفضل مشغول: الأقرب له (قبله أو بعده)، مو أول النافذة.
  bool nearest = false;

  /// اسم بديل حسب السياق (وجبات الصيام المتقطع: «أول وجبة»، «آخر وجبة»).
  String? retitle;
  String? resubtitle;

  final String key;
  final String? ruleKey;
  final ItemKind kind;
  final String title;
  final String? subtitle;
  final String icon;
  final int duration;
  Window window;
  int? preferred;
  int? lockedStart;
  final TrackMode track;
  final bool optional;
  final bool counted;
  final String category;
  final bool isExtra;
  final int? pagesFrom;
  final int? pagesTo;
  final String? book;
  final Day? carriedFrom;
  final String? oneOffId;

  /// نافذة مخصصة (اقتراحات التواصل). بدونها تُستخدم [window].
  Span? span;
  final String? personId;
  bool dropped = false;
  bool manual = false;
}
