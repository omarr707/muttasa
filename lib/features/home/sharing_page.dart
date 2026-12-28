import 'dart:async';
import 'dart:convert';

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
import '../../core/reveal.dart';
import '../../core/setting_row.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../challenges/challenges.dart';
import '../challenges/challenges_page.dart';
import '../challenges/day_log.dart';
import '../challenges/log_session.dart';
import '../shop/shop_model.dart'
    show
        ShopList,
        ShopSpend,
        encodeShopSpends,
        shopListsOf,
        shopSpendKey,
        shopSpendsOf;
import '../settings/account_page.dart' show AccountPage;
import '../settings/settings_screen.dart' show pushPage;
import 'groups.dart';
import '../../core/app_sheet.dart';
import '../search/search_page.dart' show matchesQuery;
import '../../services/push.dart';
import '../settings/plus_page.dart' show withinFreeLimit, FreeLimit;

part 'group_feed.dart';
part 'group_card.dart';
part 'group_cards.dart';
part 'group_challenges.dart';
part 'group_lists.dart';
part 'group_requests.dart';
part 'group_share_list.dart';
part 'read_state.dart';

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
    'خضار وفواكه',
    [
      ('خضار', Icons.eco_outlined),
      ('فواكه', Icons.spa_outlined),
      ('طماطم', Icons.eco_outlined),
      ('بصل', Icons.eco_outlined),
      ('بطاطس', Icons.eco_outlined),
      ('خيار', Icons.eco_outlined),
      ('موز', Icons.spa_outlined),
      ('تفاح', Icons.spa_outlined),
    ],
  ),
  (
    'لحوم ومجمدات',
    [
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

/// شكل غرض المقاضي: أيقونته ولون قسمه (نفس الشي في الإضافة والبطاقة).
(IconData, Color) shopLook(String t, MColors c) {
  final palette = [c.amber, c.good, c.now, c.water, c.accent];
  for (final (k, (_, list)) in _shopIdeas.indexed) {
    for (final (x, ic) in list) {
      if (x == t) return (ic, palette[k % palette.length]);
    }
  }
  return (Icons.shopping_basket_outlined, c.accent);
}
