import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/contact_actions.dart';
import '../../services/fx.dart';
import '../../state/providers.dart';
import '../goals/amount_sheet.dart';
import '../meds/meds.dart' show MedLineTile;
import 'ask_row.dart';
import 'breathe_sheet.dart';
import 'fun.dart';
import 'health_sheet.dart';
import '../health/ranges.dart' show levelLabel;
import 'amount_log.dart' show showAmountLogSheet;
import 'alert_mode.dart' show AlertBadge;
import 'details_sheet.dart' show DetailsRow, hasDetails, openDetails;
import '../routine/study.dart' show isStudyItem, studyFocusFor;
import 'item_sheet.dart';
import 'message_sheet.dart';
import 'move_sheet.dart';
import 'night.dart' show showJournalSheet;
import 'nap.dart';
import 'sleep_now.dart' show startNapSleep;
import 'now_tag.dart';
import 'rails.dart' show CompanionLine, companionsOf;
import 'commute_sheet.dart';
import 'sudden.dart';
import 'water_sheet.dart';
import '../../core/app_sheet.dart';

/// بطاقة المهمة من دليل التصميم: مربع أيقونة، عنوان بسطر، وصف بسطر، وإجراء واحد.
/// النقر أو الضغط المطوّل يفتح الخيارات.
class ItemCard extends ConsumerWidget {
  const ItemCard({
    super.key,
    required this.item,
    required this.date,
    this.highlight = false,
    this.missedDot = false,
    this.nested = const [],
  });
  final PlanItem item;
  final Day date;
  final bool highlight;

  /// العناصر الفرعية التي تُعرض داخل هذه البطاقة الأب.
  final List<PlanItem> nested;

  /// نقطة كهرمانية في سطر الوصف (داخل ورقة «فاتت» فقط).
  final bool missedDot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final now = ref.watch(nowMinuteProvider);
    final compact = ref.watch(
      appDataProvider.select((d) => d.settings.compact),
    );
    final remind = ref.watch(
      appDataProvider.select((d) => isRemindOnly(d.settings, item)),
    );
    final isToday = date == today;
    final isFuture = date.isAfter(today);
    final i = item;
    final done = i.isDoneLike;
    final pending = i.status == ItemStatus.pending;
    final isNow = isToday && i.start <= now && now < i.end && pending;
    final upcoming = isFuture || (isToday && i.start > now && pending);
    final running = i.log?.timerRunning == true;
    final off =
        i.status == ItemStatus.skipped ||
        i.status == ItemStatus.postponed ||
        i.status == ItemStatus.notDone ||
        i.status == ItemStatus.preJoin;

    if (i.kind == ItemKind.work) return _WorkCard(item: i, date: date);
    if (isSudden(i)) return SuddenCard(item: i, date: date);
    final tag = nowTagFor(ref, date, i.key);

    final ctrl = ref.read(appDataProvider.notifier);
    Future<void> confirm() async {
      if (done) {
        await ctrl.undo(date, i.key);
        return;
      }
      if (i.track == TrackMode.start && isToday && !(i.end <= now)) {
        return running ? ctrl.pauseTimer(date, i) : ctrl.startTimer(date, i);
      }
      await ctrl.markDone(date, i);
      if (context.mounted) {
        final details = hasDetails(i);
        toast(
          context,
          'تمّت ✓ ${i.title}',
          actionLabel: details ? 'أضف تفاصيل' : 'تراجع',
          onAction: details
              ? () => openDetails(context, ref, i, date)
              : () => ctrl.undo(date, i.key),
        );
      }
    }

    // الطلعات: مقترحة ← مجدولة ← تمّت.
    final outing = i.key.startsWith('outing:');
    final stageKey = 'stage:${date.key}:${i.key}';
    final outingCfg = outing
        ? ref.watch(
            appDataProvider.select(
              (d) => d.contacts.outing(
                OutingKind.values.byName(i.key.substring(7)),
              ),
            ),
          )
        : null;
    final scheduled =
        !outing ||
        !outingCfg!.suggested ||
        ref.watch(
          appDataProvider.select((d) => d.meta[stageKey] == 'scheduled'),
        );
    final healthKind = healthKindOf(i);
    final healthLog = healthKind == null
        ? null
        : ref.watch(
            appDataProvider.select((d) => d.logs[recordKey(date, i.key)]),
          );
    final healthLevel = healthKind == null
        ? null
        : levelOfLog(
            healthKind,
            healthLog,
            rangeContextOf(ref.read(appDataProvider)),
          );
    final reading = healthKind == null
        ? null
        : [
            ?readingText(healthKind, healthLog),
            if (healthLevel != null) levelLabel(healthKind, healthLevel),
          ].join(' · ').ifEmptyNull;
    // المذاكرة: مادة الجلسة، أو مراجعة الاختبار القريب.
    final studyFocus = isStudyItem(i) && !off
        ? studyFocusFor(
            ref.read(engineProvider),
            ref.read(appDataProvider),
            i,
            date,
          )?.text
        : null;
    final meta = <String>[
      if (outing && !done && !off) scheduled ? 'مجدولة' : 'مقترحة',
      ?reading,
      fmtRange(i.start, i.end % minutesPerDay),
      ?studyFocus,
      if (i.iqamaAt case final iq?) 'الإقامة ${fmtTime(iq)}',
      if (i.duration >= 10 && i.kind != ItemKind.prayer)
        fmtDurShort(i.duration),
      if (off) statusLabel(i, isToday: isToday, now: now),
      if (!off &&
          reading == null &&
          i.subtitle != null &&
          i.subtitle!.isNotEmpty &&
          !_isDraft(i))
        nums(i.subtitle),
      if (i.pagesFrom != null && i.kind == ItemKind.quran)
        'وردك ${nums(i.pagesTo! - i.pagesFrom! + 1)} صفحات',
      if (i.track == TrackMode.auto && i.counted && !done && !off && !isFuture)
        'تُحسب تلقائيًا',
      if (i.partner) 'للعلم',
    ].join(' · ');

    // الإجراء الواحد.
    Widget? action;
    final canCheck =
        !isFuture &&
        !off &&
        !remind &&
        i.track != TrackMode.auto &&
        (done || !upcoming || !i.fixed);
    final contact =
        i.kind == ItemKind.contact &&
        i.icon != 'gift' &&
        i.icon != 'visit' &&
        i.icon != 'love';
    if (outing && !scheduled && !done && !off) {
      action = SmallButton(
        label: 'ثبّتها',
        primary: true,
        onTap: () async {
          await ctrl.setMeta(stageKey, 'scheduled');
          if (context.mounted) {
            toast(context, 'ثبّتنا ${i.title} ${fmtTime(i.start)}');
          }
        },
      );
    } else if (contact &&
        !done &&
        !isFuture &&
        (!off || i.status == ItemStatus.preJoin)) {
      final people = ref.watch(appDataProvider.select((d) => d.people));
      // بطاقة مدمجة (أمي وأبوي): نسأل مين قبل الاتصال.
      final ids = i.key.startsWith('contact:') && i.key.contains('+')
          ? i.key.substring(8).split('+')
          : [i.personId];
      final group = [for (final id in ids) ...people.where((p) => p.id == id)];
      final call = i.icon == 'call';
      action = SmallButton(
        label: call ? 'اتصل' : 'أرسل',
        primary: true,
        onTap: () async {
          if (!call) return showMessageSheet(context, ref, i, date);
          final person = group.length > 1
              ? await pickPerson(context, group)
              : group.firstOrNull;
          if (group.length > 1 && person == null) return;
          final ok =
              person != null &&
              await openContact(
                person,
                call: call,
                draft: call ? null : i.subtitle,
              );
          if (!context.mounted) return;
          if (!ok) {
            toast(
              context,
              'أضف رقم ${person?.name ?? 'الشخص'} من روتيني › التواصل مع الناس',
            );
            return;
          }
          toast(
            context,
            call ? 'إذا خلّصت المكالمة سجّلها' : 'المسودة جاهزة، أرسلها بنفسك',
            actionLabel: 'تمّ',
            onAction: () => ctrl.markDone(date, i),
          );
        },
      );
    } else if (i.kind == ItemKind.contact &&
        i.icon == 'gift' &&
        i.personId != null &&
        !done &&
        !isFuture &&
        (!off || i.status == ItemStatus.preJoin)) {
      action = SmallButton(
        label: 'هنّئ',
        primary: true,
        onTap: () => showMessageSheet(context, ref, i, date),
      );
    } else if (healthKind != null &&
        healthKind.hasReading &&
        !done &&
        !isFuture &&
        !off) {
      action = SmallButton(
        label: 'سجّل',
        primary: true,
        onTap: () => logReading(context, ref, i, date),
      );
    } else if (i.kind == ItemKind.savings && !done && !isFuture && !off) {
      action = SmallButton(
        label: 'تم الادخار',
        primary: true,
        onTap: () => logSavingFromCard(context, ref, i, date),
      );
    } else if (canCheck &&
        i.track == TrackMode.start &&
        !done &&
        isToday &&
        i.end > now &&
        (i.log?.timerAccumSeconds ?? 0) == 0 &&
        !running) {
      // المهام المؤقتة: «ابدأ» ثم «انتهيت»، والتطبيق يسجل المدة الفعلية.
      action = SmallButton(
        label: isNap(i) ? 'نمت' : 'ابدأ',
        primary: true,
        onTap: isNap(i)
            ? () async {
                await startNapSleep(ref, date, i);
                if (context.mounted) await context.push('/night');
              }
            : () => ctrl.startTimer(date, i),
      );
    } else if (canCheck) {
      action = CheckCircle(
        checked: done,
        icon: i.track == TrackMode.start && !done && isToday && i.end > now
            ? (running ? Icons.pause : Icons.play_arrow)
            : null,
        label: done ? 'ألغِ إنجاز ${i.title}' : 'تمّت ${i.title}',
        onTap: confirm,
      );
    }

    final fun = isFun(i) && !done;
    // الصلاة بلونها: الأيقونة وحافة البطاقة بس، والخلفية عادية.
    final prayer = i.kind == ItemKind.prayer;
    final iconBg = switch (i.icon) {
      _ when prayer => c.prayerSoft,
      'gift' => c.amberSoft,
      _ when fun => funSoft(context),
      _ => done ? c.card : c.sunk,
    };
    final iconFg = switch (i.icon) {
      _ when prayer => done ? c.prayer.withValues(alpha: .6) : c.prayer,
      'gift' => c.amber,
      _ when fun => funColor(context),
      _ => done ? c.muted : c.ink2,
    };

    var border = c.line;
    var borderW = 1.0;
    // «الحين»: إطار مرجاني على العنصر الجاري، رئيسي أو فرعي.
    if ((isNow || running || tag?.state == NowState.magnet) && !done) {
      border = isNow ? c.now : c.accent;
      borderW = 2;
    }
    // داخل وقته وقد أكدته (مثل صلاة الجمعة وأنت في المسجد): يبقى مميّز
    // بإطار مرجاني و«أنت هنا»، عشان تعرف وين أنت من يومك.
    final hereDone = done && tag?.state == NowState.inside;
    if (hereDone) {
      border = c.now;
      borderW = 2;
    }
    if (highlight) {
      border = c.accent;
      borderW = 2;
    }

    final draftLine = _isDraft(i) && !done && !isFuture;
    // البطاقة تسأل في وقتها، وتسأل بلطف بعده إذا ما رد عليها.
    final simple = action is CheckCircle && i.track != TrackMode.start;
    final late = isToday && pending && i.end <= now && i.counted;
    // القيلولة ما تنحسب في الإنجاز، بس نسأل عنها بعد وقتها.
    final napLate =
        isNap(i) &&
        isToday &&
        pending &&
        i.end <= now &&
        (i.log?.timerAccumSeconds ?? 0) == 0 &&
        !running;
    final ask = (simple && pending && !done && (isNow || late)) || napLate;
    final remindNow = remind && isNow && i.kind == ItemKind.meal;

    // ركن البطاقة: كيف ننبّهك (جرس، منبّه، بدون). للي لها تنبيه بس.
    final badge =
        !done &&
        !date.isBefore(today) &&
        !(isToday && i.start <= now) &&
        AlertBadge.shows(ref, i, date);

    // السحب: يمين «تمّ»، يسار «أجّل» (لليوم بس، وللي ما تحتاج تفاصيل).
    final swipeDone =
        isToday &&
        canCheck &&
        !done &&
        !contact &&
        healthKind == null &&
        !outing &&
        i.track != TrackMode.start &&
        nested.isEmpty;
    final swipeLater =
        isToday &&
        !done &&
        !off &&
        i.kind != ItemKind.prayer &&
        (!i.fixed || i.oneOffId != null);
    return SwipeCard(
      id: '${date.key}|${i.key}',
      onDone: swipeDone
          ? () async {
              await ctrl.markDone(date, i);
              if (context.mounted) {
                toast(
                  context,
                  'تمّت ✓ ${i.title}',
                  actionLabel: 'تراجع',
                  onAction: () => ctrl.undo(date, i.key),
                );
              }
            }
          : null,
      onLater: swipeLater
          ? () => showPostponeSheet(context, ref, i, date)
          : null,
      child: Semantics(
        label: '${i.title}، ${fmtRange(i.start, i.end % minutesPerDay)}',
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          opacity: off || i.partner ? .7 : 1,
          child: PrayerEdge(
            on: prayer,
            child: Stack(
              children: [
                Material(
                  color: done && !hereDone ? c.sunk : c.card,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(R.md),
                    side: BorderSide(
                      color: done && !hereDone ? Colors.transparent : border,
                      width: borderW,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => showItemSheet(context, ref, i, date),
                    onLongPress: () => showItemSheet(context, ref, i, date),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: compact ? 48 : 58,
                          ),
                          child: Padding(
                            padding: EdgeInsetsDirectional.fromSTEB(
                              compact ? 8 : 10,
                              compact ? 6 : 10,
                              badge ? 22 : 8,
                              compact ? 6 : 10,
                            ),
                            child: LayoutBuilder(
                              builder: (context, box) => Row(
                                children: [
                                  IconSquare(
                                    iconFor(i.icon),
                                    bg: iconBg,
                                    fg: iconFg,
                                    size: compact ? 30 : 34,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          i.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: T.cardTitle.copyWith(
                                            color: done || off
                                                ? c.muted
                                                : c.ink,
                                            decoration:
                                                i.status == ItemStatus.skipped
                                                ? TextDecoration.lineThrough
                                                : null,
                                          ),
                                        ),
                                        Row(
                                          children: [
                                            if (missedDot) ...[
                                              Container(
                                                width: 6,
                                                height: 6,
                                                decoration: BoxDecoration(
                                                  color: c.amber,
                                                  shape: BoxShape.circle,
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                            ],
                                            Expanded(
                                              child: Text(
                                                meta,
                                                // فكرة الهدية تنكتب كاملة في سطرين.
                                                maxLines: i.icon == 'gift'
                                                    ? 3
                                                    : 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: T.meta.copyWith(
                                                  color: c.muted,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  // في الإطار الضيق (مع الأشرطة الجانبية) نشيل شارة الوقت.
                                  // «أنت هنا» في ركن البطاقة فوق زرها.
                                  if (tag != null &&
                                      (tag.state == NowState.inside ||
                                          box.maxWidth >= 240)) ...[
                                    const SizedBox(width: 6),
                                    Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        NowTagPill(target: tag),
                                        if (action != null) ...[
                                          const SizedBox(height: 6),
                                          action,
                                        ],
                                      ],
                                    ),
                                  ] else if (action != null) ...[
                                    const SizedBox(width: 6),
                                    action,
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (tag?.state == NowState.inside && i.end > i.start)
                          LinearProgressIndicator(
                            value: ((now - i.start) / (i.end - i.start)).clamp(
                              0,
                              1,
                            ),
                            minHeight: 3,
                            backgroundColor: c.nowSoft,
                            color: c.now,
                          ),
                        for (final cp in companionsOf(
                          ref.watch(dayPlanProvider(date)),
                          i,
                        ))
                          CompanionLine(
                            item: cp,
                            onTap: () => showItemSheet(context, ref, cp, date),
                          ),
                        if (ask)
                          AskRow(
                            item: i,
                            date: date,
                            late: (late || napLate) && !isNow,
                          ),
                        if (remindNow)
                          RemindLine(text: askQuestion(i, late: false)),
                        if (draftLine)
                          _DraftLine(
                            text: i.subtitle!,
                            onTap: i.personId == null
                                ? null
                                : () => showMessageSheet(context, ref, i, date),
                          ),
                        if (i.key.startsWith('contact:') &&
                            !i.key.contains('+') &&
                            i.personId != null &&
                            !done &&
                            !isFuture &&
                            !off)
                          _SwapRow(item: i, date: date),
                        if (running ||
                            (i.log?.timerAccumSeconds ?? 0) > 0 && !done)
                          _TimerRow(item: i, date: date),
                        if (i.pagesFrom != null && !done && !isFuture && !off)
                          _PagesRow(item: i, date: date),
                        if (i.subs.isNotEmpty)
                          _Subs(item: i, date: date, enabled: !isFuture),
                        // «تمّ» أولًا، والتفاصيل بعدين: «+ أضف تفاصيل» أو ملخصها.
                        if (done && hasDetails(i) && !remind && !off)
                          DetailsRow(item: i, date: date),
                        if (nested.isNotEmpty)
                          Padding(
                            padding: const EdgeInsetsDirectional.fromSTEB(
                              22,
                              0,
                              8,
                              8,
                            ),
                            child: ChildItems(items: nested, date: date),
                          ),
                      ],
                    ),
                  ),
                ),
                if (badge)
                  PositionedDirectional(
                    top: compact ? 5 : 7,
                    end: 6,
                    child: AlertBadge(item: i, date: date),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static bool _isDraft(PlanItem i) =>
      i.kind == ItemKind.contact && i.icon == 'message';
}

/// «خلّها رسالة / زيارة»: تبديل طريقة التواصل لليوم من البطاقة نفسها.
class _SwapRow extends ConsumerWidget {
  const _SwapRow({required this.item, required this.date});
  final PlanItem item;
  final Day date;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final person = ref
        .watch(appDataProvider.select((d) => d.people))
        .where((p) => p.id == item.personId)
        .firstOrNull;
    if (person == null) return const SizedBox.shrink();
    final cur = switch (item.icon) {
      'call' => ContactWay.call,
      'visit' => ContactWay.visit,
      _ => ContactWay.message,
    };
    final others = [
      for (final w in ContactWay.values)
        if (w != cur && person.waysOrLegacy.contains(w)) w,
    ];
    if (others.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(54, 0, 10, 10),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final w in others)
            SmallButton(
              label: 'خلّها ${w.label}',
              icon: switch (w) {
                ContactWay.call => Icons.call_outlined,
                ContactWay.message => Icons.chat_outlined,
                ContactWay.visit => Icons.home_outlined,
              },
              onTap: () => ref
                  .read(appDataProvider.notifier)
                  .swapContactWay(date, item.key, w),
            ),
        ],
      ),
    );
  }
}

/// دائرة التأكيد ٣٠: إطار، وتمتلئ بالأخضر عند الإنجاز.
class CheckCircle extends StatelessWidget {
  const CheckCircle({
    super.key,
    required this.checked,
    required this.onTap,
    required this.label,
    this.icon,
    this.size = 30,
  });
  final bool checked;
  final VoidCallback? onTap;
  final String label;
  final IconData? icon;
  final double size;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      checked: checked,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(7),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: checked ? c.good : Colors.transparent,
              shape: BoxShape.circle,
              border: Border.all(
                color: checked ? c.good : c.lineStrong,
                width: 1.5,
              ),
            ),
            child: checked
                // الصح يطلع بنطّة صغيرة (تقف مع «تقليل الحركة»).
                ? TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration:
                        MediaQuery.maybeDisableAnimationsOf(context) ?? false
                        ? Duration.zero
                        : const Duration(milliseconds: 320),
                    curve: Curves.elasticOut,
                    builder: (_, v, child) =>
                        Transform.scale(scale: v, child: child),
                    child: Icon(Icons.check, size: size * .55, color: c.card),
                  )
                : (icon == null
                      ? null
                      : Icon(icon, size: size * .55, color: c.accent)),
          ),
        ),
      ),
    );
  }
}

/// سطر المسودة داخل بطاقة الرسالة.
class _DraftLine extends StatelessWidget {
  const _DraftLine({required this.text, this.onTap});
  final String text;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      child: Material(
        color: c.sunk,
        borderRadius: BorderRadius.circular(R.sm),
        child: InkWell(
          borderRadius: BorderRadius.circular(R.sm),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '«$text»',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: T.meta.copyWith(color: c.ink2, fontSize: 13),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'ما نرسل شي عنك. اختر الرسالة وأرسلها بنفسك.',
                        style: T.micro.copyWith(color: c.muted),
                      ),
                    ),
                    if (onTap != null)
                      Text(
                        'اختر وأرسل',
                        style: T.micro.copyWith(
                          color: c.accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// العناصر الفرعية تحت بطاقة أب: خط رأسي يربطها، وكل عنصر بوقته وتأكيده.
class ChildItems extends StatelessWidget {
  const ChildItems({super.key, required this.items, required this.date});
  final List<PlanItem> items;
  final Day date;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsetsDirectional.only(start: 12),
      decoration: BoxDecoration(
        border: BorderDirectional(
          start: BorderSide(color: c.lineStrong, width: 2),
        ),
      ),
      child: Column(
        children: [for (final i in items) ChildItemRow(item: i, date: date)],
      ),
    );
  }
}

class ChildItemRow extends ConsumerWidget {
  const ChildItemRow({super.key, required this.item, required this.date});
  final PlanItem item;
  final Day date;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final i = item;
    final today = ref.watch(todayProvider);
    final now = ref.watch(nowMinuteProvider);
    final isFuture = date.isAfter(today);
    final done = i.isDoneLike;
    final isNow =
        date == today &&
        i.start <= now &&
        now < i.end &&
        i.status == ItemStatus.pending;
    final ctrl = ref.read(appDataProvider.notifier);
    final canCheck = !isFuture && i.track != TrackMode.auto;
    return Container(
      margin: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        color: done ? Colors.transparent : c.sunk,
        borderRadius: BorderRadius.circular(R.sm),
        border: isNow ? Border.all(color: c.accent, width: 1.5) : null,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(R.sm),
        onTap: () => showItemSheet(context, ref, i, date),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(10, 2, 0, 2),
          child: Row(
            children: [
              Icon(
                iconFor(i.icon),
                size: 18,
                color: i.kind == ItemKind.prayer
                    ? c.prayer.withValues(alpha: done ? .6 : 1)
                    : (done ? c.muted : c.ink2),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      i.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.label.copyWith(
                        fontSize: 13.5,
                        color: done ? c.muted : c.ink,
                        decoration: done ? TextDecoration.lineThrough : null,
                        decorationColor: c.muted,
                      ),
                    ),
                    Text(
                      fmtRange(i.start, i.end % minutesPerDay),
                      style: T.micro.copyWith(
                        color: c.muted,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              if (canCheck)
                CheckCircle(
                  size: 24,
                  checked: done,
                  label: done ? 'ألغِ ${i.title}' : 'تمّت ${i.title}',
                  onTap: () =>
                      done ? ctrl.undo(date, i.key) : ctrl.markDone(date, i),
                )
              else
                const SizedBox(height: 38),
            ],
          ),
        ),
      ),
    );
  }
}

/// البنود الفرعية داخل البطاقة (السنن الرواتب).
class _Subs extends ConsumerWidget {
  const _Subs({required this.item, required this.date, required this.enabled});
  final PlanItem item;
  final Day date;
  final bool enabled;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final ctrl = ref.read(appDataProvider.notifier);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(54, 0, 8, 8),
      child: Column(
        children: [
          for (final s in item.subs)
            Container(
              margin: const EdgeInsets.only(top: 4),
              padding: const EdgeInsetsDirectional.fromSTEB(10, 0, 0, 0),
              decoration: BoxDecoration(
                color: c.sunk,
                borderRadius: BorderRadius.circular(R.sm),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: s.title,
                            style: T.label.copyWith(
                              fontSize: 13,
                              color: s.done ? c.muted : c.ink,
                            ),
                          ),
                          TextSpan(
                            text: '  ${nums(s.detail)}',
                            style: T.micro.copyWith(color: c.muted),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (enabled)
                    CheckCircle(
                      size: 22,
                      checked: s.done,
                      label: s.done ? 'ألغِ ${s.title}' : 'تمّت ${s.title}',
                      onTap: () => ctrl.toggleLine(date, s.key, !s.done),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// ابدأ / أوقف مؤقتًا / أنهِ.
class _TimerRow extends ConsumerStatefulWidget {
  const _TimerRow({required this.item, required this.date});
  final PlanItem item;
  final Day date;
  @override
  ConsumerState<_TimerRow> createState() => _TimerRowState();
}

class _TimerRowState extends ConsumerState<_TimerRow> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || widget.item.log?.timerRunning != true) return;
      setState(() {});
      // خلص الوقت المخطط وهو ما ضغط «انتهيت»: ننهيه ونسأله كم أخذ فعلًا.
      final l = widget.item.log!;
      final secs =
          l.timerAccumSeconds +
          (DateTime.now().millisecondsSinceEpoch - l.timerStartedAt!) ~/ 1000;
      if (secs >= widget.item.duration * 60) {
        ref.read(appDataProvider.notifier).autoEndTimers();
      }
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final l = widget.item.log!;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final secs =
        l.timerAccumSeconds +
        (l.timerRunning ? (nowMs - l.timerStartedAt!) ~/ 1000 : 0);
    final target = widget.item.duration * 60;
    final mm = (secs ~/ 60).toString().padLeft(2, '0');
    final ss = (secs % 60).toString().padLeft(2, '0');
    final ctrl = ref.read(appDataProvider.notifier);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (secs / target).clamp(0, 1),
              minHeight: 4,
              backgroundColor: c.sunk,
              color: c.accent,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                nums('$mm:$ss'),
                style: T.section.copyWith(fontWeight: FontWeight.w500),
              ),
              Text(
                ' من ${fmtDuration(widget.item.duration)}',
                style: T.meta.copyWith(color: c.muted),
              ),
              const Spacer(),
              if (!isNap(widget.item)) ...[
                SmallButton(
                  label: l.timerRunning ? 'وقفة' : 'كمّل',
                  onTap: () => l.timerRunning
                      ? ctrl.pauseTimer(widget.date, widget.item)
                      : ctrl.startTimer(widget.date, widget.item),
                ),
                const SizedBox(width: 6),
              ],
              SmallButton(
                label: isNap(widget.item) ? 'صحيت' : 'تمّ',
                primary: true,
                onTap: () => ctrl.finishTimer(widget.date, widget.item),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PagesRow extends ConsumerWidget {
  const _PagesRow({required this.item, required this.date});
  final PlanItem item;
  final Day date;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(54, 0, 10, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              nums(
                'من صفحة ${item.pagesFrom} إلى ${item.pagesTo}${item.book == null ? '' : ' · ${item.book}'}',
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: T.meta.copyWith(color: c.ink2),
            ),
          ),
          SmallButton(
            label: 'سجّل تقدمي',
            onTap: () => showAmountLogSheet(context, ref, item, date),
          ),
        ],
      ),
    );
  }
}

/// فترة ثابتة (الدوام): شريط الفترات مع الاستراحة وموضع الآن.
class _WorkCard extends ConsumerWidget {
  const _WorkCard({required this.item, required this.date});
  final PlanItem item;
  final Day date;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final b = item.workBreak;
    final today = ref.watch(todayProvider);
    final now = ref.watch(nowMinuteProvider);
    final s = item.start, e = item.end;
    final total = (e - s).clamp(1, 24 * 60);
    final inside = date == today && now >= s && now < e;
    Widget seg(int from, int to, {bool gap = false}) => Expanded(
      flex: (to - from).clamp(1, 24 * 60),
      child: Container(color: gap ? c.sunk : c.accent.withValues(alpha: .55)),
    );
    return Material(
      color: c.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(R.md),
        side: BorderSide(
          color: inside ? c.accent : c.line,
          width: inside ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => showItemSheet(context, ref, item, date),
        onLongPress: () => showItemSheet(context, ref, item, date),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(10, 10, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconSquare(iconFor('work')),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: T.cardTitle,
                        ),
                        Text(
                          [
                            fmtRange(s, e % minutesPerDay),
                            if (item.subtitle == 'ذيل وردية أمس')
                              item.subtitle!,
                            if (item.estimated) 'تقديري',
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: T.meta.copyWith(color: c.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (context, cons) => Stack(
                  clipBehavior: Clip.none,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: SizedBox(
                        height: 6,
                        child: Row(
                          children: b == null
                              ? [seg(s, e)]
                              : [
                                  seg(s, b.start),
                                  seg(b.start, b.end, gap: true),
                                  seg(b.end, e),
                                ],
                        ),
                      ),
                    ),
                    if (inside)
                      PositionedDirectional(
                        start: cons.maxWidth * (now - s) / total - 1.5,
                        top: -4,
                        child: Container(
                          width: 3,
                          height: 14,
                          decoration: BoxDecoration(
                            color: c.accent,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (b != null) ...[
                const SizedBox(height: 6),
                Text(
                  'الاستراحة ${fmtRange(b.start, b.end)} · وقت متاح',
                  style: T.micro.copyWith(color: c.accent),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// الخطوط الخفيفة بين البطاقات: بلا أزرار. خط الماء يفتح ورقة الماء.
class ReminderLineTile extends ConsumerWidget {
  const ReminderLineTile({
    super.key,
    required this.line,
    required this.date,
    this.showTime = true,
  });
  final ReminderLine line;
  final Day date;

  /// داخل إطار الأب الوقت في عموده، فما نكرره.
  final bool showTime;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (line.kind == LineKind.med) {
      return MedLineTile(line: line, date: date, showTime: showTime);
    }
    if (isTomorrowLine(line.key)) {
      return TomorrowLine(line: line, date: date);
    }
    final c = context.c;
    final today = ref.watch(todayProvider);
    final icon = switch (line.kind) {
      LineKind.med => 'pill',
      LineKind.water => 'water',
      LineKind.stand => 'stand',
      LineKind.breathe => 'breathe',
      LineKind.sleep => 'sleep',
      LineKind.custom => line.key == 'journal' ? 'journal' : 'bell',
      LineKind.commute => commuteIcon(commuteModeOf(line.key)),
    };
    final color = line.kind == LineKind.water ? c.water : c.muted;
    VoidCallback? onTap;
    if (!date.isAfter(today)) {
      if (line.kind == LineKind.commute) {
        onTap = () => showCommuteSheet(context, ref, date, line);
      } else if (line.key == 'journal') {
        onTap = () => showJournalSheet(context, ref, date);
      } else if (line.kind == LineKind.water) {
        onTap = () => showWaterSheet(context, ref, date);
      } else if (line.kind == LineKind.stand && !line.done) {
        onTap = () => showMoveDialog(context, ref, date, lineKey: line.key);
      } else if (line.kind == LineKind.breathe && !line.done) {
        onTap = () => showBreatheDialog(context, ref, date, lineKey: line.key);
      } else if (line.kind == LineKind.breathe ||
          line.kind == LineKind.stand ||
          line.kind == LineKind.custom) {
        onTap = () => ref
            .read(appDataProvider.notifier)
            .toggleLine(date, line.key, !line.done);
      }
    }
    return Semantics(
      button: onTap != null,
      label: '${line.title} ${fmtTime(line.minute)}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(R.sm),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Icon(
                line.done ? Icons.check : iconFor(icon),
                size: 14,
                color: line.done ? c.good : color,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      [
                        if (showTime) fmtTime(line.minute),
                        // الحركة: موضوع الجلسة («رقبة وكتف»).
                        if (line.kind == LineKind.stand &&
                            MoveTheme.fromLine(line.subtitle) != null)
                          '${line.subtitle!.startsWith('مكتبية') ? 'حركة مكتبية' : 'حركة'}: ${MoveTheme.fromLine(line.subtitle)!.label}'
                        else
                          line.title,
                        if (line.kind == LineKind.commute &&
                            (int.tryParse(line.subtitle ?? '') ?? 0) > 0)
                          fmtDuration(int.parse(line.subtitle!)),
                      ].join(' · '),
                      overflow: TextOverflow.ellipsis,
                      style: T.micro.copyWith(
                        color: line.done ? c.muted : c.ink2,
                        fontWeight: FontWeight.w400,
                        decoration: line.done
                            ? TextDecoration.lineThrough
                            : null,
                        decorationColor: c.muted,
                      ),
                    ),
                    // الطريق يتداخل مع شي ثابت (مثل «توصيل (دورك)»): ننبّه.
                    if (line.kind == LineKind.commute && !line.done)
                      Builder(
                        builder: (_) {
                          final dur = int.tryParse(line.subtitle ?? '') ?? 0;
                          final hit = ref
                              .watch(dayPlanProvider(date))
                              .items
                              .where(
                                (i) =>
                                    i.fixed &&
                                    i.kind != ItemKind.work &&
                                    i.start < line.minute + dur &&
                                    i.end > line.minute,
                              )
                              .firstOrNull;
                          if (dur == 0 || hit == null) {
                            return const SizedBox.shrink();
                          }
                          return Text(
                            nums(
                              'يتداخل مع «${hit.title}» (${fmtRange(hit.start, hit.end % minutesPerDay)})',
                            ),
                            maxLines: 2,
                            style: T.micro.copyWith(
                              color: c.warn,
                              fontWeight: FontWeight.w600,
                            ),
                          );
                        },
                      ),
                    // اقتراح الطريق بسطر لحاله عشان ما ينقص.
                    if (line.kind == LineKind.commute &&
                        !line.done &&
                        commuteIdea(commuteModeOf(line.key), date).isNotEmpty)
                      Text(
                        commuteIdea(commuteModeOf(line.key), date),
                        maxLines: 2,
                        style: T.micro.copyWith(
                          color: c.muted,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: _Dashes(color: c.line)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Dashes extends StatelessWidget {
  const _Dashes({required this.color});
  final Color color;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, cons) {
      final n = (cons.maxWidth / 6).floor();
      return Row(
        children: [
          for (var i = 0; i < n; i++)
            Container(
              width: 3,
              height: 1,
              margin: const EdgeInsetsDirectional.only(end: 3),
              color: color,
            ),
        ],
      );
    },
  );
}

/// «تم الادخار»: يسأل المبلغ ثم يسجّله على بطاقة يوم الراتب.
Future<void> logSavingFromCard(
  BuildContext context,
  WidgetRef ref,
  PlanItem i,
  Day date,
) async {
  final engine = ref.read(engineProvider);
  final cfg = engine
      .rulesOn(date)
      .map((r) => r.config)
      .whereType<SavingsConfig>()
      .firstOrNull;
  final currency = ref.read(appDataProvider).profile?.currency ?? 'ريال';
  final amount = await showAmountSheet(
    context,
    planned: cfg?.monthly ?? 500,
    currency: currency,
  );
  if (amount == null) return;
  final ctrl = ref.read(appDataProvider.notifier);
  await ctrl.markDone(date, i, value: amount);
  if (context.mounted) {
    toast(
      context,
      nums('سجّلنا ${fmtThousands(amount)} $currency ✓'),
      actionLabel: 'تراجع',
      onAction: () => ctrl.undo(date, i.key),
    );
  }
}

/// حافة ملوّنة على بداية البطاقة (يمين في العربي) للصلاة.
class PrayerEdge extends StatelessWidget {
  const PrayerEdge({super.key, required this.on, required this.child});
  final bool on;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!on) return child;
    return ClipRRect(
      borderRadius: BorderRadius.circular(R.md),
      child: Stack(
        children: [
          child,
          PositionedDirectional(
            start: 0,
            top: 0,
            bottom: 0,
            width: 3,
            child: ColoredBox(color: context.c.prayer),
          ),
        ],
      ),
    );
  }
}

extension on String {
  String? get ifEmptyNull => isEmpty ? null : this;
}

/// «مين تكلّم أول؟» للبطاقة المدمجة.
Future<Person?> pickPerson(BuildContext context, List<Person> people) =>
    showAppSheet<Person>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final p in people)
              ListTile(
                leading: const Icon(Icons.call_outlined),
                title: Text(p.name),
                onTap: () => Navigator.pop(ctx, p),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

/// بطاقة تنسحب: الإصبع لليمين = «تمّ» (أخضر)، لليسار = «أجّل».
/// البطاقة ترجع مكانها، والحالة تتغير من الإجراء نفسه.
class SwipeCard extends ConsumerWidget {
  const SwipeCard({
    super.key,
    required this.id,
    required this.child,
    this.onDone,
    this.onLater,
  });
  final String id;
  final Widget child;
  final Future<void> Function()? onDone;
  final Future<void> Function()? onLater;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (onDone == null && onLater == null) return child;
    final c = context.c;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    // في العربي «من البداية للنهاية» = الإصبع يمشي لليسار.
    final right = rtl
        ? DismissDirection.endToStart
        : DismissDirection.startToEnd;
    final left = rtl
        ? DismissDirection.startToEnd
        : DismissDirection.endToStart;
    Widget bg(Color bg, Color fg, IconData icon, String label, bool atLeft) =>
        Container(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(R.md),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          alignment: atLeft ? Alignment.centerLeft : Alignment.centerRight,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: fg, size: 22),
              const SizedBox(width: 6),
              Text(label, style: T.label.copyWith(color: fg)),
            ],
          ),
        );
    final doneBg = bg(c.good, Colors.white, Icons.check, 'تمّ', true);
    final laterBg = bg(
      c.accentSoft,
      c.accent,
      Icons.schedule_send_outlined,
      'أجّل',
      false,
    );
    final dir = onDone != null && onLater != null
        ? DismissDirection.horizontal
        : onDone != null
        ? right
        : left;
    // background = startToEnd، secondaryBackground = endToStart.
    final startBg = right == DismissDirection.startToEnd ? doneBg : laterBg;
    final endBg = right == DismissDirection.startToEnd ? laterBg : doneBg;
    return Dismissible(
      key: ValueKey('swipe|$id'),
      direction: dir,
      dismissThresholds: const {
        DismissDirection.startToEnd: .3,
        DismissDirection.endToStart: .3,
      },
      background:
          dir == DismissDirection.horizontal ||
              dir == DismissDirection.startToEnd
          ? startBg
          : endBg,
      secondaryBackground: dir == DismissDirection.horizontal ? endBg : null,
      confirmDismiss: (d) async {
        if (ref.read(appDataProvider).settings.haptics) Fx.tap();
        if (d == right) {
          await onDone?.call();
        } else {
          await onLater?.call();
        }
        return false;
      },
      child: child,
    );
  }
}

/// «بكرة: زواج خالد»: سطر ملوّن بعد العشاء لموعد مهم بكرة.
/// الضغط يفتح بكرة، و✕ يسكّره.
class TomorrowLine extends ConsumerWidget {
  const TomorrowLine({super.key, required this.line, required this.date});
  final ReminderLine line;
  final Day date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final fg = c.accent;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(R.md),
          onTap: () => ref.read(selectedDayProvider.notifier).set(date.add(1)),
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(R.md),
              border: Border.all(color: fg.withValues(alpha: .45)),
              gradient: LinearGradient(
                begin: AlignmentDirectional.centerStart,
                end: AlignmentDirectional.centerEnd,
                colors: [c.accentSoft, c.card],
              ),
            ),
            padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 4, 8),
            child: Row(
              children: [
                Icon(Icons.event_outlined, size: 18, color: fg),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        line.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: T.label.copyWith(
                          color: fg,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if ((line.subtitle ?? '').isNotEmpty)
                        Text(
                          nums(line.subtitle!),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: T.micro.copyWith(
                            color: c.muted,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'سكّر',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.close, size: 18, color: c.muted),
                  onPressed: () => ref
                      .read(appDataProvider.notifier)
                      .toggleLine(date, line.key, true),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
