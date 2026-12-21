import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/pickers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../challenges/challenges.dart';
import '../challenges/challenges_page.dart';
import '../settings/account_page.dart' show AccountPage;
import '../settings/settings_screen.dart' show pushPage;
import 'groups.dart';

// ---------------------------------------------------------------------------
// «بيتنا» و«أصحابي»: طلبات البيت، المقاضي، المناسبات المشتركة (بحضر/أعتذر)،
// والتحديات المشتركة. كل واحد يقبل بنفسه، والتعارض يشوفه صاحبه بس.
// ---------------------------------------------------------------------------

void openBaitna(BuildContext context) => pushPage(context, const BaitnaPage());

class BaitnaPage extends ConsumerStatefulWidget {
  const BaitnaPage({super.key});
  @override
  ConsumerState<BaitnaPage> createState() => _BaitnaPageState();
}

class _BaitnaPageState extends ConsumerState<BaitnaPage> {
  String? _group;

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
    final sel =
        groups.where((g) => g.id == _group).firstOrNull ?? groups.firstOrNull;
    return Scaffold(
      appBar: AppBar(title: Text(sel?.name ?? 'بيتنا')),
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
              else if (groups.isEmpty)
                const _Start()
              else ...[
                // المجموعات (وزر «+ مجموعة» دائمًا).
                _GroupChips(
                  groups: groups,
                  selected: sel!.id,
                  onSelect: (id) => setState(() => _group = id),
                ),
                const SizedBox(height: 10),
                _GroupView(group: sel, snap: st.snap),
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
                Icons.home_outlined,
                bg: c.accentSoft,
                fg: c.accent,
                size: 40,
              ),
              const SizedBox(height: 10),
              const Text('شارك أهلك وأصحابك', style: T.cardTitle),
              const SizedBox(height: 4),
              Text(
                'طلبات البيت («جيب الحليب»)، قائمة مقاضي وحدة، مناسبات كل واحد يرد عليها «بحضر» أو «أعتذر»، وتحديات تتشجّعون فيها. يومك نفسه يبقى لك.',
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

/// أول مرة: ابدأ بيتنا، أو مجموعة أصحاب، أو انضم بكود.
class _Start extends ConsumerWidget {
  const _Start();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    Widget option(IconData i, String t, String s, VoidCallback onTap) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: MCard(
            onTap: onTap,
            child: Row(
              children: [
                IconSquare(i, bg: c.accentSoft, fg: c.accent),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t, style: T.cardTitle),
                      Text(s, style: T.meta.copyWith(color: c.muted)),
                    ],
                  ),
                ),
                const EnterChevron(),
              ],
            ),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'مجموعة للبيت أو للأصحاب. تدعوهم بكود، وكل واحد يقبل بنفسه.',
          style: T.body.copyWith(color: c.ink2),
        ),
        const SizedBox(height: 14),
        option(
          Icons.home_outlined,
          'ابدأ «بيتنا»',
          'طلبات، مقاضي، مناسبات العائلة، وتحديات',
          () => createGroupFlow(context, ref, GroupKind.home),
        ),
        option(
          Icons.groups_outlined,
          'مجموعة أصحاب',
          'طلعات ومناسبات وتحديات مع الربع',
          () => createGroupFlow(context, ref, GroupKind.friends),
        ),
        option(
          Icons.pin_outlined,
          'عندي كود',
          'أحد أرسل لك كود من 6 أرقام',
          () => joinGroupFlow(context, ref),
        ),
      ],
    );
  }
}

Future<void> createGroupFlow(
  BuildContext context,
  WidgetRef ref,
  GroupKind kind,
) async {
  final res = await _askTexts(
    context,
    title: kind == GroupKind.home ? 'ابدأ «بيتنا»' : 'مجموعة أصحاب',
    fields: [
      ('اسم المجموعة', kind == GroupKind.home ? 'بيتنا' : 'الربع', false),
      ('اسمك فيها', _myName(ref), false),
    ],
    ok: 'أنشئها',
  );
  if (res == null) return;
  await ref.read(appDataProvider.notifier).setMeta(groupNameKey, res[1]);
  final id = await ref
      .read(groupsProvider.notifier)
      .create(kind, res[0], res[1]);
  if (id != null && context.mounted) await showInvite(context, ref, id);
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
  if (id != null && context.mounted) toast(context, 'دخلت المجموعة. حيّاك!');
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
      'تعال معي في «${g?.name ?? 'بيتنا'}» على تطبيق مُتَّسَع: من حقيبتي › بيتنا › عندي كود، واكتب $code (يصلح يومين).';
  await showModalBottomSheet<void>(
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
          for (var i = 0; i < fields.length; i++)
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

class _GroupChips extends ConsumerWidget {
  const _GroupChips({
    required this.groups,
    required this.selected,
    required this.onSelect,
  });
  final List<Group> groups;
  final String selected;
  final ValueChanged<String> onSelect;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: 8,
        children: [
          for (final g in groups)
            ChoiceChip(
              label: Text(g.name),
              avatar: Icon(
                g.kind == GroupKind.home
                    ? Icons.home_outlined
                    : Icons.groups_outlined,
                size: 16,
              ),
              selected: g.id == selected,
              onSelected: (_) => onSelect(g.id),
            ),
          ActionChip(
            avatar: const Icon(Icons.add, size: 16),
            label: const Text('مجموعة'),
            onPressed: () => _more(context, ref),
          ),
        ],
      ),
    );
  }

  Future<void> _more(BuildContext context, WidgetRef ref) async {
    final pick = await showModalBottomSheet<int>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.home_outlined),
              title: const Text('بيت جديد'),
              onTap: () => Navigator.pop(ctx, 0),
            ),
            ListTile(
              leading: const Icon(Icons.groups_outlined),
              title: const Text('مجموعة أصحاب'),
              onTap: () => Navigator.pop(ctx, 1),
            ),
            ListTile(
              leading: const Icon(Icons.pin_outlined),
              title: const Text('عندي كود'),
              onTap: () => Navigator.pop(ctx, 2),
            ),
          ],
        ),
      ),
    );
    if (pick == null || !context.mounted) return;
    if (pick == 2) return joinGroupFlow(context, ref);
    return createGroupFlow(
      context,
      ref,
      pick == 0 ? GroupKind.home : GroupKind.friends,
    );
  }
}

class _GroupView extends ConsumerWidget {
  const _GroupView({required this.group, required this.snap});
  final Group group;
  final GroupsSnapshot snap;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final me = ref.watch(groupsRemoteProvider)?.myId;
    final home = group.kind == GroupKind.home;
    final today = ref.watch(todayProvider);
    final cheers = snap
        .of(group.id, SharedKind.cheer)
        .where(
          (i) =>
              i.payload['to'] == me &&
              DateTime.now().difference(i.at).inDays < 3,
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
        if (home) ...[
          _ListSection(
            group: group,
            snap: snap,
            kind: SharedKind.request,
            title: 'طلبات البيت',
            hint: 'جيب الحليب، مرّ الصيدلية…',
            empty: 'اكتب طلب ويوصل للكل، واللي يسويه يعلّم «تمّ».',
          ),
          _ListSection(
            group: group,
            snap: snap,
            kind: SharedKind.shop,
            title: 'المقاضي',
            hint: 'خبز، رز، منظفات…',
            empty: 'قائمة وحدة للبيت كله. اللي يشتري يشطب.',
          ),
        ],
        _Events(group: group, snap: snap, today: today, me: me),
        _SharedChallenges(group: group, snap: snap, me: me),
        const SizedBox(height: 20),
        SettingsGroup(
          children: [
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
                }
              },
            ),
          ],
        ),
      ],
    );
  }
}

/// الطلبات والمقاضي: سطر تكتب فيه، وكل عنصر بشطبة.
class _ListSection extends ConsumerStatefulWidget {
  const _ListSection({
    required this.group,
    required this.snap,
    required this.kind,
    required this.title,
    required this.hint,
    required this.empty,
  });
  final Group group;
  final GroupsSnapshot snap;
  final SharedKind kind;
  final String title;
  final String hint;
  final String empty;
  @override
  ConsumerState<_ListSection> createState() => _ListSectionState();
}

class _ListSectionState extends ConsumerState<_ListSection> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    _text.clear();
    await ref.read(groupsProvider.notifier).add(widget.group.id, widget.kind, {
      'text': t,
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final all = widget.snap.of(widget.group.id, widget.kind);
    final open = all.where((i) => !i.done).toList();
    final done = all
        .where(
          (i) =>
              i.done &&
              DateTime.now().difference(i.doneAt ?? i.at).inHours < 24,
        )
        .take(5)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          widget.title,
          trailing: open.isEmpty
              ? null
              : Text(
                  nums('${open.length} باقي'),
                  style: T.meta.copyWith(color: c.muted),
                ),
        ),
        MCard(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _text,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _add(),
                      decoration: InputDecoration(
                        hintText: widget.hint,
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'أضف',
                    onPressed: _add,
                    icon: Icon(Icons.add_circle, color: c.accent),
                  ),
                ],
              ),
              for (final i in [...open, ...done])
                _ItemRow(item: i, group: widget.group),
            ],
          ),
        ),
        if (all.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: NoteLine(widget.empty),
          ),
      ],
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
class _Events extends ConsumerWidget {
  const _Events({
    required this.group,
    required this.snap,
    required this.today,
    required this.me,
  });
  final Group group;
  final GroupsSnapshot snap;
  final Day today;
  final String? me;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list =
        snap
            .of(group.id, SharedKind.event)
            .where((i) => i.date != null && !i.date!.isBefore(today))
            .toList()
          ..sort((a, b) {
            final x = a.date!.compareTo(b.date!);
            return x != 0 ? x : a.start.compareTo(b.start);
          });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          group.kind == GroupKind.home ? 'مناسبات العائلة' : 'طلعات ومناسبات',
          trailing: TextButton.icon(
            onPressed: () => pushPage(context, _EventForm(group: group)),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('أضف'),
          ),
        ),
        if (list.isEmpty)
          NoteLine(
            group.kind == GroupKind.home
                ? 'زيارة، غدا العائلة، زواج… كل واحد يرد ويدخل يومه لو بيحضر.'
                : 'طلعة، مباراة، عشا… كل واحد يرد ويدخل يومه لو بيحضر.',
          ),
        for (final i in list) ...[
          _EventCard(item: i, group: group, snap: snap, me: me),
          const SizedBox(height: 8),
        ],
      ],
    );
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
class _SharedChallenges extends ConsumerWidget {
  const _SharedChallenges({
    required this.group,
    required this.snap,
    required this.me,
  });
  final Group group;
  final GroupsSnapshot snap;
  final String? me;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final list = snap.of(group.id, SharedKind.challenge).where((i) {
      final c = sharedChallengeOf(i, today);
      return c != null && today.difference(c.end) <= 7;
    }).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          'تحديات سوا',
          trailing: TextButton.icon(
            onPressed: () => pushPage(
              context,
              NewChallengePage(
                onShare: (c) async {
                  await ref
                      .read(groupsProvider.notifier)
                      .add(group.id, SharedKind.challenge, {
                        'src': c.src,
                        'title': c.title,
                        'icon': c.icon,
                        if (c.target != null) 'n': c.target,
                        if (c.unit != null) 'u': c.unit!.name,
                        'd': c.days,
                        'g': c.goal,
                        'start': c.start.key,
                        'mode': c.mode.name,
                      });
                  // اللي أنشأه ينضم على طول.
                  final mine = ref
                      .read(groupsProvider)
                      .snap
                      .of(group.id, SharedKind.challenge)
                      .where((i) => i.by == me && i.payload['src'] == c.src)
                      .firstOrNull;
                  if (mine != null) {
                    await ref.read(groupsProvider.notifier).joinChallenge(mine);
                  }
                },
              ),
            ),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('تحدي'),
          ),
        ),
        if (list.isEmpty)
          const NoteLine(
            'مشي، ماء، ورد… كل واحد يسجّل في يومه مثل العادة، والعدّ يوصل للكل (عدد الأيام بس).',
          ),
        for (final i in list) ...[
          _SharedChallengeCard(item: i, group: group, snap: snap, me: me),
          const SizedBox(height: 8),
        ],
      ],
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
    final rows = [...joined]
      ..sort((a, b) => coop ? 0 : metOf(b).compareTo(metOf(a)));
    final over = ch.overOn(today);
    return MCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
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
            ],
          ),
          const SizedBox(height: 10),
          if (coop && joined.isNotEmpty) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: need == 0 ? 0 : (total / need).clamp(0.0, 1.0),
                minHeight: 8,
                color: total >= need ? c.good : c.accent,
                backgroundColor: c.sunk,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              nums(
                total >= need
                    ? 'وصلتوا الهدف سوا 🎉'
                    : 'سوا: $total من $need يوم',
              ),
              style: T.meta.copyWith(color: c.ink2),
            ),
            const SizedBox(height: 6),
          ],
          for (final a in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Icon(
                    todayOf(a) ? Icons.check_circle : Icons.circle_outlined,
                    size: 16,
                    color: todayOf(a) ? c.good : c.lineStrong,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      a.userId == me ? 'أنت' : group.nameOf(a.userId),
                      style: T.body,
                    ),
                  ),
                  Text(
                    fmtCount(metOf(a), ch.goal),
                    style: T.label.copyWith(color: c.ink2),
                  ),
                  if (a.userId != me)
                    TextButton.icon(
                      icon: const Icon(Icons.celebration_outlined, size: 16),
                      onPressed: () async {
                        await ref.read(groupsProvider.notifier).add(
                          group.id,
                          SharedKind.cheer,
                          {'to': a.userId, 'text': 'كفو', 'title': ch.title},
                        );
                        if (context.mounted) {
                          toast(
                            context,
                            'وصل «كفو» لـ${group.nameOf(a.userId)} 👏',
                          );
                        }
                      },
                      label: const Text('كفو'),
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
          if (local != null) ...[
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
