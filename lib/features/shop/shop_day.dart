import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import 'shop_model.dart';
import 'shop_page.dart';

// ---------------------------------------------------------------------------
// «تسوّق البيت» في يومي: بطاقة المشوار (يوم التسوق)، اقتراح موسمي مرة
// وحدة، وسطر «تسوّقت» بوقته بعد التسجيل.
// ---------------------------------------------------------------------------

/// «تسوّقت» مسجّلة في يومي بوقتها.
class ShopEntry {
  const ShopEntry(this.spend, this.title);
  final ShopSpend spend;
  final String title;
  int get minute => spend.minute;
}

List<ShopEntry> shopEntriesOf(Map<String, String> meta, Day d) {
  final lists = {for (final l in shopListsOf(meta)) l.id: l.title};
  return [
    for (final s in shopSpendsOf(meta))
      if (s.date == d) ShopEntry(s, lists[s.list] ?? 'تسوّق'),
  ]..sort((a, b) => a.minute.compareTo(b.minute));
}

class ShopTile extends ConsumerWidget {
  const ShopTile({super.key, required this.entry});
  final ShopEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final s = entry.spend;
    final detail = [
      if (s.bought > 0) nums('${s.bought} غرض'),
      if (s.amount != null) money(s.amount!),
      fmtTime(s.minute),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Material(
        color: c.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: c.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => showShopSpendEdit(context, ref, s),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            child: Row(
              children: [
                Icon(Icons.shopping_cart_outlined, size: 18, color: c.ink2),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'تسوّقت · ${entry.title}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.label.copyWith(fontSize: 13),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.meta.copyWith(color: c.muted),
                  ),
                ),
                Icon(Icons.check_circle, size: 16, color: c.good),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// هل اليوم يوم تسوّق؟ (روتين المقاضي في الجدول، أو اليوم اللي اخترته).
bool isShopDay(Map<String, String> meta, DayPlan plan, Day d) {
  final day = int.tryParse(meta[shopDayKey] ?? '') ?? 0;
  if (day > 0 && d.weekday == day) return true;
  return plan.items.any(isShopTrip);
}

/// الموسم القريب اللي ما جهّز قائمته (نقترح مرة وحدة).
(ShopSeason, Day)? seasonToSuggest(
  Map<String, String> meta,
  Day today, {
  bool kids = false,
  int hijriOffset = 0,
}) {
  final lists = shopListsOf(meta);
  if (lists.isEmpty) return null;
  for (final s in ShopSeason.values) {
    if (s == ShopSeason.school && !kids) continue;
    // عيد الأضحى والصيف بدون قالب جاهز: ما نقترحها.
    if (s == ShopSeason.eidAdha || s == ShopSeason.summer) continue;
    final occ = nextSeasonDay(s, today, hijriOffset: hijriOffset);
    final left = occ.difference(today);
    if (left > seasonLead(s) || left < 3) continue;
    if (meta['shop.season.${s.name}.${occ.key}'] != null) continue;
    final have = lists.where((l) => l.season == s).firstOrNull;
    if (have != null && have.items.isNotEmpty) continue;
    return (s, occ);
  }
  return null;
}

/// بطاقة يومي: مشوار التسوق اليوم، أو اقتراح موسمي.
class ShopDayCard extends ConsumerWidget {
  const ShopDayCard({super.key, required this.date});
  final Day date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    if (date != today) return const SizedBox.shrink();
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final lists = shopListsOf(meta);
    if (lists.isEmpty) return const SizedBox.shrink();
    final ctrl = ref.read(appDataProvider.notifier);
    final profile = ref.watch(appDataProvider.select((d) => d.profile));

    // اقتراح موسمي (مرة وحدة لكل موسم).
    final season = seasonToSuggest(
      meta,
      today,
      kids: profile?.roles.contains('kids') ?? false,
      hijriOffset: profile?.hijriOffset ?? 0,
    );
    if (season != null) {
      final (s, occ) = season;
      final seen = 'shop.season.${s.name}.${occ.key}';
      final left = occ.difference(today);
      return _card(
        context,
        icon: Icons.event_outlined,
        title: s.title,
        sub: nums('${s.occasion} بعد $left يوم · تجهّز قائمتها من الحين؟'),
        onClose: () => ctrl.setMeta(seen, '0'),
        actions: [
          SmallButton(
            primary: true,
            icon: Icons.checklist,
            label: 'جهّزها',
            onTap: () async {
              await ctrl.setMeta(seen, '1');
              final t = shopTemplates.where((t) => t.season == s).firstOrNull;
              if (t == null) return;
              final l = await addShopTemplate(ref, t, today: today);
              if (context.mounted) await openShopList(context, l.id);
            },
          ),
          SmallButton(label: 'مو هالسنة', onTap: () => ctrl.setMeta(seen, '0')),
        ],
      );
    }

    // مشوار التسوق اليوم.
    if (meta['shop.hide.${today.key}'] == '1') return const SizedBox.shrink();
    final plan = ref.watch(dayPlanProvider(today));
    if (!isShopDay(meta, plan, today)) return const SizedBox.shrink();
    final spends = shopSpendsOf(meta);
    if (spends.any((s) => s.date == today)) return const SizedBox.shrink();
    final due = dueLists(lists, spends, today);
    if (due.isEmpty) return const SizedBox.shrink();
    final sub = [
      for (final l in due.take(3))
        l.openCount > 0 ? nums('${l.title} ${l.openCount}') : l.title,
    ].join(' · ');
    return _card(
      context,
      icon: Icons.shopping_cart_outlined,
      title: 'مشوار التسوق اليوم',
      sub: sub,
      onClose: () => ctrl.setMeta('shop.hide.${today.key}', '1'),
      actions: [
        SmallButton(
          primary: true,
          icon: Icons.shopping_cart_checkout,
          label: 'تسوّقت',
          onTap: () => showShopCheckout(context, ref),
        ),
        SmallButton(
          icon: Icons.checklist,
          label: due.length == 1 ? 'افتح القائمة' : 'افتح القوائم',
          onTap: () => due.length == 1
              ? openShopList(context, due.first.id)
              : openShopPage(context),
        ),
      ],
    );
  }

  Widget _card(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String sub,
    required VoidCallback onClose,
    required List<Widget> actions,
  }) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: MCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconSquare(icon),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: T.cardTitle),
                      Text(sub, style: T.meta.copyWith(color: c.muted)),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'مو اليوم',
                  onPressed: onClose,
                  icon: Icon(Icons.close, size: 18, color: c.muted),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 6, children: actions),
          ],
        ),
      ),
    );
  }
}

/// سطر «تسوّق البيت» في روتيني.
class ShopRoutineRow extends ConsumerWidget {
  const ShopRoutineRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final today = ref.watch(todayProvider);
    final lists = shopListsOf(meta);
    final spends = shopSpendsOf(meta);
    final open = lists.fold<int>(0, (a, l) => a + l.openCount);
    final budgeted = lists.where((l) => l.budget != null).firstOrNull;
    return SettingsRow(
      icon: iconFor('cart'),
      title: 'تسوّق البيت',
      subtitle: lists.isEmpty
          ? 'قوائم البيت والأولاد وميزانيتها'
          : budgeted != null
          ? '${budgeted.title}: ${budgetText(spentIn(budgeted, spends, today), budgeted.budget!)}'
          : (open == 0 ? 'القوائم فاضية' : nums('$open غرض في القوائم')),
      onTap: () => openShopPage(context),
    );
  }
}
