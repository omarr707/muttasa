import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../car/car_page.dart' show openCarPage;
import '../challenges/challenges_page.dart' show openChallenges;
import '../day/night.dart' show JournalPage;
import '../home/sharing_page.dart' show openSharing;
import '../routine/labels.dart' show ruleIcon, ruleTitle;
import '../routine/preview.dart' show saveWithPreview;
import '../routine/rule_editors.dart' show editRuleConfig;
import '../settings/contacts_screens.dart'
    show ContactsSettingsPage, OccasionsPage, PersonEditPage;
import '../settings/settings_screen.dart' show pushPage;
import '../shop/shop_model.dart' show shopListsOf;
import '../shop/shop_page.dart' show openShopList;

/// صفحات الراوتر: نسكّر البحث أول عشان الصفحة تنفتح فوق.
void _route(BuildContext c, String path) {
  final r = GoRouter.of(c);
  Navigator.of(c).pop();
  r.push(path);
}

/// يفتح البحث.
void openSearch(BuildContext context) => Navigator.of(
  context,
  rootNavigator: true,
).push(MaterialPageRoute<void>(builder: (_) => const SearchPage()));

/// زر البحث في أعلى التبويبات.
class SearchButton extends StatelessWidget {
  const SearchButton({super.key});
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'بحث',
    visualDensity: VisualDensity.compact,
    onPressed: () => openSearch(context),
    icon: Icon(Icons.search, color: context.c.ink2),
  );
}

/// نوحّد الحروف عشان «اسامه» تلقى «أسامة» و«مشي» تلقى «المشيّ».
String normalizeAr(String s) => s
    .toLowerCase()
    .replaceAll(RegExp('[\u064B-\u065F\u0670\u0640]'), '')
    .replaceAll(RegExp('[أإآٱ]'), 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي')
    .replaceAll('ؤ', 'و')
    .replaceAll('ئ', 'ي')
    .trim();

bool matchesQuery(String text, String q) {
  final t = normalizeAr(text);
  final words = normalizeAr(q).split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  return words.isNotEmpty && words.every(t.contains);
}

class _Hit {
  const _Hit(this.title, this.sub, this.icon, this.open);
  final String title;
  final String? sub;
  final IconData icon;
  final Future<void> Function(BuildContext) open;
}

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, this.initial = ''});
  final String initial;
  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  late final _q = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  String _date(Day d, Day today) {
    final diff = today.difference(d);
    if (diff == 0) return 'اليوم';
    if (diff == 1) return 'أمس';
    if (diff == -1) return 'بكرة';
    return nums('${d.day} ${arabicMonths[d.month - 1]}');
  }

  Future<void> _goDay(BuildContext context, Day d) async {
    ref.read(selectedDayProvider.notifier).set(d);
    Navigator.of(context).pop();
    GoRouter.of(context).go('/day');
  }

  Map<String, List<_Hit>> _search(String q) {
    if (normalizeAr(q).isEmpty) return const {};
    final data = ref.read(appDataProvider);
    final today = ref.read(todayProvider);
    final engine = ref.read(engineProvider);
    final out = <String, List<_Hit>>{};
    void add(String group, _Hit h) => (out[group] ??= []).add(h);

    // 1) الصفحات.
    final pages = <(String, IconData, Future<void> Function(BuildContext))>[
      (
        'الإعدادات',
        Icons.settings_outlined,
        (c) async => _route(c, '/settings'),
      ),
      ('ملفي وحسابك', Icons.person_outline, (c) async => _route(c, '/profile')),
      (
        'التواصل والناس',
        Icons.people_outline,
        (c) async {
          pushPage(c, const ContactsSettingsPage());
        },
      ),
      ('قوائمي والمهام', Icons.checklist, (c) async => _route(c, '/lists')),
      ('التحديات', Icons.emoji_events_outlined, (c) async => openChallenges(c)),
      (
        'مشاركة مع العائلة والأصحاب',
        Icons.group_outlined,
        (c) async {
          openSharing(c);
        },
      ),
      ('سيارتي', Icons.directions_car_outlined, (c) async => openCarPage(c)),
      (
        'دفتري',
        Icons.menu_book_outlined,
        (c) async {
          pushPage(c, const JournalPage());
        },
      ),
      (
        'مناسباتي والهدايا',
        Icons.celebration_outlined,
        (c) async {
          pushPage(c, const OccasionsPage());
        },
      ),
      (
        'تقدّمي وسجلّاتي',
        Icons.insights_outlined,
        (c) async {
          Navigator.of(c).pop();
          c.go('/progress');
        },
      ),
      (
        'روتيني',
        Icons.tune,
        (c) async {
          Navigator.of(c).pop();
          c.go('/routine');
        },
      ),
    ];
    for (final (t, i, o) in pages) {
      if (matchesQuery(t, q)) add('صفحات', _Hit(t, null, i, o));
    }

    // 2) روتينك.
    final weekend = data.profile?.weekend;
    for (final r in engine.rulesOn(today, includePaused: true)) {
      final t = ruleTitle(r.config);
      if (!matchesQuery(t, q)) continue;
      add(
        'روتينك',
        _Hit(
          t,
          r.pausedOn(today) ? 'موقّفة' : null,
          iconFor(ruleIcon(r.config)),
          (c) async {
            final cfg = await editRuleConfig(c, r.config, weekend: weekend!);
            if (cfg != null && c.mounted) {
              await saveWithPreview(c, ref, r, cfg);
            }
          },
        ),
      );
    }

    // 3) ناسك.
    for (final p in data.people) {
      if (!matchesQuery(p.name, q)) continue;
      add(
        'ناسك',
        _Hit(p.name, p.phone, Icons.person_outline, (c) async {
          pushPage(c, PersonEditPage(person: p));
        }),
      );
    }

    // 4) قوائم التسوّق.
    for (final l in shopListsOf(data.meta)) {
      final itemHit = l.items.where((x) => matchesQuery(x.title, q)).toList();
      if (!matchesQuery(l.title, q) && itemHit.isEmpty) continue;
      add(
        'التسوّق',
        _Hit(
          l.title,
          itemHit.isEmpty
              ? null
              : itemHit.map((x) => x.title).take(3).join('، '),
          Icons.shopping_cart_outlined,
          (c) => openShopList(c, l.id),
        ),
      );
    }

    // 5) مواعيدك ومهامك (من شهر فات لقدّام).
    final ones =
        data.oneOffs
            .where((o) => today.difference(o.date) <= 30)
            .where((o) => matchesQuery(o.title, q))
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    for (final o in ones.take(8)) {
      add(
        'مواعيد ومهام',
        _Hit(
          o.title,
          _date(o.date, today),
          Icons.event_outlined,
          (c) => _goDay(c, o.date),
        ),
      );
    }

    // 6) سجلّك: آخر المرات.
    final logs =
        data.logs.values
            .where((l) => l.status == ItemStatus.done)
            .where((l) => l.title != null && matchesQuery(l.title!, q))
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    for (final l in logs.take(10)) {
      add(
        'سجلّك',
        _Hit(
          l.title!,
          [
            _date(l.date, today),
            if (l.doneAt != null) fmtTime(l.doneAt!),
          ].join(' · '),
          Icons.history,
          (c) => _goDay(c, l.date),
        ),
      );
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final q = _q.text;
    final groups = _search(q);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _q,
          autofocus: widget.initial.isEmpty,
          textInputAction: TextInputAction.search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'دوّر على عادة، شخص، قائمة، موعد…',
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
            suffixIcon: q.isEmpty
                ? null
                : IconButton(
                    tooltip: 'امسح',
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(_q.clear),
                  ),
          ),
        ),
      ),
      body: groups.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  normalizeAr(q).isEmpty
                      ? 'اكتب أي شي: «مشي»، «أمي»، «حليب»، «زواج»…'
                      : 'ما لقينا شي باسم «$q»',
                  textAlign: TextAlign.center,
                  style: T.body.copyWith(color: c.muted),
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                for (final e in groups.entries) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
                    child: Text(e.key, style: T.label.copyWith(color: c.muted)),
                  ),
                  MCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (final (k, h) in e.value.indexed) ...[
                          if (k > 0) Divider(height: 1, color: c.line),
                          ListTile(
                            leading: Icon(h.icon, color: c.ink2),
                            title: Text(h.title, maxLines: 1),
                            subtitle: h.sub == null
                                ? null
                                : Text(
                                    nums(h.sub!),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: T.meta.copyWith(color: c.muted),
                                  ),
                            trailing: EnterChevron(size: 20, color: c.muted),
                            onTap: () => h.open(context),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}
