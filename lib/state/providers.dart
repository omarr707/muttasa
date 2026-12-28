import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';
import 'package:uuid/uuid.dart';

import '../data/calendar_link.dart';
import '../data/defaults.dart';
import '../data/repository.dart';
import '../services/fx.dart';
import '../services/review.dart';
import '../services/calendar.dart';

final repositoryProvider = Provider<Repository>(
  (ref) => throw UnimplementedError('يُحقن في main'),
);
final defaultsProvider = Provider<Defaults>(
  (ref) => throw UnimplementedError('يُحقن في main'),
);
final initialDataProvider = Provider<AppData>((ref) => const AppData());

/// الساعة: تتحدث كل 20 ثانية. يمكن تثبيتها في الاختبارات.
class Clock extends Notifier<DateTime> {
  Timer? _timer;

  @override
  DateTime build() {
    _timer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => state = DateTime.now(),
    );
    ref.onDispose(() => _timer?.cancel());
    return DateTime.now();
  }

  void refresh() => state = DateTime.now();
}

final clockProvider = NotifierProvider<Clock, DateTime>(Clock.new);

/// اليوم الحالي: يتغير مرة عند منتصف الليل فقط.
final todayProvider = Provider<Day>(
  (ref) => Day.fromDateTime(ref.watch(clockProvider)),
);

/// الدقيقة الحالية من منتصف الليل.
final nowMinuteProvider = Provider<int>((ref) {
  final n = ref.watch(clockProvider);
  return n.hour * 60 + n.minute;
});

/// إشارة احتفال اكتمال اليوم (نجوم صغيرة فوق دائرة الإنجاز).
class Celebrate extends Notifier<int> {
  @override
  int build() => 0;
  void fire() => state++;
}

final celebrateProvider = NotifierProvider<Celebrate, int>(Celebrate.new);

final appDataProvider = NotifierProvider<AppController, AppData>(
  AppController.new,
);

/// المواقيت: لمدينة المستخدم، ولمدينة الوجهة في أيام السفر.
final prayerCalcProvider = Provider<TravelAwarePrayers?>((ref) {
  final p = ref.watch(appDataProvider.select((d) => d.profile));
  final modes = ref.watch(appDataProvider.select((d) => d.modes));
  if (p == null) return null;
  return TravelAwarePrayers(p, modes);
});

/// المناسبات الوطنية والعطل لدولة المستخدم.
final holidaysProvider = Provider<List<Holiday>>((ref) {
  final code = ref.watch(appDataProvider.select((d) => d.profile?.country));
  return _holidaysOf(ref, code);
});

List<Holiday> _holidaysOf(Ref ref, String? code) {
  if (code == null) return const [];
  try {
    return ref
            .read(defaultsProvider)
            .countries
            .where((c) => c.code == code)
            .firstOrNull
            ?.holidays ??
        const [];
  } catch (_) {
    return const []; // الاختبارات بلا إعدادات افتراضية.
  }
}

/// المحرك للبيانات الحالية. يُعاد بناؤه عند أي كتابة أو تغيّر اليوم.
final engineProvider = Provider<ScheduleEngine>((ref) {
  final d = ref.watch(appDataProvider);
  final today = ref.watch(todayProvider);
  final calc = ref.watch(prayerCalcProvider);
  final holidays = ref.watch(holidaysProvider);
  return ScheduleEngine(buildInput(d, calc, today, holidays: holidays));
});

EngineInput buildInput(
  AppData d,
  TravelAwarePrayers? calc,
  Day today, {
  List<Rule>? rules,
  List<Holiday> holidays = const [],
}) => EngineInput(
  profile: d.profile!,
  settings: d.settings,
  rules: rules ?? d.rules,
  oneOffs: d.oneOffs,
  overrides: d.overrides,
  carries: d.carries,
  logs: d.logs,
  people: d.people,
  contacts: d.contacts,
  modes: d.modes,
  holidays: holidays,
  partner: d.partner,
  imported: d.calendar.events,
  contactSwaps: contactSwapsOf(d.meta),
  prayers: calc?.forDay ?? (_) => DayPrayers.neutral,
  today: today,
  nowMinute: 0,
);

/// تبديلات طريقة التواصل من البطاقة (مخزنة في meta).
Map<String, ContactWay> contactSwapsOf(Map<String, String> meta) {
  final raw = meta['contactSwaps'];
  if (raw == null || raw.isEmpty) return const {};
  try {
    final m = (jsonDecode(raw) as Map).cast<String, String>();
    return {
      for (final e in m.entries) e.key: ContactWay.values.byName(e.value),
    };
  } catch (_) {
    return const {};
  }
}

/// dayPlanProvider(date): يجمع القواعد السارية وسياق اليوم وتعديلاته، ثم يستدعي المحرك.
final dayPlanProvider = Provider.family<DayPlan, Day>(
  (ref, d) => ref.watch(engineProvider).day(d),
);

/// اليوم المعروض في «يومي».
class SelectedDay extends Notifier<Day> {
  @override
  Day build() => ref.watch(todayProvider);
  void set(Day d) => state = d;
}

final selectedDayProvider = NotifierProvider<SelectedDay, Day>(SelectedDay.new);

const _uuid = Uuid();
String newId() => _uuid.v4();

/// حالات الاستخدام: كل كتابة تذهب للقاعدة ثم تُحدّث الحالة، فتُبطَل الأيام المتأثرة.
class AppController extends Notifier<AppData> {
  @override
  AppData build() => ref.read(initialDataProvider);

  Repository get _repo => ref.read(repositoryProvider);
  TravelAwarePrayers? _calc;
  (UserProfile, List<LifeMode>)? _calcFor;

  /// محرك للحالة الحالية. لا نقرأ engineProvider هنا لأنه يعتمد على هذا الـ Notifier.
  ScheduleEngine get _engine {
    final p = state.profile!;
    if (_calc == null ||
        !identical(_calcFor?.$1, p) ||
        !identical(_calcFor?.$2, state.modes)) {
      _calc = TravelAwarePrayers(p, state.modes);
      _calcFor = (p, state.modes);
    }
    return ScheduleEngine(
      buildInput(state, _calc, _today, holidays: _holidaysOf(ref, p.country)),
    );
  }

  Day get _today => ref.read(todayProvider);
  int get _nowMin => ref.read(nowMinuteProvider);

  // --------------------------------------------------------------------------
  // المؤثرات: صوت قصير واهتزاز خفيف. تسكت وقت الصلاة ووقت النوم.
  // --------------------------------------------------------------------------

  bool _quietNow() {
    try {
      final plan = _engine.day(_today);
      final now = _nowMin;
      if (now >= plan.bedtime || now < plan.wake) return true;
      return plan.items.any(
        (i) => i.kind == ItemKind.prayer && i.start <= now && now < i.end,
      );
    } catch (_) {
      return false;
    }
  }

  void fx(FxSound sound, {bool strong = false}) {
    final s = state.settings;
    if (s.haptics) strong ? Fx.success() : Fx.tap();
    if (s.sounds && !_quietNow()) Fx.play(sound);
  }

  /// طلب التقييم بعد ما يكتمل اليوم، لو الأسبوع اللي فات كان قوي.
  Future<void> _maybeAskReview(Day d) async {
    final join = state.profile?.joinDay;
    if (join == null || !ReviewAsk.enabled) return;
    final askedRaw = state.meta[ReviewAsk.key] ?? '';
    final asked = askedRaw.isEmpty ? null : Day.parse(askedRaw);
    final week = _engine.week(d.add(-7));
    final p = week.map(dayProgress).fold(Progress.zero, (a, b) => a + b);
    if (!ReviewAsk.due(
      daysSinceJoin: d.difference(join),
      daysSinceAsked: asked == null ? null : d.difference(asked),
      strongWeek: p.total >= 10 && p.ratio >= .7,
    )) {
      return;
    }
    await setMeta(ReviewAsk.key, d.key);
    // بعد ما يخلص الاحتفال.
    await Future<void>.delayed(const Duration(seconds: 3));
    await ReviewAsk.ask();
  }

  /// احتفال اكتمال اليوم: مرة وحدة في اليوم بس.
  Future<void> _maybeCelebrate(Day d) async {
    if (d != _today) return;
    final key = 'fx.ring.${d.key}';
    if (state.meta[key] != null) return;
    final p = dayProgress(_engine.day(d));
    if (p.total == 0 || p.done < p.total) return;
    await setMeta(key, '1');
    ref.read(celebrateProvider.notifier).fire();
    unawaited(_maybeAskReview(d));
    final s = state.settings;
    if (s.haptics) Fx.success();
    if (s.sounds && !_quietNow()) {
      Future<void>.delayed(
        const Duration(milliseconds: 450),
        () => Fx.play(FxSound.ring),
      );
    }
  }

  // --------------------------------------------------------------------------
  // التهيئة والإعدادات
  // --------------------------------------------------------------------------

  Future<void> completeOnboarding(
    UserProfile profile,
    List<Rule> rules, {
    ContactsConfig? contacts,
    AppSettings? settings,
  }) async {
    await _repo.saveProfile(profile);
    final s = settings ?? state.settings;
    await _repo.saveSettings(s);
    if (contacts != null) {
      await _repo.saveContacts(contacts);
      state = state.copyWith(contacts: contacts, settings: s);
    } else {
      state = state.copyWith(settings: s);
    }
    // التهيئة تبني روتين جديد: نشيل أي قواعد قديمة (من تهيئة سابقة أو
    // نسخة تجريبية) حتى ما يغلب دوام قديم الدوام اللي اخترته الحين.
    final keep = {for (final r in rules) r.id};
    for (final old in state.rules) {
      if (!keep.contains(old.id)) await _repo.deleteRule(old.id);
    }
    for (final r in rules) {
      await _repo.upsertRule(r);
    }
    await _repo.setMeta('lastClosed', profile.joinDay.prev.key);
    state = state.copyWith(
      profile: profile,
      rules: rules,
      meta: {...state.meta, 'lastClosed': profile.joinDay.prev.key},
    );
  }

  Future<void> updateProfile(UserProfile p) async {
    await _repo.saveProfile(p);
    state = state.copyWith(profile: p);
  }

  Future<void> updateSettings(AppSettings s) async {
    await _repo.saveSettings(s);
    state = state.copyWith(settings: s);
  }

  // --------------------------------------------------------------------------
  // التسجيل الصادق
  // --------------------------------------------------------------------------

  ItemLog _baseLog(Day d, PlanItem i) =>
      state.logs[recordKey(d, i.key)] ??
      ItemLog(date: d, itemKey: i.key, status: ItemStatus.pending);

  Future<void> _putLog(ItemLog l) async {
    await _repo.upsertLog(l);
    state = state.copyWith(
      logs: {...state.logs, recordKey(l.date, l.itemKey): l},
    );
  }

  /// «تمت»: الوقت المخطط يُحفظ منفصلًا عن وقت التنفيذ.
  Future<void> markDone(
    Day d,
    PlanItem i, {
    int? at,
    int? value,
    int? value2,
  }) async {
    final when = at ?? (d == _today ? _nowMin : i.start);
    // ورد بالصفحات: «تم» بدون تحديد = قرأ المخطط له، فيتقدّم الورد.
    if (value == null && i.pagesFrom != null) {
      value = i.pagesFrom;
      value2 = i.pagesTo ?? i.pagesFrom;
    }
    if (d == _today) fx(FxSound.done);
    await _putLog(
      _baseLog(d, i).copyWith(
        status: ItemStatus.done,
        plannedStart: i.start,
        plannedEnd: i.end,
        doneAt: when,
        value: value,
        value2: value2,
        category: i.category,
        title: i.title,
        clearTimer: true,
      ),
    );
    // بطاقة الوالدين المدمجة: تُحسب تواصلًا مع كل واحد منهم.
    if (i.key.startsWith('contact:') && i.key.contains('+')) {
      for (final pid in i.key.substring(8).split('+')) {
        await _putLog(
          ItemLog(
            date: d,
            itemKey: 'contact:$pid',
            status: ItemStatus.done,
            doneAt: when,
            category: 'contacts',
            title: i.title,
          ),
        );
      }
    }
    // الطلعة مع أشخاص تُحسب تواصلًا معهم.
    final outing = outingKindOf(i.key);
    if (outing != null) {
      final kind = outing;
      for (final pid in state.contacts.outing(kind).people) {
        final key = 'contact:$pid';
        if (state.logs[recordKey(d, key)]?.status == ItemStatus.done) continue;
        await _putLog(
          ItemLog(
            date: d,
            itemKey: key,
            status: ItemStatus.done,
            doneAt: when,
            category: 'contacts',
            title: i.title,
          ),
        );
      }
    }
    await _maybeCelebrate(d);
  }

  Future<void> setStatus(Day d, PlanItem i, ItemStatus s) => _putLog(
    _baseLog(d, i).copyWith(
      status: s,
      plannedStart: i.start,
      plannedEnd: i.end,
      category: i.category,
      title: i.title,
      clearDoneAt: true,
      clearTimer: true,
    ),
  );

  /// تصحيح تسجيل من صفحة السجل (وقت أو رقم)، أو إرجاعه بعد «تراجع».
  Future<void> restoreLog(ItemLog l) => _putLog(l);

  /// تراجع: يرجع العنصر لحالته قبل التسجيل.
  Future<void> undo(Day d, String key) async {
    await _repo.deleteLog(d, key);
    final logs = {...state.logs}..remove(recordKey(d, key));
    // إن كان مؤجلًا لبكرة نحذف الترحيل أيضًا.
    final carries = state.carries
        .where((c) => !(c.fromDate == d && c.itemKey == key))
        .toList();
    for (final c in state.carries.where(
      (c) => c.fromDate == d && c.itemKey == key,
    )) {
      await _repo.deleteCarry(c.id);
    }
    state = state.copyWith(logs: logs, carries: carries);
  }

  /// الماء بالمل. كل شربة تُحفظ في سجل اليوم لتتراجع عن آخرها.
  Future<void> addWater(Day d, int ml) async {
    final cur = state.logs[recordKey(d, 'water')];
    final v = (waterMl(cur?.value) + ml).clamp(0, 10000);
    final sips = waterSips(d);
    final next = ml > 0
        ? [...sips, (_nowMin, ml)]
        : (sips.isEmpty ? sips : sips.sublist(0, sips.length - 1));
    await _putLog(
      (cur ?? ItemLog(date: d, itemKey: 'water', status: ItemStatus.pending))
          .copyWith(value: v, category: 'water'),
    );
    await setMeta(
      'water.${d.key}',
      next.map((s) => '${s.$1}:${s.$2}').join(','),
    );
    if (ml > 0 && d == _today) fx(FxSound.drop);
    if (ml > 0 && ml != state.settings.lastWaterMl) {
      await updateSettings(state.settings.copyWith(lastWaterMl: ml));
    }
  }

  /// تعديل شربات الماء (وقت/كمية/حذف) من سطرها في يومي: المجموع يتبعها.
  Future<void> setWaterSips(Day d, List<(int, int)> sips) async {
    final cur = state.logs[recordKey(d, 'water')];
    final total = sips.fold<int>(0, (a, s) => a + s.$2).clamp(0, 10000);
    await _putLog(
      (cur ?? ItemLog(date: d, itemKey: 'water', status: ItemStatus.pending))
          .copyWith(value: total, category: 'water'),
    );
    await setMeta(
      'water.${d.key}',
      sips.map((s) => '${s.$1}:${s.$2}').join(','),
    );
  }

  /// تراجع عن آخر شربة.
  Future<void> undoWater(Day d) async {
    final sips = waterSips(d);
    if (sips.isEmpty) return;
    await addWater(d, -sips.last.$2);
  }

  /// شربات اليوم: (الدقيقة، المل).
  List<(int, int)> waterSips(Day d) {
    final raw = state.meta['water.${d.key}'];
    if (raw == null || raw.isEmpty) return const [];
    return [
      for (final p in raw.split(','))
        if (p.contains(':'))
          (int.parse(p.split(':')[0]), int.parse(p.split(':')[1])),
    ];
  }

  /// مفتاح سؤال «كم أخذ فعلًا؟» لعنصر انتهى تلقائيًا.
  static String askDurationKey(Day d, String key) => 'askdur|${d.key}|$key';

  Future<void> setMeta(String key, String value) async {
    await _repo.setMeta(key, value);
    state = state.copyWith(meta: {...state.meta, key: value});
  }

  /// يشيل مفتاح (لـ«تراجع» عن شي انضاف للتو).
  Future<void> deleteMeta(String key) async {
    await _repo.deleteMeta(key);
    state = state.copyWith(meta: {...state.meta}..remove(key));
  }

  // --------------------------------------------------------------------------
  // الأهداف والادخار
  // --------------------------------------------------------------------------

  Future<void> saveGoal(Goal g) async {
    final list = [...state.goals];
    final i = list.indexWhere((e) => e.id == g.id);
    if (i >= 0) {
      list[i] = g;
    } else {
      list.add(g);
    }
    await _repo.saveGoals(list);
    state = state.copyWith(goals: list);
  }

  Future<void> deleteGoal(String id) async {
    final list = state.goals.where((g) => g.id != id).toList();
    await _repo.saveGoals(list);
    state = state.copyWith(goals: list);
  }

  /// «+١» على هدف يدوي (كتاب خلص، حديث حفظته). التراجع بـ -١.
  Future<void> addGoalEntry(String id, int delta) async {
    final g = state.goals.where((g) => g.id == id).firstOrNull;
    if (g == null) return;
    final entries = [...g.entries];
    if (delta > 0) {
      entries.add(GoalEntry(_today, delta));
    } else if (entries.isNotEmpty) {
      entries.removeLast();
    }
    await saveGoal(g.copyWith(entries: entries));
  }

  /// مبلغ ادخار يدوي خارج يوم الراتب. يُحفظ سجلًا بمفتاح فريد.
  Future<String> logSaving(int amount, {Day? date}) async {
    final key = 'savings:manual:${newId().substring(0, 8)}';
    await _putLog(
      ItemLog(
        date: date ?? _today,
        itemKey: key,
        status: ItemStatus.done,
        doneAt: _nowMin,
        value: amount,
        category: 'money',
        title: 'ادخار',
      ),
    );
    return key;
  }

  // --------------------------------------------------------------------------
  // ترك عادة
  // --------------------------------------------------------------------------

  Future<void> saveQuit(QuitPlan q) async {
    final list = [...state.quits];
    final i = list.indexWhere((e) => e.id == q.id);
    if (i >= 0) {
      list[i] = q;
    } else {
      list.add(q);
    }
    await _repo.saveQuits(list);
    state = state.copyWith(quits: list);
  }

  Future<void> deleteQuit(String id) async {
    final q = state.quits.where((e) => e.id == id).firstOrNull;
    final list = state.quits.where((e) => e.id != id).toList();
    await _repo.saveQuits(list);
    state = state.copyWith(quits: list);
    // العادة الخاصة: نمسح سجلاتها كاملة من الجهاز.
    if (q != null && q.isPrivate) {
      final next = {...state.logs};
      for (final e in state.logs.entries.toList()) {
        if (e.value.itemKey == q.checkKey || e.value.itemKey == q.urgeKey) {
          await _repo.deleteLog(e.value.date, e.value.itemKey);
          next.remove(e.key);
        }
      }
      state = state.copyWith(logs: next);
    }
  }

  /// تسجيل اليوم آخر الليل: نظيف أو زلّة (مع العدد إن وُجد).
  Future<void> checkInQuit(
    QuitPlan q,
    Day d, {
    required bool clean,
    int? count,
    String? cause,
  }) => _putLog(
    ItemLog(
      date: d,
      itemKey: q.checkKey,
      status: clean ? ItemStatus.done : ItemStatus.notDone,
      doneAt: _nowMin,
      value: clean ? null : count,
      title: clean ? null : cause,
      category: 'quit',
    ),
  );

  Future<void> undoQuitCheck(QuitPlan q, Day d) => undo(d, q.checkKey);

  /// «رغبة قاومتها»: +١ لعداد اليوم.
  Future<int> addUrge(QuitPlan q, Day d) async {
    final old = state.logs[recordKey(d, q.urgeKey)]?.value ?? 0;
    await _putLog(
      ItemLog(
        date: d,
        itemKey: q.urgeKey,
        status: ItemStatus.done,
        doneAt: _nowMin,
        value: old + 1,
        category: 'quit',
      ),
    );
    return old + 1;
  }

  // --------------------------------------------------------------------------
  // التواصل مع الناس
  // --------------------------------------------------------------------------

  Future<void> updateContacts(ContactsConfig c) async {
    await _repo.saveContacts(c);
    state = state.copyWith(contacts: c);
  }

  /// مرة وحدة: «لفتة بدون مناسبة» تتفعّل للزوج/الزوجة والوالدين المضافين قبلها.
  Future<void> _enableSurpriseOnce() async {
    if (state.meta['mig.surprise'] != null) return;
    await setMeta('mig.surprise', '1');
    final list = [
      for (final p in state.people)
        (p.relation.spouse || p.relation == Relation.parent) &&
                !p.features.contains('surprise')
            ? p.copyWith(features: {...p.features, 'surprise'})
            : p,
    ];
    if (list.any((p) => !state.people.contains(p))) {
      await _repo.savePeople(list);
      state = state.copyWith(people: list);
    }
  }

  /// مرة وحدة: «لفتة حب» تتفعّل للزوج أو الزوجة المضافين قبلها.
  Future<void> enableLoveTouchOnce() async {
    await _enableSurpriseOnce();
    if (state.meta['mig.loveTouch'] != null) return;
    await setMeta('mig.loveTouch', '1');
    final list = [
      for (final p in state.people)
        p.relation.spouse && !p.features.contains('loveTouch')
            ? p.copyWith(features: {...p.features, 'loveTouch'})
            : p,
    ];
    if (list.any((p) => !state.people.contains(p))) {
      await _repo.savePeople(list);
      state = state.copyWith(people: list);
    }
  }

  Future<void> savePerson(Person p) async {
    final list = [...state.people];
    final i = list.indexWhere((e) => e.id == p.id);
    if (i >= 0) {
      list[i] = p;
    } else {
      list.add(p);
    }
    await _repo.savePeople(list);
    state = state.copyWith(people: list);
    // الأبناء مع «طلعة عائلية»: نفعّل طلعة العائلة ونضيفهم لها.
    if (p.relation == Relation.child && p.features.contains('outing')) {
      final o = state.contacts.outing(OutingKind.family);
      await updateContacts(
        state.contacts.withOuting(
          o.copyWith(enabled: true, people: {...o.people, p.id}.toList()),
        ),
      );
    }
  }

  /// «خلّها رسالة / زيارة» من بطاقة التواصل: تبديل لليوم فقط.
  Future<void> swapContactWay(Day d, String itemKey, ContactWay w) async {
    final m = {
      for (final e in contactSwapsOf(state.meta).entries)
        // نحتفظ بآخر 60 يوم فقط.
        if (!Day.parse(e.key.split('|').first).isBefore(d.add(-60)))
          e.key: e.value.name,
    };
    m[recordKey(d, itemKey)] = w.name;
    await setMeta('contactSwaps', jsonEncode(m));
  }

  Future<void> deletePerson(String id) async {
    final list = state.people.where((p) => p.id != id).toList();
    await _repo.savePeople(list);
    state = state.copyWith(people: list);
  }

  /// «أعد توزيع الأسبوع»: يمسح النقل اليدوي لاقتراحات التواصل هذا الأسبوع.
  Future<void> resetContactWeek(Day anyDay) async {
    final ws = anyDay.weekStart;
    final next = {...state.overrides};
    for (final e in state.overrides.entries.toList()) {
      final o = e.value;
      if (!o.itemKey.startsWith('contact:')) continue;
      if (o.date.isBefore(ws) || o.date.isAfter(ws.add(6))) continue;
      await _repo.deleteOverride(o.date, o.itemKey);
      next.remove(e.key);
    }
    state = state.copyWith(overrides: next);
  }

  /// عدّاد خفيف لليوم (الوقفات): خارج النسبة.
  Future<void> countLight(Day d, String key, int delta) async {
    final cur = state.logs[recordKey(d, key)];
    final v = ((cur?.value ?? 0) + delta).clamp(0, 99);
    await _putLog(
      (cur ?? ItemLog(date: d, itemKey: key, status: ItemStatus.pending))
          .copyWith(value: v, category: 'light'),
    );
  }

  /// سطر الدواء: «أخذته» أو «تخطيت» (بدون صوت النجاح لـ«تخطيت»).
  Future<void> setLineStatus(Day d, String key, ItemStatus s) async {
    if (s == ItemStatus.done && d == _today) fx(FxSound.done);
    await _putLog(
      ItemLog(
        date: d,
        itemKey: key,
        status: s,
        doneAt: _nowMin,
        category: 'med',
      ),
    );
  }

  Future<void> toggleLine(Day d, String key, bool done) async {
    if (!done) return undo(d, key);
    if (d == _today) fx(FxSound.done);
    await _putLog(
      ItemLog(
        date: d,
        itemKey: key,
        status: ItemStatus.done,
        doneAt: _nowMin,
        category: 'light',
      ),
    );
  }

  // --------------------------------------------------------------------------
  // المؤقت: طوابع زمنية حقيقية. بدء جلسة ثانية يوقف الأولى ويحفظ تقدمها.
  // --------------------------------------------------------------------------

  Future<void> startTimer(Day d, PlanItem i) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    for (final l in state.logs.values.where((l) => l.timerRunning).toList()) {
      final acc = l.timerAccumSeconds + ((nowMs - l.timerStartedAt!) ~/ 1000);
      await _putLog(l.copyWith(clearTimer: true, timerAccumSeconds: acc));
    }
    await _putLog(
      _baseLog(d, i).copyWith(
        plannedStart: i.start,
        plannedEnd: i.end,
        timerStartedAt: nowMs,
        category: i.category,
        title: i.title,
      ),
    );
  }

  Future<void> pauseTimer(Day d, PlanItem i) async {
    final l = _baseLog(d, i);
    if (!l.timerRunning) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await _putLog(
      l.copyWith(
        clearTimer: true,
        timerAccumSeconds:
            l.timerAccumSeconds + ((nowMs - l.timerStartedAt!) ~/ 1000),
      ),
    );
  }

  Future<void> finishTimer(Day d, PlanItem i) async {
    final l = _baseLog(d, i);
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final total =
        l.timerAccumSeconds +
        (l.timerRunning ? (nowMs - l.timerStartedAt!) ~/ 1000 : 0);
    await _putLog(
      l.copyWith(
        status: ItemStatus.done,
        plannedStart: i.start,
        plannedEnd: i.end,
        doneAt: d == _today ? _nowMin : i.end,
        actualSeconds: total,
        clearTimer: true,
        timerAccumSeconds: total,
        category: i.category,
        title: i.title,
      ),
    );
  }

  /// المؤقتات اللي عدّت وقتها المخطط بدون «انتهيت»: تنتهي عند البداية + المدة،
  /// ونسأل المستخدم بعدين «كم أخذ فعلًا؟».
  Future<void> autoEndTimers() async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    for (final l in state.logs.values.where((l) => l.timerRunning).toList()) {
      final planned = (l.plannedEnd ?? 0) - (l.plannedStart ?? 0);
      if (planned <= 0) continue;
      final total = l.timerAccumSeconds + (nowMs - l.timerStartedAt!) ~/ 1000;
      if (total < planned * 60) continue;
      final secs = planned * 60;
      final startedMin = DateTime.fromMillisecondsSinceEpoch(l.timerStartedAt!);
      final endAt =
          startedMin.hour * 60 +
          startedMin.minute +
          (secs - l.timerAccumSeconds) ~/ 60;
      await _putLog(
        l.copyWith(
          status: ItemStatus.done,
          doneAt: endAt,
          actualSeconds: secs,
          clearTimer: true,
          timerAccumSeconds: secs,
        ),
      );
      await setMeta(askDurationKey(l.date, l.itemKey), l.title ?? '');
    }
  }

  /// جواب «كم أخذ فعلًا؟».
  Future<void> setActualMinutes(Day d, String key, int minutes) async {
    final l = state.logs[recordKey(d, key)];
    if (l != null) {
      await _putLog(
        l.copyWith(
          actualSeconds: minutes * 60,
          timerAccumSeconds: minutes * 60,
        ),
      );
    }
    await setMeta(askDurationKey(d, key), '');
  }

  // --------------------------------------------------------------------------
  // النقل والتأجيل
  // --------------------------------------------------------------------------

  Future<void> setOverride(DayOverride o) async {
    await _repo.upsertOverride(o);
    state = state.copyWith(
      overrides: {...state.overrides, recordKey(o.date, o.itemKey): o},
    );
  }

  Future<void> clearOverride(Day d, String key) async {
    await _repo.deleteOverride(d, key);
    state = state.copyWith(
      overrides: {...state.overrides}..remove(recordKey(d, key)),
    );
  }

  /// «هذه المرة فقط».
  Future<void> moveOnce(Day d, PlanItem i, int start) => setOverride(
    DayOverride(date: d, itemKey: i.key, start: start, reason: 'نقل يدوي'),
  );

  /// «من اليوم فصاعدًا»: نسخة جديدة من القاعدة بوقت مفضل جديد.
  Future<void> moveFromToday(Day d, PlanItem i, int start) async {
    final rule = _engine
        .rulesOn(d)
        .where((r) => r.key == i.ruleKey)
        .firstOrNull;
    if (rule == null || rule.config is! FlexConfig) {
      return moveOnce(d, i, start);
    }
    final c = rule.config as FlexConfig;
    final plan = _engine.day(d);
    // نختار النافذة التي يقع فيها الوقت الجديد، وإلا «أي وقت».
    var win = Window.any;
    for (final w in [
      Window.afterFajr,
      Window.morning,
      Window.afternoon,
      Window.night,
    ]) {
      final s = ScheduleEngine.windowSpan(
        w,
        plan.prayers,
        plan.wake,
        plan.bedtime,
      );
      if (start >= s.start && start + c.duration <= s.end) {
        win = w;
        break;
      }
    }
    final windows = [...c.windows];
    if (windows.isEmpty) {
      windows.add(win);
    } else {
      windows[0] = win;
    }
    await saveRule(
      rule,
      c.copyWith(preferred: start, windows: windows),
      from: d,
    );
    // التعديل اليدوي القديم لهذا اليوم لم يعد لازمًا.
    if (state.overrides.containsKey(recordKey(d, i.key))) {
      await clearOverride(d, i.key);
    }
  }

  Future<void> postponeHour(Day d, PlanItem i, int start) => setOverride(
    DayOverride(date: d, itemKey: i.key, start: start, reason: 'أجّل ساعة'),
  );

  /// بكرة: CarryOver، ولا يتكرر إذا العنصر موجود بكرة.
  Future<void> postponeTo(Day d, PlanItem i, Day to, {int? start}) async {
    if (to == d && start != null) return postponeHour(d, i, start);
    await setStatus(d, i, ItemStatus.postponed);
    final target = _engine.day(to);
    if (target.hasKey(i.key)) {
      if (start != null) {
        await setOverride(
          DayOverride(date: to, itemKey: i.key, start: start, reason: 'مؤجل'),
        );
      }
      return;
    }
    final c = CarryOver(
      id: newId(),
      fromDate: d,
      itemKey: i.key,
      title: i.title,
      duration: i.duration,
      toDate: to,
      start: start,
      counted: i.counted,
    );
    await _repo.upsertCarry(c);
    state = state.copyWith(carries: [...state.carries, c]);
  }

  /// موعده القادم حسب التكرار: يُسجّل مؤجلًا فقط.
  Future<void> postponeNext(Day d, PlanItem i) =>
      setStatus(d, i, ItemStatus.postponed);

  Future<void> applyRearrange(Day d, Map<String, int> moves) async {
    final next = {...state.overrides};
    for (final e in moves.entries) {
      final o = DayOverride(
        date: d,
        itemKey: e.key,
        start: e.value,
        reason: 'أعد ترتيب يومي',
      );
      await _repo.upsertOverride(o);
      next[recordKey(d, e.key)] = o;
    }
    state = state.copyWith(overrides: next);
  }

  Future<void> setWorkOff(Day d, bool off) async {
    if (off) {
      await setOverride(
        DayOverride(date: d, itemKey: 'work', off: true, reason: 'إجازة اليوم'),
      );
    } else {
      await clearOverride(d, 'work');
    }
  }

  Future<void> skipFixedToday(Day d, PlanItem i) => setOverride(
    DayOverride(date: d, itemKey: i.key, off: true, reason: 'ليس اليوم'),
  );

  // --------------------------------------------------------------------------
  // «+ إضافة»
  // --------------------------------------------------------------------------

  Future<void> addOneOff(OneOff o) async {
    await _repo.upsertOneOff(o);
    // نفس الرقم مرتين = نفس الحدث (القاعدة تحفظه مرة وحدة، والذاكرة كانت
    // تضيفه كل مرة فيطلع مكرر في يومي لين تقفل التطبيق).
    state = state.copyWith(
      oneOffs: [
        for (final x in state.oneOffs)
          if (x.id != o.id) x,
        o,
      ],
    );
  }

  /// تعديل حدث لمرة وحدة (مثل إنهاء «صار شي» بوقته الحقيقي).
  Future<void> updateOneOff(OneOff o) async {
    // وقت أو يوم جديد من التعديل يلغي النقل القديم.
    final old = state.oneOffs.where((x) => x.id == o.id).firstOrNull;
    if (old != null &&
        (old.start != o.start || old.date != o.date) &&
        state.overrides[recordKey(old.date, o.itemKey)]?.start != null) {
      await clearOverride(old.date, o.itemKey);
    }
    await _repo.upsertOneOff(o);
    state = state.copyWith(
      oneOffs: [for (final x in state.oneOffs) x.id == o.id ? o : x],
    );
  }

  Future<void> deleteOneOff(String id) async {
    await _repo.deleteOneOff(id);
    state = state.copyWith(
      oneOffs: state.oneOffs.where((o) => o.id != id).toList(),
    );
  }

  // --------------------------------------------------------------------------
  // «روتيني»: قواعد مؤرّخة
  // --------------------------------------------------------------------------

  /// يحسب قائمة القواعد بعد الحفظ دون كتابة، للمعاينة.
  List<Rule> rulesAfterSave(
    Rule? old,
    RuleConfig cfg, {
    required Day from,
    String? key,
  }) {
    final rules = [...state.rules];
    if (old == null) {
      rules.add(
        Rule(
          id: newId(),
          key: key ?? 'custom:${newId()}',
          validFrom: from,
          config: cfg,
        ),
      );
      return rules;
    }
    // نسخة سارية من «from» لنفس المفتاح.
    final idx = rules.indexWhere((r) => r.id == old.id);
    if (!old.validFrom.isBefore(from)) {
      rules[idx] = old.copyWith(config: cfg);
    } else {
      rules[idx] = old.copyWith(validTo: from.prev);
      rules.add(
        Rule(
          id: newId(),
          key: old.key,
          validFrom: from,
          validTo: old.validTo,
          config: cfg,
        ),
      );
    }
    return rules;
  }

  Future<void> saveRule(
    Rule? old,
    RuleConfig cfg, {
    required Day from,
    String? key,
  }) async {
    final next = rulesAfterSave(old, cfg, from: from, key: key);
    final changed = next.where((r) => !state.rules.contains(r));
    for (final r in changed) {
      await _repo.upsertRule(r);
    }
    state = state.copyWith(rules: next);
  }

  /// يرجّع القواعد مثل ما كانت (تراجع عن تعديل).
  Future<void> restoreRules(List<Rule> old) async {
    final ids = {for (final r in old) r.id};
    for (final r in state.rules) {
      if (!ids.contains(r.id)) await _repo.deleteRule(r.id);
    }
    for (final r in old) {
      if (!state.rules.contains(r)) await _repo.upsertRule(r);
    }
    state = state.copyWith(rules: old);
  }

  /// حذف من يوم بعينه: الأيام السابقة تبقى بقواعدها.
  Future<void> removeRule(String key, {required Day from}) async {
    final next = <Rule>[];
    for (final r in state.rules) {
      if (r.key != key) {
        next.add(r);
        continue;
      }
      if (!r.validFrom.isBefore(from)) {
        await _repo.deleteRule(r.id);
        continue;
      }
      if (r.validTo == null || !r.validTo!.isBefore(from)) {
        final closed = r.copyWith(validTo: from.prev);
        await _repo.upsertRule(closed);
        next.add(closed);
      } else {
        next.add(r);
      }
    }
    state = state.copyWith(rules: next);
  }

  /// وضع الإيقاف المؤقت للروتين.
  Future<void> pauseRule(String key, {required Day from, Day? until}) async {
    final next = <Rule>[];
    for (final r in state.rules) {
      if (r.key == key && (r.validTo == null || !r.validTo!.isBefore(from))) {
        final p = r.copyWith(pausedFrom: from, pausedUntil: until);
        await _repo.upsertRule(p);
        next.add(p);
      } else {
        next.add(r);
      }
    }
    state = state.copyWith(rules: next);
  }

  Future<void> resumeRule(String key) async {
    final next = <Rule>[];
    for (final r in state.rules) {
      if (r.key == key && r.pausedFrom != null) {
        final p = r.copyWith(clearPause: true);
        await _repo.upsertRule(p);
        next.add(p);
      } else {
        next.add(r);
      }
    }
    state = state.copyWith(rules: next);
  }

  // --------------------------------------------------------------------------
  // المواسم والأوضاع
  // --------------------------------------------------------------------------

  Future<void> updateSeason(SeasonSettings season) =>
      updateSettings(state.settings.copyWith(season: season));

  /// «نبدأ جدول رمضان؟»: الجواب يُحفظ للسنة الهجرية.
  Future<void> answerRamadan(int hijriYear, bool start) {
    final s = state.settings.season;
    return updateSeason(
      s.copyWith(ramadanYears: {...s.ramadanYears, hijriYear: start}),
    );
  }

  Future<void> saveMode(LifeMode m) async {
    final list = [...state.modes];
    final i = list.indexWhere((e) => e.id == m.id);
    if (i >= 0) {
      list[i] = m;
    } else {
      list.add(m);
    }
    list.sort((a, b) => a.from.compareTo(b.from));
    await _repo.saveModes(list);
    state = state.copyWith(modes: list);
  }

  Future<void> deleteMode(String id) async {
    final list = state.modes.where((m) => m.id != id).toList();
    await _repo.saveModes(list);
    state = state.copyWith(modes: list);
  }

  /// ينهي الوضع اليوم: يبقى في التاريخ لكنه لا يسري على بكرة.
  Future<void> endModeToday(LifeMode m) async {
    final today = _today;
    if (m.from.isAfter(today.prev)) return deleteMode(m.id);
    await saveMode(m.copyWith(to: today.prev));
  }

  Future<void> savePartner(PartnerShare p) async {
    await _repo.savePartner(p);
    state = state.copyWith(partner: p);
  }

  /// تبديل من يسوّي المشوار هذا اليوم فقط.
  Future<void> swapRun(Day d, PlanItem i) => setOverride(
    DayOverride(
      date: d,
      itemKey: i.key,
      who: i.partner ? 'me' : 'partner',
      reason: 'تبديل المشوار',
    ),
  );

  Future<void> saveCalendar(CalendarLink c) async {
    await _repo.saveCalendar(c);
    state = state.copyWith(calendar: c);
  }

  /// يقرأ مواعيد التقويمات المربوطة من الجهاز (قراءة فقط) لشهر قدام.
  Future<void> refreshCalendar() async {
    final link = state.calendar;
    if (!link.linked) return;
    try {
      final events = await CalendarService.fetch(
        link.calendars,
        from: _today.prev,
      );
      await saveCalendar(
        CalendarLink(calendars: link.calendars, events: events),
      );
    } catch (_) {
      // بلا إذن أو تقويم محذوف: نبقي آخر نسخة.
    }
  }

  // --------------------------------------------------------------------------
  // إقفال الأيام الماضية
  // --------------------------------------------------------------------------

  /// عند أول فتح بعد منتصف الليل: نكتب لكل عنصر محسوب لم يُسجّل صف Occurrence
  /// بوقته المخطط وحالته النهائية (missed أو auto). بعدها لا يغيّر أي تعديل التاريخ.
  Future<int> closePastDays() async {
    if (state.profile == null) return 0;
    final today = _today;
    final last = state.meta['lastClosed'] == null
        ? state.profile!.joinDay.prev
        : Day.parse(state.meta['lastClosed']!);
    var d = last.next;
    if (today.difference(d) > 31) d = today.add(-31);
    final engine = _engine;
    final newLogs = <ItemLog>[];
    while (d.isBefore(today)) {
      final plan = engine.day(d);
      for (final i in plan.items) {
        if (!i.counted || i.log != null) continue;
        if (i.status != ItemStatus.missed && i.status != ItemStatus.auto) {
          continue;
        }
        newLogs.add(
          ItemLog(
            date: d,
            itemKey: i.key,
            status: i.status,
            plannedStart: i.start,
            plannedEnd: i.end,
            category: i.category,
            title: i.title,
          ),
        );
      }
      d = d.next;
    }
    if (newLogs.isNotEmpty) await _repo.batchLogs(newLogs);
    final closed = today.prev.key;
    await _repo.setMeta('lastClosed', closed);
    state = state.copyWith(
      logs: {
        ...state.logs,
        for (final l in newLogs) recordKey(l.date, l.itemKey): l,
      },
      meta: {...state.meta, 'lastClosed': closed},
    );
    return newLogs.length;
  }

  // --------------------------------------------------------------------------
  // النسخ الاحتياطي
  // --------------------------------------------------------------------------

  Map<String, Object?> exportBackup() => _repo.exportJson(state);

  Future<void> importBackup(AppData d) async {
    await _repo.replaceAll(d);
    state = await _repo.loadAll();
  }

  /// بعد سحب بيانات من السحابة: نقرأ القاعدة من جديد.
  Future<void> reloadFromDb() async {
    state = await _repo.loadAll();
  }

  Future<void> resetAll() async {
    await _repo.wipe();
    state = const AppData();
  }
}

extension FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

/// نوع الطلعة من مفتاح العنصر: «outing:friends» أو طلعة منقولة ليوم بديل
/// «once:outing-friends-…».
OutingKind? outingKindOf(String key) {
  for (final k in OutingKind.values) {
    if (key == 'outing:${k.name}' || key.startsWith('once:outing-${k.name}-')) {
      return k;
    }
  }
  return null;
}
