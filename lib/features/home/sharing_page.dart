import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:schedule_core/schedule_core.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/usage.dart';
import '../../core/pickers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../challenges/challenges.dart';
import '../challenges/challenges_page.dart';
import '../settings/account_page.dart' show AccountPage;
import '../settings/settings_screen.dart' show pushPage;
import 'groups.dart';
import '../../core/app_sheet.dart';
import '../search/search_page.dart' show matchesQuery;
import '../../services/push.dart';
import '../settings/plus_page.dart' show withinFreeLimit, FreeLimit;

part 'group_feed.dart';
part 'group_cards.dart';

// ---------------------------------------------------------------------------
// «مشاركة»: مجموعاتك (البيت، العائلة، الأصحاب…). كل مجموعة تختار أقسامها
// (طلبات، مقاضي، مناسبات، تحديات)، وكل قسم صفحة لحاله بدل الزحمة.
// كل واحد يقبل بنفسه، والتعارض يشوفه صاحبه بس.
// ---------------------------------------------------------------------------

/// «مشاركة» صار تبويب تحت.
void openSharing(BuildContext context) => GoRouter.of(context).go('/share');

IconData groupIcon(Group g) => templateIcon(
  g.template ??
      (g.kind == GroupKind.home ? GroupTemplate.home : GroupTemplate.friends),
);

IconData templateIcon(GroupTemplate t) => switch (t) {
  GroupTemplate.home => Icons.home_outlined,
  GroupTemplate.couple => Icons.favorite_border,
  GroupTemplate.family => Icons.family_restroom_outlined,
  GroupTemplate.friends => Icons.groups_outlined,
  GroupTemplate.team => Icons.emoji_events_outlined,
  GroupTemplate.custom => Icons.tune,
};

IconData featureIcon(GroupFeature f) => switch (f) {
  GroupFeature.request => Icons.checklist_rtl,
  GroupFeature.shop => Icons.shopping_basket_outlined,
  GroupFeature.event => Icons.event_outlined,
  GroupFeature.challenge => Icons.emoji_events_outlined,
  GroupFeature.poll => Icons.poll_outlined,
  GroupFeature.rota => Icons.repeat_rounded,
};

class NoteLine extends StatelessWidget {
  const NoteLine(this.text, {super.key, this.color, this.icon});
  final String text;
  final Color? color;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon ?? Icons.info_outline, size: 16, color: color ?? c.muted),
        const SizedBox(width: 6),
        Expanded(
          child: Text(text, style: T.meta.copyWith(color: color ?? c.muted)),
        ),
      ],
    );
  }
}

class _SignIn extends StatelessWidget {
  const _SignIn();
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconSquare(
                Icons.group_outlined,
                bg: c.accentSoft,
                fg: c.accent,
                size: 40,
              ),
              const SizedBox(height: 10),
              const Text('شارك أهلك وأصحابك', style: T.cardTitle),
              const SizedBox(height: 4),
              Text(
                'مجموعة للبيت أو العائلة أو الأصحاب، وتختار وش تتشاركون: طلبات البيت، المقاضي، المناسبات، أو التحديات. يومك نفسه يبقى لك.',
                style: T.meta.copyWith(color: c.ink2),
              ),
              const SizedBox(height: 12),
              PillButton(
                label: 'سجّل دخول عشان تبدأ',
                icon: Icons.login,
                expand: true,
                onPressed: () => pushPage(context, const AccountPage()),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const NoteLine(
          'التحديات لحالك تشتغل بدون حساب، من «حقيبتي › التحديات».',
        ),
      ],
    );
  }
}

String _myName(WidgetRef ref) {
  final d = ref.read(appDataProvider);
  return d.meta[groupNameKey] ?? d.profile?.name ?? '';
}

/// المجموعات الجاهزة: لمسة وتختار أقسامها.
class _Templates extends StatefulWidget {
  const _Templates({required this.onPick});
  final ValueChanged<GroupTemplate> onPick;
  @override
  State<_Templates> createState() => _TemplatesState();
}

/// «بيتنا» و«أصحابي» أول، والباقي تحت «المزيد».
class _TemplatesState extends State<_Templates> {
  var _more = false;

  Widget _tile(BuildContext context, GroupTemplate t) {
    final c = context.c;
    return MCard(
      padding: const EdgeInsets.all(12),
      onTap: () => widget.onPick(t),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(templateIcon(t), color: c.accent),
          const Spacer(),
          Text(t.label, style: T.cardTitle),
          Text(
            t.blurb,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: T.micro.copyWith(color: c.muted),
          ),
        ],
      ),
    );
  }

  Widget _grid(List<Widget> children) => GridView.count(
    crossAxisCount: 2,
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    mainAxisSpacing: 8,
    crossAxisSpacing: 8,
    childAspectRatio: 1.55,
    children: children,
  );

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _grid([
          for (final t in GroupTemplate.values)
            if (t.main) _tile(context, t),
        ]),
        if (_more) ...[
          const SizedBox(height: 8),
          _grid([
            for (final t in GroupTemplate.values)
              if (!t.main) _tile(context, t),
          ]),
        ] else
          TextButton.icon(
            onPressed: () => setState(() => _more = true),
            icon: Icon(Icons.expand_more, color: c.accent),
            label: const Text('المزيد'),
          ),
      ],
    );
  }
}

/// إنشاء مجموعة (أو تعديل أقسامها): الاسم، اسمك، ووش تتشاركون.
class GroupSetupPage extends ConsumerStatefulWidget {
  const GroupSetupPage({super.key, this.template, this.group});
  final GroupTemplate? template;
  final Group? group;
  @override
  ConsumerState<GroupSetupPage> createState() => _GroupSetupPageState();
}

class _GroupSetupPageState extends ConsumerState<GroupSetupPage> {
  late final _name = TextEditingController(
    text: widget.group?.name ?? widget.template?.defaultName ?? '',
  );
  late final _me = TextEditingController(text: _myName(ref));
  late final Set<GroupFeature> _on = {
    ...?widget.group?.on,
    if (widget.group == null) ...?widget.template?.features,
  };
  final _nameKey = GlobalKey();
  final _featKey = GlobalKey();
  final _meKey = GlobalKey();
  String? _err;

  bool get _editing => widget.group != null;

  @override
  void dispose() {
    _name.dispose();
    _me.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _err = null);
    final ctrl = ref.read(groupsProvider.notifier);
    final t = widget.group?.template ?? widget.template ?? GroupTemplate.custom;
    final name = _name.text.trim();
    if (_editing) {
      final g = widget.group!;
      if (name != g.name) await ctrl.rename(g.id, name);
      await ctrl.setFeatures(g.id, _on, t);
      if (mounted) Navigator.pop(context);
      return;
    }
    await ref
        .read(appDataProvider.notifier)
        .setMeta(groupNameKey, _me.text.trim());
    final id = await ctrl.create(t.kind, name, _me.text.trim());
    if (id == null) {
      // قبل كان الزر يبقى رمادي بدون سبب: الحين يطلع السبب جنبه.
      if (mounted) {
        setState(
          () => _err =
              ref.read(groupsProvider).error ??
              'ما انشأت المجموعة. تأكد من النت وجرّب مرة ثانية.',
        );
      }
      return;
    }
    await ctrl.setFeatures(id, _on, t);
    if (!mounted) return;
    Navigator.pop(context);
    unawaited(Navigator.of(context).push(groupRoute(id)));
    await showInvite(context, ref, id);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ok =
        _name.text.trim().isNotEmpty &&
        (_editing || _me.text.trim().isNotEmpty) &&
        _on.isNotEmpty;
    return FormPage(
      title: _editing
          ? 'عدّل المجموعة'
          : widget.template == GroupTemplate.custom
          ? 'مجموعة جديدة'
          : 'مجموعة ${widget.template?.label ?? ''}',
      saveLabel: _editing ? 'احفظ' : 'أنشئها وادعُ',
      needs: [
        if (_name.text.trim().isEmpty) Need(_nameKey, 'الاسم'),
        if (!_editing && _me.text.trim().isEmpty) Need(_meKey, 'اسمك'),
        if (_on.isEmpty) Need(_featKey, 'وش تتشاركون'),
      ],
      onSave: ok ? _save : null,
      note: _err,
      children: [
        FieldLabel('اسم المجموعة', key: _nameKey),
        TextField(
          controller: _name,
          maxLength: 40,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: 'بيتنا، العائلة، الربع…',
            counterText: '',
          ),
        ),
        if (!_editing) ...[
          FieldLabel('اسمك فيها', key: _meKey),
          TextField(
            controller: _me,
            maxLength: 30,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(counterText: ''),
          ),
        ],
        FieldLabel('وش تتشاركون؟', key: _featKey),
        SettingsGroup(
          children: [
            for (final f in GroupFeature.values)
              SettingsRow(
                icon: featureIcon(f),
                title: f.label,
                subtitle: f.blurb,
                toggle: _on.contains(f),
                onToggle: (v) => setState(() => v ? _on.add(f) : _on.remove(f)),
              ),
          ],
        ),
        const SizedBox(height: 10),
        NoteLine(
          'اللي ما تختاره ما يطلع للمجموعة. تقدر تغيّره بعدين.',
          color: c.muted,
        ),
      ],
    );
  }
}

Future<void> joinGroupFlow(
  BuildContext context,
  WidgetRef ref, {
  String? code,
}) async {
  var name = _myName(ref);
  var c = code;
  // من الرابط ونعرف اسمك: ندخلك على طول.
  if (c == null || name.isEmpty) {
    final res = await _askTexts(
      context,
      title: 'انضم لمجموعة',
      fields: [
        if (c == null) ('الكود أو الرابط', '', false),
        ('اسمك فيها', name, false),
      ],
      ok: 'انضم',
    );
    if (res == null) return;
    c ??= inviteCodeOf(res[0]) ?? res[0].trim();
    name = res.last.trim();
  }
  if (name.isNotEmpty) {
    await ref.read(appDataProvider.notifier).setMeta(groupNameKey, name);
  }
  await ref.read(appDataProvider.notifier).deleteMeta(pendingInviteKey);
  final r = await ref.read(groupsProvider.notifier).openInvite(c, name);
  if (r != null && context.mounted) {
    final (gid, item) = r;
    toast(context, 'حيّاك في المجموعة!');
    await openSharedItem(context, ref, gid, item);
  }
}

/// رابط دعوة وصل قبل ما يكون عندك حساب: نكمله بعد الدخول.
const pendingInviteKey = 'grp.pending';

/// رابط الدعوة (من واتساب): يفتح «مشاركة» وينضم ويفتح البطاقة.
Future<void> handleInviteLink(
  BuildContext context,
  WidgetRef ref,
  String code,
) async {
  if (ref.read(groupsRemoteProvider) == null) {
    await ref.read(appDataProvider.notifier).setMeta(pendingInviteKey, code);
    if (context.mounted) pushPage(context, const SharingPage());
    return;
  }
  await joinGroupFlow(context, ref, code: code);
}

/// الكود والمشاركة.
Future<void> showInvite(
  BuildContext context,
  WidgetRef ref,
  String groupId, {
  String? itemId,
}) async {
  final snap = ref.read(groupsProvider).snap;
  final g = snap.group(groupId);
  final me = ref.read(groupsRemoteProvider)?.myId;
  // الحد المجاني على حجم مجموعتك (المالك). الانضمام نفسه مجاني دايمًا.
  if (g != null && g.ownerId == me) {
    final ok = await withinFreeLimit(
      context,
      ref,
      FreeLimit.groupSize,
      g.members.length,
    );
    if (!ok || !context.mounted) return;
  }
  final ctrl = ref.read(groupsProvider.notifier);
  final link = await ctrl.inviteLink(groupId, itemId);
  if (link == null || !context.mounted) return;
  final code = inviteCodeOf(link) ?? '';
  final item = itemId == null
      ? null
      : snap.items.where((i) => i.id == itemId).firstOrNull;
  final what = item == null
      ? 'تعال معي في «${g?.name ?? 'مجموعتنا'}» على مُتَّسَع'
      : 'تعال معنا: «${item.text.isEmpty ? (item.payload['q'] ?? '') : item.text}» في «${g?.name ?? 'مجموعتنا'}» على مُتَّسَع';
  final msg =
      '$what\n$link\nلو ما عندك التطبيق: حمّله، وارجع اضغط الرابط مرة ثانية. أو اكتب الكود $code (يصلح يومين).';
  await showAppSheet<void>(
    context: context,
    useRootNavigator: true,
    builder: (ctx) {
      final c = ctx.c;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(
                item == null ? 'ادعُ أحد' : 'ادعُ أحد لهالبطاقة',
                subtitle: item == null
                    ? 'أرسل الرابط بالواتساب. يقبل بنفسه، والرابط يصلح يومين.'
                    : 'الرابط يفتح البطاقة نفسها بعد ما ينضم.',
              ),
              PillButton(
                label: 'أرسل بالواتساب',
                icon: Icons.chat_outlined,
                expand: true,
                onPressed: () => launchUrl(
                  Uri.parse('https://wa.me/?text=${Uri.encodeComponent(msg)}'),
                  mode: LaunchMode.externalApplication,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: PillButton(
                      label: 'شارك',
                      icon: Icons.ios_share,
                      soft: true,
                      onPressed: () =>
                          SharePlus.instance.share(ShareParams(text: msg)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: PillButton(
                      label: 'نسخ الرابط',
                      icon: Icons.copy,
                      soft: true,
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: link));
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'أو الكود',
                textAlign: TextAlign.center,
                style: T.micro.copyWith(color: c.muted),
              ),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  code.length == 6
                      ? '${code.substring(0, 3)} ${code.substring(3)}'
                      : code,
                  textAlign: TextAlign.center,
                  style: T.stat.copyWith(letterSpacing: 6, color: c.accent),
                ),
              ),
              TextButton(
                onPressed: () async {
                  await ctrl.revokeInvites(groupId);
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('انلغت كل روابط وأكواد المجموعة'),
                      ),
                    );
                  }
                },
                child: Text(
                  'ألغِ الروابط والأكواد',
                  style: T.meta.copyWith(color: c.now),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// نافذة بحقول نص بسيطة. (العنوان، القيمة الأولية، أرقام؟)
Future<List<String>?> _askTexts(
  BuildContext context, {
  required String title,
  required List<(String, String, bool)> fields,
  required String ok,
}) async {
  final ctrls = [for (final f in fields) TextEditingController(text: f.$2)];
  final res = await showDialog<List<String>>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < fields.length; i++) ...[
            // مسافة تكفي للعنوان العائم، عشان «اسمك فيها» ما يركب على
            // حد حقل الكود (umar 2026-12-25).
            SizedBox(height: i == 0 ? 8 : 18),
            TextField(
              controller: ctrls[i],
              autofocus: i == 0,
              keyboardType: fields[i].$3
                  ? TextInputType.number
                  : TextInputType.text,
              maxLength: fields[i].$3 ? 6 : 40,
              decoration: InputDecoration(
                labelText: fields[i].$1,
                counterText: '',
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('إلغاء'),
        ),
        TextButton(
          onPressed: () {
            final v = [for (final c in ctrls) c.text.trim()];
            if (v.any((s) => s.isEmpty)) return;
            Navigator.pop(ctx, v);
          },
          child: Text(ok),
        ),
      ],
    ),
  );
  return res;
}

/// قالب صفحة قسم: يقرا المجموعة من الحالة (تتحدّث بعد كل تغيير).
abstract class _SectionPage extends ConsumerWidget {
  const _SectionPage({super.key, required this.groupId});
  final String groupId;

  String title(Group g);
  Widget? bottom(BuildContext context, WidgetRef ref, Group g) => null;
  List<Widget> body(
    BuildContext context,
    WidgetRef ref,
    Group g,
    GroupsSnapshot snap,
    String? me,
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final st = ref.watch(groupsProvider);
    final g = st.snap.groups.where((g) => g.id == groupId).firstOrNull;
    if (g == null) return Scaffold(appBar: AppBar());
    final me = ref.watch(groupsRemoteProvider)?.myId;
    final b = bottom(context, ref, g);
    return Scaffold(
      appBar: AppBar(title: Text(title(g))),
      bottomNavigationBar: b == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: b,
              ),
            ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(groupsProvider.notifier).refresh(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
          children: [
            if (st.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: NoteLine(st.error!, color: c.amber),
              ),
            ...body(context, ref, g, st.snap, me),
          ],
        ),
      ),
    );
  }
}

/// الطلبات والمقاضي: القائمة، وزر «أضف» كبير تحت يفتح إضافة سريعة.
class SharedListPage extends _SectionPage {
  const SharedListPage({
    super.key,
    required super.groupId,
    required this.feature,
  });
  final GroupFeature feature;

  bool get _shop => feature == GroupFeature.shop;

  @override
  String title(Group g) => feature.label;

  @override
  Widget bottom(BuildContext context, WidgetRef ref, Group g) => PrimaryButton(
    label: _shop ? '+ أضف أغراض' : '+ أضف طلب',
    onPressed: () => showQuickAdd(context, ref, g, feature),
  );

  @override
  List<Widget> body(context, ref, g, snap, me) {
    final c = context.c;
    final all = snap.of(g.id, feature.kind);
    final open = all.where((i) => !i.done).toList();
    final done = all
        .where(
          (i) =>
              i.done &&
              DateTime.now().difference(i.doneAt ?? i.at).inHours < 24,
        )
        .take(8)
        .toList();
    return [
      if (all.isEmpty || (open.isEmpty && done.isEmpty))
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 30),
          child: Column(
            children: [
              Icon(featureIcon(feature), size: 40, color: c.muted),
              const SizedBox(height: 10),
              Text(
                _shop
                    ? 'قائمة وحدة للكل. اللي يشتري يشطب، ويشوفونها كلهم.'
                    : 'اكتب طلب ويوصل للكل، واللي يسويه يعلّم «تمّ».',
                textAlign: TextAlign.center,
                style: T.body.copyWith(color: c.ink2),
              ),
            ],
          ),
        ),
      if (open.isNotEmpty)
        MCard(
          padding: const EdgeInsets.fromLTRB(8, 2, 4, 2),
          child: Column(
            children: [for (final i in open) _ItemRow(item: i, group: g)],
          ),
        ),
      if (done.isNotEmpty) ...[
        SectionTitle(_shop ? 'اشتروها اليوم' : 'خلصت اليوم'),
        MCard(
          padding: const EdgeInsets.fromLTRB(8, 2, 4, 2),
          child: Column(
            children: [for (final i in done) _ItemRow(item: i, group: g)],
          ),
        ),
      ],
      if (open.isNotEmpty)
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: NoteLine('اسحب الغرض لليسار عشان تحذفه.'),
        ),
    ];
  }
}

/// اقتراحات المقاضي مقسّمة، كل غرض بأيقونته.
const _shopIdeas = <(String, List<(String, IconData)>)>[
  (
    'الأساسيات',
    [
      ('خبز', Icons.bakery_dining_outlined),
      ('حليب', Icons.local_drink_outlined),
      ('بيض', Icons.egg_outlined),
      ('رز', Icons.rice_bowl_outlined),
      ('ماء', Icons.water_drop_outlined),
      ('لبن', Icons.local_drink_outlined),
      ('جبن', Icons.breakfast_dining_outlined),
      ('سكر', Icons.cookie_outlined),
      ('شاي', Icons.emoji_food_beverage_outlined),
      ('قهوة', Icons.local_cafe_outlined),
      ('زيت', Icons.oil_barrel_outlined),
      ('معكرونة', Icons.ramen_dining_outlined),
    ],
  ),
  (
    'خضار ولحوم',
    [
      ('خضار', Icons.eco_outlined),
      ('فواكه', Icons.spa_outlined),
      ('طماطم', Icons.eco_outlined),
      ('بصل', Icons.eco_outlined),
      ('دجاج', Icons.set_meal_outlined),
      ('لحم', Icons.kebab_dining_outlined),
      ('سمك', Icons.set_meal_outlined),
      ('آيسكريم', Icons.icecream_outlined),
    ],
  ),
  (
    'البيت والنظافة',
    [
      ('منظفات', Icons.cleaning_services_outlined),
      ('صابون', Icons.soap_outlined),
      ('مناديل', Icons.wash_outlined),
      ('مسحوق غسيل', Icons.dry_cleaning_outlined),
      ('أكياس زبالة', Icons.delete_outline),
      ('حفايض', Icons.baby_changing_station_outlined),
    ],
  ),
];

const _requestIdeas = <(String, IconData)>[
  ('جيب الحليب', Icons.local_drink_outlined),
  ('مرّ الصيدلية', Icons.local_pharmacy_outlined),
  ('جيب خبز وأنت راجع', Icons.bakery_dining_outlined),
  ('ارمِ الزبالة', Icons.delete_outline),
  ('ودّ الأولاد', Icons.school_outlined),
  ('اشحن الكهرباء', Icons.bolt_outlined),
  ('عبّ البنزين', Icons.directions_car_outlined),
  ('جيب عشا', Icons.restaurant_outlined),
];

/// مربع اختيار موحّد (المقاضي، الطلبات، التحديات): أيقونة واسم،
/// ولمسة تعلّمه.
class PickTile extends StatelessWidget {
  const PickTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.sub,
    this.selected = false,
    this.wide = false,
  });
  final IconData icon;
  final String label;
  final String? sub;
  final bool selected;

  /// صف (أيقونة جنب النص) بدل عمود.
  final bool wide;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final fg = selected ? c.onAccent : c.ink;
    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: wide
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        Text(
          label,
          maxLines: wide ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          textAlign: wide ? TextAlign.start : TextAlign.center,
          style: T.label.copyWith(color: fg, height: 1.25),
        ),
        if (sub != null)
          Text(
            sub!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: T.micro.copyWith(color: selected ? c.onAccent : c.muted),
          ),
      ],
    );
    final ic = Icon(
      selected ? Icons.check_circle : icon,
      size: wide ? 22 : 24,
      color: selected ? c.onAccent : c.accent,
    );
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? c.accent : c.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(R.md),
          side: BorderSide(color: selected ? c.accent : c.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: wide
                ? Row(
                    children: [
                      ic,
                      const SizedBox(width: 8),
                      Expanded(child: text),
                    ],
                  )
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [ic, const SizedBox(height: 6), text],
                  ),
          ),
        ),
      ),
    );
  }
}

/// شبكة مربعات منتظمة.
class PickGrid extends StatelessWidget {
  const PickGrid({
    super.key,
    required this.children,
    this.columns = 4,
    this.height = 84,
  });
  final List<Widget> children;
  final int columns;
  final double height;
  @override
  Widget build(BuildContext context) => GridView.count(
    crossAxisCount: columns,
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    mainAxisSpacing: 8,
    crossAxisSpacing: 8,
    childAspectRatio:
        ((MediaQuery.sizeOf(context).width - 40 - 8 * (columns - 1)) /
            columns) /
        height,
    children: children,
  );
}

/// إضافة سريعة: اكتب واضغط «التالي» لكل غرض، أو المس الاقتراحات.
/// كل اللي اخترته يطلع فوق، و«أرسل» يضيفها كلها مرة وحدة.
Future<void> showQuickAdd(
  BuildContext context,
  WidgetRef ref,
  Group g,
  GroupFeature f,
) => showAppSheet<void>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  builder: (_) => f == GroupFeature.shop
      ? _ShopAdd(group: g)
      : _QuickAdd(group: g, feature: f),
);

class _QuickAdd extends ConsumerStatefulWidget {
  const _QuickAdd({required this.group, required this.feature});
  final Group group;
  final GroupFeature feature;
  @override
  ConsumerState<_QuickAdd> createState() => _QuickAddState();
}

class _QuickAddState extends ConsumerState<_QuickAdd> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _picked = <String>[];
  var _busy = false;
  String? _to;

  bool get _shop => widget.feature == GroupFeature.shop;

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _addTyped() {
    final t = _text.text.trim();
    if (t.isNotEmpty && !_picked.contains(t)) setState(() => _picked.add(t));
    _text.clear();
    _focus.requestFocus();
  }

  Future<void> _send() async {
    _addTyped();
    if (_picked.isEmpty) return;
    setState(() => _busy = true);
    await ref.read(groupsProvider.notifier).addTexts(
      widget.group.id,
      widget.feature.kind,
      [..._picked],
      to: _shop ? null : _to,
    );
    if (!mounted) return;
    final n = _picked.length;
    Navigator.pop(context);
    toast(
      context,
      nums(
        _shop
            ? 'انضاف $n ${n == 1 ? 'غرض' : 'أغراض'} للقائمة'
            : _to == null
            ? 'انضاف الطلب للمجموعة'
            : 'انضاف الطلب لـ${widget.group.nameOf(_to!)}',
      ),
    );
  }

  void _toggle(String t) =>
      setState(() => _picked.contains(t) ? _picked.remove(t) : _picked.add(t));

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final items = ref
        .watch(groupsProvider)
        .snap
        .of(widget.group.id, widget.feature.kind);
    final open = {
      for (final i in items)
        if (!i.done) i.text,
    };
    final catalog = _shop
        ? {
            for (final (_, list) in _shopIdeas)
              for (final (t, _) in list) t,
          }
        : {for (final (t, _) in _requestIdeas) t};
    // اللي تشترونه دايمًا: من القائمة قبل (أكثر شي تكرر).
    final counts = <String, int>{};
    for (final i in items) {
      if (i.done && !catalog.contains(i.text)) {
        counts[i.text] = (counts[i.text] ?? 0) + 1;
      }
    }
    final usual =
        (counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!)))
            .where((t) => !open.contains(t))
            .take(8)
            .toList();
    final typed = [
      for (final p in _picked)
        if (!catalog.contains(p) && !usual.contains(p)) p,
    ];
    Widget tile(String t, IconData icon) => PickTile(
      icon: icon,
      label: t,
      selected: _picked.contains(t),
      onTap: () => _toggle(t),
    );
    Widget label(String t) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 8),
      child: Text(t, style: T.label.copyWith(color: c.muted)),
    );
    final cols = _shop ? 4 : 2;
    final h = _shop ? 84.0 : 52.0;
    final me = ref.watch(groupsRemoteProvider)?.myId;
    final others = [
      for (final m in widget.group.members)
        if (m.userId != me) m,
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .88,
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SheetHeader(
                  _shop ? 'أضف للمقاضي' : 'طلب للبيت',
                  subtitle: _shop
                      ? 'المس اللي تبيه، أو اكتب غرض ثاني'
                      : 'المس طلب جاهز، أو اكتب طلبك',
                ),
                TextField(
                  controller: _text,
                  focusNode: _focus,
                  textInputAction: TextInputAction.next,
                  onSubmitted: (_) => _addTyped(),
                  decoration: InputDecoration(
                    hintText: _shop ? 'غرض ثاني…' : 'طلب ثاني…',
                    suffixIcon: IconButton(
                      tooltip: 'زِد',
                      onPressed: _addTyped,
                      icon: Icon(Icons.add_circle, color: c.accent),
                    ),
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!_shop && others.isNotEmpty) ...[
                          label('لمين؟'),
                          PickGrid(
                            columns: 3,
                            height: 52,
                            children: [
                              PickTile(
                                icon: Icons.groups_outlined,
                                label: 'أي أحد',
                                wide: true,
                                selected: _to == null,
                                onTap: () => setState(() => _to = null),
                              ),
                              for (final m in others)
                                PickTile(
                                  icon: Icons.person_outline,
                                  label: m.name,
                                  wide: true,
                                  selected: _to == m.userId,
                                  onTap: () => setState(() => _to = m.userId),
                                ),
                            ],
                          ),
                        ],
                        if (typed.isNotEmpty) ...[
                          label('كتبتها'),
                          PickGrid(
                            columns: cols,
                            height: h,
                            children: [
                              for (final t in typed) tile(t, Icons.edit_note),
                            ],
                          ),
                        ],
                        if (usual.isNotEmpty) ...[
                          label('تشترونه دايمًا'),
                          PickGrid(
                            columns: cols,
                            height: h,
                            children: [
                              for (final t in usual) tile(t, Icons.history),
                            ],
                          ),
                        ],
                        if (_shop)
                          for (final (name, list) in _shopIdeas) ...[
                            label(name),
                            PickGrid(
                              children: [
                                for (final (t, i) in list)
                                  if (!open.contains(t)) tile(t, i),
                              ],
                            ),
                          ]
                        else ...[
                          label('طلبات جاهزة'),
                          PickGrid(
                            columns: 2,
                            height: 52,
                            children: [
                              for (final (t, i) in _requestIdeas)
                                if (!open.contains(t))
                                  PickTile(
                                    icon: i,
                                    label: t,
                                    wide: true,
                                    selected: _picked.contains(t),
                                    onTap: () => _toggle(t),
                                  ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                SendingRing(
                  active: _busy,
                  radius: R.md,
                  child: PrimaryButton(
                    label: _busy
                        ? 'يرسل…'
                        : _picked.isEmpty
                        ? 'أرسل'
                        : nums('أرسل (${_picked.length})'),
                    onPressed: _picked.isEmpty && _text.text.isEmpty
                        ? null
                        : _busy
                        ? () {}
                        : _send,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ItemRow extends ConsumerWidget {
  const _ItemRow({required this.item, required this.group});
  final SharedItem item;
  final Group group;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final sub = item.done
        ? '${item.kind == SharedKind.shop ? 'اشتراه' : 'سوّاه'} ${group.nameOf(item.doneBy)}'
        : 'من ${group.nameOf(item.by)}';
    return Dismissible(
      key: ValueKey(item.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.only(end: 16),
        child: Icon(Icons.delete_outline, color: c.muted),
      ),
      onDismissed: (_) => ref.read(groupsProvider.notifier).delete(item),
      child: CheckboxListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: item.done,
        onChanged: (v) async {
          final ctrl = ref.read(groupsProvider.notifier);
          await ctrl.setDone(item, v ?? false);
          if (v == true && context.mounted) {
            // تراجع فوري لو أشّرت غلط.
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  content: Text(
                    item.kind == SharedKind.shop
                        ? 'اشتريت ${item.text}'
                        : 'تمّ: ${item.text}',
                  ),
                  action: SnackBarAction(
                    label: 'تراجع',
                    onPressed: () => ctrl.setDone(item, false),
                  ),
                ),
              );
          }
        },
        title: Text(
          item.text,
          style: T.body.copyWith(
            decoration: item.done ? TextDecoration.lineThrough : null,
            color: item.done ? c.muted : c.ink,
          ),
        ),
        subtitle: Text(sub, style: T.micro.copyWith(color: c.muted)),
      ),
    );
  }
}

/// أول شي في يومك يتعارض مع الوقت (بدون النوم والتذكيرات الخفيفة).
String? conflictWith(WidgetRef ref, Day d, int start, int dur, String itemId) {
  final link = ref.read(appDataProvider).meta[groupEventKey(itemId)];
  final plan = ref.watch(dayPlanProvider(d));
  final end = start + dur;
  for (final i in plan.items) {
    if (i.oneOffId != null && i.oneOffId == link) continue;
    if (i.kind == ItemKind.prayer || i.kind == ItemKind.meal) continue;
    if (i.category == 'sleep' || i.end <= i.start) continue;
    if (i.start < end && i.end > start) return i.title;
  }
  return null;
}

/// التحديات المشتركة: «نتشجّع سوا» عدّ واحد للكل، أو «نتنافس» كل واحد بعدّه.
/// البدء بلمسة من الاقتراحات، أو «على كيفك» للتفاصيل.
class _ChallengesPage extends _SectionPage {
  const _ChallengesPage({required super.groupId});

  @override
  String title(Group g) => 'التحديات';

  @override
  List<Widget> body(context, ref, g, snap, me) {
    final today = ref.watch(todayProvider);
    final list = snap.of(g.id, SharedKind.challenge).where((i) {
      final c = sharedChallengeOf(i, today);
      return c != null && today.difference(c.end) <= 7;
    }).toList();
    return [
      for (final i in list) ...[
        _SharedChallengeCard(item: i, group: g, snap: snap, me: me),
        const SizedBox(height: 8),
      ],
      _StartChallenge(group: g, first: list.isEmpty),
    ];
  }
}

/// ابدأ تحدي سوا: تختار طريقة (سوا/نتنافس) ثم لمسة على تحدي جاهز.
class _StartChallenge extends ConsumerStatefulWidget {
  const _StartChallenge({required this.group, required this.first});
  final Group group;
  final bool first;
  @override
  ConsumerState<_StartChallenge> createState() => _StartChallengeState();
}

class _StartChallengeState extends ConsumerState<_StartChallenge> {
  var _compete = false;

  /// التحدي اللي ينرسل الحين: حلقة تلف حوله، وباقي اللمسات تنتظر.
  String? _sending;

  /// بعد ما يبدأ: نرجعك لصفحة المجموعة تشوف بطاقته.
  Future<void> _start(String id, Challenge ch, {bool back = true}) async {
    if (_sending != null) return;
    setState(() => _sending = id);
    try {
      await ref
          .read(groupsProvider.notifier)
          .startChallenge(widget.group.id, ch);
    } finally {
      if (mounted) setState(() => _sending = null);
    }
    if (!mounted) return;
    toast(context, 'بدأ تحدي ${ch.title} للمجموعة 💪');
    if (back && Navigator.of(context).canPop()) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final data = ref.watch(appDataProvider);
    final today = ref.watch(todayProvider);
    final srcs = byUsage(
      data.meta,
      'challenge',
      challengeSources(data, today),
      (s) => s.id,
    ).take(8).toList();
    final ctrl = ref.read(groupsProvider.notifier);
    return MCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.first ? 'ابدأ أول تحدي سوا' : 'تحدي جديد',
            style: T.cardTitle,
          ),
          const SizedBox(height: 4),
          Text(
            'كل واحد يسجّل في يومه مثل العادة، والعدّ بس يوصل للكل.',
            style: T.meta.copyWith(color: c.muted),
          ),
          const SizedBox(height: 10),
          Segmented<bool>(
            values: const [false, true],
            labels: const ['نتشجّع سوا', 'نتنافس'],
            selected: _compete,
            onChanged: (v) => setState(() => _compete = v),
          ),
          const SizedBox(height: 10),
          PickGrid(
            columns: 2,
            height: 58,
            children: [
              for (final s in srcs)
                SendingRing(
                  active: _sending == s.id,
                  radius: R.md,
                  child: PickTile(
                    icon: challengeIcon(s.icon),
                    label: s.title,
                    sub: _sending == s.id ? 'يرسل للمجموعة…' : _ideaSub(s),
                    wide: true,
                    onTap: () async {
                      if (_sending != null) return;
                      final n = s.unit == null
                          ? null
                          : s.targets[s.targets.length ~/ 2];
                      final d = _daysFor(s);
                      await noteUse(ref, 'challenge', s.id);
                      await _start(
                        s.id,
                        Challenge(
                          id: 'c${DateTime.now().millisecondsSinceEpoch}',
                          src: s.id,
                          title: s.title,
                          icon: s.icon,
                          metric: n == null
                              ? ChallengeMetric.days
                              : ChallengeMetric.amount,
                          target: n,
                          unit: n == null ? null : s.unit,
                          days: d,
                          goal: d,
                          start: today,
                          mode: _compete && !s.coopOnly
                              ? ChallengeMode.compete
                              : ChallengeMode.coop,
                        ),
                      );
                    },
                  ),
                ),
              PickTile(
                icon: Icons.tune,
                label: 'على كيفك',
                sub: 'تختار المدة والهدف',
                wide: true,
                onTap: () async {
                  var started = false;
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => NewChallengePage(
                        onShare: (ch) async {
                          await ctrl.startChallenge(widget.group.id, ch);
                          started = true;
                        },
                      ),
                    ),
                  );
                  if (started && context.mounted) Navigator.of(context).pop();
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  int _daysFor(ChallengeSource s) =>
      s.id == 'quran:wird' ? 30 : (s.id.startsWith('quit:') ? 21 : 7);

  String _ideaSub(ChallengeSource s) {
    final d = _daysFor(s);
    final n = s.unit == null ? null : s.targets[s.targets.length ~/ 2];
    return nums(
      n == null ? daysCount(d) : '${amountText(n, s.unit!)} · ${daysCount(d)}',
    );
  }
}

class _SharedChallengeCard extends ConsumerWidget {
  const _SharedChallengeCard({
    required this.item,
    required this.group,
    required this.snap,
    required this.me,
  });
  final SharedItem item;
  final Group group;
  final GroupsSnapshot snap;
  final String? me;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final ch = sharedChallengeOf(item, today)!;
    final joined = [
      for (final a in snap.answers(item.id))
        if (a.status == 'joined') a,
    ];
    // عدّي أنا من جهازي (أحدث من اللي على السيرفر).
    final local = ref
        .watch(challengeProgressProvider)
        .where((p) => p.challenge.group == item.id)
        .firstOrNull;
    int metOf(SharedResponse a) => a.userId == me && local != null
        ? local.met
        : ((a.value?['met'] as num?)?.toInt() ?? 0);
    bool todayOf(SharedResponse a) => a.userId == me && local != null
        ? local.todayMet
        : a.value?['today'] == true;
    final iJoined = local != null || joined.any((a) => a.userId == me);
    final coop = ch.mode != ChallengeMode.compete;
    final total = joined.fold<int>(0, (s, a) => s + metOf(a));
    final need = ch.goal * (joined.isEmpty ? 1 : joined.length);
    final over = ch.overOn(today);
    final ranked = [...joined]..sort((a, b) => metOf(b).compareTo(metOf(a)));
    List<DayMark>? marksOf(SharedResponse a) => a.userId == me && local != null
        ? local.marks
        : decodeMarks(a.value?['d']);
    String nameOf(SharedResponse a) =>
        a.userId == me ? 'أنت' : group.nameOf(a.userId);
    Future<void> cheer(SharedResponse a) async {
      await ref.read(groupsProvider.notifier).add(group.id, SharedKind.cheer, {
        'to': a.userId,
        'text': 'كفو',
        'title': ch.title,
      });
      if (context.mounted) {
        toast(context, 'وصل «كفو» لـ${group.nameOf(a.userId)} 👏');
      }
    }

    return MCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconSquare(
                challengeIcon(ch.icon),
                bg: c.accentSoft,
                fg: c.accent,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('تحدي ${ch.title}', style: T.cardTitle),
                    Text(
                      '${ch.goalText} · ${coop ? 'نتشجّع سوا' : 'نتنافس'}',
                      style: T.meta.copyWith(color: c.muted),
                    ),
                  ],
                ),
              ),
              if (over)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: c.sunk,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: const Text('النتيجة', style: T.micro),
                ),
            ],
          ),
          const SizedBox(height: 14),
          // سوا: حلقة كبيرة للمجموعة كلها.
          if (coop && joined.isNotEmpty) ...[
            Center(
              child: ProgressRing(
                progress: need == 0 ? 0 : total / need,
                size: 108,
                stroke: 11,
                color: total >= need ? c.good : c.accent,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(nums('$total'), style: T.stat.copyWith(fontSize: 26)),
                    Text(
                      nums('من ${daysCount(need)}'),
                      style: T.micro.copyWith(color: c.muted),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              total >= need
                  ? 'وصلتوا الهدف سوا 🎉'
                  : over
                  ? nums('وصلتوا $total من $need. المرة الجاية أقرب!')
                  : nums('باقي ${daysCount(need - total)} للهدف سوا'),
              textAlign: TextAlign.center,
              style: T.meta.copyWith(color: c.ink2),
            ),
            const SizedBox(height: 12),
          ],
          if (!coop && over && ranked.isNotEmpty) ...[
            Text(
              ranked.length > 1 && metOf(ranked[0]) == metOf(ranked[1])
                  ? 'تعادل! ${nameOf(ranked[0])} و${nameOf(ranked[1])}'
                  : 'الفايز: ${nameOf(ranked[0])} 🎉',
              textAlign: TextAlign.center,
              style: T.cardTitle.copyWith(color: c.good),
            ),
            const SizedBox(height: 8),
          ],
          // كل شخص: حلقته، ونقاط أيامه، و«كفو».
          for (final (i, a) in (coop ? joined : ranked).indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  ProgressRing(
                    progress: ch.goal == 0 ? 0 : metOf(a) / ch.goal,
                    size: 40,
                    stroke: 5,
                    color: todayOf(a) || metOf(a) >= ch.goal
                        ? c.good
                        : c.accent,
                    child: !coop && over && i < 3
                        ? Icon(
                            Icons.emoji_events,
                            size: 18,
                            color: const [
                              Color(0xFFD4A017),
                              Color(0xFF9AA0A6),
                              Color(0xFFB0703C),
                            ][i],
                          )
                        : todayOf(a)
                        ? Icon(Icons.check, size: 16, color: c.good)
                        : Text(
                            nums('${metOf(a)}'),
                            style: T.micro.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          [if (!coop) nums('${i + 1}.'), nameOf(a)].join(' '),
                          style: T.body.copyWith(
                            fontWeight: a.userId == me
                                ? FontWeight.w700
                                : FontWeight.w400,
                          ),
                        ),
                        const SizedBox(height: 3),
                        if (marksOf(a) case final m?)
                          DayDots(marks: m, size: 9)
                        else
                          Text(
                            fmtCount(metOf(a), ch.goal),
                            style: T.micro.copyWith(color: c.muted),
                          ),
                      ],
                    ),
                  ),
                  Text(
                    fmtCount(metOf(a), ch.goal),
                    style: T.label.copyWith(color: c.ink2),
                  ),
                  if (a.userId != me)
                    IconButton(
                      tooltip: 'كفو',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.celebration_outlined,
                        size: 20,
                        color: c.accent,
                      ),
                      onPressed: () => cheer(a),
                    ),
                ],
              ),
            ),
          if (!iJoined && !over) ...[
            const SizedBox(height: 6),
            PillButton(
              label: 'انضم للتحدي',
              icon: Icons.emoji_events_outlined,
              expand: true,
              onPressed: () =>
                  ref.read(groupsProvider.notifier).joinChallenge(item),
            ),
          ],
          if (local != null && !over) ...[
            const SizedBox(height: 6),
            Text(
              challengeStatus(local),
              style: T.meta.copyWith(color: local.todayMet ? c.good : c.muted),
            ),
          ],
        ],
      ),
    );
  }
}

/// إضافة المقاضي (فكرة Bring!): لمسة على البلاطة تضيفها للكل على طول وتصير
/// ملوّنة فوق في «في القائمة الحين»، ولمسة عليها هناك تشيلها. بدون «أرسل».
class _ShopAdd extends ConsumerStatefulWidget {
  const _ShopAdd({required this.group});
  final Group group;
  @override
  ConsumerState<_ShopAdd> createState() => _ShopAddState();
}

class _ShopAddState extends ConsumerState<_ShopAdd> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  /// ينرسل الحين (حلقة تلف حوله).
  final _sending = <String>{};

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _add(String t) async {
    t = t.trim();
    if (t.isEmpty || _sending.contains(t)) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() => _sending.add(t));
    await ref.read(groupsProvider.notifier).addTexts(
      widget.group.id,
      SharedKind.shop,
      [t],
    );
    if (mounted) setState(() => _sending.remove(t));
  }

  Future<void> _remove(SharedItem i) async {
    unawaited(HapticFeedback.selectionClick());
    setState(() => _sending.add(i.text));
    await ref.read(groupsProvider.notifier).delete(i);
    if (mounted) setState(() => _sending.remove(i.text));
  }

  void _typed() {
    final t = _text.text;
    _text.clear();
    _focus.requestFocus();
    unawaited(_add(t));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final items = ref
        .watch(groupsProvider)
        .snap
        .of(widget.group.id, SharedKind.shop);
    final open = [
      for (final i in items)
        if (!i.done) i,
    ];
    final openNames = {for (final i in open) i.text};
    final palette = [c.now, c.good, c.amber, c.water, c.accent];
    final iconOf = <String, IconData>{};
    final colorOf = <String, Color>{};
    for (final (k, (_, list)) in _shopIdeas.indexed) {
      for (final (t, ic) in list) {
        iconOf[t] = ic;
        colorOf[t] = palette[k % palette.length];
      }
    }
    final counts = <String, int>{};
    for (final i in items) {
      if (i.done) counts[i.text] = (counts[i.text] ?? 0) + 1;
    }
    final usual =
        (counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!)))
            .where((t) => !openNames.contains(t))
            .take(8)
            .toList();
    Widget label(String t) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 8),
      child: Text(t, style: T.label.copyWith(color: c.muted)),
    );
    Widget tile(String t, {SharedItem? item}) {
      final on = item != null;
      final col = colorOf[t] ?? c.accent;
      return SendingRing(
        active: _sending.contains(t),
        radius: R.md,
        child: Material(
          color: on ? col : c.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(R.md),
            side: BorderSide(color: on ? col : c.line),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => on ? _remove(item) : _add(t),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    iconOf[t] ?? Icons.shopping_basket_outlined,
                    size: 24,
                    color: on ? Colors.white : col,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    t,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: T.micro.copyWith(
                      color: on ? Colors.white : c.ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .88,
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SheetHeader(
                  'المقاضي',
                  subtitle: 'لمسة تضيف للكل على طول، ولمسة ثانية تشيل',
                ),
                TextField(
                  controller: _text,
                  focusNode: _focus,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _typed(),
                  decoration: InputDecoration(
                    hintText: 'اكتب غرض…',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: IconButton(
                      tooltip: 'زِد',
                      onPressed: _typed,
                      icon: Icon(Icons.add_circle, color: c.accent),
                    ),
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (open.isNotEmpty) ...[
                          label(nums('في القائمة الحين (${open.length})')),
                          PickGrid(
                            children: [
                              for (final i in open) tile(i.text, item: i),
                            ],
                          ),
                        ],
                        if (usual.isNotEmpty) ...[
                          label('تشترونه دايمًا'),
                          PickGrid(children: [for (final t in usual) tile(t)]),
                        ],
                        for (final (name, list) in _shopIdeas)
                          if (list.any((x) => !openNames.contains(x.$1))) ...[
                            label(name),
                            PickGrid(
                              children: [
                                for (final (t, _) in list)
                                  if (!openNames.contains(t)) tile(t),
                              ],
                            ),
                          ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                PrimaryButton(
                  label: open.isEmpty
                      ? 'تم'
                      : nums(
                          'تم · ${countOf(open.length, 'غرض', 'أغراض', two: 'غرضين')} في القائمة',
                        ),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// شكل غرض المقاضي: أيقونته ولون قسمه (نفس الشي في الإضافة والبطاقة).
(IconData, Color) shopLook(String t, MColors c) {
  final palette = [c.now, c.good, c.amber, c.water, c.accent];
  for (final (k, (_, list)) in _shopIdeas.indexed) {
    for (final (x, ic) in list) {
      if (x == t) return (ic, palette[k % palette.length]);
    }
  }
  return (Icons.shopping_basket_outlined, c.accent);
}
