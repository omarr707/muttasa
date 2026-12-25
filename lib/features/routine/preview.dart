import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/library.dart' show libraryEntries;
import '../../state/providers.dart';
import '../settings/plus_page.dart' show FreeLimit, withinFreeLimit;
import '../../core/app_sheet.dart';

/// التعديلات تذهب إلى مسودة، والجدول الحالي لا يتغير.
/// عند «احفظ» نولّد الأيام السبعة القادمة بالقواعد القديمة والجديدة ونعرض الفروق.
/// المستخدم يختار «طبّق على المتبقي اليوم» أو «ابدأ من بكرة»، وهذا يحدد validFrom.
Future<bool> saveWithPreview(
  BuildContext context,
  WidgetRef ref,
  Rule? old,
  RuleConfig cfg, {
  String? key,
}) async {
  final ctrl = ref.read(appDataProvider.notifier);
  final today = ref.read(todayProvider);
  // حد المجاني للعادات: عادة جديدة بس، التعديل مفتوح دائمًا.
  if (old == null &&
      cfg is FlexConfig &&
      cfg.kind == RuleKind.habit &&
      countsAsHabit(key)) {
    final have = ref
        .read(engineProvider)
        .rulesOn(today)
        .where(
          (r) =>
              r.key != key &&
              r.kind == RuleKind.habit &&
              r.config is FlexConfig &&
              countsAsHabit(r.key),
        )
        .length;
    if (!await withinFreeLimit(context, ref, FreeLimit.habits, have) ||
        !context.mounted) {
      return false;
    }
  }
  final data = ref.read(appDataProvider);
  final calc = ref.read(prayerCalcProvider);
  final before = ref.read(engineProvider);
  final after = ScheduleEngine(
    buildInput(
      data,
      calc,
      today,
      rules: ctrl.rulesAfterSave(old, cfg, from: today, key: key),
      holidays: ref.read(holidaysProvider),
    ),
  );
  final diffs = previewChanges(before, after, today);
  final changed = diffs.where((d) => d.changes.isNotEmpty).toList();
  final manualDays = diffs
      .where((d) => d.hasManualEdits && d.changes.isNotEmpty)
      .length;

  if (changed.isEmpty) {
    await ctrl.saveRule(old, cfg, from: today, key: key);
    if (context.mounted) {
      toast(context, 'انحفظ. ما تغيّر شي في الأيام السبعة القادمة.');
    }
    return true;
  }
  if (!context.mounted) return false;
  final choice = await showAppSheet<String>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final c = ctx.c;
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * .85,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  children: [
                    const Text(
                      'معاينة التغييرات',
                      style: TextStyle(
                        fontFamily: fontDisplay,
                        fontWeight: FontWeight.w600,
                        fontSize: 17,
                      ),
                    ),
                    Text(
                      'الأيام السبعة القادمة بعد التعديل.',
                      style: TextStyle(color: c.ink2),
                    ),
                    if (manualDays > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          '${switch (manualDays) {
                            1 => 'فيه يوم واحد',
                            2 => 'فيه يومين',
                            _ => 'فيه ${nums(manualDays)} أيام',
                          }} عدّلتها بيدك. تعديلاتك والمنجز يبقون كما هم.',
                          style: TextStyle(
                            color: c.warn,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    for (final d in changed) ...[
                      FieldLabel(
                        '${fmtDayLong(d.date)}${d.hasManualEdits ? ' · عدّلته بيدك' : ''}',
                      ),
                      for (final ch in d.changes)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            children: [
                              Icon(
                                switch (ch.type) {
                                  ChangeType.moved => Icons.swap_vert,
                                  ChangeType.added => Icons.add_circle_outline,
                                  ChangeType.removed =>
                                    Icons.remove_circle_outline,
                                  ChangeType.unplaced => Icons.hourglass_empty,
                                },
                                size: 18,
                                color: ch.type == ChangeType.unplaced
                                    ? c.warn
                                    : c.accent2,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  ch.label,
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Column(
                  children: [
                    PrimaryButton(
                      label: 'طبّق على المتبقي اليوم',
                      onPressed: () => Navigator.pop(ctx, 'today'),
                    ),
                    const SizedBox(height: 8),
                    PillButton(
                      label: 'ابدأ من بكرة',
                      soft: true,
                      expand: true,
                      onPressed: () => Navigator.pop(ctx, 'tomorrow'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('إلغاء'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (choice == null) return false;
  await ctrl.saveRule(
    old,
    cfg,
    from: choice == 'today' ? today : today.next,
    key: key,
  );
  if (context.mounted) {
    toast(context, choice == 'today' ? 'تطبّق من اليوم' : 'يبدأ من بكرة');
  }
  return true;
}

/// العادات اللي تنحسب في حد المجاني: مهام البيت والعناية وغسيل السيارة
/// مواعيد مو عادات.
bool countsAsHabit(String? key) {
  if (key == null) return true;
  if (key.startsWith('care:') || key.startsWith('car:')) return false;
  return !libraryEntries.any((e) => e.key == key && e.group == 'home');
}
