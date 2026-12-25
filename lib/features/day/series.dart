import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/pickers.dart';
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

/// المرة اللي بعد [d] (الشهري بنفس اليوم، ولو الشهر أقصر آخر يوم فيه).
Day nextRepeat(Day d, Repeat r, Day anchor) {
  switch (r) {
    case Repeat.once:
      return d;
    case Repeat.weekly:
      return d.add(7);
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
  required Repeat repeat,
  required Day from,
  required Map<String, dynamic> payload,
  String? firstId,
}) async {
  final sid = newId();
  if (firstId != null) {
    await ref.read(appDataProvider.notifier).setMeta(seriesOfKey(firstId), sid);
  }
  await ref
      .read(appDataProvider.notifier)
      .setMeta(
        seriesKey(sid),
        jsonEncode({
          'k': kind,
          'r': repeat.name,
          'a': from.key,
          'last': firstId == null ? null : from.key,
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
    final anchor = Day.parse(j['a'] as String);
    final lastKey = j['last'] as String?;
    var next = lastKey == null
        ? anchor
        : nextRepeat(Day.parse(lastKey), r, anchor);
    // ما نولّد اللي فات (لو التطبيق انقفل فترة طويلة).
    while (next.isBefore(today)) {
      next = nextRepeat(next, r, anchor);
    }
    var last = lastKey;
    var n = 0;
    while (!next.isAfter(today.add(r.horizon)) && n < 30) {
      final id = await maker(
        ref,
        (j['p'] as Map).cast<String, dynamic>(),
        next,
      );
      await ctrl.setMeta(seriesOfKey(id), sid);
      last = next.key;
      next = nextRepeat(next, r, anchor);
      n++;
    }
    if (last != lastKey) {
      await ctrl.setMeta(k, jsonEncode({...j, 'last': last}));
    }
  }
}

/// السلسلة اللي تنتمي لها البطاقة (لو فيه).
({String sid, Repeat repeat})? seriesOf(
  Map<String, String> meta,
  String oneOffId,
) {
  final sid = meta[seriesOfKey(oneOffId)];
  if (sid == null) return null;
  final j = _json(meta[seriesKey(sid)]);
  if (j == null) return null;
  return (sid: sid, repeat: Repeat.values.asNameMap()[j['r']] ?? Repeat.once);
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

Map<String, dynamic>? _json(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  try {
    return (jsonDecode(raw) as Map).cast<String, dynamic>();
  } catch (_) {
    return null;
  }
}

/// «يتكرر؟»: مرة وحدة أو كل أسبوع/أسبوعين/شهر/سنة.
class RepeatField extends StatelessWidget {
  const RepeatField({
    super.key,
    required this.value,
    required this.onChanged,
    this.label = 'يتكرر؟',
  });
  final Repeat value;
  final ValueChanged<Repeat> onChanged;
  final String label;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FieldLabel(label),
      OptionGrid(
        columns: 3,
        children: [
          for (final r in Repeat.values)
            OptionTile(
              label: r.label,
              selected: value == r,
              onTap: () => onChanged(r),
            ),
        ],
      ),
    ],
  );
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
