import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../core/pickers.dart' show toLatinDigits;
import '../../core/theme.dart';
import '../../core/undo.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../settings/settings_screen.dart' show pushPage;
import 'sport_plan.dart';
import '../../core/app_sheet.dart';

// ---------------------------------------------------------------------------
// أوزان التمارين (اختياري): جولات × تكرار × وزن لكل تمرين في جلسة اليوم.
// تنحفظ في meta «sport.log.<اليوم>» كـ {التمرين: [جولات، تكرار، وزن×10]}.
// ---------------------------------------------------------------------------

const _prefix = 'sport.log.';

String sportLogKey(Day d) => '$_prefix${d.key}';

/// مجموعة تمرين: جولات، تكرار، والوزن بالكيلو (عشري).
class SetEntry {
  const SetEntry(this.sets, this.reps, this.kg);
  final int sets;
  final int reps;
  final double? kg;

  List<int> toJson() => [sets, reps, if (kg != null) (kg! * 10).round()];
  factory SetEntry.fromJson(List<dynamic> j) => SetEntry(
    (j[0] as num).toInt(),
    (j[1] as num).toInt(),
    j.length > 2 ? (j[2] as num) / 10 : null,
  );

  String get text =>
      nums('$sets×$reps${kg == null ? '' : ' · ${_kg(kg!)} كغ'}');
}

String _kg(double v) =>
    v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);

Map<String, SetEntry> sportLogOf(Map<String, String> meta, Day d) {
  final raw = meta[sportLogKey(d)];
  if (raw == null || raw.isEmpty) return {};
  try {
    final j = (jsonDecode(raw) as Map).cast<String, dynamic>();
    return {
      for (final e in j.entries)
        e.key: SetEntry.fromJson(e.value as List<dynamic>),
    };
  } catch (_) {
    return {};
  }
}

/// كل الأيام اللي فيها أوزان، من الأحدث.
List<(Day, Map<String, SetEntry>)> sportHistory(Map<String, String> meta) {
  final out = <(Day, Map<String, SetEntry>)>[];
  for (final k in meta.keys) {
    if (!k.startsWith(_prefix)) continue;
    final Day d;
    try {
      d = Day.parse(k.substring(_prefix.length));
    } catch (_) {
      continue;
    }
    final m = sportLogOf(meta, d);
    if (m.isNotEmpty) out.add((d, m));
  }
  out.sort((a, b) => b.$1.compareTo(a.$1));
  return out;
}

/// آخر مرة سجّلت فيها هذا التمرين قبل [d].
SetEntry? lastSet(Map<String, String> meta, String name, Day d) {
  for (final (day, m) in sportHistory(meta)) {
    if (!day.isBefore(d)) continue;
    final e = m[name];
    if (e != null) return e;
  }
  return null;
}

/// التمارين اللي لها جولات (مو الإحماء والتمدد).
List<String> loggableExercises(SportDay day) => [
  for (final e in day.items)
    if (RegExp(r'^\d+×\d+(-\d+)?$').hasMatch(e.$2)) e.$1,
];

/// ورقة «سجّل أوزانك»: لكل تمرين جولات وتكرار ووزن، معبّأة من آخر مرة.
Future<void> showSportLogSheet(
  BuildContext context,
  WidgetRef ref,
  SportDay day,
  Day d,
) async {
  final meta = ref.read(appDataProvider).meta;
  final names = loggableExercises(day);
  if (names.isEmpty) return;
  final today = sportLogOf(meta, d);
  final ctl = <String, List<TextEditingController>>{};
  for (final n in names) {
    final e = today[n] ?? lastSet(meta, n, d);
    final dose = day.items.firstWhere((x) => x.$1 == n).$2;
    final m = RegExp(r'(\d+)×(\d+)').firstMatch(dose);
    ctl[n] = [
      TextEditingController(text: '${e?.sets ?? m?.group(1) ?? 3}'),
      TextEditingController(text: '${e?.reps ?? m?.group(2) ?? 10}'),
      TextEditingController(text: e?.kg == null ? '' : _kg(e!.kg!)),
    ];
  }
  final snap = UndoSnap.take(context);
  final ok = await showAppSheet<bool>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final c = ctx.c;
      Widget num(TextEditingController t, String label, {bool dec = false}) =>
          Expanded(
            child: TextField(
              controller: t,
              textAlign: TextAlign.center,
              keyboardType: TextInputType.numberWithOptions(decimal: dec),
              inputFormatters: [
                dec
                    ? FilteringTextInputFormatter.allow(RegExp(r'[0-9.٫]'))
                    : FilteringTextInputFormatter.digitsOnly,
              ],
              decoration: InputDecoration(labelText: label, isDense: true),
            ),
          );
      return FormSheet(
        title: 'أوزان ${day.focus}',
        subtitle: 'اختياري. عبّيناها من آخر مرة',
        saveLabel: 'احفظ',
        onSave: () => Navigator.pop(ctx, true),
        children: [
          for (final n in names) ...[
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 4),
              child: Row(
                children: [
                  Expanded(child: Text(n, style: T.label)),
                  if (lastSet(meta, n, d) case final l?)
                    Text(
                      'آخر مرة ${l.text}',
                      style: T.micro.copyWith(color: c.muted),
                    ),
                ],
              ),
            ),
            Row(
              children: [
                num(ctl[n]![0], 'جولات'),
                const SizedBox(width: 8),
                num(ctl[n]![1], 'تكرار'),
                const SizedBox(width: 8),
                num(ctl[n]![2], 'وزن كغ', dec: true),
              ],
            ),
          ],
        ],
      );
    },
  );
  final out = <String, List<int>>{};
  if (ok == true) {
    for (final n in names) {
      final t = ctl[n]!;
      final s = int.tryParse(toLatinDigits(t[0].text));
      final r = int.tryParse(toLatinDigits(t[1].text));
      final w = double.tryParse(toLatinDigits(t[2].text).replaceAll('٫', '.'));
      if (s == null || r == null || s <= 0 || r <= 0) continue;
      out[n] = SetEntry(s, r, w).toJson();
    }
  }
  Future<void>.delayed(const Duration(seconds: 1), () {
    for (final l in ctl.values) {
      for (final t in l) {
        t.dispose();
      }
    }
  });
  if (ok != true || out.isEmpty) return;
  await ref
      .read(appDataProvider.notifier)
      .setMeta(sportLogKey(d), jsonEncode(out));
  if (context.mounted) undoToast(context, snap, 'انحفظت أوزانك');
}

/// صف في «سجلّاتي» يفتح صفحة الأوزان (إذا فيه شي مسجّل).
class SportLogRow extends ConsumerWidget {
  const SportLogRow({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final hist = sportHistory(ref.watch(appDataProvider.select((d) => d.meta)));
    if (hist.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: MCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        onTap: () => pushPage(context, const SportLogPage()),
        child: Row(
          children: [
            IconSquare(iconFor('sport')),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('أوزان التمارين', style: T.cardTitle),
                  Text(
                    nums(
                      '${hist.length} جلسة · آخرها ${fmtDayShort(hist.first.$1)}',
                    ),
                    style: T.meta.copyWith(color: c.muted),
                  ),
                ],
              ),
            ),
            EnterChevron(color: c.muted),
          ],
        ),
      ),
    );
  }
}

/// «أوزان التمارين»: لكل تمرين آخر قيمة وأعلى وزن وتاريخه.
class SportLogPage extends ConsumerWidget {
  const SportLogPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final hist = sportHistory(meta);
    final byName = <String, List<(Day, SetEntry)>>{};
    for (final (d, m) in hist) {
      for (final e in m.entries) {
        (byName[e.key] ??= []).add((d, e.value));
      }
    }
    return Scaffold(
      appBar: AppBar(title: const Text('أوزان التمارين')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
        children: [
          for (final e in byName.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: MCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(e.key, style: T.cardTitle),
                    const SizedBox(height: 4),
                    for (final (d, s) in e.value.take(6))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                fmtDayShort(d),
                                style: T.meta.copyWith(color: c.muted),
                              ),
                            ),
                            Text(s.text, style: T.meta),
                          ],
                        ),
                      ),
                    if (_best(e.value) case final b?)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          nums(
                            'أعلى وزن ${_kg(b.$2)} كغ · ${fmtDayShort(b.$1)}',
                          ),
                          style: T.micro.copyWith(color: c.good),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          Text(
            'أرقامك كما سجّلتها. تقدر تعدّل جلسة من بطاقتها في يومي.',
            textAlign: TextAlign.center,
            style: T.meta.copyWith(color: c.muted),
          ),
        ],
      ),
    );
  }

  (Day, double)? _best(List<(Day, SetEntry)> l) {
    (Day, double)? b;
    for (final (d, s) in l) {
      if (s.kg == null) continue;
      if (b == null || s.kg! > b.$2) b = (d, s.kg!);
    }
    return b;
  }
}
