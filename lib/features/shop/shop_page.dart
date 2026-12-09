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
import '../../core/reveal.dart';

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

class ShopPage extends StatelessWidget {
  const ShopPage({super.key});

  @override
  Widget build(BuildContext context) => const SettingsPage(
    title: 'التسوّق',
    children: [ShopSection()],
  );
}

/// قسم التسوق (في «حقيبتي» وفي صفحة التسوق): القوائم، إضافة قائمة،
/// يوم التسوق، و«تسوّقت».
class ShopSection extends ConsumerWidget {
  const ShopSection({super.key, this.fresh});

  /// قائمة انضافت للتو: نبرزها.
  final String? fresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final today = ref.watch(todayProvider);
    final lists = shopListsOf(meta);
    final spends = shopSpendsOf(meta);
    final shopDay = int.tryParse(meta[shopDayKey] ?? '') ?? 0;
    const days = [
      'الاثنين',
      'الثلاثاء',
      'الأربعاء',
      'الخميس',
      'الجمعة',
      'السبت',
      'الأحد',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (lists.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: Text(
              'قوائم البيت والأولاد في مكان واحد. اكتب الغرض وسعره لو تبغى، والمجموع يصير خطتك. اشطب وأنت تتسوّق، والباقي ينتقل للمرة الجاية.',
              style: T.meta.copyWith(color: c.muted),
            ),
          ),
        for (final l in lists)
          Reveal(
            active: fresh == l.id,
            child: _ListCard(list: l, spends: spends, today: today),
          ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: PillButton(
                label: lists.isEmpty ? 'اختر أول قائمة' : 'قائمة جديدة',
                icon: Icons.add,
                soft: true,
                expand: true,
                onPressed: () => pickShopTemplate(context, ref),
              ),
            ),
            if (lists.isNotEmpty) ...[
              const SizedBox(width: 8),
              Expanded(
                child: PillButton(
                  label: 'تسوّقت',
                  icon: Icons.shopping_cart_checkout,
                  expand: true,
                  onPressed: () => showShopTripPicker(context, ref),
                ),
              ),
            ],
          ],
        ),
        if (lists.isNotEmpty)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: c.ink2),
              onPressed: () => _pickShopDay(context, ref, shopDay, days),
              icon: const Icon(Icons.event_outlined, size: 18),
              label: Text(
                shopDay == 0
                    ? 'حدّد يوم التسوق'
                    : 'يوم التسوق: ${days[shopDay - 1]}',
              ),
            ),
          ),
      ],
    );
  }
}

/// يوم التسوق المعتاد: يطلع مشوار التسوق في يومي هاليوم.
Future<void> _pickShopDay(
  BuildContext context,
  WidgetRef ref,
  int current,
  List<String> days,
) async {
  final v = await showModalBottomSheet<int>(
    context: context,
    useRootNavigator: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHeader(
              'يوم التسوق',
              subtitle: 'يطلع لك مشوار التسوق في يومي هاليوم',
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (i, d) in ['بدون', ...days].indexed)
                  ChoiceChip(
                    label: Text(d),
                    selected: current == i,
                    showCheckmark: false,
                    onSelected: (_) => Navigator.pop(ctx, i),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  if (v != null) {
    await ref.read(appDataProvider.notifier).setMeta(shopDayKey, '$v');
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
    final planned = plannedOf(l.open);
    final sub = [
      l.openCount == 0 ? 'فاضية' : nums('${l.openCount} غرض'),
      if (planned != null) 'المتوقع ${money(planned)}',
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

Future<void> pickShopTemplate(BuildContext context, WidgetRef ref) async {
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
  final _price = TextEditingController();
  final _focus = FocusNode();

  /// آخر غرض انضاف: نمرّر له ونبرزه.
  String? _fresh;

  @override
  void dispose() {
    _ctrl.dispose();
    _price.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _add(ShopList l, [String? title]) async {
    var (t, p) = parseItemPrice(title ?? _ctrl.text);
    if (t.isEmpty) return;
    if (title == null) {
      p ??= int.tryParse(_toLatin(_price.text.trim()));
      _ctrl.clear();
      _price.clear();
    }
    final item = ShopItem(
      id: _newId(),
      title: t,
      price: p != null && p > 0 ? p : null,
    );
    await _putList(ref, l.copyWith(items: [...l.items, item]));
    if (mounted) setState(() => _fresh = item.id);
    if (title == null) _focus.requestFocus();
  }

  Future<void> _editPrice(ShopList l, ShopItem i) async {
    final ctl = TextEditingController(text: i.price?.toString() ?? '');
    final v = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (ctx) => FormSheet(
        title: 'سعر «${i.title}»',
        subtitle: 'تقريبي، عشان نحسب لك المتوقع',
        saveLabel: 'احفظ',
        onSave: () => Navigator.pop(ctx, ctl.text),
        children: [
          TextField(
            controller: ctl,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              labelText: 'السعر',
              suffixText: 'ر.س',
              helperText: 'اتركه فاضي لو ما تبغى سعر',
            ),
          ),
        ],
      ),
    );
    ctl.dispose();
    if (v == null) return;
    final p = int.tryParse(_toLatin(v.trim()));
    await _putList(
      ref,
      l.copyWith(
        items: [
          for (final x in l.items)
            x.id == i.id
                ? x.copyWith(price: p, clearPrice: p == null || p <= 0)
                : x,
        ],
      ),
    );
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
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => _editPrice(l, i),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              child: Text(
                i.price == null ? '+ سعر' : money(i.price!),
                style: T.meta.copyWith(
                  color: i.price == null ? c.muted : c.ink2,
                  decoration: i.done ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
          ),
          PopupMenuButton<String>(
        icon: Icon(Icons.more_horiz, color: c.muted),
        onSelected: (v) {
          if (v == 'price') {
            _editPrice(l, i);
          } else if (v == 'keep') {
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
          const PopupMenuItem(value: 'price', child: Text('السعر')),
          PopupMenuItem(
            value: 'keep',
            child: Text(i.keep ? 'مو كل مرة' : 'يتكرر كل مرة'),
          ),
          const PopupMenuItem(value: 'delete', child: Text('احذف')),
        ],
      ),
        ],
      ),
    );
    Widget row(ShopItem i) =>
        Reveal(active: _fresh == i.id, child: itemRow(i));
    final usual = usualItems(l, spends);
    final plannedAll = plannedOf(l.items);
    final plannedOpen = plannedOf(l.open);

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
                        flex: 3,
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
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 92,
                        child: TextField(
                          controller: _price,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          textInputAction: TextInputAction.done,
                          decoration: const InputDecoration(
                            hintText: 'سعر',
                            suffixText: 'ر.س',
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 14,
                            ),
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
                  if (usual.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      'تشتريها عادة',
                      style: T.meta.copyWith(color: c.muted),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final t in usual)
                          ActionChip(
                            avatar: const Icon(Icons.add, size: 16),
                            label: Text(t),
                            onPressed: () => _add(l, t),
                          ),
                      ],
                    ),
                  ],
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
                  for (final i in l.open) row(i),
                  if (l.items.any((i) => i.done)) ...[
                    const SectionTitle('اشتريته'),
                    for (final i in l.items.where((i) => i.done)) row(i),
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
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              s.amount == null
                                  ? 'بدون مبلغ'
                                  : money(s.amount!),
                              style: T.label,
                            ),
                            if (s.amount != null && s.planned != null)
                              Text(
                                s.amount! <= s.planned!
                                    ? 'ضمن الخطة'
                                    : nums(
                                        'زاد ${fmtThousands(s.amount! - s.planned!)}',
                                      ),
                                style: T.micro.copyWith(color: c.muted),
                              ),
                          ],
                        ),
                        onTap: () => showShopSpendEdit(context, ref, s),
                      ),
                  ],
                ],
              ),
            ),
            if (plannedAll != null)
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: c.line)),
                ),
                child: Row(
                  children: [
                    Text('المتوقع', style: T.label.copyWith(color: c.ink2)),
                    const Spacer(),
                    Text(
                      plannedOpen != null && plannedOpen != plannedAll
                          ? '${money(plannedOpen)} باقي من ${money(plannedAll)}'
                          : money(plannedAll),
                      style: T.cardTitle,
                    ),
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
  final results = <String>[];
  for (final l in edited) {
    final got = l.items.where((i) => i.done).toList();
    final amount = amounts[l.id];
    if (got.isEmpty && amount == null) continue;
    final planned = tripPlanned(l);
    newSpends.add(
      ShopSpend(
        id: _newId(),
        list: l.id,
        date: today,
        minute: now,
        amount: amount,
        bought: got.length,
        planned: planned,
        items: [for (final i in got) i.title],
      ),
    );
    if (amount != null) {
      final r = tripResult(
        amount: amount,
        planned: planned,
        budgetLeft: l.budget == null
            ? null
            : l.budget! - spentIn(l, spends, today),
      );
      if (r != null) results.add(edited.length > 1 ? '${l.title}: $r' : r);
    }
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
  if (context.mounted) _done(context, newSpends, results);
}

void _done(
  BuildContext context,
  List<ShopSpend> spends, [
  List<String> results = const [],
]) {
  if (!context.mounted) return;
  final total = spends.fold<int>(0, (a, s) => a + (s.amount ?? 0));
  toast(
    context,
    total > 0
        ? ['تسوّقت · ${money(total)}', ...results].join('\n')
        : 'تسوّقت، والباقي للمرة الجاية',
  );
}

/// المتوقع للمشوار: أسعار اللي اشتريته، ولو ما شطبت شي فكل القائمة.
int? tripPlanned(ShopList l) {
  final got = l.items.where((i) => i.done);
  return got.isEmpty ? plannedOf(l.items) : plannedOf(got);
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
  // «كم صرفت؟» لكل قائمة، اختياري (مع ميزانية أو بدونها).
  late final _amounts = {
    for (final l in widget.lists) l.id: TextEditingController(),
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
                  label: Text(
                    i.price == null
                        ? i.title
                        : '${i.title} · ${money(i.price!)}',
                  ),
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
                  final planned = tripPlanned(l);
                  final parts = [
                    if (planned != null) 'المتوقع ${money(planned)}',
                    if (l.budget != null)
                      () {
                        final left =
                            l.budget! -
                            spentIn(l, widget.spends, widget.today);
                        return left >= 0
                            ? 'باقي من الميزانية ${money(left)}'
                            : 'الميزانية ${l.repeat.periodLabel} ${money(l.budget!)}';
                      }(),
                  ];
                  return parts.isEmpty ? null : parts.join(' · ');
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

String _toLatin(String t) {
  const ar = '٠١٢٣٤٥٦٧٨٩';
  for (var i = 0; i < 10; i++) {
    t = t.replaceAll(ar[i], '$i');
  }
  return t;
}

// ---------------------------------------------------------------------------
// «صار شي › تسوّقت»: من أي قائمة؟ أو قائمة جديدة.
// ---------------------------------------------------------------------------

Future<void> showShopTripPicker(BuildContext context, WidgetRef ref) async {
  final meta = ref.read(appDataProvider).meta;
  final lists = shopListsOf(meta);
  if (lists.isEmpty) return pickShopTemplate(context, ref);
  final today = ref.read(todayProvider);
  final due = {for (final l in dueLists(lists, shopSpendsOf(meta), today)) l.id};
  final ordered = [
    ...lists.where((l) => due.contains(l.id)),
    ...lists.where((l) => !due.contains(l.id)),
  ];
  final res = await showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (ctx) {
      final c = ctx.c;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetHeader(
                'تسوّقت',
                subtitle: 'من أي قائمة؟ تشطب اللي اشتريته وتكتب كم صرفت',
              ),
              for (final l in ordered)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: IconSquare(iconFor(l.icon)),
                  title: Text(l.title),
                  subtitle: Text(
                    [
                      l.openCount == 0 ? 'فاضية' : nums('${l.openCount} غرض'),
                      if (plannedOf(l.open) case final p?)
                        'المتوقع ${money(p)}',
                    ].join(' · '),
                    style: T.meta.copyWith(color: c.muted),
                  ),
                  trailing: EnterChevron(color: c.muted),
                  onTap: () => Navigator.pop(ctx, l.id),
                ),
              if (lists.length > 1)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const IconSquare(Icons.done_all),
                  title: const Text('من كذا قائمة'),
                  onTap: () => Navigator.pop(ctx, '*'),
                ),
              Divider(color: c.line),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const IconSquare(Icons.add),
                title: const Text('قائمة جديدة'),
                onTap: () => Navigator.pop(ctx, '+'),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (res == null || !context.mounted) return;
  if (res == '+') return pickShopTemplate(context, ref);
  return showShopCheckout(context, ref, only: res == '*' ? null : res);
}

// ---------------------------------------------------------------------------
// الأدوية الناقصة → قائمة الصيدلية
// ---------------------------------------------------------------------------

const _lowMedPrefix = 'shop.med.';

/// الدواء اللي باقي منه 5 أو أقل ينضاف تلقائيًا لقائمة «الصيدلية» مرة وحدة،
/// ولما ترجع تعبّي مخزونه (أكثر من 5) نرجع نراقبه.
Future<void> syncLowMedsToShop(WidgetRef ref, List<Med> meds) async {
  final data = ref.read(appDataProvider);
  final ctrl = ref.read(appDataProvider.notifier);
  final low = <Med>[];
  for (final m in meds) {
    final flag = '$_lowMedPrefix${m.id}';
    final s = m.stock;
    if (s == null) continue;
    if (s > 5) {
      if (data.meta[flag] != null) await ctrl.setMeta(flag, '');
      continue;
    }
    if ((data.meta[flag] ?? '').isEmpty) low.add(m);
  }
  if (low.isEmpty) return;
  final pharmacyT = shopTemplates.firstWhere((t) => t.icon == 'pill');
  final lists = shopListsOf(ref.read(appDataProvider).meta);
  final l =
      lists.where((x) => x.icon == 'pill' || x.title == pharmacyT.title).firstOrNull ??
      await addShopTemplate(ref, pharmacyT, today: ref.read(todayProvider));
  final fresh = shopListsOf(
    ref.read(appDataProvider).meta,
  ).where((x) => x.id == l.id).firstOrNull ?? l;
  final have = {for (final i in fresh.open) i.title};
  await _putList(
    ref,
    fresh.copyWith(
      items: [
        ...fresh.items,
        for (final m in low)
          if (!have.contains(m.name)) ShopItem(id: _newId(), title: m.name),
      ],
    ),
  );
  for (final m in low) {
    await ctrl.setMeta('$_lowMedPrefix${m.id}', '1');
  }
}
