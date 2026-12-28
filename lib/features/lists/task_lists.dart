import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/pickers.dart';
import '../../core/icons.dart';
import '../../core/line_art.dart';
import '../../core/setting_row.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../../core/app_sheet.dart';

// ---------------------------------------------------------------------------
// النموذج: القوائم تعيش في meta['lists'] كـ JSON.
// ---------------------------------------------------------------------------

enum ListRepeat {
  none('بدون تكرار'),
  monthly('كل شهر'),
  payday('يوم الراتب'),
  work('كل يوم دوام'),
  day('ليوم معيّن');

  /// مربوطة بيوم دوام أو يوم معيّن: الباقي ينتقل لليوم الجاي.
  bool get linked => this == work || this == day;

  const ListRepeat(this.label);
  final String label;
}

class ListEntry {
  const ListEntry({
    required this.id,
    this.title = '',
    this.cost,
    this.done = false,
    this.date,
    this.start,
    this.from,
    this.carries = 0,
    this.doneOn,
    this.until,
  });
  final String id;
  final String title;
  final int? cost;
  final bool done;

  /// أول يوم طلعت فيه (للوسم «من الأحد»)، وكم مرة انتقلت.
  final Day? from;
  final int carries;

  /// يوم التنفيذ (للمنفّذ والتقرير).
  final Day? doneOn;

  /// مؤجلة لين هالتاريخ.
  final Day? until;

  /// لها وقت = تدخل الجدول (مهمة لمرة وحدة بمفتاح [oneOffId]).
  final Day? date;
  final int? start;

  String get oneOffId => 'list-$id';
  bool get timed => date != null && start != null;

  ListEntry copyWith({
    String? title,
    int? cost,
    bool clearCost = false,
    bool? done,
    Day? date,
    int? start,
    bool clearTime = false,
    Day? from,
    int? carries,
    Day? until,
    bool clearUntil = false,
  }) {
    final d = done ?? this.done;
    return ListEntry(
      id: id,
      title: title ?? this.title,
      cost: clearCost ? null : (cost ?? this.cost),
      done: d,
      date: clearTime ? null : (date ?? this.date),
      start: clearTime ? null : (start ?? this.start),
      from: from ?? this.from,
      carries: carries ?? this.carries,
      doneOn: !d
          ? null
          : (this.done ? doneOn : Day.fromDateTime(DateTime.now())),
      until: clearUntil ? null : (until ?? this.until),
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    't': title,
    if (cost != null) 'c': cost,
    if (done) 'd': true,
    if (date != null) 'day': date!.key,
    if (start != null) 's': start,
    if (from != null) 'f': from!.key,
    if (carries > 0) 'n': carries,
    if (doneOn != null) 'on': doneOn!.key,
    if (until != null) 'u': until!.key,
  };
  factory ListEntry.fromJson(Map<String, Object?> j) => ListEntry(
    id: j['id']! as String,
    title: (j['t'] as String?) ?? '',
    cost: j['c'] as int?,
    done: (j['d'] as bool?) ?? false,
    date: j['day'] == null ? null : Day.parse(j['day']! as String),
    start: j['s'] as int?,
    from: j['f'] == null ? null : Day.parse(j['f']! as String),
    carries: (j['n'] as int?) ?? 0,
    doneOn: j['on'] == null ? null : Day.parse(j['on']! as String),
    until: j['u'] == null ? null : Day.parse(j['u']! as String),
  );
}

class TaskList {
  const TaskList({
    required this.id,
    required this.title,
    this.icon = 'list',
    this.repeat = ListRepeat.none,
    this.monthDay = 1,
    this.entries = const [],
    this.period,
    this.on,
    this.lastDay,
  });
  final String id;
  final String title;
  final String icon;
  final ListRepeat repeat;

  /// «ليوم معيّن»: اليوم.
  final Day? on;

  /// آخر يوم انتقلت فيه المهام الباقية.
  final Day? lastDay;

  /// للتكرار الشهري: يوم الشهر.
  final int monthDay;
  final List<ListEntry> entries;

  /// آخر فترة انمسحت فيها العلامات (YYYY-MM).
  final String? period;

  static const miscId = 'misc';
  bool get isMisc => id == miscId;

  List<ListEntry> get real =>
      entries.where((e) => e.title.trim().isNotEmpty).toList();
  int get total => real.fold(0, (a, e) => a + (e.cost ?? 0));
  int get paid =>
      real.where((e) => e.done).fold(0, (a, e) => a + (e.cost ?? 0));
  bool get hasCost => real.any((e) => e.cost != null);

  TaskList copyWith({
    String? title,
    String? icon,
    ListRepeat? repeat,
    int? monthDay,
    List<ListEntry>? entries,
    String? period,
    Day? on,
    Day? lastDay,
  }) => TaskList(
    id: id,
    title: title ?? this.title,
    icon: icon ?? this.icon,
    repeat: repeat ?? this.repeat,
    monthDay: monthDay ?? this.monthDay,
    entries: entries ?? this.entries,
    period: period ?? this.period,
    on: on ?? this.on,
    lastDay: lastDay ?? this.lastDay,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'icon': icon,
    'repeat': repeat.name,
    'monthDay': monthDay,
    'entries': [for (final e in entries) e.toJson()],
    if (period != null) 'period': period,
    if (on != null) 'on': on!.key,
    if (lastDay != null) 'last': lastDay!.key,
  };
  factory TaskList.fromJson(Map<String, Object?> j) => TaskList(
    id: j['id']! as String,
    title: j['title']! as String,
    icon: (j['icon'] as String?) ?? 'list',
    repeat: ListRepeat.values.asNameMap()[j['repeat']] ?? ListRepeat.none,
    monthDay: (j['monthDay'] as int?) ?? 1,
    entries: [
      for (final x in (j['entries'] as List?) ?? const [])
        ListEntry.fromJson((x as Map).cast<String, Object?>()),
    ],
    period: j['period'] as String?,
    on: j['on'] == null ? null : Day.parse(j['on']! as String),
    lastDay: j['last'] == null ? null : Day.parse(j['last']! as String),
  );

  /// نص للمشاركة.
  String shareText(String currency) {
    final b = StringBuffer(title)..writeln();
    for (final e in real) {
      b.write(e.done ? '✓ ' : '□ ');
      b.write(e.title.trim());
      if (e.cost != null) b.write(' · ${fmtThousands(e.cost!)} $currency');
      b.writeln();
    }
    if (hasCost) {
      b.writeln('المجموع ${fmtThousands(total)} $currency');
    }
    return b.toString().trim();
  }
}

const _metaKey = 'lists';

/// القوائم المحفوظة (ومعها «مهام متفرقة» دائمًا).
final taskListsProvider = Provider<List<TaskList>>((ref) {
  final raw = ref.watch(appDataProvider.select((d) => d.meta[_metaKey]));
  final out = <TaskList>[];
  if (raw != null && raw.isNotEmpty) {
    try {
      for (final x in jsonDecode(raw) as List) {
        out.add(TaskList.fromJson((x as Map).cast<String, Object?>()));
      }
    } catch (_) {}
  }
  if (!out.any((l) => l.isMisc)) {
    out.add(const TaskList(id: TaskList.miscId, title: 'مهام متفرقة'));
  }
  return out;
});

int _payDay(WidgetRef ref) {
  final d = ref.read(appDataProvider);
  for (final r in d.rules) {
    final c = r.config;
    if (c is SavingsConfig && r.validTo == null) return c.payDay;
  }
  return 27;
}

/// يوم استحقاق القائمة في شهر [d] (الشهر الأقصر يأخذ آخر يوم).
Day? dueDayOf(TaskList l, Day d, int payDay) {
  if (l.repeat == ListRepeat.none || l.repeat.linked) return null;
  final want = l.repeat == ListRepeat.payday ? payDay : l.monthDay;
  final last = DateTime.utc(d.year, d.month + 1, 0).day;
  return Day(d.year, d.month, want.clamp(1, last));
}

String _periodOf(Day d) => '${d.year}-${d.month}';

Future<void> saveLists(WidgetRef ref, List<TaskList> lists) =>
    _saveAll(ProviderScope.containerOf(ref.context, listen: false), lists);

Future<void> _saveAll(ProviderContainer c, List<TaskList> lists) => c
    .read(appDataProvider.notifier)
    .setMeta(_metaKey, jsonEncode([for (final l in lists) l.toJson()]));

Future<void> saveList(WidgetRef ref, TaskList l) =>
    _saveOne(ProviderScope.containerOf(ref.context, listen: false), l);

Future<void> _saveOne(ProviderContainer c, TaskList l) {
  final all = [...c.read(taskListsProvider)];
  final i = all.indexWhere((x) => x.id == l.id);
  if (i >= 0) {
    all[i] = l;
  } else {
    all.insert(all.length - 1 < 0 ? 0 : all.length - 1, l);
  }
  return _saveAll(c, all);
}

/// المتكررة: لما يجي يوم استحقاقها في شهر جديد تنمسح العلامات.
Future<void> resetDueLists(WidgetRef ref, Day today) async {
  final lists = ref.read(taskListsProvider);
  final pay = _payDay(ref);
  var changed = false;
  final out = [
    for (final l in lists)
      () {
        final due = dueDayOf(l, today, pay);
        if (due == null || today.isBefore(due)) return l;
        final p = _periodOf(today);
        if (l.period == p) return l;
        changed = true;
        return l.copyWith(
          period: p,
          entries: [for (final e in l.entries) e.copyWith(done: false)],
        );
      }(),
  ];
  if (changed) await saveLists(ref, out);
}

String _newId() => DateTime.now().microsecondsSinceEpoch.toRadixString(36);

// ---------------------------------------------------------------------------
// تبويب «مهامي»
// ---------------------------------------------------------------------------

class MyListsScreen extends ConsumerStatefulWidget {
  const MyListsScreen({super.key});
  @override
  ConsumerState<MyListsScreen> createState() => _MyListsScreenState();
}

class _MyListsScreenState extends ConsumerState<MyListsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => resetDueLists(ref, ref.read(todayProvider)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final lists = ref.watch(taskListsProvider);
    final currency = ref.watch(
      appDataProvider.select((d) => d.profile?.currency ?? 'ريال'),
    );
    final ordered = [
      ...lists.where((l) => !l.isMisc),
      ...lists.where((l) => l.isMisc),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('قوائمي')),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
          children: [
            Text(
              'قوائم بعلامة صح وتكلفة. المهمة بدون وقت تبقى هنا، واللي لها وقت تدخل يومك.',
              style: TextStyle(color: c.ink2),
            ),
            const SizedBox(height: 12),
            if (ordered.every((l) => l.entries.isEmpty))
              EmptyArt(
                kind: EmptyArtKind.lists,
                title: 'قوائمك فاضية',
                body: 'ابدأ بوحدة جاهزة بضغطة، وعدّلها على كيفك:',
                action: OptionGrid(
                  columns: 2,
                  children: [
                    for (final (t, icon, items) in listStarters)
                      OptionTile(
                        label: t,
                        selected: false,
                        onTap: () => _startList(context, ref, t, icon, items),
                      ),
                  ],
                ),
              ),
            for (final l in ordered)
              _ListTile(
                list: l,
                currency: currency,
                onTap: () => openTaskList(context, l.id),
              ),
            const SizedBox(height: 4),
            PillButton(
              label: '+ قائمة جديدة',
              expand: true,
              onPressed: () => createTaskList(context, ref),
            ),
          ],
        ),
      ),
    );
  }
}

class _ListTile extends StatelessWidget {
  const _ListTile({
    required this.list,
    required this.currency,
    required this.onTap,
  });
  final TaskList list;
  final String currency;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final real = list.real;
    final done = real.where((e) => e.done).length;
    final parts = <String>[
      if (list.isMisc)
        '${nums(real.where((e) => !e.timed && !e.done).length)} بدون وقت'
      else
        fmtCount(done, real.length),
      if (list.hasCost)
        'باقي ${fmtThousands(list.total - list.paid)} $currency',
      if (list.repeat != ListRepeat.none) list.repeat.label,
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: MCard(
        onTap: onTap,
        child: Row(
          children: [
            IconSquare(iconFor(list.icon)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(list.title, style: T.cardTitle),
                  Text(
                    nums(parts.join(' · ')),
                    style: T.meta.copyWith(color: c.muted),
                  ),
                ],
              ),
            ),
            EnterChevron(color: c.muted),
          ],
        ),
      ),
    );
  }
}

/// قوائم جاهزة لما تكون قوائمك فاضية.
const listStarters = <(String, String, List<String>)>[
  ('مشاوير', 'check', ['البنك', 'البريد', 'المغسلة']),
  ('قبل السفر', 'check', ['الجواز', 'الشاحن', 'حجز الفندق', 'الأدوية']),
  ('يوم الراتب', 'bills', ['الإيجار', 'الكهرباء', 'الجوال', 'الادخار']),
  ('مشروع البيت', 'list', ['قياسات', 'أسعار', 'موعد الفني']),
];

Future<void> _startList(
  BuildContext context,
  WidgetRef ref,
  String title,
  String icon,
  List<String> items,
) async {
  final today = ref.read(todayProvider);
  final l = TaskList(
    id: _newId(),
    title: title,
    icon: icon,
    repeat: icon == 'bills' ? ListRepeat.payday : ListRepeat.none,
    monthDay: today.day,
    period: _periodOf(today),
    entries: [for (final t in items) ListEntry(id: _newId(), title: t)],
  );
  await saveList(ref, l);
  if (context.mounted) await openTaskList(context, l.id);
}

String _iconLabel(String i) => switch (i) {
  'bills' => 'فواتير',
  'cart' => 'مقاضي',
  'gift' => 'هدايا',
  'check' => 'مهام',
  _ => 'قائمة',
};

Future<void> createTaskList(BuildContext context, WidgetRef ref) async {
  final ctrl = TextEditingController();
  var icon = 'list';
  var repeat = ListRepeat.none;
  final ok = await showAppSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => FormSheet(
        title: 'قائمة جديدة',
        saveLabel: 'أنشئ القائمة',
        onSave: () => Navigator.pop(ctx, true),
        children: [
          TextField(
            controller: ctrl,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: 'مثلًا: يوم الراتب، مقاضي البيت',
            ),
          ),
          const SizedBox(height: 12),
          SettingGroup(
            children: [
              SettingRow(
                label: 'الرمز',
                value: _iconLabel(icon),
                onTap: () async {
                  final i = await pickOne<String>(
                    ctx,
                    title: 'الرمز',
                    values: const ['list', 'bills', 'cart', 'gift', 'check'],
                    label: _iconLabel,
                    selected: icon,
                  );
                  if (i != null) set(() => icon = i);
                },
              ),
              SettingRow(
                label: 'التكرار',
                value: repeat.label,
                onTap: () async {
                  final r = await pickOne<ListRepeat>(
                    ctx,
                    title: 'التكرار',
                    values: ListRepeat.values,
                    label: (r) => r.label,
                    selected: repeat,
                  );
                  if (r != null) set(() => repeat = r);
                },
              ),
            ],
          ),
        ],
      ),
    ),
  );
  final title = ctrl.text.trim();
  ctrl.dispose();
  if (ok != true || title.isEmpty) return;
  final l = TaskList(
    id: _newId(),
    title: title,
    icon: icon,
    repeat: repeat,
    monthDay: ref.read(todayProvider).day,
    period: _periodOf(ref.read(todayProvider)),
    on: repeat == ListRepeat.day ? ref.read(todayProvider) : null,
  );
  await saveList(ref, l);
  if (context.mounted) await openTaskList(context, l.id);
}

Future<void> openTaskList(BuildContext context, String id) => Navigator.of(
  context,
  rootNavigator: true,
).push(MaterialPageRoute<void>(builder: (_) => TaskListScreen(id: id)));

// ---------------------------------------------------------------------------
// القائمة نفسها: Enter يضيف سطر، المربع للعلامة، والتكلفة جنب كل مهمة.
// ---------------------------------------------------------------------------

class TaskListScreen extends ConsumerStatefulWidget {
  const TaskListScreen({super.key, required this.id});
  final String id;
  @override
  ConsumerState<TaskListScreen> createState() => _TaskListScreenState();
}

class _TaskListScreenState extends ConsumerState<TaskListScreen> {
  late TaskList _l;
  final _titles = <String, TextEditingController>{};
  final _costs = <String, TextEditingController>{};
  final _focus = <String, FocusNode>{};
  Timer? _save;
  bool _deleted = false;

  /// للمربوطة: الباقي / المنفّذ / التقرير.
  int _tab = 0;
  late final ProviderContainer _container = ProviderScope.containerOf(
    context,
    listen: false,
  );

  @override
  void initState() {
    super.initState();
    _container;
    _l = ref
        .read(taskListsProvider)
        .firstWhere(
          (l) => l.id == widget.id,
          orElse: () => TaskList(id: widget.id, title: 'قائمة'),
        );
    if (_l.entries.isEmpty || _l.entries.last.title.trim().isNotEmpty) {
      _l = _l.copyWith(
        entries: [
          ..._l.entries,
          ListEntry(id: _newId()),
        ],
      );
    }
  }

  @override
  void dispose() {
    _save?.cancel();
    _flush();
    for (final x in _titles.values) {
      x.dispose();
    }
    for (final x in _costs.values) {
      x.dispose();
    }
    for (final x in _focus.values) {
      x.dispose();
    }
    super.dispose();
  }

  void _flush() {
    if (_deleted) return;
    // سطر فاضي ما ينحفظ.
    final clean = _l.copyWith(
      entries: _l.entries.where((e) => e.title.trim().isNotEmpty).toList(),
    );
    _saveOne(_container, clean);
  }

  void _changed(TaskList l) {
    setState(() => _l = l);
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 500), _flush);
  }

  void _update(ListEntry e) => _changed(
    _l.copyWith(entries: [for (final x in _l.entries) x.id == e.id ? e : x]),
  );

  void _insertAfter(ListEntry e) {
    final n = ListEntry(id: _newId());
    final list = [..._l.entries];
    list.insert(list.indexWhere((x) => x.id == e.id) + 1, n);
    _changed(_l.copyWith(entries: list));
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _focus[n.id]?.requestFocus(),
    );
  }

  Future<void> _toggle(ListEntry e) async {
    final v = !e.done;
    _update(e.copyWith(done: v));
    if (e.timed) {
      final n = ref.read(appDataProvider.notifier);
      if (v) {
        final plan = ref.read(dayPlanProvider(e.date!));
        final i = plan.byKey('once:${e.oneOffId}');
        if (i != null) await n.markDone(e.date!, i);
      } else {
        await n.undo(e.date!, 'once:${e.oneOffId}');
      }
    }
  }

  Future<void> _schedule(ListEntry e) async {
    final n = ref.read(appDataProvider.notifier);
    if (e.timed) {
      final remove = await showAppSheet<bool>(
        context: context,
        useRootNavigator: true,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.event_busy_outlined),
                title: const Text('شيل الوقت'),
                subtitle: const Text('ترجع للقائمة بس، وتطلع من الجدول'),
                onTap: () => Navigator.pop(ctx, true),
              ),
              ListTile(
                leading: const Icon(Icons.schedule),
                title: const Text('غيّر الوقت'),
                onTap: () => Navigator.pop(ctx, false),
              ),
            ],
          ),
        ),
      );
      if (remove == null) return;
      await n.deleteOneOff(e.oneOffId);
      if (remove) {
        _update(e.copyWith(clearTime: true));
        return;
      }
    }
    if (!mounted) return;
    final today = ref.read(todayProvider);
    final d = await pickDay(
      context,
      from: today,
      days: 365,
      initial: e.date ?? today,
    );
    if (d == null || !mounted) return;
    final t = await pickTime(
      context,
      initial: e.start ?? 20 * 60,
      title: 'متى؟',
    );
    if (t == null) return;
    final day = d;
    await n.addOneOff(
      OneOff(
        id: e.oneOffId,
        kind: OneOffKind.task,
        title: e.title.trim().isEmpty ? 'مهمة' : e.title.trim(),
        date: day,
        start: t,
        duration: 15,
        icon: 'check',
        note: _l.title,
      ),
    );
    _update(e.copyWith(date: day, start: t));
  }

  Future<void> _settings() async {
    var repeat = _l.repeat;
    var title = _l.title;
    final ctrl = TextEditingController(text: title);
    final res = await showAppSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => FormSheet(
          title: 'القائمة',
          saveLabel: 'احفظ',
          onSave: () => Navigator.pop(ctx, 'save'),
          children: [
            if (!_l.isMisc)
              TextField(
                controller: ctrl,
                decoration: const InputDecoration(labelText: 'الاسم'),
              ),
            if (!_l.isMisc) ...[
              const SizedBox(height: 12),
              SettingGroup(
                children: [
                  SettingRow(
                    label: 'التكرار',
                    value: repeat.label,
                    onTap: () async {
                      final r = await pickOne<ListRepeat>(
                        ctx,
                        title: 'التكرار',
                        values: ListRepeat.values,
                        label: (r) => r.label,
                        selected: repeat,
                      );
                      if (r != null) set(() => repeat = r);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                repeat.linked
                    ? 'تطلع لك في ${repeat == ListRepeat.work ? 'إطار الدوام' : 'يومي'}، واللي ما خلص ينتقل لليوم الجاي.'
                    : 'المتكررة تنمسح علاماتها في يومها كل شهر، والمهام تبقى.',
                style: T.meta.copyWith(color: ctx.c.muted),
              ),
            ],
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.remove_done),
              title: const Text('امسح العلامات'),
              onTap: () => Navigator.pop(ctx, 'clear'),
            ),
            if (!_l.isMisc)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.delete_outline, color: ctx.c.amber),
                title: Text(
                  'احذف القائمة',
                  style: TextStyle(color: ctx.c.amber),
                ),
                onTap: () => Navigator.pop(ctx, 'delete'),
              ),
          ],
        ),
      ),
    );
    title = ctrl.text.trim();
    ctrl.dispose();
    if (!mounted || res == null) return;
    switch (res) {
      case 'clear':
        _changed(
          _l.copyWith(
            entries: [for (final e in _l.entries) e.copyWith(done: false)],
          ),
        );
      case 'delete':
        _save?.cancel();
        final n = ref.read(appDataProvider.notifier);
        for (final e in _l.entries.where((e) => e.timed)) {
          await n.deleteOneOff(e.oneOffId);
        }
        await saveLists(ref, [
          for (final l in ref.read(taskListsProvider))
            if (l.id != _l.id) l,
        ]);
        _deleted = true;
        if (mounted) Navigator.pop(context);
      case 'save':
        _changed(
          _l.copyWith(
            title: title.isEmpty ? _l.title : title,
            repeat: repeat,
            monthDay: _l.repeat == repeat ? null : ref.read(todayProvider).day,
            on: repeat == ListRepeat.day && _l.repeat != repeat
                ? ref.read(todayProvider)
                : null,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final currency = ref.watch(
      appDataProvider.select((d) => d.profile?.currency ?? 'ريال'),
    );
    final logs = ref.watch(appDataProvider.select((d) => d.logs));
    final pay = _payDay(ref);
    final due = dueDayOf(_l, ref.watch(todayProvider), pay);
    return Scaffold(
      appBar: AppBar(
        title: Text(_l.title),
        actions: [
          IconButton(
            tooltip: 'شارك كنص',
            icon: const Icon(Icons.ios_share),
            onPressed: _l.real.isEmpty
                ? null
                : () => SharePlus.instance.share(
                    ShareParams(text: nums(_l.shareText(currency))),
                  ),
          ),
          IconButton(
            tooltip: 'إعدادات القائمة',
            icon: const Icon(Icons.more_vert),
            onPressed: _settings,
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            if (_l.repeat.linked) ...[
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('الباقي')),
                  ButtonSegment(value: 1, label: Text('المنفّذ')),
                  ButtonSegment(value: 2, label: Text('التقرير')),
                ],
                selected: {_tab},
                onSelectionChanged: (v) => setState(() => _tab = v.first),
              ),
              const SizedBox(height: 10),
            ],
            if (_l.repeat.linked && _tab == 1)
              ListDoneView(list: _l)
            else if (_l.repeat.linked && _tab == 2)
              ListReportView(list: _l, today: ref.watch(todayProvider))
            else ...[
              if (_l.repeat.linked)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    _l.repeat == ListRepeat.work
                        ? 'تطلع لك داخل إطار الدوام، واللي ما خلص ينتقل ليوم الدوام الجاي.'
                        : 'تطلع لك في يومي، واللي ما خلص ينتقل لليوم الجاي.',
                    style: T.meta.copyWith(color: c.muted),
                  ),
                ),
              if (due != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      Icon(Icons.repeat, size: 16, color: c.muted),
                      const SizedBox(width: 6),
                      Text(
                        nums(
                          '${_l.repeat.label} · ${due.day}. تطلع لك بطاقتها في يومي.',
                        ),
                        style: T.meta.copyWith(color: c.muted),
                      ),
                    ],
                  ),
                ),
              Container(
                decoration: BoxDecoration(
                  color: c.card,
                  border: Border.all(color: c.line),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    for (final e in _l.entries)
                      if (!_l.repeat.linked || !e.done)
                        _row(
                          c,
                          e,
                          logs[recordKey(
                                    e.date ?? const Day(2000, 1, 1),
                                    'once:${e.oneOffId}',
                                  )]
                                  ?.status ==
                              ItemStatus.done,
                        ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'اكتب مهمة واضغط Enter ينزل سطر جديد. التكلفة اختيارية.',
                style: T.meta.copyWith(color: c.muted),
              ),
              if (_l.hasCost) ...[
                const SizedBox(height: 14),
                _Totals(list: _l, currency: currency),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _row(MColors c, ListEntry e, bool loggedDone) {
    final done = e.done || loggedDone;
    final t = _titles.putIfAbsent(
      e.id,
      () => TextEditingController(text: e.title),
    );
    final k = _costs.putIfAbsent(
      e.id,
      () => TextEditingController(text: e.cost == null ? '' : '${e.cost}'),
    );
    final f = _focus.putIfAbsent(e.id, FocusNode.new);
    final last = e.id == _l.entries.last.id;
    return Container(
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: c.line)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Checkbox(
                value: done,
                onChanged: e.title.trim().isEmpty ? null : (_) => _toggle(e),
                activeColor: c.good,
                visualDensity: VisualDensity.compact,
              ),
              Expanded(
                child: TextField(
                  controller: t,
                  focusNode: f,
                  textInputAction: TextInputAction.next,
                  style: T.body.copyWith(
                    decoration: done ? TextDecoration.lineThrough : null,
                    color: done ? c.muted : c.ink,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    hintText: last ? 'مهمة جديدة…' : null,
                  ),
                  onChanged: (v) => _update(e.copyWith(title: v)),
                  onSubmitted: (v) {
                    if (v.trim().isEmpty) return;
                    _insertAfter(e);
                  },
                ),
              ),
              SizedBox(
                width: 74,
                child: TextField(
                  controller: k,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  textAlign: TextAlign.end,
                  style: T.body.copyWith(
                    fontSize: 13,
                    color: done ? c.muted : c.ink2,
                  ),
                  decoration: const InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    hintText: 'التكلفة',
                  ),
                  onChanged: (v) => _update(
                    v.isEmpty
                        ? e.copyWith(clearCost: true)
                        : e.copyWith(cost: int.tryParse(v)),
                  ),
                ),
              ),
              IconButton(
                tooltip: e.timed ? 'الوقت' : 'حط لها وقت',
                visualDensity: VisualDensity.compact,
                onPressed: e.title.trim().isEmpty ? null : () => _schedule(e),
                icon: Icon(
                  e.timed ? Icons.event_available : Icons.schedule,
                  size: 18,
                  color: e.timed ? c.accent : c.muted,
                ),
              ),
            ],
          ),
          if (e.timed)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 44, bottom: 6),
              child: Text(
                '${fmtDayLong(e.date!)} ${fmtTime(e.start!)} · في جدولك',
                style: T.micro.copyWith(color: c.accent),
              ),
            ),
        ],
      ),
    );
  }
}

class _Totals extends StatelessWidget {
  const _Totals({required this.list, required this.currency});
  final TaskList list;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget row(String l, int v, Color color, {bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(l, style: T.body.copyWith(color: c.ink2)),
          const Spacer(),
          Text(
            '${fmtThousands(v)} $currency',
            style: T.body.copyWith(
              color: color,
              fontWeight: bold ? FontWeight.w600 : null,
            ),
          ),
        ],
      ),
    );
    return MCard(
      child: Column(
        children: [
          row('المجموع', list.total, c.ink, bold: true),
          row('المدفوع', list.paid, c.good),
          row('الباقي', list.total - list.paid, c.ink),
        ],
      ),
    );
  }
}

/// بطاقة في يومي: يوم استحقاق قائمة متكررة.
class DueListsCard extends ConsumerWidget {
  const DueListsCard({super.key, required this.date});
  final Day date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final lists = ref.watch(taskListsProvider);
    final pay = _payDay(ref);
    final currency = ref.watch(
      appDataProvider.select((d) => d.profile?.currency ?? 'ريال'),
    );
    final due = [
      for (final l in lists)
        if (dueDayOf(l, date, pay) == date && l.real.isNotEmpty) l,
    ];
    if (due.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        for (final l in due)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: MCard(
              onTap: () => openTaskList(context, l.id),
              child: Row(
                children: [
                  IconSquare(iconFor(l.icon)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l.repeat == ListRepeat.payday
                              ? 'اليوم يوم الراتب'
                              : 'اليوم موعد «${l.title}»',
                          style: T.cardTitle,
                        ),
                        Text(
                          nums(
                            '${l.title}: ${l.real.where((e) => !e.done).length} مهام'
                            '${l.hasCost ? ' · ${fmtThousands(l.total - l.paid)} $currency' : ''}',
                          ),
                          style: T.meta.copyWith(color: c.muted),
                        ),
                      ],
                    ),
                  ),
                  SmallButton(
                    label: 'افتحها',
                    primary: true,
                    onTap: () => openTaskList(context, l.id),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// القوائم المربوطة: بالدوام أو بيوم معيّن. الباقي ينتقل لليوم الجاي بوسم
// «من الأحد»، وبعد 3 مرات نسأل: نخليها / أجّلها / شيلها.
// ---------------------------------------------------------------------------

/// هل القائمة تطلع في [d]؟ ([work] = اليوم يوم دوام).
bool listShowsOn(TaskList l, Day d, {required bool work}) => switch (l.repeat) {
  ListRepeat.work => work,
  ListRepeat.day => l.on != null && !d.isBefore(l.on!),
  _ => false,
};

/// المهام اللي تطلع في [d]: الباقي (غير المؤجل) + اللي خلص اليوم.
List<ListEntry> entriesOn(TaskList l, Day d) => [
  for (final e in l.real)
    if (e.done ? e.doneOn == d : (e.until == null || !d.isBefore(e.until!))) e,
];

/// أول فتح في يوم جديد: الباقي ينتقل (ويزيد عدّاده).
Future<void> rollLinkedLists(WidgetRef ref, Day today) async {
  final plan = ref.read(dayPlanProvider(today));
  final work = !plan.workOff && plan.items.any((i) => i.kind == ItemKind.work);
  final lists = ref.read(taskListsProvider);
  var changed = false;
  final out = [
    for (final l in lists)
      if (!l.repeat.linked ||
          l.lastDay == today ||
          !listShowsOn(l, today, work: work))
        l
      else
        () {
          changed = true;
          return l.copyWith(
            lastDay: today,
            entries: [
              for (final e in l.entries)
                if (e.done || e.title.trim().isEmpty)
                  e
                else if (e.until != null && today.isBefore(e.until!))
                  e
                else
                  e.copyWith(
                    from: e.from ?? l.lastDay ?? today,
                    carries: l.lastDay == null ? e.carries : e.carries + 1,
                    clearUntil: true,
                  ),
            ],
          );
        }(),
  ];
  if (changed) await saveLists(ref, out);
}

/// القوائم المربوطة داخل إطار الدوام (أو بطاقة في يومي لليوم المعيّن).
class LinkedListsBlock extends ConsumerStatefulWidget {
  const LinkedListsBlock({super.key, required this.date, required this.work});
  final Day date;

  /// true = قوائم الدوام (داخل الإطار)، false = قوائم اليوم المعيّن.
  final bool work;

  @override
  ConsumerState<LinkedListsBlock> createState() => _LinkedListsBlockState();
}

class _LinkedListsBlockState extends ConsumerState<LinkedListsBlock> {
  final _open = <String>{};

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    if (widget.date != today) return const SizedBox.shrink();
    final lists = [
      for (final l in ref.watch(taskListsProvider))
        if (widget.work
            ? l.repeat == ListRepeat.work
            : l.repeat == ListRepeat.day && listShowsOn(l, today, work: false))
          l,
    ];
    final shown = [
      for (final l in lists)
        if (entriesOn(l, today).isNotEmpty) l,
    ];
    if (shown.isEmpty) return const SizedBox.shrink();
    Future<void> put(TaskList l, ListEntry e, {bool remove = false}) =>
        saveList(
          ref,
          l.copyWith(
            entries: [
              for (final x in l.entries)
                if (x.id != e.id) x else if (!remove) e,
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final l in shown)
          Builder(
            builder: (context) {
              final es = entriesOn(l, today);
              final done = es.where((e) => e.done).length;
              final open = _open.contains(l.id);
              return Container(
                margin: const EdgeInsetsDirectional.fromSTEB(10, 0, 10, 8),
                decoration: BoxDecoration(
                  color: c.sunk,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkWell(
                      onTap: () => setState(
                        () => open ? _open.remove(l.id) : _open.add(l.id),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.checklist, size: 17, color: c.accent),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                l.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: T.label.copyWith(color: c.ink),
                              ),
                            ),
                            Text(
                              fmtCount(done, es.length),
                              style: T.micro.copyWith(color: c.ink2),
                            ),
                            Icon(
                              open ? Icons.expand_less : Icons.expand_more,
                              size: 18,
                              color: c.muted,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (open) ...[
                      for (final e in es) _entry(c, l, e, put),
                      TextButton(
                        onPressed: () => openTaskList(context, l.id),
                        child: const Text('افتح القائمة'),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _entry(
    MColors c,
    TaskList l,
    ListEntry e,
    Future<void> Function(TaskList, ListEntry, {bool remove}) put,
  ) {
    final today = ref.read(todayProvider);
    final carried = e.from != null && e.from != today && !e.done;
    final ask = !e.done && e.carries >= 3;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(2, 0, 10, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Checkbox(
                value: e.done,
                visualDensity: VisualDensity.compact,
                activeColor: c.good,
                onChanged: (v) => put(l, e.copyWith(done: v ?? false)),
              ),
              Expanded(
                child: Text(
                  e.title.trim(),
                  style: T.body.copyWith(
                    fontSize: 14,
                    color: e.done ? c.muted : c.ink,
                    decoration: e.done ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
              if (carried)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: c.amberSoft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'من ${arabicWeekdays[e.from!.weekday]}',
                    style: T.micro.copyWith(color: c.ink),
                  ),
                ),
            ],
          ),
          if (ask)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 40, bottom: 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'انتقلت ${nums(e.carries)} مرات.',
                    style: T.micro.copyWith(
                      color: c.muted,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                  SmallButton(
                    label: 'نخليها',
                    onTap: () => put(l, e.copyWith(carries: 0)),
                  ),
                  SmallButton(
                    label: 'أجّلها لتاريخ',
                    onTap: () async {
                      final today = Day.fromDateTime(DateTime.now());
                      final d = await pickDay(
                        context,
                        from: today,
                        first: today.next,
                        last: today.add(365),
                        initial: today.add(7),
                        title: 'أجّلها لين',
                      );
                      if (d == null) return;
                      await put(l, e.copyWith(until: d, carries: 0));
                    },
                  ),
                  SmallButton(
                    label: 'شيلها',
                    onTap: () => put(l, e, remove: true),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// «المنفّذ»: المهام اللي خلصت، الأحدث أول.
class ListDoneView extends StatelessWidget {
  const ListDoneView({super.key, required this.list});
  final TaskList list;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final done = list.real.where((e) => e.done).toList()
      ..sort(
        (a, b) => (b.doneOn ?? const Day(2000, 1, 1)).compareTo(
          a.doneOn ?? const Day(2000, 1, 1),
        ),
      );
    if (done.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          'ما خلّصت شي من القائمة للحين.',
          textAlign: TextAlign.center,
          style: T.body.copyWith(color: c.muted),
        ),
      );
    }
    Day? last;
    final rows = <Widget>[];
    for (final e in done) {
      if (e.doneOn != last) {
        last = e.doneOn;
        rows.add(
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 4),
            child: Text(
              last == null ? 'قبل' : fmtDayLong(last),
              style: T.meta.copyWith(color: c.muted),
            ),
          ),
        );
      }
      rows.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Icon(Icons.check_circle, size: 18, color: c.good),
              const SizedBox(width: 8),
              Expanded(child: Text(e.title.trim(), style: T.body)),
              if (e.carries > 0)
                Text(
                  'انتقلت ${nums(e.carries)}',
                  style: T.micro.copyWith(color: c.muted),
                ),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}

/// «التقرير»: المنفّذ بالأيام، كم انتقل، وأكثر مهمة تأجلت.
class ListReportView extends StatelessWidget {
  const ListReportView({super.key, required this.list, required this.today});
  final TaskList list;
  final Day today;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final real = list.real;
    final days = [for (var k = 6; k >= 0; k--) today.add(-k)];
    final perDay = [
      for (final d in days) real.where((e) => e.done && e.doneOn == d).length,
    ];
    final top = perDay.fold(1, (a, b) => b > a ? b : a);
    final carried = real.where((e) => !e.done && e.carries > 0).length;
    final worst = real
        .where((e) => !e.done && e.carries > 0)
        .fold<ListEntry?>(
          null,
          (m, e) => m == null || e.carries > m.carries ? e : m,
        );
    Widget stat(String v, String l) => Expanded(
      child: Column(
        children: [
          Text(v, style: T.cardTitle.copyWith(fontFamily: fontDisplay)),
          Text(
            l,
            style: T.micro.copyWith(
              color: c.muted,
              fontWeight: FontWeight.w400,
            ),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            stat(nums('${real.where((e) => e.done).length}'), 'منفّذة'),
            stat(nums('${real.where((e) => !e.done).length}'), 'باقية'),
            stat(nums('$carried'), 'انتقلت'),
          ],
        ),
        const SizedBox(height: 16),
        Text('آخر 7 أيام', style: T.meta.copyWith(color: c.muted)),
        const SizedBox(height: 8),
        SizedBox(
          height: 90,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final (k, d) in days.indexed)
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (perDay[k] > 0)
                        Text(
                          nums('${perDay[k]}'),
                          style: T.micro.copyWith(color: c.ink2),
                        ),
                      Container(
                        height: 4 + 50 * perDay[k] / top,
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                          color: perDay[k] > 0 ? c.accent : c.line,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        arabicWeekdayLetters[d.weekday] ?? '',
                        style: T.micro.copyWith(color: c.muted),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (worst != null) ...[
          const SizedBox(height: 16),
          MCard(
            child: Row(
              children: [
                Icon(Icons.update, color: c.amber),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'أكثر مهمة تأجلت: «${worst.title.trim()}» '
                    '(${nums('${worst.carries}')} مرات)',
                    style: T.body,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
