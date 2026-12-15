import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../../services/plus.dart' show plusUnlockedProvider;
import '../settings/plus_page.dart' show PlusBadge, requirePlus;
import '../settings/settings_screen.dart' show pushPage;
import '../shop/shop_model.dart' show money;
import 'labels.dart';
import 'preview.dart';
import 'rule_editors.dart';

/// بند في «تكلفة روتيني»: قاعدة متكررة لها سعر للمرة.
class RoutineCost {
  const RoutineCost(this.rule, this.config, this.monthly);
  final Rule rule;
  final FlexConfig config;
  final int monthly;
}

/// كل الأشياء المتكررة اللي لها سعر، من الأغلى بالشهر.
List<RoutineCost> routineCosts(ScheduleEngine engine, Day today) {
  final out = <RoutineCost>[];
  for (final r in engine.rulesOn(today)) {
    final c = r.config;
    if (c is! FlexConfig) continue;
    final m = c.monthlyCost;
    if (m == null || m <= 0) continue;
    out.add(RoutineCost(r, c, m));
  }
  out.sort((a, b) => b.monthly.compareTo(a.monthly));
  return out;
}

/// بطاقة صغيرة «تكلفة روتيني · 320 ر.س بالشهر»، تفتح التفاصيل.
class RoutineCostCard extends ConsumerWidget {
  const RoutineCostCard({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    if (ref.watch(appDataProvider.select((d) => d.profile)) == null) {
      return const SizedBox.shrink();
    }
    final items = routineCosts(
      ref.watch(engineProvider),
      ref.watch(todayProvider),
    );
    if (items.isEmpty) return const SizedBox.shrink();
    final total = items.fold(0, (a, b) => a + b.monthly);
    final plus = ref.watch(plusUnlockedProvider);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: MCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        onTap: () {
          // تكلفة روتيني من بلس.
          if (requirePlus(context, ref)) {
            pushPage(context, const RoutineCostPage());
          }
        },
        child: Row(
          children: [
            IconSquare(iconFor('wallet')),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('تكلفة روتيني', style: T.cardTitle),
                  Text(
                    plus
                        ? nums(
                            '${money(total)} بالشهر تقريبًا · ${items.length} ${items.length == 1 ? 'بند' : 'بنود'}',
                          )
                        : nums(
                            'كم يكلّفك روتينك بالشهر · ${items.length} ${items.length == 1 ? 'بند' : 'بنود'} بسعر',
                          ),
                    style: T.meta.copyWith(color: c.muted),
                  ),
                ],
              ),
            ),
            if (plus) EnterChevron(color: c.muted) else const PlusBadge(),
          ],
        ),
      ),
    );
  }
}

/// تفاصيل «تكلفة روتيني»: كل بند، كم مرة بالشهر، وكم يطلع. أرقام فقط بدون
/// نصائح.
class RoutineCostPage extends ConsumerWidget {
  const RoutineCostPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final items = routineCosts(
      ref.watch(engineProvider),
      ref.watch(todayProvider),
    );
    final total = items.fold(0, (a, b) => a + b.monthly);
    return Scaffold(
      appBar: AppBar(title: const Text('تكلفة روتيني')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
        children: [
          MCard(
            child: Column(
              children: [
                Text(
                  money(total),
                  style: const TextStyle(
                    fontFamily: fontDisplay,
                    fontSize: 30,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  nums('بالشهر تقريبًا · ${money(total * 12)} بالسنة'),
                  style: T.meta.copyWith(color: c.muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (items.isEmpty)
            const EmptyHint(
              icon: Icons.payments_outlined,
              title: 'ولا شي له سعر',
              when:
                  'حط سعر المرة لأي شي متكرر (الحلاق، غسيل السيارة، النادي) '
                  'من «خيارات أكثر» في إعداده، ونجمعه لك هنا بالشهر.',
            ),
          for (final i in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: MCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                onTap: () async {
                  final cfg = await editRuleConfig(
                    context,
                    i.config,
                    weekend: ref.read(appDataProvider).profile!.weekend,
                  );
                  if (cfg != null && context.mounted) {
                    await saveWithPreview(context, ref, i.rule, cfg);
                  }
                },
                child: Row(
                  children: [
                    IconSquare(iconFor(i.config.icon)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(i.config.title, style: T.cardTitle),
                          Text(
                            nums(
                              '${money(i.config.price!)} للمرة · ${recurrenceLabel(i.config.recurrence)}',
                            ),
                            style: T.meta.copyWith(color: c.muted),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      money(i.monthly),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 6),
          Text(
            'تقديري حسب التكرار. التسوّق والسيارة لهم صفحاتهم في «حقيبتي».',
            textAlign: TextAlign.center,
            style: T.meta.copyWith(color: c.muted),
          ),
        ],
      ),
    );
  }
}
