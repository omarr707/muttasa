import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/fx.dart';
import '../../state/providers.dart';
import 'reorder_sheet.dart' show showReorderSheet;

// ---------------------------------------------------------------------------
// «صار شي»: شي ما كان في جدولك ويبدأ الحين (ضيوف، مشوار مستعجل، طارئ…).
// ينحفظ حدثًا لمرة وحدة بأيقونة «bolt»، ويطلع ببطاقة مرجانية «مستمر» مع
// «خلص». البنود اللي تأثرت تطلع تحته مع «أعد ترتيب يومي» و«أجّلها» و«خلّها»،
// واللي فات بسببه ما ينحسب ضدك.
// ---------------------------------------------------------------------------

const suddenIcon = 'bolt';

bool isSudden(PlanItem i) => i.icon == suddenIcon && i.oneOffId != null;

const _types = [
  ('guests', 'ضيوف', Icons.groups_outlined),
  ('errand', 'مشوار مستعجل', Icons.directions_car_outlined),
  ('emergency', 'طارئ', Icons.emergency_outlined),
  ('call', 'اتصال مهم', Icons.call_outlined),
  ('tired', 'تعبان', Icons.bedtime_outlined),
  ('other', 'غيره', Icons.more_horiz),
];

/// null = «ما أدري»: نحجز ساعة، وتنتهي لما تضغط «خلص».
const _durations = [15, 30, 60, null];

String _endKey(String id) => 'sudden.end.$id';
String _keepKey(String id) => 'sudden.keep.$id';

/// نوع المفاجئ من ملاحظته.
(String, String, IconData) suddenTypeOf(PlanItem i) {
  final t = (i.subtitle ?? '').replaceFirst('sudden:', '');
  return _types.firstWhere((x) => x.$1 == t, orElse: () => _types.last);
}

/// الورقة السريعة: وش صار؟ وكم تتوقع ياخذ؟
Future<void> showSuddenSheet(BuildContext context, WidgetRef ref) async {
  var type = _types.first;
  int? dur = 60;
  final title = TextEditingController();
  final ok = await showModalBottomSheet<bool>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final c = ctx.c;
        final now = ref.read(nowMinuteProvider);
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SheetHeader(
                    'وش صار؟',
                    subtitle: 'يبدأ الحين ${fmtTime(now)}',
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final t in _types)
                        ChoiceChip(
                          avatar: Icon(t.$3, size: 16),
                          label: Text(t.$2),
                          selected: type == t,
                          onSelected: (_) => set(() => type = t),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'كم تتوقع ياخذ؟',
                    style: T.label.copyWith(color: c.ink2),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final d in _durations)
                        ChoiceChip(
                          label: Text(d == null ? 'ما أدري' : fmtDuration(d)),
                          selected: dur == d,
                          onSelected: (_) => set(() => dur = d),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: title,
                    decoration: const InputDecoration(
                      hintText: 'عنوان (اختياري): زيارة أبو خالد',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 14),
                  PrimaryButton(
                    label: 'سجّل',
                    onPressed: () => Navigator.pop(ctx, true),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
  final extra = title.text.trim();
  title.dispose();
  if (ok != true || !context.mounted) return;

  final today = ref.read(todayProvider);
  final now = ref.read(nowMinuteProvider);
  final o = OneOff(
    id: newId(),
    kind: OneOffKind.event,
    title: extra.isEmpty ? type.$2 : '${type.$2} · $extra',
    date: today,
    start: now,
    duration: (dur ?? 60).clamp(5, minutesPerDay - now),
    icon: suddenIcon,
    note: 'sudden:${type.$1}',
  );
  Fx.tap();
  await ref.read(appDataProvider.notifier).addOneOff(o);
  if (context.mounted) toast(context, 'انسجّل «${o.title}» من ${fmtTime(now)}');
}

/// البطاقة المرجانية في «يومي».
class SuddenCard extends ConsumerWidget {
  const SuddenCard({super.key, required this.item, required this.date});
  final PlanItem item;
  final Day date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final i = item;
    final id = i.oneOffId!;
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final today = ref.watch(todayProvider);
    final now = ref.watch(nowMinuteProvider);
    final plan = ref.watch(dayPlanProvider(date));
    final ended = meta[_endKey(id)] != null || date != today || now >= i.end;
    final type = suddenTypeOf(i);

    // البنود اللي تأثرت: تتداخل مع وقته وللحين ما ردّيت عليها.
    final affected = ended || meta[_keepKey(id)] != null
        ? const <PlanItem>[]
        : reflowAfter(plan, i, i.start).overlapped;

    final ctrl = ref.read(appDataProvider.notifier);
    Future<void> finish() async {
      Fx.success();
      final o = ref
          .read(appDataProvider)
          .oneOffs
          .where((x) => x.id == id)
          .firstOrNull;
      final realEnd = now.clamp(i.start + 5, minutesPerDay);
      // اللي فات بسببه: ما ينحسب ضدك.
      for (final x in plan.items) {
        if (x.key == i.key || !x.counted) continue;
        if (x.status != ItemStatus.pending) continue;
        if (x.start >= i.start && x.end <= realEnd) {
          await ctrl.setStatus(date, x, ItemStatus.skipped);
        }
      }
      if (o != null) {
        await ctrl.updateOneOff(
          OneOff(
            id: o.id,
            kind: o.kind,
            title: o.title,
            date: o.date,
            start: o.start,
            duration: realEnd - i.start,
            icon: o.icon,
            note: o.note,
          ),
        );
      }
      await ctrl.setMeta(_endKey(id), '$realEnd');
    }

    return Material(
      color: ended ? c.card : c.nowSoft,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(R.md),
        side: BorderSide(color: ended ? c.line : c.now, width: ended ? 1 : 2),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconSquare(
                  type.$3,
                  bg: ended ? c.sunk : c.now,
                  fg: ended ? c.muted : Colors.white,
                  size: 34,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        i.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: T.cardTitle.copyWith(
                          color: ended ? c.muted : c.ink,
                        ),
                      ),
                      Text(
                        ended
                            ? '${fmtRange(i.start, i.end)} · صار فجأة'
                            : 'من ${fmtTime(i.start)} · مستمر · متوقع ${fmtDurShort(i.duration)}',
                        maxLines: 2,
                        style: T.meta.copyWith(color: c.muted),
                      ),
                    ],
                  ),
                ),
                if (!ended) ...[
                  const SizedBox(width: 6),
                  SmallButton(label: 'خلص', primary: true, onTap: finish),
                ],
              ],
            ),
            if (affected.isNotEmpty) ...[
              const SizedBox(height: 8),
              Divider(height: 1, color: c.now.withValues(alpha: .35)),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.schedule, size: 15, color: c.amber),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'تأثرت: ${affected.take(3).map((x) => '${x.title} ${fmtTime(x.start)}').join(' · ')}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: T.micro.copyWith(
                        color: c.ink2,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  SmallButton(
                    label: 'أعد ترتيب يومي',
                    primary: true,
                    onTap: () =>
                        showReorderSheet(context, ref, date, around: i),
                  ),
                  SmallButton(
                    label: 'أجّلها',
                    onTap: () async {
                      final r = reflowAfter(plan, i, i.start);
                      if (r.moves.isEmpty) {
                        toast(context, 'ما فيه مكان قبل النوم، تبقى كما هي');
                        return;
                      }
                      await ctrl.applyRearrange(date, r.moves);
                      if (context.mounted) {
                        toast(context, 'تأجلت لأقرب وقت فاضي');
                      }
                    },
                  ),
                  SmallButton(
                    label: 'خلّها',
                    onTap: () => ctrl.setMeta(_keepKey(id), '1'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// زر «صار شي» تحت على اليمين (و«+» على اليسار).
class SuddenFab extends StatelessWidget {
  const SuddenFab({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: 'صار شي الحين',
      excludeSemantics: true,
      child: Container(
        decoration: const BoxDecoration(
          borderRadius: BorderRadius.all(Radius.circular(16)),
          boxShadow: shadowFloat,
        ),
        child: Material(
          color: c.now,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.bolt, size: 20, color: Colors.white),
                  SizedBox(width: 4),
                  Text(
                    'صار شي',
                    style: TextStyle(
                      fontFamily: fontDisplay,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
