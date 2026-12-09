import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../settings/settings_screen.dart' show SettingsPage;
import 'shop_model.dart';

// ---------------------------------------------------------------------------
// صفحات «تسوّق البيت»: القوائم، القائمة الواحدة، «تسوّقت»، و«ناقص شي».
// ---------------------------------------------------------------------------

String _newId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${Random().nextInt(1296).toRadixString(36)}';

Future<void> saveShopLists(WidgetRef ref, List<ShopList> l) => ref
    .read(appDataProvider.notifier)
    .setMeta(shopListsKey, encodeShopLists(l));

Future<void> saveShopSpends(WidgetRef ref, List<ShopSpend> l) => ref
    .read(appDataProvider.notifier)
    .setMeta(shopSpendKey, encodeShopSpends(l));

Future<void> _putList(WidgetRef ref, ShopList l) {
  final all = [...shopListsOf(ref.read(appDataProvider).meta)];
  final i = all.indexWhere((x) => x.id == l.id);
  if (i >= 0) {
    all[i] = l;
  } else {
    all.add(l);
  }
  return saveShopLists(ref, all);
}

Future<void> openShopPage(BuildContext context) => Navigator.of(
  context,
  rootNavigator: true,
).push(MaterialPageRoute<void>(builder: (_) => const ShopPage()));

Future<void> openShopList(BuildContext context, String id) => Navigator.of(
  context,
  rootNavigator: true,
).push(MaterialPageRoute<void>(builder: (_) => ShopListPage(id: id)));

/// ينشئ قائمة من قالب (أو يرجع الموجودة بنفس الاسم).
Future<ShopList> addShopTemplate(
  WidgetRef ref,
  ShopTemplate t, {
  Day? today,
}) async {
  final all = shopListsOf(ref.read(appDataProvider).meta);
  final have = all.where((l) => l.title == t.title).firstOrNull;
  if (have != null) return have;
  final l = ShopList(
    id: _newId(),
    title: t.title,
    icon: t.icon,
    repeat: t.repeat,
    season: t.season,
    since: t.repeat == ShopRepeat.season ? today : null,
  );
  await saveShopLists(ref, [...all, l]);
  return l;
}

// ---------------------------------------------------------------------------
// صفحة القوائم
// ---------------------------------------------------------------------------

class ShopPage extends ConsumerWidget {
  const ShopPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final today = ref.watch(todayProvider);
    final lists = shopListsOf(meta);
    final spends = shopSpendsOf(meta);
    final shopDay = int.tryParse(meta[shopDayKey] ?? '') ?? 0;
    final ctrl = ref.read(appDataProvider.notifier);
    const days = [
      'الاثنين',
      'الثلاثاء',
      'الأربعاء',
      'الخميس',
      'الجمعة',
      'السبت',
      'الأحد',
    ];

    return SettingsPage(
      title: 'تسوّق البيت',
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          child: Text(
            'قوائم البيت والأولاد في مكان واحد. اشطب وأنت تتسوّق، والباقي ينتقل للمرة الجاية. والميزانية اختيارية.',
            style: T.meta.copyWith(color: c.muted),
          ),
        ),
        for (final l in lists) _ListCard(list: l, spends: spends, today: today),
        const SizedBox(height: 4),
        PillButton(
          label: lists.isEmpty ? 'اختر أول قائمة' : 'أضف قائمة',
          icon: Icons.add,
          soft: true,
          expand: true,
          onPressed: () => _pickTemplate(context, ref),
        ),
        if (lists.isNotEmpty) ...[
          const SectionTitle('يوم التسوق'),
          Text(
            'يطلع لك مشوار التسوق في يومي هاليوم. ولو عندك «المقاضي» في روتيني نمشي على موعدها.',
            style: T.meta.copyWith(color: c.muted),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: const Text('بدون'),
                selected: shopDay == 0,
                showCheckmark: false,
                onSelected: (_) => ctrl.setMeta(shopDayKey, '0'),
              ),
              for (final (i, d) in days.indexed)
                ChoiceChip(
                  label: Text(d),
                  selected: shopDay == i + 1,
                  showCheckmark: false,
                  onSelected: (_) => ctrl.setMeta(shopDayKey, '${i + 1}'),
                ),
            ],
          ),
          const SizedBox(height: 16),
          PillButton(
            label: 'تسوّقت',
            icon: Icons.shopping_cart_checkout,
            expand: true,
            onPressed: () => showShopCheckout(context, ref),
          ),
        ],
      ],
    );
  }
}

class _ListCard extends ConsumerWidget {
  const _ListCard({
    required this.list,
    required this.spends,
    required this.today,
  });
  final ShopList list;
  final List<ShopSpend> spends;
  final Day today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final l = list;
    final spent = spentIn(l, spends, today);
    final b = l.budget;
    final sub = [
      l.openCount == 0 ? 'فاضية' : nums('${l.openCount} غرض'),
      l.repeat.label,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: MCard(
        onTap: () => openShopList(context, l.id),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconSquare(iconFor(l.icon)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l.title, style: T.cardTitle),
                      Text(sub, style: T.meta.copyWith(color: c.muted)),
                    ],
                  ),
                ),
                EnterChevron(color: c.muted),
              ],
            ),
            if (b != null) ...[
              const SizedBox(height: 10),
              BudgetBar(spent: spent, budget: b, label: l.repeat.periodLabel),
            ],
          ],
        ),
      ),
    );
  }
}

/// شريط الميزانية: هادي، بدون أحمر. فوق الميزانية يصير رمادي غامق.
class BudgetBar extends StatelessWidget {
  const BudgetBar({
    super.key,
    required this.spent,
    required this.budget,
    required this.label,
  });
  final int spent;
  final int budget;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final over = spent > budget;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: budget <= 0 ? 0 : (spent / budget).clamp(0, 1).toDouble(),
            minHeight: 6,
            backgroundColor: c.sunk,
            color: over ? c.ink2 : c.good,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '$label: ${budgetText(spent, budget)}',
          style: T.meta.copyWith(color: over ? c.ink2 : c.muted),
        ),
      ],
    );
  }
}

Future<void> _pickTemplate(BuildContext context, WidgetRef ref) async {
  final data = ref.read(appDataProvider);
  final kids = data.profile?.roles.contains('kids') ?? false;
  final have = {for (final l in shopListsOf(data.meta)) l.title};
  final opts = [
    for (final t in shopTemplates)
      if (!have.contains(t.title) && (!t.kids || kids)) t,
  ];
  final res = await showModalBottomSheet<Object>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHeader('أي قائمة؟'),
            for (final t in opts)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(iconFor(t.icon)),
                title: Text(t.title),
                subtitle: Text(t.repeat.label),
                onTap: () => Navigator.pop(ctx, t),
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.add),
              title: const Text('قائمة ثانية…'),
              onTap: () => Navigator.pop(ctx, 'custom'),
            ),
          ],
        ),
      ),
    ),
  );
  if (!context.mounted || res == null) return;
  final today = ref.read(todayProvider);
  if (res is ShopTemplate) {
    final l = await addShopTemplate(ref, res, today: today);
    if (context.mounted) await openShopList(context, l.id);
    return;
  }
  final l = ShopList(
    id: _newId(),
    title: 'قائمة جديدة',
    repeat: ShopRepeat.monthly,
  );
  await _putList(ref, l);
  if (!context.mounted) return;
  await showShopListSettings(context, ref, l);
  if (context.mounted) await openShopList(context, l.id);
}

// ---------------------------------------------------------------------------
// القائمة الواحدة
// ---------------------------------------------------------------------------

class ShopListPage extends ConsumerStatefulWidget {
  const ShopListPage({super.key, required this.id});
  final String id;
  @override
  ConsumerState<ShopListPage> createState() => _ShopListPageState();
}

class _ShopListPageState extends ConsumerState<ShopListPage> {
  final _ctrl = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _add(ShopList l) async {
    final t = _ctrl.text.trim();
    if (t.isEmpty) return;
    _ctrl.clear();
    await _putList(
      ref,
      l.copyWith(
        items: [
          ...l.items,
          ShopItem(id: _newId(), title: t),
        ],
      ),
    );
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final today = ref.watch(todayProvider);
    final l = shopListsOf(meta).where((x) => x.id == widget.id).firstOrNull;
    if (l == null) {
      return Scaffold(appBar: AppBar(), body: const SizedBox.shrink());
    }
    final spends = shopSpendsOf(meta);
    final mine = [
      for (final s in spends)
        if (s.list == l.id) s,
    ];

    Widget itemRow(ShopItem i) => ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Checkbox(
        value: i.done,
        onChanged: (v) => _putList(
          ref,
          l.copyWith(
            items: [
              for (final x in l.items)
                x.id == i.id ? x.copyWith(done: v ?? false) : x,
            ],
          ),
        ),
      ),
      title: Text(
        i.title,
        style: T.body.copyWith(
          color: i.done ? c.muted : c.ink,
          decoration: i.done ? TextDecoration.lineThrough : null,
        ),
      ),
      subtitle: i.keep || i.carries > 0
          ? Text(
              [
                if (i.keep) 'يتكرر كل مرة',
                if (i.carries > 0) nums('من المرة اللي فاتت'),
              ].join(' · '),
              style: T.meta.copyWith(color: c.muted),
            )
          : null,
      trailing: PopupMenuButton<String>(
        icon: Icon(Icons.more_horiz, color: c.muted),
        onSelected: (v) {
          if (v == 'keep') {
            _putList(
              ref,
              l.copyWith(
                items: [
                  for (final x in l.items)
                    x.id == i.id ? x.copyWith(keep: !x.keep) : x,
                ],
              ),
            );
          } else if (v == 'delete') {
            _putList(
              ref,
              l.copyWith(
                items: [
                  for (final x in l.items)
                    if (x.id != i.id) x,
                ],
              ),
            );
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(
            value: 'keep',
            child: Text(i.keep ? 'مو كل مرة' : 'يتكرر كل مرة'),
          ),
          const PopupMenuItem(value: 'delete', child: Text('احذف')),
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(l.title),
        actions: [
          IconButton(
            tooltip: 'إعدادات القائمة',
            icon: const Icon(Icons.tune),
            onPressed: () => showShopListSettings(context, ref, l),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  if (l.budget != null) ...[
                    const SizedBox(height: 8),
                    BudgetBar(
                      spent: spentIn(l, spends, today),
                      budget: l.budget!,
                      label: l.repeat.periodLabel,
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _ctrl,
                          focusNode: _focus,
                          textInputAction: TextInputAction.done,
                          decoration: const InputDecoration(
                            hintText: 'أضف غرض: حليب، خبز…',
                          ),
                          onSubmitted: (_) => _add(l),
                        ),
                      ),
                      IconButton(
                        tooltip: 'أضف',
                        onPressed: () => _add(l),
                        icon: const Icon(Icons.add_circle_outline),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (l.items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        'القائمة فاضية. أضف اللي ناقص، أو من «صار شي › ناقص شي».',
                        textAlign: TextAlign.center,
                        style: T.meta.copyWith(color: c.muted),
                      ),
                    ),
                  for (final i in l.open) itemRow(i),
                  if (l.items.any((i) => i.done)) ...[
                    const SectionTitle('اشتريته'),
                    for (final i in l.items.where((i) => i.done)) itemRow(i),
                  ],
                  if (mine.isNotEmpty) ...[
                    const SectionTitle('آخر المشاوير'),
                    for (final s in mine.take(6))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.check_circle,
                          color: c.good,
                          size: 20,
                        ),
                        title: Text(fmtDayShort(s.date)),
                        subtitle: s.bought > 0
                            ? Text(nums('${s.bought} غرض'))
                            : null,
                        trailing: Text(
                          s.amount == null ? 'بدون مبلغ' : money(s.amount!),
                          style: T.label,
                        ),
                        onTap: () => showShopSpendEdit(context, ref, s),
                      ),
                  ],
                ],
              ),
            ),
            SaveBar(
              label: 'تسوّقت',
              icon: Icons.shopping_cart_checkout,
              onSave: () => showShopCheckout(context, ref, only: l.id),
            ),
          ],
        ),
      ),
    );
  }
}

/// إعدادات القائمة: الاسم، التكرار، الميزانية، الحذف.
Future<void> showShopListSettings(
  BuildContext context,
  WidgetRef ref,
  ShopList l,
) async {
  final title = TextEditingController(text: l.title);
  final budget = TextEditingController(
    text: l.budget == null ? '' : '${l.budget}',
  );
  var repeat = l.repeat;
  final res = await showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => FormSheet(
        title: 'إعدادات القائمة',
        saveLabel: 'احفظ',
        onSave: () => Navigator.pop(ctx, 'save'),
        children: [
          TextField(
            controller: title,
            decoration: const InputDecoration(labelText: 'اسم القائمة'),
          ),
          const SizedBox(height: 14),
          const Text('تتكرر', style: T.label),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            children: [
              for (final r in ShopRepeat.values)
                ChoiceChip(
                  label: Text(r.label),
                  selected: repeat == r,
                  showCheckmark: false,
                  onSelected: (_) => set(() => repeat = r),
                ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: budget,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: 'الميزانية ${repeat.periodLabel} (اختياري)',
              hintText: 'مثلًا 500',
              suffixText: 'ر.س',
              helperText: 'لو حطيتها، نسألك «كم صرفت؟» لما تتسوّق',
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => Navigator.pop(ctx, 'delete'),
              icon: Icon(Icons.delete_outline, color: Colors.red.shade400),
              label: Text(
                'احذف القائمة',
                style: TextStyle(color: Colors.red.shade400),
              ),
            ),
          ),
        ],
      ),
    ),
  );
  if (res == 'save') {
    final b = int.tryParse(budget.text.trim());
    await _putList(
      ref,
      l.copyWith(
        title: title.text.trim().isEmpty ? l.title : title.text.trim(),
        repeat: repeat,
        budget: b != null && b > 0 ? b : null,
        clearBudget: b == null || b <= 0,
      ),
    );
  } else if (res == 'delete') {
    final all = shopListsOf(ref.read(appDataProvider).meta);
    await saveShopLists(ref, [
      for (final x in all)
        if (x.id != l.id) x,
    ]);
    if (context.mounted) Navigator.of(context).maybePop();
  }
}

// ---------------------------------------------------------------------------
// «تسوّقت»
// ---------------------------------------------------------------------------

/// «تسوّقت»: تشطب اللي اشتريته من القوائم المستحقة، و«كم صرفت؟» للي لها
/// ميزانية. الباقي ينتقل للمرة الجاية.
Future<void> showShopCheckout(
  BuildContext context,
  WidgetRef ref, {
  String? only,
}) async {
  final today = ref.read(todayProvider);
  final meta = ref.read(appDataProvider).meta;
  final all = shopListsOf(meta);
  final spends = shopSpendsOf(meta);
  var lists = only != null
      ? [
          for (final l in all)
            if (l.id == only) l,
        ]
      : dueLists(all, spends, today);
  if (lists.isEmpty) lists = all;
  if (lists.isEmpty) {
    await openShopPage(context);
    return;
  }
  final res = await showModalBottomSheet<(List<ShopList>, Map<String, int>)>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (_) => _CheckoutSheet(lists: lists, spends: spends, today: today),
  );
  if (res == null) return;
  final (edited, amounts) = res;
  final now = ref.read(nowMinuteProvider);
  // نحفظ القوائم بعد المشوار، ونسجّل الصرف.
  final byId = {for (final l in edited) l.id: l};
  final newSpends = <ShopSpend>[];
  for (final l in edited) {
    final bought = l.items.where((i) => i.done).length;
    final amount = amounts[l.id];
    if (bought == 0 && amount == null) continue;
    newSpends.add(
      ShopSpend(
        id: _newId(),
        list: l.id,
        date: today,
        minute: now,
        amount: amount,
        bought: bought,
      ),
    );
  }
  final latest = shopListsOf(ref.read(appDataProvider).meta);
  await saveShopLists(ref, [
    for (final l in latest)
      byId[l.id] != null && newSpends.any((s) => s.list == l.id)
          ? afterTrip(byId[l.id]!)
          : (byId[l.id] ?? l),
  ]);
  if (newSpends.isEmpty) return;
  await saveShopSpends(ref, [
    ...newSpends,
    ...shopSpendsOf(ref.read(appDataProvider).meta),
  ]);
  // مشوار التسوق في الجدول (روتين «المقاضي») يصير منجز.
  if (ref.read(appDataProvider).profile == null) {
    if (context.mounted) _done(context, newSpends);
    return;
  }
  final plan = ref.read(dayPlanProvider(today));
  final ctrl = ref.read(appDataProvider.notifier);
  final logs = ref.read(appDataProvider).logs;
  final trip = plan.items
      .where(isShopTrip)
      .where((i) => logs[recordKey(today, i.key)]?.status != ItemStatus.done)
      .firstOrNull;
  if (trip != null) await ctrl.markDone(today, trip, at: now);
  if (context.mounted) _done(context, newSpends);
}

void _done(BuildContext context, List<ShopSpend> spends) {
  if (!context.mounted) return;
  final total = spends.fold<int>(0, (a, s) => a + (s.amount ?? 0));
  toast(
    context,
    total > 0 ? 'تسوّقت · ${money(total)}' : 'تسوّقت، والباقي للمرة الجاية',
  );
}

/// مشوار تسوق في الجدول (روتين المقاضي أو طلعة تسوق).
bool isShopTrip(PlanItem i) =>
    i.icon == 'cart' ||
    i.title.contains('مقاضي') ||
    i.title.contains('تسوق') ||
    i.title.contains('تسوّق');

class _CheckoutSheet extends StatefulWidget {
  const _CheckoutSheet({
    required this.lists,
    required this.spends,
    required this.today,
  });
  final List<ShopList> lists;
  final List<ShopSpend> spends;
  final Day today;
  @override
  State<_CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends State<_CheckoutSheet> {
  late var _lists = [...widget.lists];
  late final _amounts = {
    for (final l in widget.lists)
      if (l.budget != null) l.id: TextEditingController(),
  };

  @override
  void dispose() {
    for (final c in _amounts.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _toggle(ShopList l, ShopItem i) => setState(() {
    _lists = [
      for (final x in _lists)
        x.id != l.id
            ? x
            : x.copyWith(
                items: [
                  for (final y in x.items)
                    y.id == i.id ? y.copyWith(done: !y.done) : y,
                ],
              ),
    ];
  });

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return FormSheet(
      title: 'تسوّقت',
      subtitle: 'اشطب اللي اشتريته، والباقي ينتقل للمرة الجاية',
      saveLabel: 'سجّل',
      saveIcon: Icons.check,
      onSave: () => Navigator.pop(context, (
        _lists,
        {
          for (final e in _amounts.entries)
            if (int.tryParse(e.value.text.trim()) case final v? when v > 0)
              e.key: v,
        },
      )),
      children: [
        for (final l in _lists) ...[
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: Row(
              children: [
                Icon(iconFor(l.icon), size: 18, color: c.ink2),
                const SizedBox(width: 6),
                Text(l.title, style: T.cardTitle),
              ],
            ),
          ),
          if (l.items.isEmpty)
            Text('ما فيها أغراض', style: T.meta.copyWith(color: c.muted)),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final i in l.items)
                FilterChip(
                  label: Text(i.title),
                  selected: i.done,
                  onSelected: (_) => _toggle(l, i),
                ),
            ],
          ),
          if (_amounts[l.id] case final ctl?) ...[
            const SizedBox(height: 8),
            TextField(
              controller: ctl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: 'كم صرفت؟ (اختياري)',
                suffixText: 'ر.س',
                helperText: () {
                  final left =
                      l.budget! - spentIn(l, widget.spends, widget.today);
                  return left >= 0
                      ? 'باقي لك ${money(left)} ${l.repeat.periodLabel}'
                      : 'الميزانية ${l.repeat.periodLabel} ${money(l.budget!)}';
                }(),
              ),
            ),
          ],
          const SizedBox(height: 6),
        ],
      ],
    );
  }
}

/// تعديل مشوار مسجّل: المبلغ، الوقت، أو الحذف (القاعدة 5).
Future<void> showShopSpendEdit(
  BuildContext context,
  WidgetRef ref,
  ShopSpend s,
) async {
  final amount = TextEditingController(
    text: s.amount == null ? '' : '${s.amount}',
  );
  var minute = s.minute;
  final list = shopListsOf(
    ref.read(appDataProvider).meta,
  ).where((l) => l.id == s.list).firstOrNull;
  final res = await showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => FormSheet(
        title: 'تسوّقت · ${list?.title ?? ''}',
        subtitle: '${fmtDayShort(s.date)} · ${fmtTime(minute)}',
        saveLabel: 'احفظ',
        onSave: () => Navigator.pop(ctx, 'save'),
        children: [
          TextField(
            controller: amount,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              labelText: 'كم صرفت؟',
              suffixText: 'ر.س',
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.schedule),
            title: const Text('الوقت'),
            trailing: Text(fmtTime(minute)),
            onTap: () async {
              final p = await showTimePicker(
                context: ctx,
                initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
              );
              if (p != null) set(() => minute = p.hour * 60 + p.minute);
            },
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => Navigator.pop(ctx, 'delete'),
              icon: Icon(Icons.delete_outline, color: Colors.red.shade400),
              label: Text('احذف', style: TextStyle(color: Colors.red.shade400)),
            ),
          ),
        ],
      ),
    ),
  );
  if (res == null) return;
  final all = shopSpendsOf(ref.read(appDataProvider).meta);
  if (res == 'delete') {
    await saveShopSpends(ref, [
      for (final x in all)
        if (x.id != s.id) x,
    ]);
    return;
  }
  final v = int.tryParse(amount.text.trim());
  await saveShopSpends(ref, [
    for (final x in all)
      x.id == s.id
          ? x.copyWith(
              amount: v != null && v > 0 ? v : null,
              clearAmount: v == null || v <= 0,
              minute: minute,
            )
          : x,
  ]);
}

// ---------------------------------------------------------------------------
// «ناقص شي»
// ---------------------------------------------------------------------------

/// إضافة سريعة لقائمة من أي مكان (من «صار شي»).
Future<void> showShopQuickAdd(BuildContext context, WidgetRef ref) async {
  var lists = shopListsOf(ref.read(appDataProvider).meta);
  if (lists.isEmpty) {
    final l = await addShopTemplate(
      ref,
      shopTemplates.first,
      today: ref.read(todayProvider),
    );
    lists = [l];
  }
  if (!context.mounted) return;
  final res = await showModalBottomSheet<(String, String)>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (_) => _QuickAddSheet(lists: lists),
  );
  if (res == null) return;
  final (listId, text) = res;
  final titles = [
    for (final t in text.split(RegExp(r'[،,\n]')))
      if (t.trim().isNotEmpty) t.trim(),
  ];
  if (titles.isEmpty) return;
  final l = shopListsOf(
    ref.read(appDataProvider).meta,
  ).where((x) => x.id == listId).firstOrNull;
  if (l == null) return;
  await _putList(
    ref,
    l.copyWith(
      items: [
        ...l.items,
        for (final t in titles) ShopItem(id: _newId(), title: t),
      ],
    ),
  );
  if (context.mounted) {
    toast(
      context,
      'انضاف لـ«${l.title}»',
      actionLabel: 'افتحها',
      onAction: () => openShopList(context, l.id),
    );
  }
}

class _QuickAddSheet extends StatefulWidget {
  const _QuickAddSheet({required this.lists});
  final List<ShopList> lists;
  @override
  State<_QuickAddSheet> createState() => _QuickAddSheetState();
}

class _QuickAddSheetState extends State<_QuickAddSheet> {
  final _ctrl = TextEditingController();
  final _key = GlobalKey();
  final _focus = FocusNode();
  late String _list = widget.lists.first.id;

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FormSheet(
      title: 'ناقص شي؟',
      subtitle: 'ينضاف للقائمة وتشوفه وقت المشوار',
      saveLabel: 'أضف',
      saveIcon: Icons.add,
      needs: [
        if (_ctrl.text.trim().isEmpty) Need(_key, 'وش ناقص', focus: _focus),
      ],
      onSave: () => Navigator.pop(context, (_list, _ctrl.text)),
      children: [
        TextField(
          key: _key,
          controller: _ctrl,
          focusNode: _focus,
          autofocus: true,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(hintText: 'حليب، خبز، حفاضات…'),
        ),
        if (widget.lists.length > 1) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final l in widget.lists)
                ChoiceChip(
                  label: Text(l.title),
                  selected: _list == l.id,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _list = l.id),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
