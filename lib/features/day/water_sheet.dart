import '../logs/log_page.dart' show openLogPage;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/line_art.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import 'drinks.dart';

const _amounts = [
  ('فنجان', 150, Icons.coffee_outlined),
  ('كوب', 250, Icons.local_drink_outlined),
  ('قارورة', 330, Icons.water_drop_outlined),
  ('قارورة', 500, Icons.water_outlined),
];

/// «لتر» بفاصلة عشرية واحدة: ٠٫٥ لتر.
String fmtLiters(int ml) {
  final l = ml / 1000;
  final s = l == l.roundToDouble()
      ? l.toStringAsFixed(0)
      : l.toStringAsFixed(ml % 100 == 0 ? 1 : 2);
  return nums(s);
}

/// ورقة الماء: ضغطة على الكمية تسجّلها على طول (القاعدة 2)، و«تراجع» بعدها.
Future<void> showWaterSheet(BuildContext context, WidgetRef ref, Day date) =>
    showModalBottomSheet<void>(
      useRootNavigator: true,
      context: context,
      isScrollControlled: true,
      builder: (_) => _WaterSheet(date: date),
    );

class _WaterSheet extends ConsumerStatefulWidget {
  const _WaterSheet({required this.date});
  final Day date;
  @override
  ConsumerState<_WaterSheet> createState() => _WaterSheetState();
}

class _WaterSheetState extends ConsumerState<_WaterSheet> {
  late int _ml = ref.read(appDataProvider).settings.lastWaterMl;

  /// نوع المشروب: الماء يدخل في هدف الماء، والباقي يتسجّل في يومك.
  String _type = 'water';
  bool get _isWater => _type == 'water';

  Future<void> _other() async {
    final ctl = TextEditingController(text: '$_ml');
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('كمية أخرى'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(suffixText: 'مل'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, int.tryParse(ctl.text)),
            child: const Text('تمّ'),
          ),
        ],
      ),
    );
    if (v != null && v > 0 && v <= 3000) await _log(v);
  }

  /// تسجيل بضغطة: نضيف ونقفل الورقة ونعرض «تراجع».
  Future<void> _log(int ml) async {
    final ctrl = ref.read(appDataProvider.notifier);
    final d = widget.date;
    setState(() => _ml = ml);
    if (!_isWater) {
      final before = drinksOf(ref.read(appDataProvider).meta, d);
      await addDrink(ref, d, _type, ml, ref.read(nowMinuteProvider));
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.pop(context);
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(
        SnackBar(
          content: Text(nums('${drinkType(_type).$2} ${nums(ml)} مل ✓')),
          persist: false,
          showCloseIcon: true,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 76),
          action: SnackBarAction(
            label: 'تراجع',
            onPressed: () => saveDrinks(ref, d, before),
          ),
        ),
      );
      return;
    }
    await ctrl.addWater(d, ml);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.pop(context);
    final total = waterMl(
      ref.read(appDataProvider).logs[recordKey(d, 'water')]?.value,
    );
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text('شربت ${nums(ml)} مل · ${fmtLiters(total)} لتر اليوم'),
        persist: false,
        showCloseIcon: true,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 76),
        action: SnackBarAction(
          label: 'تراجع',
          onPressed: () => ctrl.undoWater(d),
        ),
      ),
    );
  }

  Future<void> _goal() async {
    final s = ref.read(appDataProvider).settings;
    var goal = s.waterGoalMl;
    final v = await showModalBottomSheet<int>(
      useRootNavigator: true,
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SheetHeader(
                  'هدف الماء اليومي',
                  subtitle: 'التذكيرات تتوزع على يومك حسب الهدف',
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'أقل',
                      onPressed: goal > 500
                          ? () => set(() => goal -= 250)
                          : null,
                      icon: const Icon(Icons.remove),
                    ),
                    SizedBox(
                      width: 120,
                      child: Text(
                        '${fmtLiters(goal)} لتر',
                        textAlign: TextAlign.center,
                        style: T.stat.copyWith(color: ctx.c.water),
                      ),
                    ),
                    IconButton(
                      tooltip: 'أكثر',
                      onPressed: goal < 5000
                          ? () => set(() => goal += 250)
                          : null,
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                PrimaryButton(
                  label: 'احفظ',
                  onPressed: () => Navigator.pop(ctx, goal),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (v != null) {
      await ref
          .read(appDataProvider.notifier)
          .updateSettings(s.copyWith(waterGoalMl: v));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final d = widget.date;
    final data = ref.watch(appDataProvider);
    final ctrl = ref.read(appDataProvider.notifier);
    final goal = data.settings.waterGoalMl;
    final drank = waterMl(data.logs[recordKey(d, 'water')]?.value);
    final sips = ctrl.waterSips(d);
    final plan = ref.watch(dayPlanProvider(d));
    final now = ref.watch(nowMinuteProvider);
    final next = plan.lines
        .where((l) => l.kind == LineKind.water && !l.done && l.minute > now)
        .firstOrNull;
    final filled = (drank / goal * 8).floor().clamp(0, 8);

    // خيارات الكمية: عمودين متساويين بعرض الورقة.
    Widget tile(String label, IconData icon, bool on, VoidCallback onTap) =>
        Material(
          color: on ? c.accentSoft : c.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: on ? c.accent : c.line),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: SizedBox(
              height: 46,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 18, color: on ? c.accent : c.water),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.body.copyWith(
                        color: c.ink,
                        fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

    Widget amount(String label, int ml, IconData icon) =>
        tile('$label ${nums(ml)}', icon, _ml == ml, () => _log(ml));

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SheetHeader(
              'وش شربت؟',
              trailing: _isWater
                  ? TextButton.icon(
                      onPressed: _goal,
                      icon: const Icon(Icons.settings_outlined, size: 18),
                      label: const Text('الهدف'),
                    )
                  : null,
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 6,
                children: [
                  for (final t in drinkTypes)
                    ChoiceChip(
                      avatar: Icon(t.$3, size: 18),
                      label: Text(t.$2),
                      selected: _type == t.$1,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _type = t.$1),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (_isWater) ...[
              Row(
                children: [
                  // الكوب يمتلي مع كل كوب، بموجة خفيفة.
                  WaterCup(
                    fill: goal == 0 ? 0 : drank / goal,
                    width: 40,
                    animate: data.settings.motion,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          '${fmtLiters(drank)} لتر',
                          style: T.stat.copyWith(color: c.water),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'من ${fmtLiters(goal)} لتر اليوم',
                            style: T.meta.copyWith(color: c.muted),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Semantics(
                label: 'شربت ${fmtLiters(drank)} لتر من ${fmtLiters(goal)}',
                excludeSemantics: true,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (var k = 0; k < 8; k++)
                      Icon(
                        k < filled
                            ? Icons.water_drop
                            : Icons.water_drop_outlined,
                        size: 20,
                        color: k < filled ? c.water : c.lineStrong,
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            Text(
              'كم شربت؟ ضغطة وحدة تسجّل',
              style: T.label.copyWith(color: c.muted),
            ),
            const SizedBox(height: 8),
            for (var k = 0; k < _amounts.length; k += 2)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: amount(
                        _amounts[k].$1,
                        _amounts[k].$2,
                        _amounts[k].$3,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: k + 1 < _amounts.length
                          ? amount(
                              _amounts[k + 1].$1,
                              _amounts[k + 1].$2,
                              _amounts[k + 1].$3,
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
            SizedBox(
              width: double.infinity,
              child: tile('كمية أخرى', Icons.edit_outlined, false, _other),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    sips.isNotEmpty
                        ? 'آخر شربة ${fmtTime(sips.last.$1)}'
                        : 'ما سجلت ماء اليوم',
                    style: T.meta.copyWith(color: c.muted),
                  ),
                ),
                if (next != null)
                  Text(
                    'التذكير القادم ${fmtTime(next.minute)}',
                    style: T.meta.copyWith(color: c.muted),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            // نفس سطر «افتح السجل» في كل الأوراق.
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.insights_outlined, color: c.ink2),
              title: const Text('افتح السجل'),
              trailing: const EnterChevron(),
              onTap: () {
                final nav = Navigator.of(context);
                nav.pop();
                openLogPage(
                  nav.context,
                  id: 'water',
                  title: 'الماء',
                  icon: 'water',
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
