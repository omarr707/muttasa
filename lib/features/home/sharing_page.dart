import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';
import 'package:share_plus/share_plus.dart';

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

// ---------------------------------------------------------------------------
// «مشاركة»: مجموعاتك (البيت، العائلة، الأصحاب…). كل مجموعة تختار أقسامها
// (طلبات، مقاضي، مناسبات، تحديات)، وكل قسم صفحة لحاله بدل الزحمة.
// كل واحد يقبل بنفسه، والتعارض يشوفه صاحبه بس.
// ---------------------------------------------------------------------------

void openSharing(BuildContext context) =>
    pushPage(context, const SharingPage());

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
};

class SharingPage extends ConsumerStatefulWidget {
  const SharingPage({super.key});
  @override
  ConsumerState<SharingPage> createState() => _SharingPageState();
}

class _SharingPageState extends ConsumerState<SharingPage> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(groupsProvider.notifier).refresh());
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final remote = ref.watch(groupsRemoteProvider);
    final st = ref.watch(groupsProvider);
    final groups = st.snap.groups;
    return Scaffold(
      appBar: AppBar(title: const Text('مشاركة')),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => ref.read(groupsProvider.notifier).refresh(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
            children: [
              if (st.error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: NoteLine(st.error!, color: c.amber),
                ),
              if (remote == null)
                const _SignIn()
              else if (!st.loaded && st.loading)
                const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                )
              else ...[
                if (groups.isNotEmpty) ...[
                  const SectionTitle('مجموعاتك'),
                  for (final g in groups) ...[
                    _GroupCard(group: g, snap: st.snap),
                    const SizedBox(height: 8),
                  ],
                ] else
                  Text(
                    'تشارك أهلك وأصحابك اللي تختاره بس: طلبات، مقاضي، مناسبات، أو تحديات. يومك نفسه يبقى لك.',
                    style: T.body.copyWith(color: c.ink2),
                  ),
                SectionTitle(
                  groups.isEmpty ? 'ابدأ مجموعة' : 'مجموعة جديدة',
                  trailing: TextButton.icon(
                    onPressed: () => joinGroupFlow(context, ref),
                    icon: const Icon(Icons.pin_outlined, size: 18),
                    label: const Text('عندي كود'),
                  ),
                ),
                const _Templates(),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// سطر ملاحظة صغير بأيقونة.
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

/// بطاقة مجموعة: أيقونتها، أعضاؤها، وملخص اللي فيها الحين.
class _GroupCard extends ConsumerWidget {
  const _GroupCard({required this.group, required this.snap});
  final Group group;
  final GroupsSnapshot snap;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final bits = [
      for (final f in GroupFeature.values)
        if (group.has(f)) ?featureSummary(snap, group, f, today, short: true),
    ];
    return MCard(
      onTap: () => pushPage(context, GroupPage(groupId: group.id)),
      child: Row(
        children: [
          IconSquare(groupIcon(group), bg: c.accentSoft, fg: c.accent),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(group.name, style: T.cardTitle),
                Text(
                  nums(
                    [
                      '${group.members.length} ${group.members.length == 1 ? 'شخص' : 'أشخاص'}',
                      ...bits,
                    ].join(' · '),
                  ),
                  style: T.meta.copyWith(color: c.muted),
                ),
              ],
            ),
          ),
          const EnterChevron(),
        ],
      ),
    );
  }
}

/// المجموعات الجاهزة: لمسة وتختار أقسامها.
class _Templates extends ConsumerWidget {
  const _Templates();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 1.55,
      children: [
        for (final t in GroupTemplate.values)
          MCard(
            padding: const EdgeInsets.all(12),
            onTap: () => pushPage(context, GroupSetupPage(template: t)),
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
          ),
      ],
    );
  }
}

/// ملخص قسم: «2 باقي»، «5 أغراض»، «الخميس: غدا»…
String? featureSummary(
  GroupsSnapshot snap,
  Group g,
  GroupFeature f,
  Day today, {
  bool short = false,
}) {
  final items = snap.of(g.id, f.kind);
  switch (f) {
    case GroupFeature.request:
      final n = items.where((i) => !i.done).length;
      if (n == 0) return short ? null : 'ما فيه طلبات';
      return short ? '$n ${n == 1 ? 'طلب' : 'طلبات'}' : '$n باقي';
    case GroupFeature.shop:
      final n = items.where((i) => !i.done).length;
      if (n == 0) return short ? null : 'القائمة فاضية';
      return '$n ${n == 1 ? 'غرض' : 'أغراض'}';
    case GroupFeature.event:
      final next =
          items
              .where((i) => i.date != null && !i.date!.isBefore(today))
              .toList()
            ..sort((a, b) => a.date!.compareTo(b.date!));
      if (next.isEmpty) return short ? null : 'ما فيه شي جاي';
      final e = next.first;
      final when = e.date == today
          ? 'اليوم'
          : e.date == today.add(1)
          ? 'بكرة'
          : arabicWeekdays[e.date!.weekday];
      return '$when: ${e.text}';
    case GroupFeature.challenge:
      final n = items.where((i) {
        final c = sharedChallengeOf(i, today);
        return c != null && !c.overOn(today);
      }).length;
      if (n == 0) return short ? null : 'ابدأ تحدي سوا';
      return '$n ${n == 1 ? 'تحدي جاري' : 'تحديات جارية'}';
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
  var _busy = false;

  bool get _editing => widget.group != null;

  @override
  void dispose() {
    _name.dispose();
    _me.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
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
      if (mounted) setState(() => _busy = false);
      return;
    }
    await ctrl.setFeatures(id, _on, t);
    if (!mounted) return;
    Navigator.pop(context);
    pushPage(context, GroupPage(groupId: id));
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
      onSave: ok && !_busy ? _save : null,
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

Future<void> joinGroupFlow(BuildContext context, WidgetRef ref) async {
  final res = await _askTexts(
    context,
    title: 'انضم بكود',
    fields: [('الكود (6 أرقام)', '', true), ('اسمك فيها', _myName(ref), false)],
    ok: 'انضم',
  );
  if (res == null) return;
  await ref.read(appDataProvider.notifier).setMeta(groupNameKey, res[1]);
  final id = await ref.read(groupsProvider.notifier).join(res[0], res[1]);
  if (id != null && context.mounted) {
    toast(context, 'دخلت المجموعة. حيّاك!');
    pushPage(context, GroupPage(groupId: id));
  }
}

/// الكود والمشاركة.
Future<void> showInvite(
  BuildContext context,
  WidgetRef ref,
  String groupId,
) async {
  final code = await ref.read(groupsProvider.notifier).invite(groupId);
  if (code == null || !context.mounted) return;
  final g = ref
      .read(groupsProvider)
      .snap
      .groups
      .where((g) => g.id == groupId)
      .firstOrNull;
  final msg =
      'تعال معي في «${g?.name ?? 'مجموعتنا'}» على تطبيق مُتَّسَع: من «يومي» اضغط أيقونة المشاركة › عندي كود، واكتب $code (يصلح يومين).';
  await showAppSheet<void>(
    context: context,
    useRootNavigator: true,
    builder: (ctx) {
      final c = ctx.c;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetHeader(
                'ادعُ أحد',
                subtitle: 'أرسل له الكود. يصلح 48 ساعة، وهو يقبل بنفسه.',
              ),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  '${code.substring(0, 3)} ${code.substring(3)}',
                  textAlign: TextAlign.center,
                  style: T.stat.copyWith(letterSpacing: 6, color: c.accent),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: PillButton(
                      label: 'شارك',
                      icon: Icons.ios_share,
                      onPressed: () =>
                          SharePlus.instance.share(ShareParams(text: msg)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: PillButton(
                      label: 'نسخ',
                      icon: Icons.copy,
                      soft: true,
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: code));
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                    ),
                  ),
                ],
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

/// صفحة المجموعة: الأعضاء، وأقسامها المختارة بس، كل قسم يفتح صفحته.
class GroupPage extends ConsumerWidget {
  const GroupPage({super.key, required this.groupId});
  final String groupId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final st = ref.watch(groupsProvider);
    final snap = st.snap;
    final group = snap.groups.where((g) => g.id == groupId).firstOrNull;
    if (group == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: st.loading
              ? const CircularProgressIndicator()
              : const Text('المجموعة ما عادت موجودة', style: T.body),
        ),
      );
    }
    final me = ref.watch(groupsRemoteProvider)?.myId;
    final today = ref.watch(todayProvider);
    final cheers = snap
        .of(group.id, SharedKind.cheer)
        .where(
          (i) =>
              i.payload['to'] == me &&
              DateTime.now().difference(i.at).inDays < 3,
        )
        .toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(group.name),
        actions: [
          IconButton(
            tooltip: 'عدّل المجموعة',
            onPressed: () => pushPage(context, GroupSetupPage(group: group)),
            icon: const Icon(Icons.tune),
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => ref.read(groupsProvider.notifier).refresh(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
            children: [
              if (st.error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: NoteLine(st.error!, color: c.amber),
                ),
              MCard(
                child: Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final m in group.members)
                            Chip(
                              visualDensity: VisualDensity.compact,
                              label: Text(
                                m.userId == me ? '${m.name} (أنت)' : m.name,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    SmallButton(
                      label: 'ادعُ',
                      icon: Icons.person_add_alt,
                      primary: true,
                      onTap: () => showInvite(context, ref, group.id),
                    ),
                  ],
                ),
              ),
              for (final ch in cheers.take(3)) ...[
                const SizedBox(height: 8),
                NoteLine(
                  '${group.nameOf(ch.by)} قال لك «${ch.text.isEmpty ? 'كفو' : ch.text}» على تحدي ${ch.payload['title'] ?? ''} 👏',
                  color: c.good,
                  icon: Icons.celebration_outlined,
                ),
              ],
              const SizedBox(height: 14),
              for (final f in GroupFeature.values)
                if (group.has(f)) ...[
                  MCard(
                    onTap: () => _openFeature(context, group, f),
                    child: Row(
                      children: [
                        IconSquare(
                          featureIcon(f),
                          bg: c.accentSoft,
                          fg: c.accent,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                f == GroupFeature.event &&
                                        group.kind == GroupKind.friends
                                    ? 'الطلعات والمناسبات'
                                    : f.label,
                                style: T.cardTitle,
                              ),
                              Text(
                                nums(featureSummary(snap, group, f, today)!),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: T.meta.copyWith(color: c.muted),
                              ),
                            ],
                          ),
                        ),
                        const EnterChevron(),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              const SizedBox(height: 12),
              SettingsGroup(
                children: [
                  SettingsRow(
                    icon: Icons.tune,
                    title: 'وش تتشاركون؟',
                    value:
                        '${group.on.length} من ${GroupFeature.values.length}',
                    onTap: () =>
                        pushPage(context, GroupSetupPage(group: group)),
                  ),
                  SettingsRow(
                    icon: Icons.logout,
                    title: 'اطلع من المجموعة',
                    danger: true,
                    onTap: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          content: Text(
                            'تطلع من «${group.name}»؟ تقدر ترجع بكود جديد.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: const Text('لا'),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, true),
                              child: const Text('اطلع'),
                            ),
                          ],
                        ),
                      );
                      if (ok == true) {
                        await ref.read(groupsProvider.notifier).leave(group.id);
                        if (context.mounted) Navigator.pop(context);
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openFeature(BuildContext context, Group g, GroupFeature f) =>
      pushPage(context, switch (f) {
        GroupFeature.request ||
        GroupFeature.shop => SharedListPage(groupId: g.id, feature: f),
        GroupFeature.event => _EventsPage(groupId: g.id),
        GroupFeature.challenge => _ChallengesPage(groupId: g.id),
      });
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
  builder: (_) => _QuickAdd(group: g, feature: f),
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
    );
    if (!mounted) return;
    final n = _picked.length;
    Navigator.pop(context);
    toast(
      context,
      nums(
        _shop
            ? 'انضاف $n ${n == 1 ? 'غرض' : 'أغراض'} للقائمة'
            : 'وصل الطلب للمجموعة',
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
                PrimaryButton(
                  label: _picked.isEmpty
                      ? 'أرسل'
                      : nums('أرسل (${_picked.length})'),
                  onPressed: _busy || _picked.isEmpty && _text.text.isEmpty
                      ? null
                      : _send,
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
        onChanged: (v) =>
            ref.read(groupsProvider.notifier).setDone(item, v ?? false),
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

/// المناسبات المشتركة: كل واحد يرد «بحضر» أو «أعتذر»، وتعارضك تشوفه أنت بس.
class _EventsPage extends _SectionPage {
  const _EventsPage({required super.groupId});

  @override
  String title(Group g) =>
      g.kind == GroupKind.home ? 'المناسبات' : 'الطلعات والمناسبات';

  @override
  Widget bottom(BuildContext context, WidgetRef ref, Group g) => PrimaryButton(
    label: g.kind == GroupKind.home ? '+ أضف مناسبة' : '+ أضف طلعة أو مناسبة',
    onPressed: () => pushPage(context, _EventForm(group: g)),
  );

  @override
  List<Widget> body(context, ref, g, snap, me) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final list =
        snap
            .of(g.id, SharedKind.event)
            .where((i) => i.date != null && !i.date!.isBefore(today))
            .toList()
          ..sort((a, b) {
            final x = a.date!.compareTo(b.date!);
            return x != 0 ? x : a.start.compareTo(b.start);
          });
    return [
      if (list.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 30),
          child: Column(
            children: [
              Icon(Icons.event_outlined, size: 40, color: c.muted),
              const SizedBox(height: 10),
              Text(
                g.kind == GroupKind.home
                    ? 'زيارة، غدا العائلة، زواج… كل واحد يرد، ولو بيحضر تدخل يومه.'
                    : 'طلعة، مباراة، عشا… كل واحد يرد، ولو بيحضر تدخل يومه.',
                textAlign: TextAlign.center,
                style: T.body.copyWith(color: c.ink2),
              ),
            ],
          ),
        ),
      for (final i in list) ...[
        _EventCard(item: i, group: g, snap: snap, me: me),
        const SizedBox(height: 8),
      ],
    ];
  }
}

class _EventCard extends ConsumerWidget {
  const _EventCard({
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
    final answers = snap.answers(item.id);
    final mine = snap.answer(item.id, me)?.status;
    final going = [
      for (final a in answers)
        if (a.status == 'going') group.nameOf(a.userId),
    ];
    final sorry = [
      for (final a in answers)
        if (a.status == 'sorry') group.nameOf(a.userId),
    ];
    final conflict = mine == 'sorry'
        ? null
        : conflictWith(ref, item.date!, item.start, item.duration, item.id);
    final place = item.payload['place'] as String?;
    return MCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconSquare(Icons.event_outlined, bg: c.accentSoft, fg: c.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.text, style: T.cardTitle),
                    Text(
                      '${fmtDayLong(item.date!)} · ${fmtRange(item.start, (item.start + item.duration) % minutesPerDay)}${place == null || place.isEmpty ? '' : ' · $place'}',
                      style: T.meta.copyWith(color: c.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            [
              if (going.isNotEmpty) 'بيحضر: ${going.join('، ')}',
              if (sorry.isNotEmpty) 'اعتذر: ${sorry.join('، ')}',
              if (going.isEmpty && sorry.isEmpty)
                'أضافها ${group.nameOf(item.by)} · ما أحد رد للحين',
            ].join(' · '),
            style: T.meta.copyWith(color: c.ink2),
          ),
          if (conflict != null) ...[
            const SizedBox(height: 6),
            NoteLine(
              'عندك تعارض مع «$conflict». هذي تشوفها أنت بس.',
              color: c.amber,
              icon: Icons.warning_amber_rounded,
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: SmallButton(
                  label: 'بحضر',
                  icon: Icons.check,
                  selected: mine == 'going',
                  primary: mine == null,
                  onTap: () =>
                      ref.read(groupsProvider.notifier).rsvp(item, true),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SmallButton(
                  label: 'أعتذر',
                  selected: mine == 'sorry',
                  onTap: () =>
                      ref.read(groupsProvider.notifier).rsvp(item, false),
                ),
              ),
              if (item.by == me) ...[
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'احذف',
                  onPressed: () =>
                      ref.read(groupsProvider.notifier).delete(item),
                  icon: Icon(Icons.delete_outline, color: c.muted),
                ),
              ],
            ],
          ),
        ],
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

class _EventForm extends ConsumerStatefulWidget {
  const _EventForm({required this.group});
  final Group group;
  @override
  ConsumerState<_EventForm> createState() => _EventFormState();
}

class _EventFormState extends ConsumerState<_EventForm> {
  final _title = TextEditingController();
  final _place = TextEditingController();
  final _titleKey = GlobalKey();
  final _focus = FocusNode();
  Day? _date;
  var _start = 20 * 60;
  var _end = 22 * 60;

  @override
  void dispose() {
    _title.dispose();
    _place.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final date = _date ?? today;
    final hasTitle = _title.text.trim().isNotEmpty;
    return FormPage(
      title: widget.group.kind == GroupKind.home
          ? 'مناسبة للعائلة'
          : 'طلعة أو مناسبة',
      saveLabel: 'أرسلها للمجموعة',
      needs: [if (!hasTitle) Need(_titleKey, 'العنوان', focus: _focus)],
      onSave: !hasTitle
          ? null
          : () async {
              final dur = ((_end - _start) % minutesPerDay).clamp(15, 14 * 60);
              await ref
                  .read(groupsProvider.notifier)
                  .add(widget.group.id, SharedKind.event, {
                    'text': _title.text.trim(),
                    'date': date.key,
                    'start': _start,
                    'dur': dur,
                    if (_place.text.trim().isNotEmpty)
                      'place': _place.text.trim(),
                  });
              if (context.mounted) Navigator.pop(context);
            },
      children: [
        FieldLabel('وش المناسبة؟', key: _titleKey),
        TextField(
          controller: _title,
          focusNode: _focus,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: 'غدا عند الوالدة، طلعة بر، زواج…',
          ),
        ),
        const FieldLabel('متى؟'),
        SettingsGroup(
          children: [
            SettingsRow(
              icon: Icons.calendar_today_outlined,
              title: 'اليوم',
              value: fmtDayLong(date),
              onTap: () async {
                final d = await pickDay(
                  context,
                  from: today,
                  days: 180,
                  initial: date,
                );
                if (d != null) setState(() => _date = d);
              },
            ),
          ],
        ),
        const SizedBox(height: 10),
        TimeRangeField(
          start: _start,
          end: _end,
          onChanged: (s, e) => setState(() {
            _start = s;
            _end = e;
          }),
        ),
        const FieldLabel('وين؟ (اختياري)'),
        TextField(
          controller: _place,
          decoration: const InputDecoration(hintText: 'بيت الوالد، الاستراحة…'),
        ),
        const SizedBox(height: 14),
        const NoteLine(
          'كل واحد يرد «بحضر» أو «أعتذر». اللي يحضر تدخل يومه بنفس الوقت، ولو عنده تعارض يشوفه هو بس.',
        ),
      ],
    );
  }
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
                PickTile(
                  icon: challengeIcon(s.icon),
                  label: s.title,
                  sub: _ideaSub(s),
                  wide: true,
                  onTap: () async {
                    final n = s.unit == null
                        ? null
                        : s.targets[s.targets.length ~/ 2];
                    final d = _daysFor(s);
                    await noteUse(ref, 'challenge', s.id);
                    await ctrl.startChallenge(
                      widget.group.id,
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
                    if (context.mounted) {
                      toast(context, 'بدأ تحدي ${s.title} للمجموعة 💪');
                    }
                  },
                ),
              PickTile(
                icon: Icons.tune,
                label: 'على كيفك',
                sub: 'تختار المدة والهدف',
                wide: true,
                onTap: () => pushPage(
                  context,
                  NewChallengePage(
                    onShare: (ch) => ctrl.startChallenge(widget.group.id, ch),
                  ),
                ),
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
    return nums(n == null ? '$d يوم' : '${amountText(n, s.unit!)} · $d يوم');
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
                      nums('من $need يوم'),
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
                  : nums('باقي ${need - total} يوم للهدف سوا'),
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
