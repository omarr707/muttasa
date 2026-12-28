import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/setting_row.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import 'alert_mode.dart';
import 'occasion.dart' show makeOccasion;
import 'remind_before.dart';
import '../../core/app_sheet.dart';

// ---------------------------------------------------------------------------
// «مرة وحدة أو تتكرر»: الأحداث والمناسبات والتذكيرات والمهام اللي تنضاف من
// «+» تقدر تتكرر كل أسبوع، كل أسبوعين، كل شهر، أو كل سنة.
// كل مرة بطاقة لحالها (تنعدل وتنحذف لحالها)، والسلسلة تولّد المرات الجاية
// أول بأول (أسابيع قدّام، أو المرة الجاية للشهري والسنوي).
// ---------------------------------------------------------------------------

enum Repeat { once, weekly, biweekly, monthly, yearly }

extension RepeatLabel on Repeat {
  String get label => switch (this) {
    Repeat.once => 'مرة وحدة',
    Repeat.weekly => 'كل أسبوع',
    Repeat.biweekly => 'كل أسبوعين',
    Repeat.monthly => 'كل شهر',
    Repeat.yearly => 'كل سنة',
  };

  /// كم يوم قدّام نولّد.
  int get horizon => switch (this) {
    Repeat.once => 0,
    Repeat.weekly => 42,
    Repeat.biweekly => 56,
    Repeat.monthly => 62,
    Repeat.yearly => 370,
  };
}

/// التكرار ومعه أيامه: «كل خميس»، «كل خميس وجمعة»، «كل شهر، يوم 2».
class RepeatChoice {
  const RepeatChoice(this.repeat, [this.days = const {}]);
  static const once = RepeatChoice(Repeat.once);
  final Repeat repeat;

  /// أيام الأسبوع لـ«كل أسبوع». فاضية = نفس يوم البداية.
  final Set<int> days;

  bool get isOnce => repeat == Repeat.once;

  /// الاسم باليوم نفسه، على حسب يوم البداية [from].
  String labelFor(Day from) => switch (repeat) {
    Repeat.once => repeat.label,
    Repeat.weekly => _weekly(days.isEmpty ? {from.weekday} : days),
    Repeat.biweekly => '${repeat.label}، ${arabicWeekdays[from.weekday]}',
    Repeat.monthly => '${repeat.label}، يوم ${from.day}',
    Repeat.yearly => '${repeat.label}، ${fmtDayShort(from)}',
  };

  static String _weekly(Set<int> days) {
    if (days.length == 7) return 'كل يوم';
    return 'كل ${[for (final d in weekOrder)
      if (days.contains(d)) arabicWeekdays[d]!.replaceFirst(RegExp('^ال'), '')].join(' و')}';
  }

  /// أول يوم من [from] يطابق الأيام المختارة.
  Day firstOn(Day from) {
    if (repeat != Repeat.weekly || days.isEmpty) return from;
    var d = from;
    while (!days.contains(d.weekday)) {
      d = d.next;
    }
    return d;
  }

  /// غيّرت يوم البداية ليوم برّا الأيام المختارة: التكرار يتبع اليوم الجديد.
  RepeatChoice movedTo(Day d) =>
      repeat != Repeat.weekly || days.isEmpty || days.contains(d.weekday)
      ? this
      : RepeatChoice(repeat, {d.weekday});
}

/// ورقة «يتكرر؟»: مرة وحدة، كل أسبوع (وتختار أيامه)، أسبوعين، شهر، سنة.
Future<RepeatChoice?> pickRepeat(
  BuildContext context, {
  required RepeatChoice initial,
  required Day date,
  String title = 'يتكرر؟',
}) => editInSheet<RepeatChoice>(
  context,
  title: title,
  initial: initial.repeat == Repeat.weekly && initial.days.isEmpty
      ? RepeatChoice(Repeat.weekly, {date.weekday})
      : initial,
  canSave: (v) => v.repeat != Repeat.weekly || v.days.isNotEmpty,
  button: (v) => v.repeat == Repeat.weekly && v.days.isEmpty
      ? 'اختر يوم'
      : nums('تمّ · ${v.labelFor(date)}'),
  builder: (ctx, v, set) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ChoiceChips<Repeat>(
        values: Repeat.values,
        label: (r) => r.label,
        selected: (r) => r == v.repeat,
        onSelected: (r) => set(
          r == Repeat.weekly
              ? RepeatChoice(r, v.days.isEmpty ? {date.weekday} : v.days)
              : RepeatChoice(r),
        ),
      ),
      if (v.repeat == Repeat.weekly) ...[
        const FieldLabel('أي يوم؟'),
        WeekdayPicker(
          selected: v.days,
          onChanged: (d) => set(RepeatChoice(Repeat.weekly, d)),
        ),
        const SizedBox(height: 6),
        Text(
          'تقدر تختار أكثر من يوم.',
          style: T.micro.copyWith(
            color: ctx.c.muted,
            fontWeight: FontWeight.w400,
          ),
        ),
      ],
    ],
  ),
);

/// المرة اللي بعد [d] (الشهري بنفس اليوم، ولو الشهر أقصر آخر يوم فيه).
Day nextRepeat(Day d, Repeat r, Day anchor, [Set<int> days = const {}]) {
  switch (r) {
    case Repeat.once:
      return d;
    case Repeat.weekly:
      if (days.isEmpty) return d.add(7);
      return RepeatChoice(r, days).firstOn(d.next);
    case Repeat.biweekly:
      return d.add(14);
    case Repeat.monthly:
      final m = d.month == 12 ? 1 : d.month + 1;
      final y = d.month == 12 ? d.year + 1 : d.year;
      return Day(y, m, anchor.day.clamp(1, _daysIn(y, m)));
    case Repeat.yearly:
      return Day(
        d.year + 1,
        anchor.month,
        anchor.day.clamp(1, _daysIn(d.year + 1, anchor.month)),
      );
  }
}

int _daysIn(int y, int m) => DateTime.utc(y, m + 1, 0).day;

String seriesKey(String sid) => 'series.$sid';

/// رابط المرة بسلسلتها.
String seriesOfKey(String oneOffId) => 'series.of.$oneOffId';

/// منشئ المرة حسب نوع السلسلة: يرجع id البطاقة الأساسية.
typedef SeriesMaker =
    Future<String> Function(WidgetRef ref, Map<String, dynamic> j, Day date);

const _makers = <String, SeriesMaker>{
  'oneoff': _makeOneOff,
  'occ': makeOccasion,
};

/// سلسلة جديدة: تنشئ أول مرة في [from] وتكمّل للأمام.
Future<String> startSeries(
  WidgetRef ref, {
  required String kind,
  required RepeatChoice repeat,
  required Day from,
  required Map<String, dynamic> payload,
  String? firstId,
}) async {
  final sid = newId();
  final start = firstId == null ? repeat.firstOn(from) : from;
  if (firstId != null) {
    await ref.read(appDataProvider.notifier).setMeta(seriesOfKey(firstId), sid);
  }
  await ref
      .read(appDataProvider.notifier)
      .setMeta(
        seriesKey(sid),
        jsonEncode({
          'k': kind,
          'r': repeat.repeat.name,
          if (repeat.days.isNotEmpty) 'd': repeat.days.toList(),
          'a': start.key,
          'last': firstId == null ? null : start.key,
          'p': payload,
        }),
      );
  await extendSeries(ref, only: sid);
  return sid;
}

/// قالب بطاقة لمرة (بدون id والتاريخ) مع تنبيهها وتذكير قبلها.
Map<String, dynamic> oneOffPayload(
  OneOff o, {
  AlertMode alert = AlertMode.notify,
  int before = 0,
}) => {...o.toJson()..remove('id'), 'alert': alert.name, 'before': before};

Future<String> _makeOneOff(
  WidgetRef ref,
  Map<String, dynamic> j,
  Day date,
) async {
  final o = OneOff.fromJson(
    {...j, 'id': newId(), 'date': date.key}
      ..removeWhere((k, _) => k == 'alert' || k == 'before'),
  );
  await ref.read(appDataProvider.notifier).addOneOff(o);
  final alert = AlertMode.values.asNameMap()[j['alert']] ?? AlertMode.notify;
  if (alert != AlertMode.notify) await setAlertMode(ref, o.itemKey, alert);
  final before = (j['before'] as num?)?.toInt() ?? 0;
  if (before > 0) await setBeforeDays(ref, beforeKeyForOneOff(o.id), before);
  return o.id;
}

/// يولّد المرات الجاية لكل السلاسل (عند فتح التطبيق، وبعد الإنشاء).
Future<void> extendSeries(WidgetRef ref, {String? only}) async {
  final today = ref.read(todayProvider);
  final ctrl = ref.read(appDataProvider.notifier);
  final meta = ref.read(appDataProvider).meta;
  for (final k in meta.keys.toList()) {
    if (!k.startsWith('series.') || k.startsWith('series.of.')) continue;
    final sid = k.substring('series.'.length);
    if (only != null && sid != only) continue;
    final j = _json(ref.read(appDataProvider).meta[k]);
    if (j == null) continue;
    final r = Repeat.values.asNameMap()[j['r']] ?? Repeat.once;
    final maker = _makers[j['k']];
    if (r == Repeat.once || maker == null) continue;
    final days = _daysOf(j);
    final anchor = Day.parse(j['a'] as String);
    final lastKey = j['last'] as String?;
    var next = lastKey == null
        ? anchor
        : nextRepeat(Day.parse(lastKey), r, anchor, days);
    // ما نولّد اللي فات (لو التطبيق انقفل فترة طويلة).
    while (next.isBefore(today)) {
      next = nextRepeat(next, r, anchor, days);
    }
    var last = lastKey;
    var n = 0;
    while (!next.isAfter(today.add(r.horizon)) && n < 60) {
      final id = await maker(
        ref,
        (j['p'] as Map).cast<String, dynamic>(),
        next,
      );
      await ctrl.setMeta(seriesOfKey(id), sid);
      last = next.key;
      next = nextRepeat(next, r, anchor, days);
      n++;
    }
    if (last != lastKey) {
      await ctrl.setMeta(k, jsonEncode({...j, 'last': last}));
    }
  }
}

/// السلسلة اللي تنتمي لها البطاقة (لو فيه).
({String sid, RepeatChoice repeat})? seriesOf(
  Map<String, String> meta,
  String oneOffId,
) {
  final sid = meta[seriesOfKey(oneOffId)];
  if (sid == null) return null;
  final j = _json(meta[seriesKey(sid)]);
  if (j == null) return null;
  return (
    sid: sid,
    repeat: RepeatChoice(
      Repeat.values.asNameMap()[j['r']] ?? Repeat.once,
      _daysOf(j),
    ),
  );
}

/// يوقف السلسلة ويحذف مراتها من [from] وبعد. [remove] يحذف البطاقة ومتعلقاتها.
Future<void> stopSeries(
  WidgetRef ref,
  String sid, {
  required Day from,
  required Future<void> Function(String oneOffId) remove,
}) async {
  final ctrl = ref.read(appDataProvider.notifier);
  final data = ref.read(appDataProvider);
  for (final e in data.meta.entries.toList()) {
    if (!e.key.startsWith('series.of.') || e.value != sid) continue;
    final id = e.key.substring('series.of.'.length);
    final o = data.oneOffs.where((x) => x.id == id).firstOrNull;
    if (o != null && o.date.isBefore(from)) continue;
    await remove(id);
    await ctrl.deleteMeta(e.key);
  }
  await ctrl.deleteMeta(seriesKey(sid));
}

/// «احذفها» من ورقة البند: لو تتكرر نسأل هذي بس ولا كلها.
Future<void> deleteMaybeSeries(
  BuildContext context,
  WidgetRef ref,
  String id, {
  Future<void> Function(String id)? remove,
}) async {
  final rm = remove ?? (x) => removeOneOff(ref, x);
  final s = seriesOf(ref.read(appDataProvider).meta, id);
  if (s == null) return rm(id);
  final all = await askSeriesScope(context, 'حذف');
  if (all == null) return;
  if (!all) {
    await ref.read(appDataProvider.notifier).deleteMeta(seriesOfKey(id));
    return rm(id);
  }
  final o = ref.read(appDataProvider).oneOffs.where((x) => x.id == id);
  await stopSeries(
    ref,
    s.sid,
    from: o.isEmpty ? ref.read(todayProvider) : o.first.date,
    remove: rm,
  );
}

/// حذف بطاقة عادية ومتعلقاتها.
Future<void> removeOneOff(WidgetRef ref, String id) async {
  final ctrl = ref.read(appDataProvider.notifier);
  await ctrl.deleteOneOff(id);
  await ctrl.deleteMeta(beforeKeyForOneOff(id));
}

Set<int> _daysOf(Map<String, dynamic> j) => {
  for (final d in (j['d'] as List?) ?? const []) (d as num).toInt(),
};

Map<String, dynamic>? _json(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  try {
    return (jsonDecode(raw) as Map).cast<String, dynamic>();
  } catch (_) {
    return null;
  }
}

/// «هذي بس ولا كلها؟» عند حذف مرة من سلسلة. null = تراجع.
Future<bool?> askSeriesScope(BuildContext context, String what) =>
    showAppSheet<bool>(
      useRootNavigator: true,
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SheetHeader(what, subtitle: 'هذي تتكرر'),
            ListTile(
              leading: const Icon(Icons.event_busy_outlined),
              title: const Text('هذي المرة بس'),
              onTap: () => Navigator.pop(ctx, false),
            ),
            ListTile(
              leading: const Icon(Icons.event_repeat_outlined),
              title: const Text('هذي وكل اللي بعدها'),
              onTap: () => Navigator.pop(ctx, true),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
