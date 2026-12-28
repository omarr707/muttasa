import 'dart:async';
import 'dart:convert';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import '../shop/shop_page.dart' show syncLowMedsToShop;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/pickers.dart';
import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../core/setting_row.dart';
import '../../services/notifications.dart';
import '../../state/providers.dart';
import '../../core/app_sheet.dart';

// ---------------------------------------------------------------------------
// «أدويتي»: تذكير وتسجيل فقط. ما نقترح جرعة ولا وقت، وإذا فات يُسجّل «فات».
// القاعدة وحدة بمفتاح 'meds' فيها كل الأدوية، وكل موعد سطر خفيف في يومك.
// ---------------------------------------------------------------------------

const medsRuleKey = 'meds';

/// لون الدواء: نيلي هادي، مختلف عن الماء والصلاة.
Color medColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFFA5A6F6)
    : const Color(0xFF5B5BD6);

Color medSoft(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFF23233F)
    : const Color(0xFFE9E9FB);

Rule? medsRuleOf(WidgetRef ref) {
  final today = ref.read(todayProvider);
  return ref
      .read(engineProvider)
      .rulesOn(today)
      .where((r) => r.key == medsRuleKey)
      .firstOrNull;
}

List<Med> medsOf(WidgetRef ref) =>
    (medsRuleOf(ref)?.config as MedsConfig?)?.meds ?? const [];

Future<void> saveMeds(WidgetRef ref, List<Med> meds) async {
  final old = medsRuleOf(ref);
  await ref
      .read(appDataProvider.notifier)
      .saveRule(
        old,
        MedsConfig(meds: meds),
        from: ref.read(todayProvider),
        key: medsRuleKey,
      );
  // قرب يخلص؟ ينضاف لقائمة الصيدلية.
  await syncLowMedsToShop(ref, meds);
}

Med? medById(WidgetRef ref, String id) =>
    medsOf(ref).where((m) => m.id == id).firstOrNull;

/// «أخذته»: يسجّل وينقّص المخزون إذا مسجّل.
Future<void> takeMed(WidgetRef ref, Day d, String key) async {
  final ctrl = ref.read(appDataProvider.notifier);
  final was = ref.read(appDataProvider).logs[recordKey(d, key)]?.status;
  await ctrl.setLineStatus(d, key, ItemStatus.done);
  if (was == ItemStatus.done) return;
  final id = medIdOf(key);
  final m = id == null ? null : medById(ref, id);
  if (m?.stock != null && m!.stock! > 0) {
    await saveMeds(ref, [
      for (final x in medsOf(ref))
        x.id == m.id ? x.copyWith(stock: m.stock! - 1) : x,
    ]);
  }
}

Future<void> skipMed(WidgetRef ref, Day d, String key) => ref
    .read(appDataProvider.notifier)
    .setLineStatus(d, key, ItemStatus.skipped);

Future<void> undoMed(WidgetRef ref, Day d, String key) async {
  final was = ref.read(appDataProvider).logs[recordKey(d, key)]?.status;
  await ref.read(appDataProvider.notifier).undo(d, key);
  final id = medIdOf(key);
  final m = id == null ? null : medById(ref, id);
  if (was == ItemStatus.done && m?.stock != null) {
    await saveMeds(ref, [
      for (final x in medsOf(ref))
        x.id == m!.id ? x.copyWith(stock: m.stock! + 1) : x,
    ]);
  }
}

/// «بعد 10 د»: تنبيه واحد بعد عشر دقايق.
Future<void> snoozeMed(WidgetRef ref, Day d, ReminderLine l) =>
    NotificationService.instance.snooze(
      date: d,
      itemKey: l.key,
      title: l.hideName ? 'وقت دوائك' : 'وقت ${l.title}',
      body: l.subtitle ?? 'سجّله بلمسة',
      sound: l.sound,
      minutes: 10,
    );

String _prnKey(String id) => 'med.prn.$id';

/// «عند الحاجة»: أوقات الأخذ المسجّلة.
List<DateTime> prnTakes(Map<String, String> meta, String id) {
  try {
    return [
      for (final s in jsonDecode(meta[_prnKey(id)] ?? '[]') as List)
        DateTime.parse(s as String),
    ];
  } catch (_) {
    return const [];
  }
}

Future<void> takePrn(WidgetRef ref, Med m) async {
  final meta = ref.read(appDataProvider).meta;
  final list = [
    ...prnTakes(meta, m.id),
    ref.read(clockProvider),
  ].map((e) => e.toIso8601String()).toList();
  final keep = list.length > 60 ? list.sublist(list.length - 60) : list;
  await ref
      .read(appDataProvider.notifier)
      .setMeta(_prnKey(m.id), jsonEncode(keep));
  if (m.stock != null && m.stock! > 0) {
    await saveMeds(ref, [
      for (final x in medsOf(ref))
        x.id == m.id ? x.copyWith(stock: m.stock! - 1) : x,
    ]);
  }
}

/// الالتزام آخر [days] يوم: (أخذته، المواعيد).
(int, int) medAdherence(WidgetRef ref, Med m, {int days = 21}) {
  final today = ref.read(todayProvider);
  final logs = ref.read(appDataProvider).logs;
  var due = 0, took = 0;
  for (var k = 0; k < days; k++) {
    final d = today.add(-k);
    if (!m.dueOn(d)) continue;
    for (var n = 1; n <= m.times.length; n++) {
      final st = logs[recordKey(d, medLineKey(m.id, n))]?.status;
      if (st == ItemStatus.skipped) continue;
      // اليوم: ما ينحسب إلا اللي سجّلته (الباقي لسّا وقته).
      if (k == 0 && st != ItemStatus.done) continue;
      due++;
      if (st == ItemStatus.done) took++;
    }
  }
  return (took, due);
}

// ---------------------------------------------------------------------------
// السطر في يومي.
// ---------------------------------------------------------------------------

class MedLineTile extends ConsumerWidget {
  const MedLineTile({
    super.key,
    required this.line,
    required this.date,
    this.showTime = true,
  });
  final ReminderLine line;
  final Day date;
  final bool showTime;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final mc = medColor(context);
    final today = ref.watch(todayProvider);
    final m = medById(ref, medIdOf(line.key) ?? '');
    final icon = iconFor(m?.form.icon ?? 'pill');
    final canAct = !date.isAfter(today);
    final faded = line.done || line.skipped;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Material(
        color: faded ? Colors.transparent : medSoft(context),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: canAct
              ? () => showMedSheet(context, ref, date, line.minute)
              : null,
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: faded ? c.line : mc.withValues(alpha: .35),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  line.done ? Icons.check_circle : icon,
                  size: 18,
                  color: line.done ? c.good : (line.skipped ? c.muted : mc),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        if (showTime)
                          TextSpan(text: '${fmtTime(line.minute)} · '),
                        TextSpan(
                          text: line.title,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        if (line.subtitle != null)
                          TextSpan(text: ' · ${line.subtitle}'),
                        if (line.skipped) const TextSpan(text: ' · تخطيته'),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.micro.copyWith(
                      color: faded ? c.muted : c.ink,
                      fontWeight: FontWeight.w400,
                      decoration: line.done ? TextDecoration.lineThrough : null,
                      decorationColor: c.muted,
                    ),
                  ),
                ),
                if (canAct && !faded)
                  SizedBox(
                    height: 30,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: mc,
                        foregroundColor: medSoft(context),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        textStyle: T.micro.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onPressed: () async {
                        await takeMed(ref, date, line.key);
                        if (context.mounted) {
                          toast(
                            context,
                            'أخذت ${line.hideName ? 'الجرعة' : line.title} ✓',
                            actionLabel: 'تراجع',
                            onAction: () => undoMed(ref, date, line.key),
                          );
                        }
                      },
                      child: const Text('أخذته'),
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

/// ورقة أدوية الوقت نفسه: تعلّم كل واحد، أو «أخذتها كلها»، أو «بعد 10 د».
Future<void> showMedSheet(
  BuildContext context,
  WidgetRef ref,
  Day date,
  int minute,
) => showAppSheet<void>(
  useRootNavigator: true,
  context: context,
  isScrollControlled: true,
  builder: (_) => _MedSheet(date: date, minute: minute),
);

class _MedSheet extends ConsumerWidget {
  const _MedSheet({required this.date, required this.minute});
  final Day date;
  final int minute;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final mc = medColor(context);
    final plan = ref.watch(dayPlanProvider(date));
    final lines = plan.lines
        .where((l) => l.kind == LineKind.med && l.minute == minute)
        .toList();
    final open = lines.where((l) => !l.done && !l.skipped).toList();
    final isToday = date == ref.watch(todayProvider);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconSquare(Icons.medication, bg: medSoft(context), fg: mc),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    lines.length > 1
                        ? 'أدوية ${fmtTime(minute)} · ${nums(lines.length)}'
                        : 'دواء ${fmtTime(minute)}',
                    style: T.cardTitle.copyWith(color: c.ink),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final l in lines)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: c.good,
                value: l.done,
                onChanged: (v) => v == true
                    ? takeMed(ref, date, l.key)
                    : undoMed(ref, date, l.key),
                title: Text(
                  l.title,
                  style: T.cardTitle.copyWith(
                    color: l.skipped ? c.muted : c.ink,
                    decoration: l.skipped ? TextDecoration.lineThrough : null,
                  ),
                ),
                subtitle: Text(
                  [
                    l.subtitle ?? '',
                    if (l.skipped) 'تخطيته',
                  ].where((e) => e.isNotEmpty).join(' · '),
                  style: T.meta.copyWith(color: c.muted),
                ),
                secondary: l.done || l.skipped
                    ? (l.skipped
                          ? TextButton(
                              onPressed: () => undoMed(ref, date, l.key),
                              child: const Text('رجّعه'),
                            )
                          : null)
                    : TextButton(
                        onPressed: () => skipMed(ref, date, l.key),
                        child: const Text('تخطيت'),
                      ),
              ),
            const SizedBox(height: 8),
            if (open.isNotEmpty)
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: mc),
                      onPressed: () async {
                        for (final l in open) {
                          await takeMed(ref, date, l.key);
                        }
                        if (context.mounted) Navigator.pop(context);
                      },
                      child: Text(open.length > 1 ? 'أخذتها كلها' : 'أخذته'),
                    ),
                  ),
                  if (isToday) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () async {
                          for (final l in open) {
                            await snoozeMed(ref, date, l);
                          }
                          if (!context.mounted) return;
                          Navigator.pop(context);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('نذكّرك بعد 10 د')),
                          );
                        },
                        child: const Text('بعد 10 د'),
                      ),
                    ),
                  ],
                ],
              )
            else
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('تمّ'),
              ),
            const SizedBox(height: 6),
            Text(
              'تذكير وتسجيل بس. الجرعة والوقت من طبيبك.',
              textAlign: TextAlign.center,
              style: T.micro.copyWith(color: c.muted),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// «أدويتي»: القائمة.
// ---------------------------------------------------------------------------

Future<void> openMeds(BuildContext context) => Navigator.of(
  context,
  rootNavigator: true,
).push(MaterialPageRoute<void>(builder: (_) => const MedsScreen()));

/// يفتح «دواء جديد» مباشرة (من +).
Future<void> addMedFlow(BuildContext context, WidgetRef ref) async {
  final m = await Navigator.of(context, rootNavigator: true).push<Med>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => MedEditor(today: ref.read(todayProvider)),
    ),
  );
  if (m == null) return;
  await saveMeds(ref, [...medsOf(ref), m]);
  if (context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('انضاف «${m.name}» لجدولك')));
  }
}

class MedsScreen extends ConsumerWidget {
  const MedsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final mc = medColor(context);
    ref.watch(engineProvider);
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final today = ref.watch(todayProvider);
    final meds = medsOf(ref);
    final active = meds
        .where((m) => !m.paused && (m.end == null || !m.end!.isBefore(today)))
        .toList();
    final ended = meds.where((m) => !active.contains(m)).toList();

    Future<void> edit(Med m) async {
      final r = await Navigator.of(context).push<Object>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => MedEditor(today: today, initial: m),
        ),
      );
      if (r is Med) {
        await saveMeds(ref, [
          for (final x in medsOf(ref)) x.id == m.id ? r : x,
        ]);
      } else if (r == 'delete') {
        await saveMeds(ref, [
          for (final x in medsOf(ref))
            if (x.id != m.id) x,
        ]);
      }
    }

    Widget row(Med m) {
      final (took, due) = medAdherence(ref, m);
      final low = m.stock != null && m.stock! <= 5;
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: c.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(R.md),
            side: BorderSide(color: c.line),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(R.md),
            onTap: () => edit(m),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  IconSquare(
                    iconFor(m.form.icon),
                    bg: medSoft(context),
                    fg: mc,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(m.name, style: T.cardTitle),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: nums(
                                  [
                                    if (m.dose.isNotEmpty) m.dose,
                                    m.summary,
                                    if (m.end != null && m.end!.isBefore(today))
                                      'خلص ${m.end!.day}/${m.end!.month}',
                                  ].join(' · '),
                                ),
                              ),
                              if (m.stock != null)
                                TextSpan(
                                  text: ' · باقي ${nums(m.stock!)}',
                                  style: TextStyle(
                                    color: low ? c.amber : null,
                                    fontWeight: low ? FontWeight.w600 : null,
                                  ),
                                ),
                            ],
                          ),
                          style: T.meta.copyWith(color: c.muted),
                        ),
                      ],
                    ),
                  ),
                  if (!m.scheduled)
                    OutlinedButton(
                      onPressed: () async {
                        await takePrn(ref, m);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('سجّلنا «${m.name}»')),
                          );
                        }
                      },
                      child: Text(
                        prnTakes(meta, m.id).where((t) {
                              final d = Day.fromDateTime(t);
                              return d == today;
                            }).isEmpty
                            ? 'أخذته'
                            : 'أخذته مرة ثانية',
                      ),
                    )
                  else if (due > 0)
                    Text(
                      nums('$took/$due'),
                      style: T.label.copyWith(
                        color: took >= due * .8 ? c.good : c.amber,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('أدويتي'),
        actions: [
          TextButton.icon(
            onPressed: () => addMedFlow(context, ref),
            icon: const Icon(Icons.add),
            label: const Text('دواء'),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            if (meds.isEmpty) ...[
              const SizedBox(height: 40),
              Icon(Icons.medication_outlined, size: 56, color: mc),
              const SizedBox(height: 12),
              const Text(
                'أضف دواءك أو مكمّلك',
                textAlign: TextAlign.center,
                style: T.section,
              ),
              const SizedBox(height: 6),
              Text(
                'يطلع في يومك في وقته، مع وجبتك أو بساعة ثابتة، وبصوت خاص له. تسجّل «أخذته» بلمسة.',
                textAlign: TextAlign.center,
                style: T.meta.copyWith(color: c.muted),
              ),
              const SizedBox(height: 16),
              PillButton(
                label: '+ أضف دواء',
                expand: true,
                onPressed: () => addMedFlow(context, ref),
              ),
            ],
            for (final m in active) row(m),
            if (ended.isNotEmpty) ...[
              const SectionTitle('موقوفة أو خلصت'),
              for (final m in ended) Opacity(opacity: .6, child: row(m)),
            ],
            if (meds.any((m) => m.scheduled))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'الأرقام: كم مرة سجّلت «أخذته» آخر 3 أسابيع. تذكير وتسجيل بس، الجرعة والوقت من طبيبك.',
                  style: T.micro.copyWith(color: c.muted),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// إضافة أو تعديل دواء: شاشة وحدة.
// ---------------------------------------------------------------------------

class MedEditor extends StatefulWidget {
  const MedEditor({super.key, required this.today, this.initial});
  final Day today;
  final Med? initial;
  @override
  State<MedEditor> createState() => _MedEditorState();
}

enum _Dur { always, until, days }

class _MedEditorState extends State<MedEditor> {
  late Med m =
      widget.initial ??
      Med(id: newId().substring(0, 8), name: '', start: widget.today);
  late final _name = TextEditingController(text: m.name);
  late final _dose = TextEditingController(text: m.dose);
  late final _stock = TextEditingController(text: m.stock?.toString() ?? '');
  late _Dur _dur = m.end == null ? _Dur.always : _Dur.until;
  late int _courseDays = m.end == null ? 7 : m.end!.difference(m.start) + 1;
  final _nameKey = GlobalKey();
  final _nameFocus = FocusNode();
  AudioPlayer? _player;

  @override
  void dispose() {
    _name.dispose();
    _nameFocus.dispose();
    _dose.dispose();
    _stock.dispose();
    _player?.dispose();
    super.dispose();
  }

  void _set(Med n) => setState(() => m = n);

  String _freqLabel(Med m) => switch (m.freq) {
    MedFreq.days ||
    MedFreq.weekly => '${m.freq.label} · ${weekdaysLabel(m.days)}',
    MedFreq.monthly => nums('يوم ${m.monthDay} من كل شهر'),
    MedFreq.everyN => nums('كل ${m.everyN} أيام'),
    _ => m.freq.label,
  };

  Future<void> _preview(MedTone t) async {
    final f = t.file;
    if (f == null) return;
    try {
      final p = _player ??= AudioPlayer();
      await p.stop();
      await p.play(AssetSource('sounds/$f.wav'));
    } catch (_) {}
  }

  void _save() {
    final stock = int.tryParse(_stock.text.trim());
    var out = m.copyWith(
      name: _name.text.trim(),
      dose: _dose.text.trim(),
      stock: stock,
      clearStock: stock == null,
    );
    out = switch (_dur) {
      _Dur.always => out.copyWith(clearEnd: true),
      _Dur.days => out.copyWith(end: out.start.add(_courseDays - 1)),
      _Dur.until => out.copyWith(end: out.end ?? out.start.add(6)),
    };
    if (out.times.isEmpty && out.scheduled) {
      out = out.copyWith(times: const [MedTime(MedAnchor.breakfast)]);
    }
    Navigator.pop(context, out);
  }

  /// عدد المرات باليوم: يزيد أو ينقص أوقات الدواء.
  void _count(int n) {
    final t = [...m.times];
    const defaults = [
      MedAnchor.breakfast,
      MedAnchor.dinner,
      MedAnchor.lunch,
      MedAnchor.bed,
    ];
    while (t.length < n) {
      final next = defaults.firstWhere(
        (a) => !t.any((x) => x.anchor == a),
        orElse: () => MedAnchor.fixed,
      );
      t.add(MedTime(next, next == MedAnchor.fixed ? 12 * 60 : null));
    }
    while (t.length > n) {
      t.removeLast();
    }
    _set(m.copyWith(times: t));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final mc = medColor(context);
    final editing = widget.initial != null;
    Widget chip(String label, bool on, VoidCallback tap, {IconData? icon}) =>
        ChoiceChip(
          avatar: icon == null ? null : Icon(icon, size: 16, color: mc),
          showCheckmark: false,
          label: Text(label),
          selected: on,
          onSelected: (_) => tap(),
        );

    final needs = <Need>[
      if (_name.text.trim().isEmpty)
        Need(_nameKey, 'اسم الدواء', focus: _nameFocus),
    ];
    final moreSummary = [
      m.form.label,
      if (m.scheduled)
        switch (_dur) {
          _Dur.always => 'مستمر',
          _Dur.until => 'لين تاريخ',
          _Dur.days => '${nums(_courseDays)} أيام',
        },
      m.tone.label,
    ].join(' · ');

    return FormPage(
      title: editing ? m.name : 'دواء جديد',
      saveLabel: editing ? 'احفظ' : 'أضف لجدولي',
      onSave: _save,
      needs: needs,
      actions: [
        if (editing)
          IconButton(
            tooltip: 'احذف',
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: Text('نحذف «${m.name}»؟'),
                  content: const Text(
                    'يختفي من الأيام الجاية. اللي سجّلته قبل يبقى.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('لا'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('احذف'),
                    ),
                  ],
                ),
              );
              if (ok == true && context.mounted) {
                Navigator.pop(context, 'delete');
              }
            },
            icon: const Icon(Icons.delete_outline),
          ),
      ],
      children: [
        const SizedBox(height: 4),
        TextField(
          key: _nameKey,
          focusNode: _nameFocus,
          controller: _name,
          autofocus: !editing,
          textInputAction: TextInputAction.next,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'اسم الدواء',
            hintText: 'مثل: دواء الضغط، فيتامين د',
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _dose,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: 'الجرعة (اختياري)',
            hintText: m.form == MedForm.injection
                ? 'مثل: 10 وحدات'
                : 'مثل: حبة وحدة',
          ),
        ),
        // «كم مرة؟» صف يعرض القيمة، واللمسة تفتح الاختيار (umar 2026-12-28).
        SettingGroup(
          children: [
            SettingRow(
              label: 'كم مرة؟',
              value: _freqLabel(m),
              onTap: () async {
                final r = await editInSheet<Med>(
                  context,
                  title: 'كم مرة؟',
                  initial: m,
                  builder: (ctx, v, set) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      OptionGrid(
                        columns: 3,
                        children: [
                          for (final f in MedFreq.values)
                            OptionTile(
                              label: f.label,
                              selected: v.freq == f,
                              onTap: () {
                                var n = v.copyWith(freq: f);
                                if (f == MedFreq.weekly && v.days.length != 1) {
                                  n = n.copyWith(days: {widget.today.weekday});
                                }
                                if (f == MedFreq.monthly) {
                                  n = n.copyWith(monthDay: widget.today.day);
                                }
                                set(n);
                              },
                            ),
                        ],
                      ),
                      if (v.freq == MedFreq.days ||
                          v.freq == MedFreq.weekly) ...[
                        const SizedBox(height: 10),
                        WeekdayPicker(
                          selected: v.days,
                          onChanged: (d) {
                            if (d.isEmpty) return;
                            set(
                              v.copyWith(
                                days: v.freq == MedFreq.weekly && d.length > 1
                                    ? (d.difference(v.days))
                                    : d,
                              ),
                            );
                          },
                        ),
                      ],
                      if (v.freq == MedFreq.monthly)
                        _Stepper(
                          label: 'يوم ${nums(v.monthDay)} من كل شهر',
                          value: v.monthDay,
                          min: 1,
                          max: 31,
                          onChanged: (x) => set(v.copyWith(monthDay: x)),
                        ),
                      if (v.freq == MedFreq.everyN)
                        _Stepper(
                          label: 'كل ${nums(v.everyN)} أيام',
                          value: v.everyN,
                          min: 2,
                          max: 60,
                          onChanged: (x) => set(v.copyWith(everyN: x)),
                        ),
                    ],
                  ),
                );
                if (r != null) _set(r);
              },
            ),
          ],
        ),
        if (m.scheduled) ...[
          const FieldLabel('متى؟'),
          for (var k = 0; k < m.times.length; k++)
            _TimeRow(
              label: m.times.length > 1 ? 'المرة ${nums(k + 1)}' : null,
              value: m.times[k].anchor == MedAnchor.fixed
                  ? fmtTime(m.times[k].minute ?? 9 * 60)
                  : m.times[k].anchor.label,
              color: mc,
              onTap: () => _pickTime(k),
              onRemove: m.times.length > 1
                  ? () => _set(m.copyWith(times: [...m.times]..removeAt(k)))
                  : null,
            ),
          if (m.times.length < 6)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => _count(m.times.length + 1),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('مرة ثانية باليوم'),
              ),
            ),
        ],
        MoreOptions(
          summary: moreSummary,
          children: [
            const FieldLabel('النوع'),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final f in MedForm.values)
                  chip(
                    f.label,
                    m.form == f,
                    () => _set(m.copyWith(form: f)),
                    icon: iconFor(f.icon),
                  ),
              ],
            ),
            if (m.scheduled) ...[
              const FieldLabel('المدة'),
              Segmented<_Dur>(
                values: _Dur.values,
                labels: const ['مستمر', 'لين تاريخ', 'عدد أيام'],
                selected: _dur,
                small: true,
                onChanged: (v) async {
                  if (v == _Dur.until) {
                    final d = await pickDay(
                      context,
                      from: m.start,
                      last: m.start.add(730),
                      initial: m.end ?? m.start.add(6),
                      title: 'لين متى؟',
                    );
                    if (d == null) return;
                    _set(m.copyWith(end: d));
                  }
                  setState(() => _dur = v);
                },
              ),
              if (_dur == _Dur.days)
                _Stepper(
                  label: '${nums(_courseDays)} أيام',
                  value: _courseDays,
                  min: 1,
                  max: 120,
                  onChanged: (v) => setState(() => _courseDays = v),
                ),
              if (_dur == _Dur.until && m.end != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    nums(
                      'آخر يوم: ${m.end!.day}/${m.end!.month}/${m.end!.year}',
                    ),
                    style: T.meta.copyWith(color: c.muted),
                  ),
                ),
            ],
            const FieldLabel('صوت التنبيه'),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in MedTone.values)
                  chip(t.label, m.tone == t, () {
                    _set(m.copyWith(tone: t));
                    _preview(t);
                  }, icon: t.file == null ? Icons.vibration : Icons.play_arrow),
              ],
            ),
            const SizedBox(height: 8),
            SettingsGroup(
              children: [
                SettingsRow(
                  icon: Icons.replay,
                  title: 'عاود ذكّرني بعد 10 د',
                  toggle: m.renag,
                  onToggle: (v) => _set(m.copyWith(renag: v)),
                ),
                SettingsRow(
                  icon: Icons.priority_high,
                  title: 'مهم: ما يسكت وأنا نايم',
                  toggle: m.important,
                  onToggle: (v) => _set(m.copyWith(important: v)),
                ),
                SettingsRow(
                  icon: Icons.lock_outline,
                  title: 'أخفِ الاسم في شاشة القفل',
                  toggle: m.hideName,
                  onToggle: (v) => _set(m.copyWith(hideName: v)),
                ),
                if (editing)
                  SettingsRow(
                    icon: Icons.pause_circle_outline,
                    title: 'إيقاف مؤقت',
                    toggle: m.paused,
                    onToggle: (v) => _set(m.copyWith(paused: v)),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _stock,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'كم باقي عندك؟ (اختياري)',
                hintText: 'ينقص مع كل «أخذته»',
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          'تذكير وتسجيل بس. الجرعة والوقت من طبيبك.',
          style: T.micro.copyWith(color: c.muted, fontWeight: FontWeight.w400),
        ),
      ],
    );
  }

  Future<void> _pickTime(int k) async {
    final cur = m.times[k];
    final picked = await showAppSheet<MedTime>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 4),
            for (final a in MedAnchor.values)
              ListTile(
                leading: Icon(
                  a == MedAnchor.fixed ? Icons.schedule : Icons.restaurant,
                  color: a == cur.anchor ? ctx.c.accent : ctx.c.muted,
                ),
                title: Text(a == MedAnchor.fixed ? 'ساعة محددة…' : a.label),
                trailing: a == cur.anchor
                    ? Icon(Icons.check, color: ctx.c.accent)
                    : null,
                onTap: () async {
                  if (a != MedAnchor.fixed) {
                    Navigator.pop(ctx, MedTime(a));
                    return;
                  }
                  final v = await pickTime(
                    ctx,
                    initial: cur.minute ?? 9 * 60,
                    title: 'وقت الدواء',
                  );
                  if (v != null && ctx.mounted) {
                    Navigator.pop(ctx, MedTime(a, v));
                  }
                },
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Text(
                'المربوط بوجبة يمشي معها لو تغيّر وقتها.',
                style: T.micro.copyWith(color: ctx.c.muted),
              ),
            ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    _set(m.copyWith(times: [...m.times]..[k] = picked));
  }
}

/// سطر وقت الدواء: يفتح الاختيار بلمسة.
class _TimeRow extends StatelessWidget {
  const _TimeRow({
    required this.value,
    required this.color,
    required this.onTap,
    this.label,
    this.onRemove,
  });
  final String? label;
  final String value;
  final Color color;
  final VoidCallback onTap;
  final VoidCallback? onRemove;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: c.sunk,
        borderRadius: BorderRadius.circular(R.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(R.md),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 4, 4),
            child: Row(
              children: [
                Icon(Icons.schedule, size: 18, color: color),
                const SizedBox(width: 8),
                if (label != null) ...[
                  Text(label!, style: T.micro.copyWith(color: c.muted)),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(value, style: T.label.copyWith(color: c.ink)),
                ),
                if (onRemove != null)
                  IconButton(
                    tooltip: 'شيل',
                    onPressed: onRemove,
                    icon: Icon(Icons.close, size: 18, color: c.muted),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: EnterChevron(size: 18, color: c.muted),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });
  final String label;
  final int value, min, max;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(
        color: c.sunk,
        borderRadius: BorderRadius.circular(R.md),
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: value < max ? () => onChanged(value + 1) : null,
            icon: const Icon(Icons.add),
          ),
          Expanded(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: T.cardTitle.copyWith(color: c.ink),
            ),
          ),
          IconButton(
            onPressed: value > min ? () => onChanged(value - 1) : null,
            icon: const Icon(Icons.remove),
          ),
        ],
      ),
    );
  }
}
