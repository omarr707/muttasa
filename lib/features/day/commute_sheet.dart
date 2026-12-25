import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../lists/task_lists.dart';
import '../../core/app_sheet.dart';

/// الطريقة من مفتاح السطر: `commute:to:drive`.
CommuteMode commuteModeOf(String key) =>
    CommuteMode.values.asNameMap()[key.split(':').last] ?? CommuteMode.drive;

bool commuteIsTo(String key) => key.split(':').elementAtOrNull(1) == 'to';

String commuteIcon(CommuteMode m) => switch (m) {
  CommuteMode.drive => 'car',
  CommuteMode.ride => 'bus',
  CommuteMode.walk => 'walk',
  CommuteMode.none => 'road',
};

/// اقتراحات الطريق حسب الطريقة. اللي يسوق: سماع ومكالمة بالسماعة فقط، بدون قراءة.
List<(String icon, String text)> commuteIdeas(CommuteMode m) => switch (m) {
  CommuteMode.drive => const [
    ('headphones', 'اسمع حلقة بودكاست'),
    ('quran', 'ورد استماع من القرآن'),
    ('call', 'مكالمة بالسماعة لشخص من التواصل'),
  ],
  CommuteMode.ride => const [
    ('book', 'اقرأ صفحات من كتابك'),
    ('message', 'رد على رسالة أجّلتها'),
    ('list', 'راجع مهامك لليوم'),
  ],
  CommuteMode.walk => const [
    ('walk', 'المشي نفسه حركة اليوم'),
    ('headphones', 'امشِ وانت تسمع شي تحبه'),
  ],
  CommuteMode.none => const [],
};

/// اقتراح واحد على السطر، يتبدّل مع الأيام.
String commuteIdea(CommuteMode m, Day d) {
  final ideas = commuteIdeas(m);
  if (ideas.isEmpty) return '';
  return ideas[(d.day + d.month) % ideas.length].$2;
}

String _errandsKey(Day d) => 'commute.errands.${d.key}';

/// مشاوير اليوم على الطريق: أزواج (القائمة، المهمة).
List<(String, String)> _errandIds(Map<String, String> meta, Day d) {
  final raw = meta[_errandsKey(d)];
  if (raw == null || raw.isEmpty) return const [];
  try {
    return [
      for (final x in jsonDecode(raw) as List)
        ((x as List)[0] as String, x[1] as String),
    ];
  } catch (_) {
    return const [];
  }
}

Future<void> _saveErrands(WidgetRef ref, Day d, List<(String, String)> ids) =>
    ref
        .read(appDataProvider.notifier)
        .setMeta(
          _errandsKey(d),
          jsonEncode([
            for (final (l, e) in ids) [l, e],
          ]),
        );

/// المهام اللي تنفع مشوار: الباقية في كل القوائم، والقوائم اللي اسمها
/// فيه «مشوار» أو «مقاضي» أولًا.
List<(TaskList, ListEntry)> errandCandidates(List<TaskList> lists) {
  bool tagged(TaskList l) =>
      l.title.contains('مشوار') ||
      l.title.contains('مشاوير') ||
      l.title.contains('مقاضي') ||
      l.icon == 'cart' ||
      l.icon == 'shopping';
  final out = <(TaskList, ListEntry)>[];
  for (final first in [true, false]) {
    for (final l in lists) {
      if (tagged(l) != first) continue;
      for (final e in l.real) {
        if (!e.done && !e.timed) out.add((l, e));
      }
    }
  }
  return out;
}

Future<void> showCommuteSheet(
  BuildContext context,
  WidgetRef ref,
  Day date,
  ReminderLine line,
) => showAppSheet<void>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  builder: (_) => _CommuteSheet(date: date, lineKey: line.key),
);

class _CommuteSheet extends ConsumerWidget {
  const _CommuteSheet({required this.date, required this.lineKey});
  final Day date;
  final String lineKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final plan = ref.watch(dayPlanProvider(date));
    final line = plan.lines.where((l) => l.key == lineKey).firstOrNull;
    if (line == null) return const SizedBox.shrink();
    final mode = commuteModeOf(line.key);
    final to = commuteIsTo(line.key);
    final mins = int.tryParse(line.subtitle ?? '') ?? 0;
    final lists = ref.watch(taskListsProvider);
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final ids = _errandIds(meta, date);
    final errands = <(TaskList, ListEntry)>[
      for (final (lid, eid) in ids)
        for (final l in lists.where((l) => l.id == lid))
          for (final e in l.entries.where((e) => e.id == eid)) (l, e),
    ];

    Future<void> toggle(TaskList l, ListEntry e) => saveList(
      ref,
      l.copyWith(
        entries: [
          for (final x in l.entries)
            x.id == e.id ? x.copyWith(done: !x.done) : x,
        ],
      ),
    );

    Future<void> add() async {
      final picked = await _pickErrand(context, ref, ids);
      if (picked == null) return;
      await _saveErrands(ref, date, [...ids, (picked.$1.id, picked.$2.id)]);
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(
                line.title,
                subtitle: [
                  fmtTime(line.minute),
                  if (mins > 0) fmtDuration(mins),
                  mode.label,
                ].join(' · '),
              ),
              if (commuteIdeas(mode).isNotEmpty) ...[
                Text(
                  mode == CommuteMode.drive
                      ? 'وانت تسوق (بدون قراءة ولا جوال باليد)'
                      : 'اقتراح للطريق',
                  style: T.micro.copyWith(color: c.muted),
                ),
                const SizedBox(height: 6),
                for (final (icon, text) in commuteIdeas(mode))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Icon(iconFor(icon), size: 18, color: c.accent),
                        const SizedBox(width: 10),
                        Expanded(child: Text(text, style: T.body)),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
              ],
              Text(
                'مشاوير على الطريق',
                style: T.micro.copyWith(color: c.muted),
              ),
              for (final (l, e) in errands)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: e.done,
                  onChanged: (_) => toggle(l, e),
                  title: Text(
                    e.title,
                    style: T.body.copyWith(
                      decoration: e.done ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  subtitle: Text(l.title, style: T.micro),
                  secondary: IconButton(
                    tooltip: 'شيله من الطريق',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => _saveErrands(ref, date, [
                      for (final x in ids)
                        if (x != (l.id, e.id)) x,
                    ]),
                  ),
                ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: add,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('في الطريق'),
                ),
              ),
              const SizedBox(height: 8),
              PrimaryButton(
                label: line.done
                    ? (to ? 'وصلت الدوام ✓' : 'وصلت البيت ✓')
                    : (to ? 'وصلت الدوام' : 'وصلت البيت'),
                onPressed: () async {
                  await ref
                      .read(appDataProvider.notifier)
                      .toggleLine(date, line.key, !line.done);
                  if (context.mounted) Navigator.pop(context);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<(TaskList, ListEntry)?> _pickErrand(
  BuildContext context,
  WidgetRef ref,
  List<(String, String)> taken,
) {
  final all = errandCandidates(
    ref.read(taskListsProvider),
  ).where((x) => !taken.contains((x.$1.id, x.$2.id))).toList();
  return showAppSheet<(TaskList, ListEntry)>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (ctx) {
      final c = ctx.c;
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * .7,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SheetHeader(
                  'مشوار في الطريق',
                  subtitle: 'من مهامي. قائمة «مشاوير» تطلع أول.',
                ),
                if (all.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'ما عندك مهام باقية. أضف قائمة «مشاوير» من «مهامي» '
                      'وتطلع هنا.',
                      style: T.body.copyWith(color: c.ink2),
                    ),
                  )
                else
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final x in all)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(iconFor(x.$1.icon), size: 20),
                            title: Text(x.$2.title),
                            subtitle: Text(x.$1.title),
                            onTap: () => Navigator.pop(ctx, x),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
