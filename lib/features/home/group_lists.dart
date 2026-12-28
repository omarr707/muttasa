part of 'sharing_page.dart';

// ---------------------------------------------------------------------------
// قوائم المجموعة (umar 2026-12-28): كذا قائمة لكل مجموعة، ونفس الأغراض
// تنعرض بشكلين: «قائمة سريعة» أو «جدول أسعار».
//
// القائمة بطاقة shop فيها {list: 'own', text: اسمها، view: quick|priced،
// fin: آخر «خلّصت التسوّق»}، وأغراضها فيها {l: رقم القائمة، q: الكمية،
// p: سعر الوحدة}. الأغراض بدون l هي قائمة «المقاضي» الأساسية (القديمة)،
// وبطاقتها {list: 'main'} تنضاف أول ما نحتاج نحفظ لها fin.
// ---------------------------------------------------------------------------

const mainListId = 'main';

bool isListHeader(SharedItem i) =>
    i.kind == SharedKind.shop && i.payload['list'] != null;

extension ShopItemX on SharedItem {
  int get qty => ((payload['q'] as num?)?.toInt() ?? 1).clamp(1, 999);
  num? get price => payload['p'] as num?;
  num? get lineTotal => price == null ? null : price! * qty;
}

class GroupList {
  const GroupList({
    required this.id,
    required this.groupId,
    required this.name,
    required this.priced,
    required this.left,
    required this.bought,
    this.header,
    this.at,
  });
  final String id;
  final String groupId;
  final String name;

  /// تنعرض «جدول أسعار» افتراضيًا.
  final bool priced;

  /// الباقي، الأحدث فوق.
  final List<SharedItem> left;

  /// «اشتروها اليوم» (بعد آخر «خلّصت التسوّق»).
  final List<SharedItem> bought;
  final SharedItem? header;

  /// آخر إضافة فيها (لترتيب البطاقات).
  final DateTime? at;

  int get total => left.length + bought.length;
  List<SharedItem> get all => [...left, ...bought];

  /// «3 باقية من 9».
  String get status => left.isEmpty
      ? (bought.isEmpty ? 'فاضية' : 'انشرت كلها')
      : total == 1
      ? 'غرض واحد'
      : bought.isEmpty
      ? nums(countOf(total, 'غرض', 'أغراض', two: 'غرضين'))
      : nums('${left.length} باقية من $total');
}

/// ترتيب الغرض في قائمة انتشرت دفعة وحدة.
int _seqOf(SharedItem i) => (i.payload['s'] as num?)?.toInt() ?? 0;

/// قوائم المجموعة. الأساسية تطلع لو فيها أغراض من قبل.
List<GroupList> groupListsOf(GroupsSnapshot s, String groupId, Day today) {
  final all = s.of(groupId, SharedKind.shop);
  final heads = {
    for (final i in all)
      if (i.payload['list'] == 'own') i.id: i,
  };
  // ممكن جهازين يضيفون بطاقة الأساسية بنفس اللحظة: آخر fin هو المعتمد.
  SharedItem? main;
  String finOf(SharedItem? i) => '${i?.payload['fin'] ?? ''}';
  for (final i in all) {
    if (i.payload['list'] != 'main') continue;
    if (main == null || finOf(i).compareTo(finOf(main)) > 0) main = i;
  }
  final items = <String, List<SharedItem>>{};
  for (final i in all) {
    if (isListHeader(i)) continue;
    final l = i.payload['l'] as String?;
    // قائمتها ما وصلتنا: تبقى ظاهرة في الأساسية بدل ما تضيع.
    (items[heads.containsKey(l) ? l! : mainListId] ??= []).add(i);
  }
  GroupList build(String id, SharedItem? h) {
    final fin = DateTime.tryParse(finOf(h));
    // قائمة انتشرت دفعة وحدة: السيرفر يعطيها نفس الوقت، فترتيبها من «s».
    final got = items[id] ?? const <SharedItem>[];
    final mine = [
      for (final (_, i)
          in got.indexed.toList()..sort((a, b) {
            final t = b.$2.at.compareTo(a.$2.at);
            if (t != 0) return t;
            final (x, y) = (_seqOf(a.$2), _seqOf(b.$2));
            return x != y ? x.compareTo(y) : a.$1.compareTo(b.$1);
          }))
        i,
    ];
    DateTime? at = h?.at;
    for (final i in mine) {
      if (at == null || i.at.isAfter(at)) at = i.at;
    }
    return GroupList(
      id: id,
      groupId: groupId,
      name: h?.text.isNotEmpty == true ? h!.text : 'المقاضي',
      priced: h?.payload['view'] == 'priced',
      header: h,
      at: at,
      left: [
        for (final i in mine)
          if (!i.done) i,
      ],
      bought: [
        for (final i in mine)
          if (i.done &&
              i.doneAt != null &&
              Day.fromDateTime(i.doneAt!.toLocal()) == today &&
              (fin == null || i.doneAt!.isAfter(fin)))
            i,
      ]..sort((a, b) => b.doneAt!.compareTo(a.doneAt!)),
    );
  }

  return [
    if (items.containsKey(mainListId)) build(mainListId, main),
    for (final h in heads.values) build(h.id, h),
  ];
}

GroupList? groupListById(
  GroupsSnapshot s,
  String groupId,
  String id,
  Day today,
) => groupListsOf(s, groupId, today).where((l) => l.id == id).firstOrNull;

/// القائمة اللي فيها هالغرض (أو هي بطاقتها).
String listIdOf(SharedItem i, GroupsSnapshot s) {
  if (i.payload['list'] == 'own') return i.id;
  final l = i.payload['l'] as String?;
  final known = l != null && s.items.any((x) => x.id == l);
  return known ? l : mainListId;
}

String _n(num v) => v == v.roundToDouble()
    ? '${v.round()}'
    : v.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');

/// «12.5 ر.س».
String riyals(num v) => nums('${_n(v)} ر.س');

/// «المجموع» لو كل الأغراض لها سعر، وإلا «المجموع المعروف» وكم بلا سعر.
(String, String) totalOf(Iterable<(num?, int)> rows) {
  num sum = 0;
  var none = 0;
  for (final (p, q) in rows) {
    p == null ? none++ : sum += p * q;
  }
  if (none == 0) return ('المجموع', riyals(sum));
  if (none == rows.length) return ('المجموع', 'ما فيه أسعار للحين');
  final miss = none == 1
      ? 'غرض بلا سعر'
      : '${countOf(none, 'غرض', 'أغراض', two: 'غرضين')} بلا سعر';
  return ('المجموع المعروف', nums('${riyals(sum)} · $miss'));
}

Iterable<(num?, int)> _rowsOf(Iterable<SharedItem> l) => [
  for (final i in l) (i.price, i.qty),
];

/// رقم من نص كتبه المستخدم (عربي أو لاتيني، وفاصلة عشرية).
num? parsePrice(String s) {
  final t = toLatinDigits(s)
      .replaceAll('٫', '.')
      .replaceAll(',', '.')
      .replaceAll(RegExp(r'[^0-9.]'), '');
  final v = num.tryParse(t);
  return v == null || v < 0 || v > 999999 ? null : v;
}

/// أكثر شي تشترونه: من كل القوائم، ويكمّل بالأساسيات.
List<String> usualShop(GroupsSnapshot s, String groupId, {int max = 8}) {
  final counts = <String, int>{};
  for (final i in s.of(groupId, SharedKind.shop)) {
    if (isListHeader(i) || !i.done || i.text.isEmpty) continue;
    counts[i.text] = (counts[i.text] ?? 0) + 1;
  }
  final top = counts.keys.toList()
    ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  final out = top.take(max).toList();
  for (final (_, list) in _shopIdeas) {
    for (final (t, _) in list) {
      if (out.length >= max) return out;
      if (!out.contains(t)) out.add(t);
    }
  }
  return out;
}

void openGroupList(BuildContext context, String groupId, String listId) =>
    pushPage(context, GroupListPage(groupId: groupId, listId: listId));

// -- بطاقة القائمة في المجموعة -----------------------------------------------

/// قائمة سريعة: كم باقي ومعاينة وشريط. جدول أسعار: أول ثلاثة والمجموع.
class _ListCard extends StatelessWidget {
  const _ListCard({required this.list});
  final GroupList list;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final l = list;
    // «و1 غيرها» ما لها معنى: نكتب الرابع باسمه.
    final show = l.left.length == 4 ? 4 : 3;
    final names = [for (final i in l.left.take(show)) i.text].join('، ');
    final more = l.left.length - show;
    return MCard(
      onTap: () => openGroupList(context, l.groupId, l.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconSquare(
                l.priced
                    ? Icons.table_chart_outlined
                    : Icons.shopping_cart_outlined,
                bg: c.accentSoft,
                fg: c.accent,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.cardTitle,
                ),
              ),
              const SizedBox(width: 8),
              Text(l.status, style: T.meta.copyWith(color: c.muted)),
              const EnterChevron(),
            ],
          ),
          const SizedBox(height: 8),
          if (l.priced && l.total > 0) ...[
            for (final i in l.all.take(3)) _PriceLine(item: i),
            Divider(height: 14, color: c.line),
            _TotalLine(
              rows: _rowsOf(l.all),
              prefix: l.total <= 3
                  ? ''
                  : l.total == 4
                  ? '+ غرض ثاني · '
                  : '+ ${countOf(l.total - 3, 'غرض', 'أغراض', two: 'غرضين')} · ',
            ),
          ] else ...[
            Text(
              l.left.isEmpty
                  ? 'ما بقي شي'
                  : nums(more > 0 ? '$names و$more غيرها' : names),
              style: T.body.copyWith(color: c.ink2),
            ),
            if (l.bought.isNotEmpty) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: l.bought.length / l.total,
                  minHeight: 6,
                  backgroundColor: c.sunk,
                  color: c.good,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _PriceLine extends StatelessWidget {
  const _PriceLine({required this.item});
  final SharedItem item;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final st = T.body.copyWith(
      color: item.done ? c.muted : c.ink,
      decoration: item.done ? TextDecoration.lineThrough : null,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              item.text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: st,
            ),
          ),
          Text(nums('${item.qty} ×'), style: T.meta.copyWith(color: c.muted)),
          SizedBox(
            width: 70,
            child: Text(
              item.lineTotal == null ? '—' : nums(_n(item.lineTotal!)),
              textAlign: TextAlign.end,
              style: T.label.copyWith(fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

class _TotalLine extends StatelessWidget {
  const _TotalLine({required this.rows, this.prefix = ''});
  final Iterable<(num?, int)> rows;
  final String prefix;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final (label, value) = totalOf(rows);
    return Row(
      children: [
        Text(nums('$prefix$label'), style: T.meta.copyWith(color: c.ink2)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: T.label.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

// -- أجزاء مشتركة بين القائمة والمسودة ----------------------------------------

/// «اكتب غرض…» وزر +: زر الكيبورد و+ يضيفون بنفس الطريقة، والمؤشر يبقى.
class _AddLine extends StatefulWidget {
  const _AddLine({super.key, required this.hint, required this.onAdd});
  final String hint;
  final ValueChanged<String> onAdd;
  @override
  State<_AddLine> createState() => _AddLineState();
}

class _AddLineState extends State<_AddLine> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _add() {
    final t = _text.text.trim();
    _focus.requestFocus();
    if (t.isEmpty) return;
    _text.clear();
    widget.onAdd(t);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _text,
            focusNode: _focus,
            maxLength: 80,
            textInputAction: TextInputAction.done,
            // ما نسكّر الكيبورد: تكتب اللي بعده على طول.
            onEditingComplete: _add,
            decoration: InputDecoration(hintText: widget.hint, counterText: ''),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filled(
          tooltip: 'أضف الغرض',
          style: IconButton.styleFrom(
            minimumSize: const Size(48, 48),
            backgroundColor: c.accent,
            foregroundColor: c.onAccent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(R.md),
            ),
          ),
          onPressed: _add,
          icon: const Icon(Icons.add),
        ),
      ],
    );
  }
}

/// بلاطات ملوّنة: «تشترونه دايمًا»، والأصناف كلها بلمسة.
class _ShopTiles extends StatefulWidget {
  const _ShopTiles({
    required this.usual,
    required this.has,
    required this.onAdd,
    required this.onRemove,
  });
  final List<String> usual;
  final bool Function(String) has;
  final ValueChanged<String> onAdd;
  final ValueChanged<String> onRemove;
  @override
  State<_ShopTiles> createState() => _ShopTilesState();
}

class _ShopTilesState extends State<_ShopTiles> {
  var _all = false;

  Widget _tile(BuildContext context, String t) {
    final c = context.c;
    final (ic, col) = shopLook(t, c);
    final on = widget.has(t);
    return Semantics(
      button: true,
      selected: on,
      label: t,
      excludeSemantics: true,
      child: Material(
        color: on ? col : col.withValues(alpha: .13),
        borderRadius: BorderRadius.circular(R.md),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            on ? widget.onRemove(t) : widget.onAdd(t);
          },
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  on ? Icons.check_circle : ic,
                  size: 22,
                  color: on ? Colors.white : col,
                ),
                const SizedBox(height: 4),
                Flexible(
                  child: Text(
                    t,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: T.micro.copyWith(
                      color: on ? Colors.white : c.ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final h = 72.0 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.5);
    Widget grid(List<String> l) =>
        PickGrid(height: h, children: [for (final t in l) _tile(context, t)]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        grid(widget.usual),
        if (_all)
          for (final (name, list) in _shopIdeas) ...[
            FieldLabel(name),
            grid([for (final (t, _) in list) t]),
          ],
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            style: TextButton.styleFrom(
              foregroundColor: c.accent,
              padding: EdgeInsets.zero,
              textStyle: T.label.copyWith(fontSize: 13),
            ),
            onPressed: () => setState(() => _all = !_all),
            child: Text(_all ? 'أخفِ باقي الأصناف' : 'كل الأصناف'),
          ),
        ),
      ],
    );
  }
}

/// عدّاد كمية صغير بمساحة لمس كافية.
class _QtyStepper extends StatelessWidget {
  const _QtyStepper({
    required this.name,
    required this.qty,
    required this.onChanged,
  });
  final String name;
  final int qty;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget b(IconData i, String tip, int to) => InkResponse(
      radius: 20,
      onTap: to < 1 || to > 999 ? null : () => onChanged(to),
      child: Semantics(
        button: true,
        label: tip,
        child: SizedBox(
          width: 30,
          height: 40,
          child: Icon(i, size: 17, color: to < 1 ? c.line : c.accent),
        ),
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        b(Icons.add, 'زد كمية $name', qty + 1),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 18),
          child: Text(
            nums('$qty'),
            textAlign: TextAlign.center,
            style: T.label.copyWith(fontSize: 13),
          ),
        ),
        b(Icons.remove, 'نقّص كمية $name', qty - 1),
      ],
    );
  }
}

/// سعر الوحدة: ينحفظ لحاله وأنت تكتب. فاضي = بلا سعر.
class _PriceField extends StatefulWidget {
  const _PriceField({
    super.key,
    required this.name,
    required this.value,
    required this.onChanged,
  });
  final String name;
  final num? value;
  final ValueChanged<num?> onChanged;
  @override
  State<_PriceField> createState() => _PriceFieldState();
}

class _PriceFieldState extends State<_PriceField> {
  late final _text = TextEditingController(
    text: widget.value == null ? '' : _n(widget.value!),
  );
  late final _focus = FocusNode()..addListener(_blur);
  late num? _saved = widget.value;
  Timer? _wait;

  @override
  void didUpdateWidget(_PriceField old) {
    super.didUpdateWidget(old);
    // عدّله غيرك وأنت ما تكتب فيه: ناخذ الجديد.
    if (widget.value != _saved && !_focus.hasFocus) {
      _saved = widget.value;
      _text.text = widget.value == null ? '' : _n(widget.value!);
    }
  }

  void _blur() {
    if (!_focus.hasFocus) _save();
  }

  void _save() {
    _wait?.cancel();
    final v = parsePrice(_text.text);
    if (v == _saved) return;
    _saved = v;
    widget.onChanged(v);
  }

  @override
  void deactivate() {
    // طلع من الصفحة وهو يكتب: ما يضيع السعر.
    if (_wait?.isActive ?? false) {
      _wait!.cancel();
      final v = parsePrice(_text.text);
      final f = widget.onChanged;
      if (v != _saved) {
        _saved = v;
        Future.microtask(() => f(v));
      }
    }
    super.deactivate();
  }

  @override
  void dispose() {
    _wait?.cancel();
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      label: 'سعر ${widget.name}',
      child: TextField(
        controller: _text,
        focusNode: _focus,
        textAlign: TextAlign.center,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: TextInputAction.done,
        style: T.body,
        onChanged: (_) {
          _wait?.cancel();
          _wait = Timer(const Duration(milliseconds: 500), _save);
        },
        onSubmitted: (_) => _save(),
        decoration: InputDecoration(
          hintText: '—',
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 4,
            vertical: 10,
          ),
          hintStyle: T.body.copyWith(color: c.muted),
        ),
      ),
    );
  }
}

/// صف في جدول الأسعار (القائمة والمسودة). على الشاشة الصغيرة أو الخط
/// الكبير ينقسم سطرين بدل ما ينقطع.
class _TableRow extends StatelessWidget {
  const _TableRow({
    super.key,
    required this.name,
    required this.qty,
    required this.price,
    required this.onQty,
    required this.onPrice,
    required this.fieldKey,
    this.lead,
    this.trail,
    this.under,
    this.onName,
  });

  /// لمسة على اسم الغرض: تأشّره، مثل القائمة السريعة.
  final VoidCallback? onName;
  final String name;
  final int qty;
  final num? price;
  final ValueChanged<int> onQty;
  final ValueChanged<num?> onPrice;
  final Key fieldKey;
  final Widget? lead;
  final Widget? trail;
  final Widget? under;

  /// سطرين لو الأعمدة ما تكفي.
  static bool stacked(BuildContext context, double width) =>
      width / MediaQuery.textScalerOf(context).scale(1) < 330;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final total = price == null ? '—' : nums(_n(price! * qty));
    final label = InkWell(
      onTap: onName,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: onName == null ? 0 : 44),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          heightFactor: 1,
          child: Text(
            name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: T.body,
          ),
        ),
      ),
    );
    final field = _PriceField(
      key: fieldKey,
      name: name,
      value: price,
      onChanged: onPrice,
    );
    final sum = Text(
      total,
      textAlign: TextAlign.end,
      maxLines: 1,
      style: T.label.copyWith(fontSize: 13),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final stack = stacked(context, box.maxWidth);
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (stack) ...[
                Row(
                  children: [
                    ?lead,
                    Expanded(child: label),
                    sum,
                    ?trail,
                  ],
                ),
                Row(
                  children: [
                    const SizedBox(width: 40),
                    _QtyStepper(name: name, qty: qty, onChanged: onQty),
                    const SizedBox(width: 8),
                    Text('×', style: T.body.copyWith(color: c.muted)),
                    const SizedBox(width: 8),
                    Expanded(child: field),
                  ],
                ),
              ] else
                Row(
                  children: [
                    ?lead,
                    Expanded(child: label),
                    _QtyStepper(name: name, qty: qty, onChanged: onQty),
                    const SizedBox(width: 4),
                    SizedBox(width: 62, child: field),
                    SizedBox(width: 58, child: sum),
                    ?trail,
                  ],
                ),
              ?under,
            ],
          ),
        );
      },
    );
  }
}

/// رؤوس الجدول: البند · الكمية · سعر الوحدة · الإجمالي.
class _TableHead extends StatelessWidget {
  const _TableHead({this.lead = 0, this.trail = 0});
  final double lead;
  final double trail;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (_TableRow.stacked(context, box.maxWidth)) {
        return const SizedBox(height: 4);
      }
      final st = T.micro.copyWith(color: context.c.muted);
      return Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 4),
        child: Row(
          children: [
            SizedBox(width: lead),
            Expanded(child: Text('البند', style: st)),
            SizedBox(
              width: 82,
              child: Text('الكمية', textAlign: TextAlign.center, style: st),
            ),
            SizedBox(
              width: 62,
              child: Text(
                'سعر الوحدة',
                maxLines: 1,
                textAlign: TextAlign.center,
                style: st,
              ),
            ),
            SizedBox(
              width: 58,
              child: Text('الإجمالي', textAlign: TextAlign.end, style: st),
            ),
            SizedBox(width: trail),
          ],
        ),
      );
    },
  );
}

// -- صفحة القائمة -------------------------------------------------------------

String _viewKey(String groupId, String listId) => 'grp.view.$groupId.$listId';

class GroupListPage extends ConsumerStatefulWidget {
  const GroupListPage({super.key, required this.groupId, required this.listId});
  final String groupId;
  final String listId;
  @override
  ConsumerState<GroupListPage> createState() => _GroupListPageState();
}

class _GroupListPageState extends ConsumerState<GroupListPage> {
  var _tiles = false;
  var _showDone = true;

  /// «ابدأ التسوّق»: التأشير بس، بدون الإضافة وطريقة العرض.
  var _trip = false;
  String? _flash;

  GroupsController get _ctrl => ref.read(groupsProvider.notifier);
  bool get _isMain => widget.listId == mainListId;

  GroupList? _list(GroupsSnapshot s) =>
      groupListById(s, widget.groupId, widget.listId, ref.read(todayProvider));

  Future<void> _add(String t) async {
    final l = _list(ref.read(groupsProvider).snap);
    final have = l?.left.where((i) => i.text == t).firstOrNull;
    if (have != null) {
      setState(() => _flash = have.id);
      toast(context, '«$t» موجود في القائمة.');
      return;
    }
    final id = await _ctrl.add(widget.groupId, SharedKind.shop, {
      'text': t,
      if (!_isMain) 'l': widget.listId,
    });
    if (mounted) setState(() => _flash = id);
  }

  void _tick(SharedItem i) {
    final done = !i.done;
    HapticFeedback.selectionClick();
    unawaited(_ctrl.setDone(i, done));
    toast(
      context,
      done ? 'اشتريت «${i.text}».' : 'رجع «${i.text}» للقائمة.',
      actionLabel: 'تراجع',
      onAction: () => _ctrl.setDone(i, !done),
    );
  }

  Future<void> _delete(SharedItem i) async {
    await _ctrl.delete(i);
    if (!mounted) return;
    toast(
      context,
      'انحذف «${i.text}».',
      actionLabel: 'تراجع',
      onAction: () => _ctrl.add(i.groupId, SharedKind.shop, i.payload),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final st = ref.watch(groupsProvider);
    final today = ref.watch(todayProvider);
    final g = st.snap.group(widget.groupId);
    final l =
        groupListById(st.snap, widget.groupId, widget.listId, today) ??
        (_isMain
            ? GroupList(
                id: mainListId,
                groupId: widget.groupId,
                name: 'المقاضي',
                priced: false,
                left: const [],
                bought: const [],
              )
            : null);
    if (g == null || l == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(
          child: Text('القائمة ما عادت موجودة', style: T.body),
        ),
      );
    }
    final key = _viewKey(widget.groupId, widget.listId);
    final saved = ref.watch(appDataProvider.select((d) => d.meta[key]));
    final priced = saved == null ? l.priced : saved == 'priced';
    final me = _ctrl.myId;
    return LayoutBuilder(
      builder: (context, box) {
        final tight = box.maxHeight < 400;
        return Scaffold(
          appBar: AppBar(
            title: _TitleSub(l.name, l.status),
            actions: [
              if (l.header != null && l.id != mainListId)
                PopupMenuButton<String>(
                  tooltip: 'خيارات القائمة',
                  onSelected: (v) => v == 'name'
                      ? _rename(l)
                      : confirmDeleteList(context, ref, l, pop: true),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'name', child: Text('غيّر الاسم')),
                    PopupMenuItem(value: 'delete', child: Text('احذف القائمة')),
                  ],
                ),
            ],
          ),
          // جوال صغير والكيبورد مفتوح: المكان للأغراض، والشريط يرجع بعده.
          bottomNavigationBar: tight
              ? null
              : _BottomBar(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (priced && l.total > 0) ...[
                        _TotalLine(rows: _rowsOf(l.all)),
                        const SizedBox(height: 8),
                      ],
                      if (!_trip && l.bought.isEmpty)
                        PillButton(
                          label: 'ابدأ التسوّق',
                          icon: Icons.shopping_cart_outlined,
                          soft: true,
                          expand: true,
                          onPressed: () => l.left.isEmpty
                              ? toast(context, 'أضف أغراض للقائمة أول.')
                              : setState(() => _trip = true),
                        )
                      else
                        PillButton(
                          label: 'خلّصت التسوّق',
                          icon: Icons.shopping_bag_outlined,
                          soft: true,
                          expand: true,
                          onPressed: () async {
                            if (l.bought.isEmpty) {
                              toast(context, 'أشّر على اللي اشتريته أول.');
                              return;
                            }
                            await showFinishTrip(
                              context,
                              ref,
                              l,
                              priced: priced,
                            );
                            if (mounted) setState(() => _trip = false);
                          },
                        ),
                    ],
                  ),
                ),
          body: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: SharedBadge(group: g),
              ),
              const SizedBox(height: 10),
              if (_trip)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'أشّر على كل غرض تشتريه.',
                        style: T.body.copyWith(color: c.ink2),
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: c.accent),
                      onPressed: () => setState(() => _trip = false),
                      child: const Text('أضف أغراض'),
                    ),
                  ],
                )
              else ...[
                Segmented<bool>(
                  values: const [false, true],
                  labels: const ['قائمة سريعة', 'جدول أسعار'],
                  selected: priced,
                  // طريقة العرض لك أنت؛ الأغراض نفسها.
                  onChanged: (v) => ref
                      .read(appDataProvider.notifier)
                      .setMeta(key, v ? 'priced' : 'quick'),
                ),
                const SizedBox(height: 10),
                _AddLine(hint: 'أضف غرض…', onAdd: _add),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: c.accent,
                      padding: EdgeInsets.zero,
                      textStyle: T.label.copyWith(fontSize: 13),
                    ),
                    onPressed: () => setState(() => _tiles = !_tiles),
                    child: Text(
                      _tiles
                          ? 'أخفِ الاقتراحات'
                          : 'اقتراحات من اللي تشترونه دايمًا',
                    ),
                  ),
                ),
                if (_tiles)
                  _ShopTiles(
                    usual: usualShop(st.snap, widget.groupId),
                    has: (t) => l.left.any((i) => i.text == t),
                    onAdd: _add,
                    onRemove: (t) {
                      for (final i in l.left) {
                        if (i.text == t) unawaited(_ctrl.delete(i));
                      }
                    },
                  ),
              ],
              SectionTitle(nums('الباقي (${l.left.length})')),
              if (l.left.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Text(
                    l.bought.isEmpty
                        ? 'القائمة فاضية. اكتب أول غرض فوق.'
                        : 'كل الأغراض انشرت',
                    textAlign: TextAlign.center,
                    style: T.body.copyWith(color: c.muted),
                  ),
                )
              else
                MCard(
                  padding: const EdgeInsets.fromLTRB(10, 2, 4, 2),
                  child: Column(
                    children: [
                      if (priced) const _TableHead(lead: 44),
                      for (final i in l.left)
                        Dismissible(
                          key: ValueKey(i.id),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            alignment: AlignmentDirectional.centerEnd,
                            padding: const EdgeInsetsDirectional.only(end: 16),
                            child: Icon(Icons.delete_outline, color: c.muted),
                          ),
                          onDismissed: (_) => _delete(i),
                          child: Reveal(
                            active: _flash == i.id,
                            child: priced ? _tableRow(i, st) : _quickRow(i, st),
                          ),
                        ),
                    ],
                  ),
                ),
              if (l.bought.isNotEmpty) ...[
                InkWell(
                  onTap: () => setState(() => _showDone = !_showDone),
                  child: SectionTitle(
                    nums('اشتروها اليوم (${l.bought.length})'),
                    trailing: Text(
                      _showDone ? 'إخفاء' : 'عرض',
                      style: T.label.copyWith(color: c.accent),
                    ),
                  ),
                ),
                if (_showDone)
                  MCard(
                    padding: const EdgeInsets.fromLTRB(14, 2, 4, 2),
                    child: Column(
                      children: [
                        for (final i in l.bought)
                          InkWell(
                            onTap: () => _tick(i),
                            child: Row(
                              children: [
                                _TickBox(item: i, onTap: () => _tick(i)),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        i.text,
                                        style: T.body.copyWith(
                                          color: c.muted,
                                          decoration:
                                              TextDecoration.lineThrough,
                                        ),
                                      ),
                                      Text(
                                        i.doneBy == me
                                            ? 'اشتريته أنت'
                                            : 'اشتُري · ${g.nameOf(i.doneBy)}',
                                        style: T.micro.copyWith(color: c.muted),
                                      ),
                                    ],
                                  ),
                                ),
                                if (i.lineTotal != null)
                                  Text(
                                    nums(_n(i.lineTotal!)),
                                    style: T.meta.copyWith(color: c.muted),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }

  /// ◷ أو ! على الغرض نفسه لو ما وصل للحين.
  Widget? _sendLine(SharedItem i, GroupsState st) => switch (st.sending[i.id]) {
    SendState.failed => Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 44),
        child: _RetryLink(itemIds: [i.id]),
      ),
    ),
    _ => null,
  };

  Widget _tableRow(SharedItem i, GroupsState st) => _TableRow(
    fieldKey: ValueKey('price:${i.id}'),
    name: i.text,
    qty: i.qty,
    price: i.price,
    lead: _TickBox(item: i, onTap: () => _tick(i)),
    onName: () => _tick(i),
    onQty: (q) => _ctrl.update(i, {'q': q}),
    onPrice: (p) => _ctrl.update(i, {'p': p}),
    under: _sendLine(i, st),
  );

  Widget _quickRow(SharedItem i, GroupsState st) {
    final c = context.c;
    final sub = [
      if (i.qty > 1) nums('× ${i.qty}'),
      if (i.price != null) '${riyals(i.price!)}${i.qty > 1 ? ' للحبة' : ''}',
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => _tick(i),
          child: Row(
            children: [
              _TickBox(item: i, onTap: () => _tick(i)),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(i.text, style: T.cardTitle),
                      if (sub.isNotEmpty)
                        Text(sub, style: T.meta.copyWith(color: c.muted)),
                    ],
                  ),
                ),
              ),
              if (st.sending[i.id] == SendState.pending)
                Icon(Icons.schedule, size: 14, color: c.muted),
              IconButton(
                tooltip: 'عدّل ${i.text}',
                onPressed: () => _edit(i),
                icon: Icon(Icons.edit_outlined, size: 18, color: c.muted),
              ),
            ],
          ),
        ),
        ?_sendLine(i, st),
      ],
    );
  }

  Future<void> _edit(SharedItem i) async {
    final act = await showAppSheet<Object>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => _ItemEditSheet(item: i),
    );
    if (act == 'delete') {
      await _delete(i);
    } else if (act is Map<String, Object?>) {
      await _ctrl.update(i, act);
    }
  }

  Future<void> _rename(GroupList l) async {
    final name = await askText(context, title: 'اسم القائمة', initial: l.name);
    if (name != null) await _ctrl.update(l.header!, {'text': name});
  }
}

/// مربع التأشير بمساحة لمس 44.
class _TickBox extends StatelessWidget {
  const _TickBox({required this.item, required this.onTap});
  final SharedItem item;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      checked: item.done,
      label: item.done ? 'رجّع ${item.text} للقائمة' : 'اشتريت ${item.text}',
      excludeSemantics: true,
      child: InkResponse(
        radius: 22,
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(
            item.done ? Icons.check_circle : Icons.radio_button_unchecked,
            size: 23,
            color: item.done ? c.good : c.muted,
          ),
        ),
      ),
    );
  }
}

/// «مشتركة مع بيتنا»: تفرّق قائمة المجموعة عن قوائمك الخاصة.
class SharedBadge extends StatelessWidget {
  const SharedBadge({super.key, required this.group});
  final Group group;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.waterSoft,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.groups_outlined, size: 14, color: c.water),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              'مشتركة مع ${group.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: T.micro.copyWith(color: c.water),
            ),
          ),
        ],
      ),
    );
  }
}

/// سؤال نصي قصير (اسم).
Future<String?> askText(
  BuildContext context, {
  required String title,
  String initial = '',
}) async {
  final ctl = TextEditingController(text: initial);
  final v = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctl,
        autofocus: true,
        maxLength: 60,
        onSubmitted: (v) => Navigator.pop(ctx, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('إلغاء'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, ctl.text),
          child: const Text('احفظ'),
        ),
      ],
    ),
  );
  final t = v?.trim() ?? '';
  return t.isEmpty || t == initial ? null : t;
}

Future<void> confirmDeleteList(
  BuildContext context,
  WidgetRef ref,
  GroupList l, {
  bool pop = false,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      content: Text(
        nums(
          'تحذف «${l.name}»؟ تختفي من عند الكل، ومعها ${countOf(l.total, 'غرض', 'أغراض', two: 'غرضين')}.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('لا'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('احذفها'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  final ctrl = ref.read(groupsProvider.notifier);
  if (pop && context.mounted) Navigator.pop(context);
  // كل أغراضها (حتى اللي انشرت قبل)، ثم بطاقتها.
  final snap = ref.read(groupsProvider).snap;
  for (final i in snap.of(l.groupId, SharedKind.shop)) {
    if (i.payload['l'] == l.id) await ctrl.delete(i);
  }
  final h = l.header;
  if (h != null) await ctrl.delete(h);
}

/// تعديل غرض: الاسم والكمية والسعر (اختياري)، والحذف.
class _ItemEditSheet extends StatefulWidget {
  const _ItemEditSheet({required this.item});
  final SharedItem item;
  @override
  State<_ItemEditSheet> createState() => _ItemEditSheetState();
}

class _ItemEditSheetState extends State<_ItemEditSheet> {
  late final _name = TextEditingController(text: widget.item.text);
  late final _price = TextEditingController(
    text: widget.item.price == null ? '' : _n(widget.item.price!),
  );
  late var _qty = widget.item.qty;

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
    title: 'عدّل الغرض',
    saveLabel: 'احفظ',
    onSave: _name.text.trim().isEmpty
        ? null
        : () => Navigator.pop(context, <String, Object?>{
            'text': _name.text.trim(),
            'q': _qty,
            'p': parsePrice(_price.text),
          }),
    children: [
      TextField(
        controller: _name,
        maxLength: 80,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(counterText: ''),
      ),
      const FieldLabel('الكمية'),
      NumberStepper(
        value: _qty,
        min: 1,
        onChanged: (v) => setState(() => _qty = v.toInt()),
      ),
      const FieldLabel('سعر الوحدة (اختياري)'),
      TextField(
        controller: _price,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(suffixText: 'ر.س'),
      ),
      const SizedBox(height: 8),
      TextButton.icon(
        style: TextButton.styleFrom(foregroundColor: context.c.coral),
        onPressed: () => Navigator.pop(context, 'delete'),
        icon: const Icon(Icons.delete_outline, size: 18),
        label: const Text('احذف الغرض'),
      ),
    ],
  );
}

// -- «خلّصت التسوّق» ----------------------------------------------------------

Future<void> showFinishTrip(
  BuildContext context,
  WidgetRef ref,
  GroupList l, {
  bool priced = false,
}) async {
  final r = await showAppSheet<(int?, bool)>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (_) => _FinishSheet(list: l, priced: priced),
  );
  if (r == null || !context.mounted) return;
  final (amount, summary) = r;
  final ctrl = ref.read(groupsProvider.notifier);
  final data = ref.read(appDataProvider.notifier);
  final h = l.header;
  final before = h?.payload['fin'];
  final fin = DateTime.now().toUtc().toIso8601String();
  String? added;
  if (h != null) {
    await ctrl.update(h, {'fin': fin});
  } else {
    added = await ctrl.add(l.groupId, SharedKind.shop, {
      'list': 'main',
      'text': l.name,
      'fin': fin,
    });
  }
  ctrl.endShop(l.groupId, send: summary);
  // المبلغ عندك أنت بس، مع باقي مشاويرك في «سجلّاتي».
  final oldSpends = ref.read(appDataProvider).meta[shopSpendKey];
  if (amount != null) {
    final all = shopSpendsOf(ref.read(appDataProvider).meta);
    await data.setMeta(
      shopSpendKey,
      encodeShopSpends([
        ShopSpend(
          id: 'g${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
          list: 'grp:${l.id}',
          date: ref.read(todayProvider),
          minute: ref.read(nowMinuteProvider),
          amount: amount,
          bought: l.bought.length,
          items: [for (final i in l.bought) i.text],
        ),
        ...all,
      ]),
    );
  }
  if (!context.mounted) return;
  toast(
    context,
    nums(
      [
        'خلص المشوار${amount == null ? '' : ' بـ${riyals(amount)}'}.',
        l.left.isEmpty
            ? 'القائمة فاضية.'
            : 'باقي ${countOf(l.left.length, 'غرض', 'أغراض', two: 'غرضين')} للمرة الجاية.',
        if (summary) 'وأرسلنا الملخّص.',
      ].join(' '),
    ),
    actionLabel: 'تراجع',
    onAction: () async {
      if (h != null) {
        await ctrl.update(h, {'fin': before});
      } else {
        final x = ref
            .read(groupsProvider)
            .snap
            .items
            .where((i) => i.id == added)
            .firstOrNull;
        if (x != null) await ctrl.delete(x);
      }
      if (amount != null) {
        oldSpends == null
            ? await data.deleteMeta(shopSpendKey)
            : await data.setMeta(shopSpendKey, oldSpends);
      }
    },
  );
}

class _FinishSheet extends StatefulWidget {
  const _FinishSheet({required this.list, required this.priced});
  final GroupList list;
  final bool priced;
  @override
  State<_FinishSheet> createState() => _FinishSheetState();
}

class _FinishSheetState extends State<_FinishSheet> {
  final _amount = TextEditingController();
  var _summary = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final l = widget.list;
    // السجل بالريال الصحيح، فنعرض نفس الرقم اللي بينحفظ.
    final v = parsePrice(_amount.text)?.round();
    final has = v != null && v > 0;
    Widget stat(String n, String t, Color col) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: c.sunk,
          borderRadius: BorderRadius.circular(R.md),
        ),
        child: Column(
          children: [
            Text(nums(n), style: T.stat.copyWith(fontSize: 22, color: col)),
            Text(t, style: T.meta.copyWith(color: c.muted)),
          ],
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetHeader('خلّصت التسوّق'),
              Row(
                children: [
                  stat('${l.bought.length}', 'انشرت', c.good),
                  const SizedBox(width: 8),
                  stat('${l.left.length}', 'تبقى في القائمة', c.ink),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                l.left.isEmpty
                    ? 'ما يبقى شي في القائمة.'
                    : 'يبقى: ${[for (final i in l.left) i.text].join('، ')}',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: T.body.copyWith(color: c.ink2),
              ),
              const FieldLabel('كم دفعت؟ (اختياري، يبقى عندك أنت)'),
              TextField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(suffixText: 'ر.س'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('أرسل ملخّص للمجموعة', style: T.body),
                subtitle: Text(
                  'إشعار واحد للي مفعّلين ملخّص المقاضي',
                  style: T.meta.copyWith(color: c.muted),
                ),
                value: _summary,
                onChanged: (x) => setState(() => _summary = x),
              ),
              const SizedBox(height: 4),
              if (has) ...[
                PrimaryButton(
                  label: 'سجّل ${riyals(v)}',
                  onPressed: () => Navigator.pop(context, (v, _summary)),
                ),
                const SizedBox(height: 8),
              ],
              PillButton(
                label: 'إنهاء بدون مبلغ',
                soft: has,
                expand: true,
                onPressed: () => Navigator.pop(context, (null, _summary)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// -- قائمة جديدة --------------------------------------------------------------

/// «أضف قائمة»: سريعة، أو جدول أسعار، أو قائمة جاهزة عندك تشاركها.
/// إضافة الأغراض على قائمة منشورة مكانها داخل القائمة نفسها.
Future<void> showNewListSheet(
  BuildContext context,
  WidgetRef ref,
  Group g,
) async {
  final pick = await showAppSheet<String>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHeader('أضف قائمة'),
            _AddRow(
              icon: Icons.shopping_cart_outlined,
              title: 'قائمة سريعة',
              sub: 'أغراض تكتبها سطر سطر وتأشّرون عليها',
              onTap: () => Navigator.pop(ctx, 'quick'),
            ),
            _AddRow(
              icon: Icons.table_chart_outlined,
              title: 'جدول أسعار',
              sub: 'الكمية وسعر الوحدة والمجموع',
              onTap: () => Navigator.pop(ctx, 'priced'),
            ),
            _AddRow(
              icon: Icons.ios_share,
              title: 'شارك قائمة موجودة',
              sub: 'من قوائمك الجاهزة في «حقيبتي»',
              onTap: () => Navigator.pop(ctx, 'share'),
            ),
          ],
        ),
      ),
    ),
  );
  if (pick == null || !context.mounted) return;
  if (pick == 'share') {
    await pickMyListToShare(context, ref, g);
  } else {
    pushPage(context, NewListPage(groupId: g.id, priced: pick == 'priced'));
  }
}

/// صف في ورقة الإضافة: أيقونة، اسم، وصف.
class _AddRow extends StatelessWidget {
  const _AddRow({
    required this.icon,
    required this.title,
    required this.sub,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String sub;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return InkWell(
      borderRadius: BorderRadius.circular(R.md),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
        child: Row(
          children: [
            IconSquare(icon, bg: c.accentSoft, fg: c.accent),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: T.cardTitle),
                  Text(sub, style: T.meta.copyWith(color: c.muted)),
                ],
              ),
            ),
            const EnterChevron(),
          ],
        ),
      ),
    );
  }
}

/// غرض في المسودة.
class _Draft {
  _Draft(this.id, this.text, {this.qty = 1, this.price});
  final int id;
  final String text;
  int qty;
  num? price;
}

String _draftKey(String groupId) => 'grp.draft.$groupId';

/// قائمة جديدة: مسودة عندك لين تضغط «انشر القائمة». لو طلعت، ترجع لها.
class NewListPage extends ConsumerStatefulWidget {
  const NewListPage({super.key, required this.groupId, this.priced = false});
  final String groupId;
  final bool priced;
  @override
  ConsumerState<NewListPage> createState() => _NewListPageState();
}

class _NewListPageState extends ConsumerState<NewListPage> {
  final _name = TextEditingController();
  final _items = <_Draft>[];
  final _addKey = GlobalKey();
  late var _priced = widget.priced;
  var _n0 = 0;
  var _restored = false;
  late final AppController _data = ref.read(appDataProvider.notifier);

  @override
  void initState() {
    super.initState();
    final raw = ref.read(appDataProvider).meta[_draftKey(widget.groupId)];
    if (raw == null) return;
    try {
      final j = (jsonDecode(raw) as Map).cast<String, Object?>();
      _name.text = j['t'] as String? ?? '';
      for (final x in (j['i'] as List? ?? const [])) {
        final m = (x as Map).cast<String, Object?>();
        _items.add(
          _Draft(
            _n0++,
            m['t']! as String,
            qty: (m['q'] as num?)?.toInt() ?? 1,
            price: m['p'] as num?,
          ),
        );
      }
      _restored = _items.isNotEmpty;
    } catch (_) {}
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _changed() {
    setState(() {});
    final key = _draftKey(widget.groupId);
    if (_items.isEmpty && _name.text.trim().isEmpty) {
      unawaited(_data.deleteMeta(key));
      return;
    }
    unawaited(
      _data.setMeta(
        key,
        jsonEncode({
          't': _name.text,
          'i': [
            for (final i in _items)
              {'t': i.text, 'q': i.qty, if (i.price != null) 'p': i.price},
          ],
        }),
      ),
    );
  }

  void _add(String t) {
    if (_items.any((i) => i.text == t)) {
      toast(context, '«$t» موجود في القائمة.');
      return;
    }
    _items.add(_Draft(_n0++, t));
    _changed();
  }

  void _remove(_Draft i) {
    _items.remove(i);
    _changed();
  }

  Future<void> _publish() async {
    final name = _name.text.trim();
    final id = await publishList(
      ref.read(groupsProvider.notifier),
      widget.groupId,
      name: name.isEmpty ? 'قائمة جديدة' : name,
      priced: _priced,
      items: [for (final i in _items) (i.text, i.qty, i.price)],
    );
    if (id == null) return;
    await _data.deleteMeta(_draftKey(widget.groupId));
    if (!mounted) return;
    final nav = Navigator.of(context)..pop();
    if (nav.context.mounted) {
      await openSharedItem(nav.context, ref, widget.groupId, id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final snap = ref.watch(groupsProvider.select((s) => s.snap));
    final g = snap.group(widget.groupId);
    if (g == null) return Scaffold(appBar: AppBar());
    final anyPrice = _items.any((i) => i.price != null);
    return Scaffold(
      appBar: AppBar(
        title: const _TitleSub(
          'قائمة جديدة',
          'مسودة عندك، ما أحد يشوفها قبل النشر',
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                children: [
                  if (_restored)
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'كمّلنا لك مسودتك السابقة.',
                            style: T.meta.copyWith(color: c.muted),
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            _items.clear();
                            _name.clear();
                            _restored = false;
                            _changed();
                          },
                          child: const Text('ابدأ من جديد'),
                        ),
                      ],
                    ),
                  const FieldLabel('اسم القائمة'),
                  TextField(
                    controller: _name,
                    maxLength: 60,
                    onChanged: (_) => _changed(),
                    decoration: const InputDecoration(
                      hintText: 'مثلًا: عشاء الجمعة',
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Segmented<bool>(
                    values: const [false, true],
                    labels: const ['قائمة سريعة', 'جدول أسعار'],
                    selected: _priced,
                    onChanged: (v) => setState(() => _priced = v),
                  ),
                  const SizedBox(height: 10),
                  MCard(
                    padding: const EdgeInsets.fromLTRB(4, 2, 14, 2),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_priced && _items.isNotEmpty)
                          const _TableHead(trail: 40),
                        if (_items.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                              'اكتب سطر سطر، أو اختر من تحت',
                              style: T.body.copyWith(color: c.muted),
                            ),
                          ),
                        for (final i in _items)
                          if (_priced)
                            _TableRow(
                              key: ValueKey(i.id),
                              fieldKey: ValueKey('draft:${i.id}'),
                              name: i.text,
                              qty: i.qty,
                              price: i.price,
                              onQty: (q) {
                                i.qty = q;
                                _changed();
                              },
                              onPrice: (p) {
                                i.price = p;
                                if (mounted) _changed();
                              },
                              trail: _x(i),
                            )
                          else
                            Row(
                              key: ValueKey(i.id),
                              children: [
                                Expanded(
                                  child: Text(
                                    nums(
                                      i.qty > 1
                                          ? '${i.text} × ${i.qty}'
                                          : i.text,
                                    ),
                                    style: T.body,
                                  ),
                                ),
                                _x(i),
                              ],
                            ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  _AddLine(key: _addKey, hint: 'اكتب غرض…', onAdd: _add),
                  const FieldLabel('تشترونه دايمًا'),
                  _ShopTiles(
                    usual: usualShop(snap, widget.groupId),
                    has: (t) => _items.any((i) => i.text == t),
                    onAdd: _add,
                    onRemove: (t) =>
                        _remove(_items.firstWhere((i) => i.text == t)),
                  ),
                ],
              ),
            ),
            if (_priced && _items.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: _TotalLine(
                  rows: [for (final i in _items) (i.price, i.qty)],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Text(
                anyPrice
                    ? 'أعضاء «${g.name}» بيشوفون الأغراض والأسعار'
                    : 'أعضاء «${g.name}» بيشوفون أسماء الأغراض',
                textAlign: TextAlign.center,
                style: T.meta.copyWith(color: c.muted),
              ),
            ),
            SaveBar(
              label: nums(
                _items.isEmpty
                    ? 'انشر القائمة'
                    : 'انشر القائمة (${_items.length})',
              ),
              needs: [
                if (_items.isEmpty)
                  Need(_addKey, 'الغرض', action: 'أضف غرض واحد على الأقل'),
              ],
              onSave: _publish,
            ),
          ],
        ),
      ),
    );
  }

  Widget _x(_Draft i) => IconButton(
    tooltip: 'احذف ${i.text}',
    visualDensity: VisualDensity.compact,
    onPressed: () => _remove(i),
    icon: Icon(Icons.close, size: 18, color: context.c.muted),
  );
}

/// قوائم المجموعات في «حقيبتي»: نفس القائمة، وعليها «مشتركة مع بيتنا».
class SharedListsSection extends ConsumerWidget {
  const SharedListsSection({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final snap = ref.watch(groupsProvider.select((s) => s.snap));
    final today = ref.watch(todayProvider);
    final rows = [
      for (final g in snap.groups)
        if (g.has(GroupFeature.shop))
          for (final l in groupListsOf(snap, g.id, today)) (g, l),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('قوائم المجموعات'),
        for (final (g, l) in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: MCard(
              onTap: () => openGroupList(context, g.id, l.id),
              child: Row(
                children: [
                  IconSquare(
                    l.priced
                        ? Icons.table_chart_outlined
                        : Icons.shopping_cart_outlined,
                    bg: c.accentSoft,
                    fg: c.accent,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l.name, style: T.cardTitle),
                        Text(
                          [
                            l.status,
                            if (l.priced && l.all.any((i) => i.price != null))
                              totalOf(_rowsOf(l.all)).$2,
                          ].join(' · '),
                          style: T.meta.copyWith(color: c.muted),
                        ),
                        const SizedBox(height: 4),
                        SharedBadge(group: g),
                      ],
                    ),
                  ),
                  const EnterChevron(),
                ],
              ),
            ),
          ),
        Text(
          'نفس القائمة هنا وفي المجموعة. اللي تأشره هنا يتأشر عندهم.',
          style: T.meta.copyWith(color: c.muted),
        ),
      ],
    );
  }
}
