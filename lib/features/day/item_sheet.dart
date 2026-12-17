import 'package:flutter/material.dart';
import 'alert_mode.dart' show alertModeOf, pickAlertMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import 'parent_frame.dart' show isContainer;
import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/pickers.dart';
import '../../core/widgets.dart';
import '../../services/plus.dart' show plusUnlockedProvider;
import '../../state/providers.dart';
import '../logs/log_page.dart' show openLogPage;
import '../logs/logs.dart' show hasLogPage, seriesIdOf;
import 'remind_before.dart';
import '../routine/sport_plan.dart' show sportDayFor, SportDayView;
import '../routine/sport_log.dart' show loggableExercises, showSportLogSheet;
import '../routine/study.dart' show isStudyItem, studyFocusFor, StudyHubPage;
import '../settings/settings_screen.dart' show pushPage;
import 'details_sheet.dart' show hasDetails, openDetails;
import 'message_sheet.dart' show showMessageSheet;
import 'occasion.dart' show OccasionDetails, deleteOccasion, isOccasionItem;
import 'series.dart' show deleteMaybeSeries;
import 'sleep_now.dart' show showSleepNowSheet;
import 'wake_reflow.dart' show expectedArriveReason, hasRealArrive;

class _Action {
  const _Action(this.icon, this.label, this.run, {this.danger = false});
  final IconData icon;
  final String label;
  final Future<void> Function() run;
  final bool danger;
}

/// خيارات البطاقة: تمت، تمت لاحقًا، لم أنفّذها، تخطَّ، أجّل، انقل، تراجع.
/// كل إجراء سريع يغلق النافذة فورًا.
Future<void> showItemSheet(
  BuildContext context,
  WidgetRef ref,
  PlanItem item,
  Day date,
) {
  final ctrl = ref.read(appDataProvider.notifier);
  final today = ref.read(todayProvider);
  final isFuture = date.isAfter(today);
  final nowM = ref.read(nowMinuteProvider);
  final actions = <_Action>[];
  final i = item;

  // رسالة لشخص: نفتح الرسائل المقترحة، تختار وحدة وترسلها بنفسك.
  final canMessage =
      i.kind == ItemKind.contact &&
      i.personId != null &&
      (i.icon == 'message' || i.icon == 'gift') &&
      !i.isDoneLike &&
      !isFuture;
  if (canMessage) {
    actions.add(
      _Action(
        Icons.chat_outlined,
        i.icon == 'gift' ? 'اختر التهنئة وأرسلها' : 'اختر الرسالة وأرسلها',
        () => showMessageSheet(context, ref, i, date),
      ),
    );
  }

  if (i.kind == ItemKind.work) {
    final off = ref.read(dayPlanProvider(date)).workOff;
    final engine = ref.read(engineProvider);
    final flexible = engine
        .rulesOn(date)
        .map((r) => r.config)
        .whereType<WorkConfig>()
        .any((w) => w.flexible);
    // الدوام الثابت: «وصلت» و«طلعت» الفعلية تعيد ترتيب اليوم حولها.
    if (!off && !flexible && date == today) {
      final now = ref.read(nowMinuteProvider);
      // الوصول «المتوقع» بعد الغفوة مو وصول فعلي: «داومت الحين» يبقى.
      final arrived = hasRealArrive(ref.read(appDataProvider), date)
          ? engine.arrivedAt(date)
          : null;
      final leftKey = recordKey(date, workLeaveKey);
      final left = ref.read(appDataProvider).overrides[leftKey]?.start;
      Future<void> set(String key, int m, String why) => ctrl.setOverride(
        DayOverride(date: date, itemKey: key, start: m, reason: why),
      );
      final follow = engine
          .rulesOn(date)
          .map((r) => r.config)
          .whereType<WorkConfig>()
          .any((w) => w.leaveFollowsArrive);
      // الخيارات حسب وقتك من الدوام: قبله، أثناءه، بعده (مو كلها دفعة وحدة).
      final before = now < i.start;
      final after = now >= i.end;
      void arriveNow() {
        final leave = (now + i.end - i.start) % minutesPerDay;
        actions.add(
          _Action(
            Icons.login,
            'داومت الحين (${fmtTime(now)})'
            '${follow ? ' · تطلع ${fmtTime(leave)}' : ''}',
            () => set(workArriveKey, now, 'وصلت'),
          ),
        );
      }

      void late() => actions.add(
        _Action(Icons.schedule, 'بتأخر… (اختر متى توصل)', () async {
          final m = await pickTime(
            context,
            initial: ((now > i.start ? now : i.start) + 30) ~/ 5 * 5,
            title: 'متى بتوصل الدوام؟',
          );
          if (m != null) await set(workArriveKey, m, expectedArriveReason);
        }),
      );
      void arriveOther() => actions.add(
        _Action(
          Icons.edit_calendar_outlined,
          arrived == null ? 'داومت في وقت ثاني' : 'عدّل وقت وصولك',
          () async {
            final m = await pickTime(
              context,
              initial: arrived ?? i.start,
              title: 'متى وصلت؟',
            );
            if (m != null) await set(workArriveKey, m, 'وصلت');
          },
        ),
      );
      void leaveNow() => actions.add(
        _Action(
          Icons.logout,
          'طلعت الحين (${fmtTime(now)})',
          () =>
              set(workLeaveKey, now, now < i.end ? 'طلعت بدري' : 'طلعت متأخر'),
        ),
      );
      void leaveOther() => actions.add(
        _Action(
          Icons.history,
          left == null ? 'طلعت في وقت ثاني' : 'عدّل وقت طلوعك',
          () async {
            final m = await pickTime(
              context,
              initial: left ?? i.end % minutesPerDay,
              title: 'متى طلعت؟',
            );
            if (m != null) await set(workLeaveKey, m, 'طلعت');
          },
        ),
      );

      if (before) {
        // قبل الدوام: وصلت بدري، بتأخر، أو بغفى شوي.
        arriveNow();
        late();
        actions.add(
          _Action(
            Icons.bedtime_outlined,
            'بنام قيلولة قبل الدوام',
            () => showSleepNowSheet(context, ref),
          ),
        );
      } else if (!after) {
        // أثناء الدوام: ما سجلت وصولك؟ داومت/بتأخر. وصلت؟ طلعت بدري.
        if (arrived == null) {
          arriveNow();
          late();
          arriveOther();
        } else {
          if (left == null) leaveNow();
          arriveOther();
          if (left != null) leaveOther();
        }
      } else {
        // بعد وقته: لسا هناك؟ متى بتطلع. أو طلعت الحين/في وقت ثاني.
        if (left == null) {
          actions.add(
            _Action(Icons.work_history_outlined, 'إي، لسا في الدوام', () async {
              final m = await pickTime(
                context,
                initial: (now + 30) ~/ 5 * 5,
                title: 'متى بتطلع؟',
              );
              if (m != null) await set(workLeaveKey, m, 'طوّلت في الدوام');
            }),
          );
          leaveNow();
        }
        leaveOther();
        arriveOther();
      }
      if (arrived != null || left != null) {
        actions.add(
          _Action(Icons.undo, 'رجّع الدوام لوقته', () async {
            await ctrl.clearOverride(date, workArriveKey);
            await ctrl.clearOverride(date, workLeaveKey);
          }),
        );
      }
    }
    actions.add(
      _Action(
        Icons.beach_access_outlined,
        off ? 'ألغِ غياب أو إجازة اليوم' : 'غياب أو إجازة اليوم',
        () => ctrl.setWorkOff(date, !off),
      ),
    );
  } else if (i.status == ItemStatus.pending ||
      i.status == ItemStatus.missed ||
      // قبل انضمامك: ما تنحسب، بس تقدر تسويها عادي.
      i.status == ItemStatus.preJoin) {
    final share = ref.read(appDataProvider).partner;
    if (i.kind == ItemKind.kid && share.active) {
      actions.add(
        _Action(
          Icons.swap_horiz,
          i.partner ? 'أنا أسويه هذا اليوم' : 'على ${share.name} هذا اليوم',
          () => ctrl.swapRun(date, i),
        ),
      );
    }
    if (!isFuture && i.track != TrackMode.auto) {
      actions.add(
        _Action(
          Icons.check_circle_outline,
          'تمّ',
          () => ctrl.markDone(date, i),
        ),
      );
      if (hasDetails(i)) {
        actions.add(
          _Action(
            Icons.edit_note,
            'تمّ وأضف تفاصيل',
            () => openDetails(context, ref, i, date),
          ),
        );
      }
      actions.add(
        _Action(Icons.history, 'تمّ في وقت ثاني', () async {
          final at = await pickTime(
            context,
            initial: i.start,
            title: 'متى نفّذتها؟',
          );
          if (at != null) await ctrl.markDone(date, i, at: at);
        }),
      );
      if (i.track == TrackMode.start && date == today) {
        actions.add(
          _Action(
            Icons.play_arrow_rounded,
            'ابدأ المؤقت',
            () => ctrl.startTimer(date, i),
          ),
        );
      }
      // فات وقتها: «ما سوّيتها». قبل وقتها: «تخطَّ هذه المرة» تحت.
      if (date.isBefore(today) || (date == today && nowM >= i.end)) {
        actions.add(
          _Action(
            Icons.do_not_disturb_on_outlined,
            'ما سوّيتها',
            () => ctrl.setStatus(date, i, ItemStatus.notDone),
          ),
        );
      }
    }
    if (!i.fixed || i.oneOffId != null) {
      actions.add(
        _Action(
          Icons.schedule_send_outlined,
          'أجّل أو انقل',
          () => showPostponeSheet(context, ref, i, date),
        ),
      );
    }
    if (i.fixed && i.oneOffId == null) {
      actions.add(
        _Action(
          Icons.event_busy_outlined,
          'ليس هذا اليوم',
          () => ctrl.skipFixedToday(date, i),
        ),
      );
    } else if (i.track != TrackMode.auto &&
        !(date.isBefore(today) || (date == today && nowM >= i.end))) {
      actions.add(
        _Action(
          Icons.event_busy_outlined,
          'تخطَّ هذه المرة',
          () => ctrl.setStatus(date, i, ItemStatus.skipped),
        ),
      );
    }
    // «ذكّرني قبلها»: للي جاي بيوم أو أكثر (موعد، حلاقة، تجديد…).
    if (date.isAfter(today) && i.kind != ItemKind.prayer) {
      final b = beforeDaysOf(ref.read(appDataProvider).meta, beforeKeyOf(i));
      actions.add(
        _Action(
          Icons.notification_add_outlined,
          b == 0 ? 'ذكّرني قبلها' : 'ذكّرني ${beforeLabel(b)}',
          () => showRemindBeforeSheet(context, ref, i),
        ),
      );
    }
    if (i.manual) {
      actions.add(
        _Action(
          Icons.restore,
          'رجّعها لوقتها الأصلي',
          () => ctrl.clearOverride(date, i.key),
        ),
      );
    }
    if (i.oneOffId != null) {
      actions.add(
        _Action(
          Icons.delete_outline,
          'احذفها',
          () => deleteMaybeSeries(
            context,
            ref,
            i.oneOffId!,
            remove: isOccasionItem(i)
                ? (id) => deleteOccasion(ref, id)
                : null,
          ),
          danger: true,
        ),
      );
    }
  } else {
    actions.add(
      _Action(
        Icons.undo,
        'تراجع عن «${statusLabel(i, isToday: false, now: 0)}»',
        () => ctrl.undo(date, i.key),
      ),
    );
  }

  // «كيف أنبّهك؟»: إشعار، منبّه، أو بدون (نفس أيقونة ركن البطاقة).
  {
    final mode = alertModeOf(ref.read(appDataProvider).meta, i.key);
    actions.add(
      _Action(
        mode.icon,
        'التنبيه: ${mode.label}',
        () => pickAlertMode(context, ref, i),
      ),
    );
  }

  // «افتح السجل»: لكل نشاط ينسجّل (قراءات، دواء، نوم، دوام، مؤقتات…).
  if (hasLogPage(i, ref.read(appDataProvider))) {
    actions.add(
      _Action(
        Icons.insights_outlined,
        'افتح السجل',
        () => openLogPage(
          context,
          id: seriesIdOf(i),
          title: i.kind == ItemKind.work ? 'ساعات الدوام' : i.title,
          icon: i.icon,
        ),
      ),
    );
  }

  // خطة التمارين والأوزان من بلس.
  final sportDay = ref.read(plusUnlockedProvider)
      ? sportDayFor(
          ref.read(engineProvider),
          i,
          date,
          age: ref.read(appDataProvider).profile?.ageGroup,
        )
      : null;

  // المذاكرة: مادة الجلسة، وباب «مذاكرتي».
  final studyFocus = isStudyItem(i)
      ? studyFocusFor(
          ref.read(engineProvider),
          ref.read(appDataProvider),
          i,
          date,
        )
      : null;
  if (isStudyItem(i)) {
    actions.insert(
      0,
      _Action(
        Icons.school_outlined,
        'مذاكرتي: المواد والاختبارات',
        () async => pushPage(context, const StudyHubPage()),
      ),
    );
  }

  return showModalBottomSheet<void>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final c = ctx.c;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(iconFor(i.icon), color: c.ink),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      i.title,
                      style: const TextStyle(
                        fontFamily: fontDisplay,
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: 34,
                  top: 2,
                  bottom: 8,
                ),
                child: Text(
                  '${fmtDayLong(date)} · ${fmtRangeLong(i.start, i.end % minutesPerDay)}'
                  '${i.doneAt != null ? ' · نفّذتها ${fmtTime(i.doneAt!)}' : ''}',
                  style: TextStyle(color: c.ink2, fontSize: 12.5),
                ),
              ),
              if (!i.counted && i.kind != ItemKind.work)
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: 34,
                    bottom: 8,
                  ),
                  child: Text(
                    'خارج نسبة الإنجاز',
                    style: TextStyle(color: c.muted, fontSize: 12),
                  ),
                ),
              if (isOccasionItem(i))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: OccasionDetails(oneOffId: i.oneOffId!),
                ),
              if (studyFocus != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: MCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          studyFocus.exam == null
                              ? 'مادة اليوم: ${studyFocus.subject}'
                              : studyFocus.text,
                          style: T.cardTitle,
                        ),
                        if (studyFocus.exam?.lessons case final l?
                            when l.isNotEmpty)
                          Text(
                            'الدروس: $l',
                            style: T.meta.copyWith(color: c.ink2),
                          ),
                      ],
                    ),
                  ),
                ),
              if (sportDay != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: MCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SportDayView(day: sportDay),
                        if (loggableExercises(sportDay).isNotEmpty && !isFuture)
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: TextButton.icon(
                              onPressed: () {
                                Navigator.pop(ctx);
                                showSportLogSheet(context, ref, sportDay, date);
                              },
                              icon: const Icon(Icons.edit_note),
                              label: const Text('سجّل أوزانك (اختياري)'),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              for (final a in actions)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  leading: Icon(
                    a.icon,
                    color: a.danger ? Colors.red.shade400 : c.ink,
                  ),
                  title: Text(
                    a.label,
                    style: TextStyle(
                      color: a.danger ? Colors.red.shade400 : c.ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    a.run();
                  },
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// التأجيل: بعد ساعة، أو بكرة، أو موعده القادم حسب التكرار، أو «اختر موعدًا».
Future<void> showPostponeSheet(
  BuildContext context,
  WidgetRef ref,
  PlanItem i,
  Day date,
) {
  final ctrl = ref.read(appDataProvider.notifier);
  final today = ref.read(todayProvider);
  final now = ref.read(nowMinuteProvider);
  final plan = ref.read(dayPlanProvider(date));
  final hourSlot = date == today
      ? postponeHourSlot(
          plan,
          i,
          now,
          frameKeys: {
            for (final f in plan.items)
              if (isContainer(f)) f.key,
          },
        )
      : null;
  final recurring =
      i.ruleKey != null && i.oneOffId == null && i.carriedFrom == null;
  return showModalBottomSheet<void>(
    useRootNavigator: true,
    context: context,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'أجّل «${i.title}»',
              style: const TextStyle(
                fontFamily: fontDisplay,
                fontWeight: FontWeight.w600,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 8),
            if (date == today)
              ListTile(
                leading: const Icon(Icons.timer_outlined),
                title: const Text('بعد ساعة'),
                subtitle: Text(
                  hourSlot == null
                      ? 'ما فيه فراغ بعد ساعة اليوم'
                      : 'أول فراغ: ${fmtTime(hourSlot)}',
                ),
                enabled: hourSlot != null,
                onTap: () {
                  Navigator.pop(ctx);
                  ctrl.postponeHour(date, i, hourSlot!);
                  toast(
                    context,
                    'انتقلت إلى ${fmtTime(hourSlot)}',
                    actionLabel: 'تراجع',
                    onAction: () => ctrl.clearOverride(date, i.key),
                  );
                },
              ),
            ListTile(
              leading: const Icon(Icons.wb_twilight),
              title: const Text('بكرة'),
              subtitle: Text(
                ref.read(dayPlanProvider(date.next)).hasKey(i.key)
                    ? 'موجودة بكرة أصلًا، فلن تتكرر'
                    : 'تنضاف لجدول بكرة',
              ),
              onTap: () {
                Navigator.pop(ctx);
                ctrl.postponeTo(date, i, date.next);
                toast(
                  context,
                  'تأجلت لبكرة',
                  actionLabel: 'تراجع',
                  onAction: () => ctrl.undo(date, i.key),
                );
              },
            ),
            if (recurring)
              ListTile(
                leading: const Icon(Icons.repeat),
                title: const Text('موعدها القادم'),
                subtitle: const Text('حسب التكرار، بدون إضافة'),
                onTap: () {
                  Navigator.pop(ctx);
                  ctrl.postponeNext(date, i);
                },
              ),
            ListTile(
              leading: const Icon(Icons.event_outlined),
              title: const Text('اختر موعدًا'),
              onTap: () async {
                Navigator.pop(ctx);
                final picked = await pickDay(context, from: date);
                if (picked == null || !context.mounted) return;
                final t = await pickTime(
                  context,
                  initial: i.start,
                  title: 'الوقت',
                );
                if (t == null) return;
                await ctrl.postponeTo(date, i, picked, start: t);
              },
            ),
          ],
        ),
      ),
    ),
  );
}

/// النقل: المدة ثابتة. ConflictChecker يرد بالسبب مع أقرب وقت فاضٍ.
/// المتكرر: بعد النقل نسأل «هذه المرة فقط» أو «من اليوم فصاعدًا».
Future<void> moveItemFlow(
  BuildContext context,
  WidgetRef ref,
  PlanItem i,
  Day date,
) async {
  final t = await pickTime(
    context,
    initial: i.start,
    title: 'انقل «${i.title}» إلى',
  );
  if (t == null || !context.mounted) return;
  await moveItemTo(context, ref, i, date, t);
}

/// ينقل العنصر إلى [target]: يفحص الثابت، ويسأل «نزحزح اللي بعده؟»،
/// ثم «هذه المرة فقط» أو «من اليوم فصاعدًا» للمتكرر.
Future<void> moveItemTo(
  BuildContext context,
  WidgetRef ref,
  PlanItem i,
  Day date,
  int target,
) async {
  final ctrl = ref.read(appDataProvider.notifier);
  int? t = target;
  final plan = ref.read(dayPlanProvider(date));
  final soft = {
    for (final x in plan.items)
      if (isMovable(x)) x.key,
  };
  final check = checkMove(plan, i, t, soft: soft);
  if (!check.ok) {
    final accept = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('هذا الوقت ما يناسب'),
        content: Text(
          '${check.reason}.${check.suggestion == null ? '' : '\nأقرب وقت فاضٍ: ${fmtTime(check.suggestion!)}'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          if (check.suggestion != null)
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('انقلها إلى ${fmtTime(check.suggestion!)}'),
            ),
        ],
      ),
    );
    if (accept != true) return;
    t = check.suggestion!;
  }
  if (!context.mounted) return;
  final reflow = await askReflow(context, plan, i, t);
  if (reflow == null || !context.mounted) return;
  if (reflow.isNotEmpty) await ctrl.applyRearrange(date, reflow);
  if (!context.mounted) return;
  final recurring =
      i.ruleKey != null &&
      i.oneOffId == null &&
      i.carriedFrom == null &&
      !i.fixed;
  if (!recurring) {
    await ctrl.moveOnce(date, i, t);
    return;
  }
  final scope = await showModalBottomSheet<String>(
    useRootNavigator: true,
    context: context,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'نقل «${i.title}» إلى ${fmtTime(t!)}',
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
            ),
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.today_outlined),
              title: const Text('هذه المرة فقط'),
              onTap: () => Navigator.pop(ctx, 'once'),
            ),
            ListTile(
              leading: const Icon(Icons.update),
              title: const Text('من اليوم فصاعدًا'),
              subtitle: const Text('يتغير وقتها المفضل في روتيني'),
              onTap: () => Navigator.pop(ctx, 'forward'),
            ),
          ],
        ),
      ),
    ),
  );
  if (scope == 'once') await ctrl.moveOnce(date, i, t);
  if (scope == 'forward') await ctrl.moveFromToday(date, i, t);
}

/// «نزحزح اللي بعده؟»: إذا الوقت الجديد يتداخل مع عناصر قابلة للتحريك.
/// يرجع null للإلغاء، أو خريطة النقلات (فارغة = خلّها متداخلة أو ما فيه تداخل).
Future<Map<String, int>?> askReflow(
  BuildContext context,
  DayPlan plan,
  PlanItem item,
  int start,
) async {
  final r = reflowAfter(plan, item, start);
  if (!r.needed) return const {};
  final names = r.overlapped.map((x) => '«${x.title}»').take(3).join('، ');
  final choice = await showModalBottomSheet<String>(
    useRootNavigator: true,
    context: context,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SheetHeader('نزحزح اللي بعده؟'),
            Text(
              '«${item.title}» ${fmtTime(start)} تتداخل مع $names.',
              style: T.body.copyWith(color: ctx.c.ink2),
            ),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.low_priority),
              title: const Text('زحزح اللي بعدها'),
              subtitle: Text(
                r.moves.isEmpty
                    ? 'ما فيه مكان قبل النوم، تبقى كما هي'
                    : r.moves.entries
                          .take(3)
                          .map(
                            (e) =>
                                '${plan.byKey(e.key)?.title ?? ''} ← ${fmtTime(e.value)}',
                          )
                          .join('\n'),
              ),
              onTap: () => Navigator.pop(ctx, 'reflow'),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.layers_outlined),
              title: const Text('خلّها متداخلة'),
              onTap: () => Navigator.pop(ctx, 'keep'),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.close),
              title: const Text('إلغاء'),
              onTap: () => Navigator.pop(ctx),
            ),
          ],
        ),
      ),
    ),
  );
  return switch (choice) {
    'reflow' => r.moves,
    'keep' => const {},
    _ => null,
  };
}
