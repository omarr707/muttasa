import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../lists/task_lists.dart';
import 'breathe_sheet.dart';
import 'move_sheet.dart';
import 'water_sheet.dart';
import '../../core/app_sheet.dart';

/// أقل من هذا = «شي سريع».
const quickFreeMinutes = 20;

/// نص الوقت الفاضي: «شي سريع» للقصير، و«اقترح» للأطول.
String freeLabel(int minutes) => minutes < quickFreeMinutes
    ? 'فاضي ${fmtDuration(minutes)} · شي سريع'
    : 'فاضي ${fmtDuration(minutes)} · اقترح';

/// «وقت متاح»: اقتراح بضغطة من مهامي، والتواصل، والأهداف والعادات.
Future<void> showFreeTimeSheet(
  BuildContext context,
  WidgetRef ref,
  Day date, {
  required int from,
  required int minutes,
}) => showAppSheet<void>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  builder: (_) => _FreeSheet(date: date, from: from, minutes: minutes),
);

class _FreeSheet extends ConsumerWidget {
  const _FreeSheet({
    required this.date,
    required this.from,
    required this.minutes,
  });
  final Day date;
  final int from;
  final int minutes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final plan = ref.watch(dayPlanProvider(date));
    final lists = ref.watch(taskListsProvider);
    final quick = minutes < quickFreeMinutes;

    // عناصر اليوم المرنة اللي ما صارت للحين وتنفع تنسحب هنا.
    final later = plan.items
        .where(
          (i) =>
              i.status == ItemStatus.pending &&
              !i.fixed &&
              !i.companion &&
              i.start > from &&
              i.duration <= minutes &&
              (i.kind == ItemKind.contact ||
                  i.kind == ItemKind.habit ||
                  i.kind == ItemKind.task),
        )
        .toList();
    final contacts = later.where((i) => i.kind == ItemKind.contact).take(2);
    final habits = later.where((i) => i.kind == ItemKind.habit).take(2);
    final tasks = <(TaskList, ListEntry)>[
      for (final l in lists)
        for (final e in l.real)
          if (!e.done && !e.timed) (l, e),
    ].take(quick ? 2 : 3).toList();

    void close() => Navigator.pop(context);

    Future<void> pull(PlanItem i) async {
      await ref.read(appDataProvider.notifier).moveOnce(date, i, from);
      close();
    }

    Future<void> placeTask(TaskList l, ListEntry e) async {
      final dur = minutes.clamp(5, 30);
      await ref
          .read(appDataProvider.notifier)
          .addOneOff(
            OneOff(
              id: e.oneOffId,
              kind: OneOffKind.task,
              title: e.title.trim(),
              date: date,
              start: from,
              duration: dur,
              icon: 'check',
              note: l.title,
            ),
          );
      await saveList(
        ref,
        l.copyWith(
          entries: [
            for (final x in l.entries)
              x.id == e.id ? x.copyWith(date: date, start: from) : x,
          ],
        ),
      );
      close();
    }

    // أفكار للوقت الفاضي: ضغطة وتنضاف لهالفراغ في يومي.
    Future<void> placeIdea(FreeIdea idea) async {
      final dur = idea.minutes.clamp(5, minutes);
      await ref
          .read(appDataProvider.notifier)
          .addOneOff(
            OneOff(
              id: newId(),
              kind: OneOffKind.task,
              title: idea.title,
              date: date,
              start: from,
              duration: dur,
              icon: idea.icon,
            ),
          );
      close();
      if (context.mounted) {
        toast(context, 'انضافت «${idea.title}» ${fmtTime(from)}');
      }
    }

    Widget row(String icon, String title, String? sub, VoidCallback onTap) =>
        ListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          leading: Icon(iconFor(icon), size: 20, color: c.accent),
          title: Text(title, style: T.body),
          subtitle: sub == null ? null : Text(sub, style: T.micro),
          trailing: Text('الحين', style: T.micro.copyWith(color: c.accent)),
          onTap: onTap,
        );

    Widget head(String t) => Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 2),
      child: Text(t, style: T.micro.copyWith(color: c.muted)),
    );

    final empty = contacts.isEmpty && habits.isEmpty && tasks.isEmpty;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .8,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(
                quick ? 'شي سريع' : 'وقت متاح',
                subtitle:
                    '${fmtRange(from, from + minutes)} · ${fmtDuration(minutes)}',
              ),
              if (quick) ...[
                row('water', 'كوب ماء', null, () {
                  close();
                  showWaterSheet(context, ref, date);
                }),
                row('stand', 'دقيقتين حركة', null, () {
                  close();
                  showMoveDialog(context, ref, date);
                }),
                row('breathe', 'تنفّس دقيقة', null, () {
                  close();
                  showBreatheDialog(context, ref, date);
                }),
              ],
              if (contacts.isNotEmpty) ...[
                head('التواصل'),
                for (final i in contacts)
                  row(
                    i.icon,
                    i.title,
                    'كان ${fmtTime(i.start)}',
                    () => pull(i),
                  ),
              ],
              if (habits.isNotEmpty) ...[
                head('أهدافك وعاداتك'),
                for (final i in habits)
                  row(
                    i.icon,
                    i.title,
                    'كان ${fmtTime(i.start)}',
                    () => pull(i),
                  ),
              ],
              if (tasks.isNotEmpty) ...[
                head('من مهامي'),
                for (final (l, e) in tasks)
                  row('check', e.title, l.title, () => placeTask(l, e)),
              ],
              if (!quick)
                for (final g in freeIdeaGroups) ...[
                  head(g.title),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final idea in g.ideas)
                        if (idea.minutes <= minutes + 10)
                          ActionChip(
                            avatar: Icon(
                              iconFor(idea.icon),
                              size: 18,
                              color: c.accent,
                            ),
                            label: Text(idea.title),
                            onPressed: () => placeIdea(idea),
                          ),
                    ],
                  ),
                ],
              if (empty && !quick)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    'اختر فكرة وتنضاف لهالوقت في يومك، وتقدر تعدّلها أو تحذفها بعدين.',
                    style: T.micro.copyWith(color: c.muted),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// فكرة للوقت الفاضي.
class FreeIdea {
  const FreeIdea(this.title, this.icon, this.minutes);
  final String title;
  final String icon;
  final int minutes;
}

class FreeIdeaGroup {
  const FreeIdeaGroup(this.title, this.ideas);
  final String title;
  final List<FreeIdea> ideas;
}

/// أفكار عامة مرتبة بمجموعات، تنعرض في «وش أسوي؟».
const freeIdeaGroups = [
  FreeIdeaGroup('عقلك', [
    FreeIdea('قراءة', 'book', 30),
    FreeIdea('تعلّم لغة', 'language', 20),
    FreeIdea('بودكاست', 'headphones', 30),
    FreeIdea('دورة أونلاين', 'course', 45),
  ]),
  FreeIdeaGroup('إبداع', [
    FreeIdea('كتابة', 'journal', 20),
    FreeIdea('رسم', 'draw', 30),
    FreeIdea('تدوين يومك', 'journal', 10),
  ]),
  FreeIdeaGroup('جسمك', [
    FreeIdea('مشي', 'walk', 30),
    FreeIdea('تمرين خفيف', 'sport', 20),
    FreeIdea('تمدد', 'stand', 10),
  ]),
  FreeIdeaGroup('ناسك وبيتك', [
    FreeIdea('اتصل بأحد تحبه', 'call', 15),
    FreeIdea('زيارة', 'visit', 60),
    FreeIdea('رتّب غرفة', 'tidy', 30),
    FreeIdea('اطبخ شي', 'cook', 45),
  ]),
  FreeIdeaGroup('راحة', [
    FreeIdea('قيلولة', 'nap', 20),
    FreeIdea('فيلم أو حلقة', 'movie', 45),
    FreeIdea('لعبة', 'games', 30),
  ]),
];
