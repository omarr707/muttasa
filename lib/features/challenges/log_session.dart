import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/app_sheet.dart';
import '../../core/pickers.dart';
import '../../core/theme.dart';
import '../../core/undo.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../day/amount_log.dart' show logUnitKey, quranLastPageKey;
import '../day/water_sheet.dart' show showWaterSheet;
import 'challenges.dart';

// ---------------------------------------------------------------------------
// «سجّل جلسة» من التحدي ومن «عاداتي»: نفس السجل اللي يكتبه «يومي»، فينحسب
// مرة وحدة في كل مكان. لو سجّلت قبل اليوم، الجديد يزيد عليه.
// ---------------------------------------------------------------------------

/// آخر صفحة وصلت لها في كتابك: عندك أنت بس، ما تروح لأي مجموعة.
const readPositionKey = 'read.pos';

/// كيف يتسجّل هالنشاط؟
enum LogWay {
  /// كمية: دقايق أو صفحات.
  amount,

  /// «تمّ» بلمسة.
  done,

  /// ورقة الماء.
  water,

  /// ينحسب لحاله (النوم، الصلاة، الصيام): مكانه «يومي».
  auto,
}

LogWay logWayOf(String src, ChallengeUnit? unit) => switch (src) {
  'water' => LogWay.water,
  'sleep' || 'prayer' || 'fast' => LogWay.auto,
  _ when unit == ChallengeUnit.minutes || unit == ChallengeUnit.pages =>
    LogWay.amount,
  _ => LogWay.done,
};

/// اسم الزر: «سجّل مشيك»، «سجّل قراءتك»، «تمّ».
String logActionOf(String src, ChallengeUnit? unit, {bool met = false}) {
  final way = logWayOf(src, unit);
  if (way == LogWay.auto) return 'سجّل';
  if (way == LogWay.done) return src.startsWith('quit:') ? 'يوم نظيف' : 'تمّ';
  if (met) return 'سجّل زيادة';
  return switch (src) {
    'habit:walk' => 'سجّل مشيك',
    'habit:read' => 'سجّل قراءتك',
    'quran:wird' => 'سجّل وردك',
    'water' => 'سجّل ماءك',
    _ => unit == ChallengeUnit.pages ? 'سجّل الصفحات' : 'سجّل المدة',
  };
}

/// جلسات النشاط في يوم [d]: من روتينك، ومعها الإضافية اللي في الجدول.
List<PlanItem> sessionItemsOf(WidgetRef ref, Day d, String src) {
  final extra = {
    for (final o in ref.read(appDataProvider).oneOffs)
      if (o.habitKey == src && o.date == d) o.itemKey,
  };
  return [
    for (final i in ref.read(dayPlanProvider(d)).items)
      if (i.ruleKey == src ||
          i.key.split('#').first == src ||
          extra.contains(i.key))
        i,
  ];
}

/// عنصر اليوم لهالنشاط: اللي ما تسجّل أول، وإلا آخر واحد.
PlanItem? _todayItem(WidgetRef ref, Day today, String src) {
  final mine = sessionItemsOf(ref, today, src);
  return mine.where((i) => !i.isDoneLike).firstOrNull ?? mine.lastOrNull;
}

/// المسجّل قبل. «تمّ» بدون رقم = [full] (الهدف كامل)، فالزيادة تنضاف عليه.
int _pagesOrValue(ItemLog? l, int full) => l == null
    ? 0
    : l.value == null
    ? full
    : l.value2 != null
    ? (l.value2! - l.value! + 1).clamp(0, 9999)
    : l.value!;

/// يكتب جلسة اليوم: على بطاقتها في «يومي»، أو جلسة جديدة بوقتها الحين لو
/// ما هي في جدول اليوم. [amount] null = «تمّ» بدون رقم.
/// [day] يوم سابق من «عاداتي»، و[replace] تصحيح: الرقم بدل المسجّل.
Future<void> writeSession(
  WidgetRef ref, {
  required String src,
  required String title,
  required String icon,
  ChallengeUnit? unit,
  int? amount,
  int? position,
  num? target,
  Day? day,
  bool replace = false,
}) async {
  final Day today = day ?? ref.read(todayProvider);
  final past = today.isBefore(ref.read(todayProvider));
  final now = ref.read(nowMinuteProvider);
  final ctrl = ref.read(appDataProvider.notifier);
  if (src.startsWith('quit:')) {
    final q = ref
        .read(appDataProvider)
        .quits
        .where((q) => 'quit:${q.id}' == src)
        .firstOrNull;
    if (q != null) await ctrl.checkInQuit(q, today, clean: true);
    return;
  }
  var item = _todayItem(ref, today, src);
  if (item == null) {
    // مو في جدول اليوم: جلسة بوقتها الحين، تطلع في «يومي» وتنحسب للعادة.
    final dur = unit == ChallengeUnit.minutes && amount != null
        ? amount.clamp(5, 240)
        : 15;
    final o = OneOff(
      id: newId(),
      kind: OneOffKind.habitSession,
      title: title,
      date: today,
      // يوم سابق: ما نعرف الساعة، نحطها المغرب ويقدر يغيّرها.
      start: past ? 18 * 60 : (now - dur).clamp(0, minutesPerDay - dur),
      duration: dur,
      habitKey: src,
      icon: icon,
    );
    await ctrl.addOneOff(o);
    item = ref.read(dayPlanProvider(today)).byKey(o.itemKey);
    if (item == null) return;
  }
  // التصحيح ما يغيّر ساعة التسجيل، واليوم السابق ينحسب بوقت جلسته.
  final at = replace && item.log?.doneAt != null
      ? item.log!.doneAt!
      : past
      ? item.end
      : now;
  if (amount == null) {
    await ctrl.markDone(today, item, at: at);
    return;
  }
  final log = item.isDoneLike ? item.log : null;
  final full =
      (target ?? (unit == ChallengeUnit.minutes ? item.end - item.start : 0))
          .round();
  final quran = src.startsWith('quran');
  if (unit == ChallengeUnit.pages && (quran || item.pagesFrom != null)) {
    // بنطاق صفحات: «كم قرأت» تزيد النطاق، و«وين وصلت» تنقله.
    final cap = quran ? 604 : 9999;
    final total = (replace ? 0 : _pagesOrValue(log, full)) + amount;
    final last =
        int.tryParse(ref.read(appDataProvider).meta[quranLastPageKey] ?? '') ??
        0;
    var from =
        (log?.value2 != null ? log!.value : null) ??
        item.pagesFrom ??
        (last >= 604 ? 1 : last + 1);
    var to = from + total - 1;
    if (position != null) {
      to = position;
      from = to - total + 1;
    }
    to = to.clamp(1, cap);
    from = from.clamp(1, to);
    await ctrl.markDone(today, item, at: at, value: from, value2: to);
    // تسجيل يوم سابق ما يرجّع ورد اليوم لورا.
    if (quran && (!past || to > last)) {
      await ctrl.setMeta(quranLastPageKey, '$to');
    }
  } else {
    await ctrl.markDone(
      today,
      item,
      at: at,
      value: (replace ? 0 : _pagesOrValue(log, full)) + amount,
    );
  }
  if (position != null && !quran) {
    await ctrl.setMeta(readPositionKey, '$position');
  }
  await ctrl.setMeta(
    logUnitKey(src),
    unit == ChallengeUnit.pages ? 'صفحة' : 'دقيقة',
  );
}

String _unitWord(ChallengeUnit u, int n) => switch (u) {
  ChallengeUnit.pages => n >= 3 && n <= 10 ? 'صفحات' : 'صفحة',
  _ => n >= 3 && n <= 10 ? 'دقايق' : 'دقيقة',
};

/// «12 من 30 دقيقة اليوم»، أو «12 دقيقة اليوم» بدون هدف.
String todayAmountText(num a, num? target, ChallengeUnit u) {
  if (target == null) return nums('${amountPlain(a)} ${_word(u, a)} اليوم');
  return nums(
    '${amountPlain(a)} من ${amountPlain(target)} ${_word(u, target)} اليوم',
  );
}

/// «30 دقيقة».
String amountWithUnit(num a, ChallengeUnit u) =>
    nums('${amountPlain(a)} ${_word(u, a)}');

String _word(ChallengeUnit u, num n) => switch (u) {
  ChallengeUnit.minutes || ChallengeUnit.pages => _unitWord(u, n.round()),
  _ => u.few != null && n >= 3 && n <= 10 ? u.few! : u.word,
};

String amountPlain(num v) {
  final n = (v * 10).round() / 10;
  return n == n.roundToDouble() ? '${n.toInt()}' : '$n';
}

/// زر التسجيل: يفتح المناسب، ويقول وش تغيّر بالضبط، ومعه «تراجع».
Future<void> logSession(
  BuildContext context,
  WidgetRef ref, {
  required String src,
  required String title,
  required String icon,
  ChallengeUnit? unit,
  num? target,
  Day? day,
  bool replace = false,
  bool less = false,
}) async {
  final Day today = day ?? ref.read(todayProvider);
  final past = today.isBefore(ref.read(todayProvider));
  final when = past ? 'يوم ${arabicWeekdays[today.weekday]}' : 'اليوم';
  switch (logWayOf(src, unit)) {
    case LogWay.water:
      return showWaterSheet(context, ref, today);
    case LogWay.auto:
      GoRouter.of(context).go('/day');
      return;
    case LogWay.done:
      final already = amountOnDay(ref.read(appDataProvider), src, null, today);
      if (already != null) {
        toast(context, '$title: مسجّلة $when من قبل.');
        return;
      }
      final snap = UndoSnap.take(context);
      await writeSession(ref, src: src, title: title, icon: icon, day: day);
      if (!context.mounted) return;
      undoToast(context, snap, '$title: تمّت $when.${_weekLine(ref, src)}');
    case LogWay.amount:
      final had = amountOnDay(ref.read(appDataProvider), src, unit, today);
      // «تمّ» بدون رقم: كأنه الهدف كامل.
      final already = had == 0 ? (target ?? 0) : (had ?? 0);
      final r = await showAppSheet<(int, int?)>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        builder: (_) => _LogSheet(
          src: src,
          title: title,
          unit: unit!,
          target: target,
          already: already,
          replace: replace,
          less: less,
          when: past ? fmtDayLong(today) : null,
          lastPosition: int.tryParse(
            ref.read(appDataProvider).meta[readPositionKey] ?? '',
          ),
        ),
      );
      if (r == null || !context.mounted) return;
      final snap = UndoSnap.take(context);
      await writeSession(
        ref,
        src: src,
        title: title,
        icon: icon,
        unit: unit,
        amount: r.$1,
        position: r.$2,
        target: target,
        day: day,
        replace: replace,
      );
      if (!context.mounted) return;
      if (past || replace) {
        final v = amountOnDay(ref.read(appDataProvider), src, unit, today) ?? 0;
        undoToast(
          context,
          snap,
          '$title: ${amountWithUnit(v, unit!)} $when.${_weekLine(ref, src)}',
        );
        return;
      }
      final data = ref.read(appDataProvider);
      final now = amountOnDay(data, src, unit, today) ?? 0;
      final full = target != null && now >= target;
      final running = challengesOf(
        data.meta,
      ).any((c) => c.src == src && !c.overOn(today));
      undoToast(
        context,
        snap,
        [
          full
              ? '$title: كمّلت هدف اليوم.'
              : '$title: صار ${todayAmountText(now, target, unit!)}.',
          _weekLine(ref, src).trim(),
          // لو كمّل يوم التحدي، undoToast يضيف سطره بالعدد.
          if (running && snap.challengeNews().isEmpty) 'وتحدّث التحدي معها.',
        ].where((s) => s.isNotEmpty).join(' '),
      );
  }
}

/// « صارت 2 من 3 هالأسبوع.» لو النشاط عادة في روتينك.
String _weekLine(WidgetRef ref, String src) {
  final today = ref.read(todayProvider);
  final engine = ref.read(engineProvider);
  final rule = engine
      .rulesOn(today)
      .where((r) => r.key == src && r.config is FlexConfig)
      .firstOrNull;
  if (rule == null) return '';
  final w = habitWeek(engine, rule, today);
  return ' صارت ${fmtCount(w.done, w.target)} هالأسبوع.';
}

class _LogSheet extends StatefulWidget {
  const _LogSheet({
    required this.src,
    required this.title,
    required this.unit,
    required this.target,
    required this.already,
    this.lastPosition,
    this.replace = false,
    this.less = false,
    this.when,
  });

  /// تصحيح المسجّل بدل الزيادة عليه.
  final bool replace;

  /// «أقل من المطلوب»: نبدأ من نص الباقي بدل الكامل.
  final bool less;

  /// يوم سابق: «الأحد 27 ديسمبر».
  final String? when;
  final String src;
  final String title;
  final ChallengeUnit unit;
  final num? target;
  final num already;
  final int? lastPosition;
  @override
  State<_LogSheet> createState() => _LogSheetState();
}

class _LogSheetState extends State<_LogSheet> {
  bool get _pages => widget.unit == ChallengeUnit.pages;
  bool get _reading =>
      _pages &&
      !widget.replace &&
      widget.when == null &&
      !widget.src.startsWith('quran');
  late final List<int> _quick = widget.src.startsWith('quran')
      ? const [1, 2, 4, 5]
      : _pages
      ? const [3, 5, 10, 15]
      : const [10, 15, 20, 30];
  late int _v = _start();
  final _pos = TextEditingController();

  int _start() {
    if (widget.replace && widget.already >= 1) return widget.already.round();
    final t = widget.target;
    if (t != null) {
      final left = (t - widget.already).ceil();
      if (widget.less && left > 1) {
        final half = left ~/ 2;
        return _pages || half < 5 ? half : half - half % 5;
      }
      if (left > 0 && left <= 180) return left;
    }
    return _quick[1];
  }

  @override
  void dispose() {
    _pos.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final after = widget.already + _v;
    return FormSheet(
      title: widget.replace
          ? 'عدّل ${widget.title}'
          : _pages
          ? 'كم قرأت؟'
          : 'سجّل ${widget.title}',
      subtitle: [
        ?widget.when,
        if (widget.already > 0 && !widget.replace)
          widget.when == null
              ? 'مسجّل لك ${todayAmountText(widget.already, null, widget.unit)}'
              : 'مسجّل لك ${amountWithUnit(widget.already, widget.unit)}',
      ].join(' · ').ifEmpty,
      saveLabel: widget.replace ? 'احفظ' : 'سجّل',
      onSave: () => Navigator.pop(context, (
        _v,
        _reading ? int.tryParse(toLatinDigits(_pos.text.trim())) : null,
      )),
      children: [
        NumberStepper(
          value: _v,
          min: 1,
          step: _pages ? 1 : 5,
          unit: _unitWord(widget.unit, _v),
          onChanged: (v) => setState(() => _v = v.toInt().clamp(1, 999)),
        ),
        const SizedBox(height: 8),
        OptionGrid(
          columns: 4,
          children: [
            for (final n in _quick)
              OptionTile(
                label: nums('$n'),
                selected: n == _v,
                onTap: () => setState(() => _v = n),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (!widget.replace && widget.when == null)
          Text(
            'يصير ${todayAmountText(after, widget.target, widget.unit)}',
            textAlign: TextAlign.center,
            style: T.body.copyWith(color: c.ink2),
          ),
        if (_reading) ...[
          const FieldLabel('وصلت صفحة كم؟ (اختياري)'),
          TextField(
            controller: _pos,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              hintText: widget.lastPosition == null
                  ? 'رقم الصفحة'
                  : nums('آخر مرة: ${widget.lastPosition}'),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(Icons.lock_outline, size: 14, color: c.muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'لك أنت بس. اللي يوصل للمجموعة إنك كمّلت اليوم أو لا.',
                  style: T.meta.copyWith(color: c.muted),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

extension on String {
  String? get ifEmpty => isEmpty ? null : this;
}
