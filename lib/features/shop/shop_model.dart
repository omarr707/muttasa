import 'dart:convert';

import 'package:schedule_core/schedule_core.dart';

// ---------------------------------------------------------------------------
// «تسوّق البيت»: قوائم بتصنيفات (البيت، الأولاد، الصيدلية…)، لكل قائمة
// تكرار وميزانية اختيارية. «تسوّقت» تشطب المشترى، تنقل الباقي للمرة الجاية،
// وتسأل «كم صرفت؟» لو للقائمة ميزانية. كله في meta (shop.*) ويتزامن.
// بدون نصائح مالية: أرقامك مقابل خطتك، وبس.
// ---------------------------------------------------------------------------

const shopListsKey = 'shop.lists';
const shopSpendKey = 'shop.spend';

/// يوم التسوق المعتاد (0 = ما حدّد، 1..7 = الاثنين..الأحد).
const shopDayKey = 'shop.day';

enum ShopRepeat {
  weekly('كل أسبوع', 'هالأسبوع'),
  monthly('كل شهر', 'هالشهر'),
  season('موسمي', 'هالموسم');

  const ShopRepeat(this.label, this.periodLabel);
  final String label;
  final String periodLabel;
}

/// مواسم التسوق اللي نذكّر فيها مرة وحدة قبلها.
enum ShopSeason {
  eidFitr('ملابس العيد', 'عيد الفطر'),
  eidAdha('عيد الأضحى', 'عيد الأضحى'),
  school('مستلزمات المدارس', 'بداية الدراسة'),
  winter('ملابس الشتاء', 'الشتاء'),
  summer('ملابس الصيف', 'الصيف');

  const ShopSeason(this.title, this.occasion);
  final String title;
  final String occasion;
}

/// موعد الموسم الجاي (من اليوم وقدّام).
Day nextSeasonDay(ShopSeason s, Day today, {int hijriOffset = 0}) {
  Day hijri(int m, int d) {
    for (var i = 0; i < 400; i++) {
      final x = today.add(i);
      final h = HijriDay.of(x, offset: hijriOffset);
      if (h.month == m && h.day == d) return x;
    }
    return today.add(365);
  }

  Day fixed(int month, int day) {
    final y = Day(today.year, month, day);
    return y.isBefore(today) ? Day(today.year + 1, month, day) : y;
  }

  return switch (s) {
    ShopSeason.eidFitr => hijri(10, 1),
    ShopSeason.eidAdha => hijri(12, 10),
    ShopSeason.school => fixed(8, 20),
    ShopSeason.winter => fixed(11, 15),
    ShopSeason.summer => fixed(5, 1),
  };
}

/// كم يوم قبل الموسم نقترح تجهيز القائمة (ملابس العيد قبل زحمة رمضان).
int seasonLead(ShopSeason s) => switch (s) {
  ShopSeason.eidFitr => 40,
  ShopSeason.school => 21,
  _ => 14,
};

class ShopItem {
  const ShopItem({
    required this.id,
    required this.title,
    this.done = false,
    this.keep = false,
    this.carries = 0,
    this.price,
    this.qty = 1,
  });
  final String id;
  final String title;
  final bool done;

  /// الكمية (حليب × 2). السعر للحبة، والمجموع = السعر × الكمية.
  final int qty;

  /// سعر السطر: سعر الحبة × الكمية.
  int? get lineTotal => price == null ? null : price! * qty;

  /// السعر المتوقع (اختياري). مجموعها = خطة المشوار.
  final int? price;

  /// «يتكرر كل مرة» (حليب، خبز): بعد «تسوّقت» يرجع غير مشطوب بدل ما ينحذف.
  final bool keep;

  /// كم مرة انتقل للمشوار الجاي.
  final int carries;

  ShopItem copyWith({
    String? title,
    bool? done,
    bool? keep,
    int? carries,
    int? price,
    bool clearPrice = false,
    int? qty,
  }) => ShopItem(
    id: id,
    title: title ?? this.title,
    done: done ?? this.done,
    keep: keep ?? this.keep,
    carries: carries ?? this.carries,
    price: clearPrice ? null : (price ?? this.price),
    qty: qty ?? this.qty,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    't': title,
    if (done) 'd': true,
    if (keep) 'k': true,
    if (carries > 0) 'n': carries,
    if (price != null) 'p': price,
    if (qty != 1) 'q': qty,
  };

  static ShopItem fromJson(Map<String, dynamic> j) => ShopItem(
    id: j['id'] as String,
    title: j['t'] as String? ?? '',
    done: j['d'] as bool? ?? false,
    keep: j['k'] as bool? ?? false,
    carries: (j['n'] as num?)?.toInt() ?? 0,
    price: (j['p'] as num?)?.toInt(),
    qty: (j['q'] as num?)?.toInt() ?? 1,
  );
}

class ShopList {
  const ShopList({
    required this.id,
    required this.title,
    this.icon = 'cart',
    this.repeat = ShopRepeat.weekly,
    this.budget,
    this.season,
    this.since,
    this.items = const [],
    this.keepAll = true,
  });
  final String id;
  final String title;
  final String icon;
  final ShopRepeat repeat;

  /// بعد «تسوّقت»: القائمة تبقى كاملة للمرة الجاية (قالب)، أو يبقى المتبقي بس.
  final bool keepAll;

  /// الميزانية للفترة (أسبوع/شهر/موسم). null = بدون ميزانية ولا نسأل عن المبلغ.
  final int? budget;
  final ShopSeason? season;

  /// بداية الموسم الحالي للقوائم الموسمية (المصروف ينحسب من هنا).
  final Day? since;
  final List<ShopItem> items;

  List<ShopItem> get open => [
    for (final i in items)
      if (!i.done) i,
  ];
  int get openCount => items.where((i) => !i.done).length;

  /// «المتوقع»: مجموع أسعار الأغراض (اللي لها سعر). null = ما فيه أسعار.
  int? get planned => plannedOf(items);

  /// بداية الفترة اللي تنحسب فيها الميزانية.
  Day periodStart(Day today) => switch (repeat) {
    ShopRepeat.weekly => today.weekStart,
    ShopRepeat.monthly => Day(today.year, today.month, 1),
    ShopRepeat.season => since ?? Day(today.year, 1, 1),
  };

  ShopList copyWith({
    String? title,
    String? icon,
    ShopRepeat? repeat,
    int? budget,
    bool clearBudget = false,
    ShopSeason? season,
    Day? since,
    List<ShopItem>? items,
    bool? keepAll,
  }) => ShopList(
    id: id,
    title: title ?? this.title,
    icon: icon ?? this.icon,
    repeat: repeat ?? this.repeat,
    budget: clearBudget ? null : (budget ?? this.budget),
    season: season ?? this.season,
    since: since ?? this.since,
    items: items ?? this.items,
    keepAll: keepAll ?? this.keepAll,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    't': title,
    'i': icon,
    'r': repeat.name,
    if (budget != null) 'b': budget,
    if (season != null) 's': season!.name,
    if (since != null) 'since': since!.key,
    if (!keepAll) 'ka': false,
    'items': [for (final i in items) i.toJson()],
  };

  static ShopList fromJson(Map<String, dynamic> j) => ShopList(
    id: j['id'] as String,
    title: j['t'] as String? ?? '',
    icon: j['i'] as String? ?? 'cart',
    repeat: ShopRepeat.values.firstWhere(
      (r) => r.name == j['r'],
      orElse: () => ShopRepeat.weekly,
    ),
    budget: (j['b'] as num?)?.toInt(),
    season: ShopSeason.values.where((s) => s.name == j['s']).firstOrNull,
    since: j['since'] == null ? null : Day.parse(j['since'] as String),
    keepAll: j['ka'] as bool? ?? true,
    items: [
      for (final x in (j['items'] as List? ?? const []))
        ShopItem.fromJson((x as Map).cast<String, dynamic>()),
    ],
  );
}

/// قيد صرف: «تسوّقت» من قائمة، بمبلغ اختياري.
class ShopSpend {
  const ShopSpend({
    required this.id,
    required this.list,
    required this.date,
    required this.minute,
    this.amount,
    this.bought = 0,
    this.planned,
    this.items = const [],
  });
  final String id;
  final String list;
  final Day date;
  final int minute;
  final int? amount;

  /// كم غرض انشطب في هالمشوار.
  final int bought;

  /// المتوقع وقت المشوار (مجموع أسعار اللي اشتريته).
  final int? planned;

  /// أسماء اللي اشتريته (عشان نقترح الثابت كل مرة).
  final List<String> items;

  ShopSpend copyWith({
    int? amount,
    bool clearAmount = false,
    Day? date,
    int? minute,
  }) => ShopSpend(
    id: id,
    list: list,
    date: date ?? this.date,
    minute: minute ?? this.minute,
    amount: clearAmount ? null : (amount ?? this.amount),
    bought: bought,
    planned: planned,
    items: items,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'l': list,
    'd': date.key,
    'm': minute,
    if (amount != null) 'a': amount,
    if (bought > 0) 'k': bought,
    if (planned != null) 'pl': planned,
    if (items.isNotEmpty) 'it': items,
  };

  static ShopSpend fromJson(Map<String, dynamic> j) => ShopSpend(
    id: j['id'] as String,
    list: j['l'] as String,
    date: Day.parse(j['d'] as String),
    minute: (j['m'] as num?)?.toInt() ?? 0,
    amount: (j['a'] as num?)?.toInt(),
    bought: (j['k'] as num?)?.toInt() ?? 0,
    planned: (j['pl'] as num?)?.toInt(),
    items: [for (final x in (j['it'] as List? ?? const [])) x as String],
  );
}

/// القوائم الجاهزة اللي يختار منها (البيت أول).
class ShopTemplate {
  const ShopTemplate(
    this.title,
    this.icon,
    this.repeat, {
    this.season,
    this.kids = false,
  });
  final String title;
  final String icon;
  final ShopRepeat repeat;
  final ShopSeason? season;
  final bool kids;
}

const shopTemplates = [
  ShopTemplate('مقاضي البيت', 'cart', ShopRepeat.weekly),
  ShopTemplate('الأولاد', 'baby', ShopRepeat.monthly, kids: true),
  ShopTemplate('الصيدلية', 'pill', ShopRepeat.monthly),
  ShopTemplate('العناية الشخصية', 'love', ShopRepeat.monthly),
  ShopTemplate('أدوات البيت والمنظفات', 'tidy', ShopRepeat.monthly),
  ShopTemplate(
    'ملابس العيد',
    'gift',
    ShopRepeat.season,
    season: ShopSeason.eidFitr,
  ),
  ShopTemplate(
    'مستلزمات المدارس',
    'school',
    ShopRepeat.season,
    season: ShopSeason.school,
    kids: true,
  ),
  ShopTemplate(
    'ملابس الشتاء',
    'shopping',
    ShopRepeat.season,
    season: ShopSeason.winter,
  ),
];

List<ShopList> shopListsOf(Map<String, String> meta) {
  final raw = meta[shopListsKey];
  if (raw == null || raw.isEmpty) return const [];
  try {
    return [
      for (final x in jsonDecode(raw) as List)
        ShopList.fromJson((x as Map).cast<String, dynamic>()),
    ];
  } catch (_) {
    return const [];
  }
}

String encodeShopLists(List<ShopList> l) =>
    jsonEncode([for (final x in l) x.toJson()]);

List<ShopSpend> shopSpendsOf(Map<String, String> meta) {
  final raw = meta[shopSpendKey];
  if (raw == null || raw.isEmpty) return const [];
  try {
    return [
      for (final x in jsonDecode(raw) as List)
        ShopSpend.fromJson((x as Map).cast<String, dynamic>()),
    ]..sort((a, b) {
      final c = b.date.compareTo(a.date);
      return c != 0 ? c : b.minute.compareTo(a.minute);
    });
  } catch (_) {
    return const [];
  }
}

String encodeShopSpends(List<ShopSpend> l) =>
    jsonEncode([for (final x in l) x.toJson()]);

/// كم صرف من القائمة في فترتها الحالية.
int spentIn(ShopList l, List<ShopSpend> spends, Day today) {
  final from = l.periodStart(today);
  var sum = 0;
  for (final s in spends) {
    if (s.list != l.id || s.amount == null) continue;
    if (s.date.isBefore(from) || s.date.isAfter(today)) continue;
    sum += s.amount!;
  }
  return sum;
}

/// «تسوّق من القائمة هالفترة؟»
bool shoppedIn(ShopList l, List<ShopSpend> spends, Day today) {
  final from = l.periodStart(today);
  return spends.any(
    (s) => s.list == l.id && !s.date.isBefore(from) && !s.date.isAfter(today),
  );
}

/// القوائم المستحقة لمشوار اليوم: فيها أغراض، أو دورية وما تسوّقت منها
/// هالفترة ولها ميزانية (عشان «كم صرفت؟»).
List<ShopList> dueLists(
  List<ShopList> lists,
  List<ShopSpend> spends,
  Day today,
) => [
  for (final l in lists)
    if (l.openCount > 0 ||
        (l.repeat != ShopRepeat.season &&
            l.budget != null &&
            !shoppedIn(l, spends, today)))
      l,
];

/// بعد «تسوّقت»: المشطوب ينحذف (أو يرجع لو «يتكرر»)، والباقي ينتقل.
ShopList afterTrip(ShopList l) => l.copyWith(
  items: [
    for (final i in l.items)
      if (l.keepAll)
        // قالب: ترجع كاملة، واللي ما اشتريته يتعلّم «من المرة اللي فاتت».
        i.copyWith(done: false, carries: i.done ? 0 : i.carries + 1)
      else if (!i.done)
        i.copyWith(carries: i.carries + 1)
      else if (i.keep)
        i.copyWith(done: false, carries: 0),
  ],
);

/// نص المبلغ «470 ر.س».
String money(int v) => nums('${fmtThousands(v)} ر.س');

/// «470 من 500» أو «زاد 150».
String budgetText(int spent, int budget) => spent <= budget
    ? nums('${fmtThousands(spent)} من ${fmtThousands(budget)} ر.س')
    : nums(
        '${fmtThousands(spent)} من ${fmtThousands(budget)} · زاد ${fmtThousands(spent - budget)}',
      );

/// مجموع الأسعار، أو null لو ولا غرض له سعر.
int? plannedOf(Iterable<ShopItem> items) {
  int? sum;
  for (final i in items) {
    if (i.lineTotal != null) sum = (sum ?? 0) + i.lineTotal!;
  }
  return sum;
}

/// كم غرض بلا سعر (عشان نقول «المجموع المعروف» بدل ما نوهم إنه كامل).
int unpricedOf(Iterable<ShopItem> items) =>
    items.where((i) => i.price == null).length;

/// نتيجة المشوار مقابل المتوقع بالأرقام بدون حكم: «أقل من المتوقع بـ8 ر.س».
/// بدون خطة نقارن بالباقي من الميزانية. null = ما فيه شي نقارن فيه.
String? tripResult({required int amount, int? planned, int? budgetLeft}) {
  if (planned != null && planned > 0) {
    if (amount == planned) return 'نفس المتوقع بالضبط';
    return amount < planned
        ? nums('أقل من المتوقع بـ${fmtThousands(planned - amount)} ر.س')
        : nums('أكثر من المتوقع بـ${fmtThousands(amount - planned)} ر.س');
  }
  if (budgetLeft != null) {
    return amount <= budgetLeft
        ? nums('باقي من الميزانية ${fmtThousands(budgetLeft - amount)} ر.س')
        : nums('أكثر من الميزانية بـ${fmtThousands(amount - budgetLeft)} ر.س');
  }
  return null;
}

/// «تشتريها عادة»: اللي تكرر شراه من القائمة (مرتين أو أكثر في آخر
/// عشر مشاوير) وما هو فيها الحين.
List<String> usualItems(ShopList l, List<ShopSpend> spends, {int max = 8}) {
  final count = <String, int>{};
  var trips = 0;
  for (final s in spends) {
    if (s.list != l.id) continue;
    if (++trips > 10) break;
    for (final t in s.items.toSet()) {
      count[t] = (count[t] ?? 0) + 1;
    }
  }
  final have = {for (final i in l.items) i.title};
  final out = [
    for (final e in count.entries)
      if (e.value >= 2 && !have.contains(e.key)) e,
  ]..sort((a, b) => b.value.compareTo(a.value));
  return [for (final e in out.take(max)) e.key];
}

/// «حليب 12 ريال» → (حليب، 12). لازم «ريال/ر.س» عشان «بيض 30» تبقى كمية.
(String, int?) parseItemPrice(String raw) {
  const ar = '٠١٢٣٤٥٦٧٨٩';
  var t = raw.trim();
  for (var i = 0; i < 10; i++) {
    t = t.replaceAll(ar[i], '$i');
  }
  final m = RegExp(
    r'^(.*?)[\s:،,-]+(\d{1,6})\s*(ر\.?س|ريال|رس)$',
  ).firstMatch(t);
  if (m == null || m.group(1)!.trim().isEmpty) return (raw.trim(), null);
  return (m.group(1)!.trim(), int.parse(m.group(2)!));
}

/// مبلغ غريب مقارنة بالمتوقع (أكثر من 5 أضعاف): نتأكد قبل ما نسجّله.
bool unusualAmount(int amount, int? planned) =>
    planned != null && planned > 0 && amount > planned * 5;
