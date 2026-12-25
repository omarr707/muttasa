import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/undo.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../car/car_model.dart';
import '../day/meals.dart' show mealKey, snacksOf;
import '../day/sleep_log.dart' show editWake, sleepLogOf;
import '../day/water_sheet.dart' show showWaterSheet;
import '../night/day_review.dart' show moodFaces, moodKey, moodLabels;
import '../shop/shop_model.dart';
import '../shop/shop_page.dart' show showShopSpendEdit;
import 'logs.dart';
import '../../core/app_sheet.dart';

// ---------------------------------------------------------------------------
// تصحيح السجلات اللي ما تجي من بطاقة يومي (الماء، النوم، الدوام، السيارة،
// التسوق، المزاج، الأكل، أدوية «صار شي»). كل صف في صفحة السجل يفتح هنا
// (المنهجية: القاعدة 5)، والحذف دايمًا معه «تراجع».
// ---------------------------------------------------------------------------

/// اللي يفتحه الضغط على صف يوم [d] في سلسلة [s]، أو null لو ما فيه شي.
VoidCallback? metaEditOf(
  BuildContext context,
  WidgetRef ref,
  LogSeries s,
  Day d,
) {
  final data = ref.read(appDataProvider);
  final meta = data.meta;
  switch (s.id) {
    case 'water':
      return () => showWaterSheet(context, ref, d);
    case 'sleep':
      if (sleepLogOf(meta, d)?.complete != true) return null;
      return () => _entries(context, 'النوم · ${fmtDayShort(d)}', [
        _Entry(
          'وقت الصحيان',
          editTime: (ctx) => editWake(ctx, ref, d),
          delete: (ctrl) => ctrl.deleteMeta('sleep.n.${d.key}'),
        ),
      ]);
    case 'work':
      return () => _entries(context, 'الدوام · ${fmtDayShort(d)}', [
        for (final (k, label) in [
          (workArriveKey, 'وصلت'),
          (workLeaveKey, 'طلعت'),
        ])
          if (data.overrides[recordKey(d, k)]?.start case final at?)
            _Entry(
              '$label ${fmtTime(at)}',
              editTime: (ctx) async {
                final m = await pickTime(
                  ctx,
                  initial: at,
                  title: '$label متى؟',
                );
                if (m == null) return;
                final o = data.overrides[recordKey(d, k)]!;
                await ref
                    .read(appDataProvider.notifier)
                    .setOverride(
                      DayOverride(
                        date: d,
                        itemKey: k,
                        start: m,
                        reason: o.reason,
                      ),
                    );
              },
              delete: (ctrl) => ctrl.clearOverride(d, k),
            ),
      ]);
    case 'mood':
      return () => _moodSheet(context, ref, d);
    case 'shop':
      final spends = [
        for (final x in shopSpendsOf(meta))
          if (x.date == d) x,
      ];
      if (spends.isEmpty) return null;
      if (spends.length == 1) {
        return () => showShopSpendEdit(context, ref, spends.single);
      }
      final lists = {for (final l in shopListsOf(meta)) l.id: l.title};
      return () => _entries(context, 'التسوّق · ${fmtDayShort(d)}', [
        for (final x in spends)
          _Entry(
            [
              lists[x.list] ?? 'تسوّق',
              if (x.amount != null) money(x.amount!),
            ].join(' · '),
            open: (ctx) => showShopSpendEdit(ctx, ref, x),
          ),
      ]);
    case 'car':
      final entries = [
        for (final e in carLogOf(meta))
          if (e.date == d) e,
      ];
      if (entries.isEmpty) return null;
      return () => _entries(context, 'السيارة · ${fmtDayShort(d)}', [
        for (final e in entries)
          _Entry(
            [
              e.title,
              if (e.cost != null) nums('${fmtThousands(e.cost!)} ر.س'),
            ].join(' · '),
            editTime: (ctx) async {
              final m = await pickTime(ctx, initial: e.at, title: 'متى؟');
              if (m != null) await _putCar(ref, e, at: m);
            },
            delete: (_) => _putCar(ref, e, remove: true),
          ),
      ]);
    case 'food':
      final out = <_Entry>[];
      for (final (item, label) in const [
        ('meal:breakfast', 'الفطور'),
        ('meal:lunch', 'الغداء'),
        ('meal:dinner', 'العشاء'),
      ]) {
        if (meta[mealKey(d, item)] case final v? when v.isNotEmpty) {
          out.add(
            _Entry(label, delete: (ctrl) => ctrl.deleteMeta(mealKey(d, item))),
          );
        }
      }
      final snacks = snacksOf(meta, d);
      for (final (i, (m, t)) in snacks.indexed) {
        out.add(
          _Entry(
            '$t · ${fmtTime(m)}',
            editTime: (ctx) async {
              final at = await pickTime(ctx, initial: m, title: 'متى؟');
              if (at != null) await _putSnack(ref, d, i, at: at);
            },
            delete: (_) => _putSnack(ref, d, i, remove: true),
          ),
        );
      }
      if (out.isEmpty) return null;
      return () => _entries(context, 'الأكل · ${fmtDayShort(d)}', out);
  }
  if (s.id.startsWith('pmed:')) {
    final name = s.id.substring(5);
    final ones = [
      for (final o in data.oneOffs)
        if (o.date == d && o.note == 'sudden:med' && o.title == 'دواء · $name')
          o,
    ];
    if (ones.isEmpty) return null;
    return () => _entries(context, '$name · ${fmtDayShort(d)}', [
      for (final o in ones)
        _Entry(
          fmtTime(o.start ?? 0),
          editTime: (ctx) async {
            final m = await pickTime(ctx, initial: o.start ?? 0, title: 'متى؟');
            if (m != null) {
              await ref
                  .read(appDataProvider.notifier)
                  .updateOneOff(OneOff.fromJson({...o.toJson(), 'start': m}));
            }
          },
          delete: (ctrl) => ctrl.deleteOneOff(o.id),
        ),
    ]);
  }
  return null;
}

Future<void> _putCar(
  WidgetRef ref,
  CarEntry e, {
  int? at,
  bool remove = false,
}) {
  final log = carLogOf(ref.read(appDataProvider).meta);
  final next = [
    for (final x in log)
      if (x.id != e.id)
        x
      else if (!remove)
        CarEntry(
          id: x.id,
          date: x.date,
          at: at ?? x.at,
          title: x.title,
          taskId: x.taskId,
          km: x.km,
          cost: x.cost,
          place: x.place,
        ),
  ];
  return ref
      .read(appDataProvider.notifier)
      .setMeta(carLogKey, jsonEncode([for (final x in next) x.toJson()]));
}

Future<void> _putSnack(
  WidgetRef ref,
  Day d,
  int index, {
  int? at,
  bool remove = false,
}) {
  final s = [...snacksOf(ref.read(appDataProvider).meta, d)];
  if (index >= s.length) return Future.value();
  if (remove) {
    s.removeAt(index);
  } else {
    s[index] = (at ?? s[index].$1, s[index].$2);
  }
  return ref
      .read(appDataProvider.notifier)
      .setMeta(
        'snack.${d.key}',
        jsonEncode([
          for (final (m, t) in s) {'m': m, 't': t},
        ]),
      );
}

class _Entry {
  const _Entry(this.label, {this.editTime, this.delete, this.open});
  final String label;
  final Future<void> Function(BuildContext ctx)? editTime;
  final Future<void> Function(AppController ctrl)? delete;
  final Future<void> Function(BuildContext ctx)? open;
}

Future<void> _entries(
  BuildContext context,
  String title,
  List<_Entry> entries,
) => showAppSheet<void>(
  useRootNavigator: true,
  context: context,
  builder: (ctx) => Consumer(
    builder: (ctx, ref, _) {
      final c = ctx.c;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(title),
              if (entries.isEmpty)
                Text('ما فيه شي هنا', style: T.meta.copyWith(color: c.muted)),
              for (final e in entries) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 4),
                  child: Text(e.label, style: T.cardTitle),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (e.open != null)
                      SmallButton(
                        icon: Icons.edit_outlined,
                        label: 'عدّل',
                        onTap: () async {
                          Navigator.pop(ctx);
                          if (context.mounted) await e.open!(context);
                        },
                      ),
                    if (e.editTime != null)
                      SmallButton(
                        icon: Icons.schedule,
                        label: 'غيّر الوقت',
                        onTap: () => e.editTime!(ctx),
                      ),
                    if (e.delete != null)
                      SmallButton(
                        icon: Icons.delete_outline,
                        label: 'احذفه',
                        onTap: () async {
                          final snap = UndoSnap.take(ctx);
                          await e.delete!(ref.read(appDataProvider.notifier));
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (context.mounted) {
                            undoToast(context, snap, 'انحذف التسجيل');
                          }
                        },
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      );
    },
  ),
);

/// المزاج: نفس الوجوه الخمسة، أو حذف.
Future<void> _moodSheet(BuildContext context, WidgetRef ref, Day d) =>
    showAppSheet<void>(
      useRootNavigator: true,
      context: context,
      builder: (ctx) => Consumer(
        builder: (ctx, ref, _) {
          final c = ctx.c;
          final meta = ref.watch(appDataProvider.select((x) => x.meta));
          final ctrl = ref.read(appDataProvider.notifier);
          final mood = int.tryParse(meta[moodKey(d)] ?? '');
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SheetHeader('المزاج · ${fmtDayShort(d)}'),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (var k = 0; k < 5; k++)
                        InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => ctrl.setMeta(moodKey(d), '${k + 1}'),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Column(
                              children: [
                                Icon(
                                  moodFaces[k],
                                  size: 34,
                                  color: mood == k + 1 ? c.accent : c.muted,
                                ),
                                Text(
                                  moodLabels[k],
                                  style: T.micro.copyWith(
                                    color: mood == k + 1 ? c.ink : c.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: SmallButton(
                      icon: Icons.delete_outline,
                      label: 'احذفه',
                      onTap: () async {
                        final snap = UndoSnap.take(ctx);
                        await ctrl.deleteMeta(moodKey(d));
                        await ctrl.deleteMeta('energy.${d.key}');
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (context.mounted) {
                          undoToast(context, snap, 'انحذف التسجيل');
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
