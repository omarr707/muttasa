import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../services/badge.dart' show badgeKey, badgeOn;
import '../../services/backend.dart' show telemetryOffKey;
import 'feedback_sheet.dart';
import '../../core/pickers.dart';
import '../../core/setting_row.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/defaults.dart';
import '../../services/backup.dart';
import '../../services/cloud/cloud.dart';
import '../../services/location.dart';
import '../../services/notifications.dart';
import '../../state/providers.dart';
import '../routine/labels.dart';
import '../routine/preview.dart';
import '../routine/rule_editors.dart';
import 'outings_screen.dart';
import 'plus_page.dart';
import 'profile_screen.dart' show confirmSignOut;
import '../../services/plus.dart' show plusUnlockedProvider, testersFree;
import 'season_screens.dart';
import '../../core/app_sheet.dart';

void pushPage(BuildContext context, Widget page) {
  // شريط «تراجع» يخص الصفحة اللي قبل؛ ما يلحقك للصفحة الجديدة.
  ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
}

/// صفحة فرعية بعنوان وقائمة.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.title, required this.children});
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: children,
      ),
    ),
  );
}

/// «الإعدادات» (من أيقونة ⚙︎ فوق): أربع مجموعات بدل قائمة طويلة.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(appDataProvider);
    final p = data.profile;
    if (p == null) return const SizedBox.shrink();
    final s = data.settings;
    final ctrl = ref.read(appDataProvider.notifier);
    final defaults = ref.watch(defaultsProvider);
    final work = ref
        .watch(engineProvider)
        .rulesOn(ref.watch(todayProvider))
        .where((r) => r.config is WorkConfig)
        .firstOrNull;
    final contacts = data.contacts;

    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          children: [
            SettingsGroup(
              title: 'يومك',
              children: [
                SettingsRow(
                  icon: Icons.location_on_outlined,
                  title: 'المدينة',
                  value: p.city,
                  onTap: () => pickCity(context, ref, defaults, p),
                ),
                SettingsRow(
                  icon: Icons.schedule,
                  title: 'النوم والدوام',
                  value: work == null
                      ? fmtRange(p.wake, p.sleep)
                      : '${fmtRange(p.wake, p.sleep)} · دوام',
                  onTap: () => pushPage(context, const SleepWorkPage()),
                ),
                if (p.islam)
                  SettingsRow(
                    icon: Icons.mosque_outlined,
                    title: 'أوقات الصلاة',
                    value: p.calcMethod.label,
                    onTap: () => pushPage(context, const PrayerTimesPage()),
                  ),
              ],
            ),
            SettingsGroup(
              title: 'المواسم والأوضاع',
              children: [
                if (p.islam)
                  SettingsRow(
                    icon: Icons.nightlight_outlined,
                    title: 'رمضان والعيد',
                    value: s.season.fasting.label,
                    onTap: () => pushPage(context, const RamadanPage()),
                  ),
                SettingsRow(
                  icon: Icons.luggage_outlined,
                  title: 'الإجازة والسفر والإيقاف',
                  value: _modeValue(data.modes, ref.watch(todayProvider)),
                  onTap: () => pushPage(context, const ModesPage()),
                ),
                SettingsRow(
                  icon: Icons.calendar_month_outlined,
                  title: 'التقويمات',
                  value: data.calendar.linked
                      ? '${nums(data.calendar.calendars.length)} مربوط'
                      : 'غير مربوط',
                  onTap: () => pushPage(context, const CalendarsPage()),
                ),
              ],
            ),
            SettingsGroup(
              title: 'الإضافات',
              children: [
                SettingsRow(
                  icon: Icons.local_cafe_outlined,
                  title: 'الطلعات',
                  subtitle: outingsSummary(contacts),
                  onTap: () => pushPage(context, const OutingsPage()),
                ),
                SettingsRow(
                  icon: Icons.auto_stories_outlined,
                  title: 'المحتوى الديني',
                  subtitle: 'الأذكار، القرآن، الجمعة',
                  toggle: p.islam,
                  onToggle: (v) => ctrl.updateProfile(
                    p.copyWith(religion: v ? Religion.islam : Religion.none),
                  ),
                ),
                for (final k in const ['health', 'mother'])
                  _PackRow(packKey: k),
                SettingsRow(
                  icon: Icons.track_changes,
                  title: 'الأهداف',
                  toggle: s.goalsEnabled,
                  onToggle: (v) =>
                      ctrl.updateSettings(s.copyWith(goalsEnabled: v)),
                ),
              ],
            ),
            SettingsGroup(
              title: 'التنبيهات والمظهر',
              children: [
                SettingsRow(
                  icon: Icons.notifications_none,
                  title: 'التنبيهات',
                  value: s.leadMinutes == 0
                      ? 'في الوقت'
                      : 'قبل المهمة بـ ${nums(s.leadMinutes)} د',
                  onTap: () => pushPage(context, const NotificationsPage()),
                ),
                SettingsRow(
                  icon: Icons.palette_outlined,
                  title: 'المظهر',
                  value: '${s.theme.label} · خط ${s.fontSize.label}',
                  onTap: () => pushPage(context, const AppearancePage()),
                ),
              ],
            ),
            SettingsGroup(
              title: 'بياناتك',
              children: [
                // الاسم والصورة والحساب وبلس مكانها «ملفي» (مكان واحد لكل شي).
                SettingsRow(
                  icon: Icons.person_outline,
                  title: 'ملفي وحسابك',
                  subtitle: [
                    if (p.name.isNotEmpty) p.name,
                    ref.watch(cloudProvider).signedIn
                        ? 'متصل: ${ref.watch(cloudProvider).email ?? 'حسابك'}'
                        : 'بدون حساب',
                  ].join(' · '),
                  onTap: () => context.push('/profile'),
                ),
                // الاشتراك يبان في الإعدادات بعد (المكان اللي يدوّر فيه الناس).
                SettingsRow(
                  icon: Icons.workspace_premium_outlined,
                  title: 'مُتَّسَع بلس',
                  subtitle: testersFree
                      ? 'الاشتراك · مفتوح لك كمختبر'
                      : 'الاشتراك والباقات',
                  onTap: () => pushPage(context, const PlusPage()),
                ),
                SettingsRow(
                  icon: Icons.lock_outline,
                  title: 'النسخ الاحتياطي والخصوصية',
                  subtitle: 'تصدير واسترجاع بملف، وبياناتك مشفّرة على جهازك',
                  onTap: () => pushPage(context, const DataPage()),
                ),
              ],
            ),
            SettingsGroup(
              children: [
                SettingsRow(
                  icon: Icons.feedback_outlined,
                  title: 'أرسل ملاحظة',
                  subtitle: 'فكرة، مشكلة، أو شي ما فهمته',
                  onTap: () => showFeedbackSheet(context, ref),
                ),
                const MyFeedbackRow(),
              ],
            ),
            if (ref.watch(cloudProvider).signedIn)
              SettingsGroup(
                children: [
                  SettingsRow(
                    icon: Icons.logout,
                    title: 'تسجيل الخروج',
                    subtitle: 'بياناتك تبقى على هذا الجهاز',
                    onTap: () => confirmSignOut(context, ref),
                  ),
                ],
              ),
            const SizedBox(height: 16),
            Center(
              child: Text(
                'مُتَّسَع ${nums(appVersion)}',
                style: T.micro.copyWith(color: context.c.muted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _modeValue(List<LifeMode> modes, Day today) {
  final now = modes.where((m) => m.covers(today)).firstOrNull;
  if (now != null) return '${now.kind.label} الآن';
  final next = modes.where((m) => m.from.isAfter(today)).firstOrNull;
  if (next != null) return '${next.kind.label} ${fmtDayShort(next.from)}';
  return 'لا شيء';
}

/// النوم والدوام.
class SleepWorkPage extends ConsumerWidget {
  const SleepWorkPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(appDataProvider.select((d) => d.profile))!;
    final ctrl = ref.read(appDataProvider.notifier);
    final today = ref.watch(todayProvider);
    final work = ref
        .watch(engineProvider)
        .rulesOn(today, includePaused: true)
        .where((r) => r.config is WorkConfig)
        .firstOrNull;
    return SettingsPage(
      title: 'النوم والدوام',
      children: [
        SettingsGroup(
          title: 'النوم',
          children: [
            SettingsRow(
              icon: Icons.wb_twilight,
              title: 'أصحى مع الفجر',
              subtitle: 'يتحرك مع الفجر في مدينتك كل يوم',
              toggle: p.wakeFajr != null,
              onToggle: (v) => ctrl.updateProfile(
                p.copyWith(wakeFajr: () => v ? -20 : null),
              ),
            ),
            if (p.wakeFajr case final off?)
              WakeFajrRow(
                offset: off,
                onChanged: (v) =>
                    ctrl.updateProfile(p.copyWith(wakeFajr: () => v)),
              )
            else
              SettingsRow(
                icon: Icons.alarm,
                title: 'أصحى',
                value: fmtTime(p.wake),
                onTap: () async {
                  final t = await pickTime(
                    context,
                    initial: p.wake,
                    title: 'أصحى',
                  );
                  if (t != null) {
                    await ctrl.updateProfile(p.copyWith(wake: t));
                  }
                },
              ),
            SettingsRow(
              icon: Icons.bedtime_outlined,
              title: 'أنام',
              value: fmtTime(p.sleep),
              onTap: () async {
                final t = await pickTime(
                  context,
                  initial: p.sleep,
                  title: 'أنام',
                );
                if (t != null) await ctrl.updateProfile(p.copyWith(sleep: t));
              },
            ),
            Builder(
              builder: (context) {
                final e = ref.watch(engineProvider);
                final today = ref.watch(todayProvider);
                final wake = e.wakeOn(today.next);
                final bed = e.suggestedBedtime(today.next);
                final gap = (wake - p.sleep) % minutesPerDay;
                return SettingsRow(
                  icon: Icons.tips_and_updates_outlined,
                  title: 'وقت نوم مقترح ${fmtTime(bed)}',
                  subtitle: gap < 7 * 60
                      ? 'نومك الحالي ${fmtDuration(gap)} فقط. ${fmtTime(bed)} يكمل لك 7 ساعات'
                      : 'يكمل لك 7 ساعات قبل صحيانك ${fmtTime(wake)}',
                  onTap: gap < 7 * 60
                      ? () => ctrl.updateProfile(p.copyWith(sleep: bed))
                      : null,
                );
              },
            ),
          ],
        ),
        SettingsGroup(
          title: 'نمط نومك',
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: Segmented<SleepPattern>(
                values: SleepPattern.values,
                labels: [for (final v in SleepPattern.values) v.label],
                selected: p.sleepPattern,
                onChanged: (v) =>
                    ctrl.updateProfile(p.copyWith(sleepPattern: v)),
              ),
            ),
            if (p.sleepPattern == SleepPattern.shift)
              SettingsRow(
                icon: Icons.light_mode_outlined,
                title: 'نوم النهار بعد الوردية',
                subtitle: work == null
                    ? 'أضف دوامك كورديات ليلية، ونرتّب نومك بعدها'
                    : 'يبدأ بعد الوردية بنص ساعة',
                value: fmtDurShort(p.shiftSleep),
                onTap: () async {
                  final m = await _pickHours(context, p.shiftSleep);
                  if (m != null) {
                    await ctrl.updateProfile(p.copyWith(shiftSleep: m));
                  }
                },
              ),
            if (p.sleepPattern == SleepPattern.split) ...[
              SettingsRow(
                icon: Icons.nights_stay_outlined,
                title: 'أصحى بالليل',
                value: fmtTime(p.splitAt),
                onTap: () async {
                  final t = await pickTime(
                    context,
                    initial: p.splitAt,
                    title: 'أصحى بالليل',
                  );
                  if (t != null && t < 12 * 60) {
                    await ctrl.updateProfile(p.copyWith(splitAt: t));
                  }
                },
              ),
              SettingsRow(
                icon: Icons.timelapse,
                title: 'أجلس صاحي',
                value: fmtDurShort(p.splitAwake),
                onTap: () async {
                  final m = await _pickMinutes(context, p.splitAwake);
                  if (m != null) {
                    await ctrl.updateProfile(p.copyWith(splitAwake: m));
                  }
                },
              ),
            ],
          ],
        ),
        // الدوام مكانه روتيني › التزاماتي (مكان واحد)، وهنا رابط له.
        SettingsGroup(
          title: 'الدوام',
          children: [
            SettingsRow(
              icon: Icons.work_outline,
              title: work == null ? 'أضف دوامك' : 'الدوام',
              subtitle: work == null
                  ? 'من روتيني › التزاماتي'
                  : '${ruleSummary(work.config)} · يتعدّل من روتيني',
              onTap: () => context.go('/routine'),
            ),
          ],
        ),
      ],
    );
  }
}

/// أوقات الصلاة: طريقة الحساب، الإزاحة الهجرية، والسنن.
class PrayerTimesPage extends ConsumerWidget {
  const PrayerTimesPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(appDataProvider.select((d) => d.profile))!;
    final ctrl = ref.read(appDataProvider.notifier);
    final today = ref.watch(todayProvider);
    final plan = ref.watch(dayPlanProvider(today));
    final rule = ref
        .watch(engineProvider)
        .rulesOn(today, includePaused: true)
        .where((r) => r.config is PrayersConfig)
        .firstOrNull;
    final pr = plan.prayers;
    return SettingsPage(
      title: 'أوقات الصلاة',
      children: [
        SettingsGroup(
          title: 'اليوم في ${p.city}',
          children: [
            for (final (n, m) in [
              ('الفجر', pr.fajr),
              ('الشروق', pr.sunrise),
              (today.weekday == DateTime.friday ? 'الجمعة' : 'الظهر', pr.dhuhr),
              ('العصر', pr.asr),
              ('المغرب', pr.maghrib),
              ('العشاء', pr.isha),
            ])
              SettingsRow(title: n, value: fmtTime(m)),
          ],
        ),
        SettingsGroup(
          title: 'الحساب',
          children: [
            SettingsRow(
              title: 'طريقة الحساب',
              value: p.calcMethod.label,
              onTap: () async {
                final m = await showAppSheet<CalcMethod>(
                  useRootNavigator: true,
                  context: context,
                  builder: (ctx) => SafeArea(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final m in CalcMethod.values)
                          ListTile(
                            title: Text(m.label),
                            trailing: m == p.calcMethod
                                ? const Icon(Icons.check)
                                : null,
                            onTap: () => Navigator.pop(ctx, m),
                          ),
                      ],
                    ),
                  ),
                );
                if (m != null) {
                  await ctrl.updateProfile(p.copyWith(calcMethod: m));
                }
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'إزاحة التاريخ الهجري',
                      style: T.body.copyWith(fontWeight: FontWeight.w500),
                    ),
                  ),
                  Segmented<int>(
                    small: true,
                    values: const [-1, 0, 1],
                    labels: [nums('-1'), nums('0'), nums('+1')],
                    selected: p.hijriOffset,
                    onChanged: (v) =>
                        ctrl.updateProfile(p.copyWith(hijriOffset: v)),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (rule != null)
          SettingsGroup(
            title: 'الصلوات في جدولك',
            children: [
              SettingsRow(
                title: 'المكان والسنن والتتبع',
                subtitle: ruleSummary(rule.config, city: p.city),
                onTap: () async {
                  final cfg = await editRuleConfig(
                    context,
                    rule.config,
                    weekend: p.weekend,
                  );
                  if (cfg == null || !context.mounted) return;
                  await saveWithPreview(context, ref, rule, cfg);
                },
              ),
            ],
          ),
      ],
    );
  }
}

/// التنبيهات.
class NotificationsPage extends ConsumerWidget {
  const NotificationsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appDataProvider.select((d) => d.settings));
    final ctrl = ref.read(appDataProvider.notifier);
    Future<int?> choose(
      String title,
      List<int> values,
      String Function(int) label,
      int current,
    ) => showAppSheet<int>(
      useRootNavigator: true,
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SheetHeader(title),
            ),
            for (final v in values)
              ListTile(
                title: Text(label(v)),
                trailing: v == current ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(ctx, v),
              ),
          ],
        ),
      ),
    );
    return SettingsPage(
      title: 'التنبيهات',
      children: [
        SettingsGroup(
          title: 'ما ينبّهك',
          children: [
            for (final k in NotifyKind.values)
              if (k != NotifyKind.suggestions)
                SettingsRow(
                  title: k.label,
                  subtitle: switch (k) {
                    NotifyKind.prayer => 'في وقتها، ولا تتأثر بأوقات الهدوء',
                    NotifyKind.water => 'في وقتها',
                    _ => 'قبلها بـ ${nums(s.leadMinutes)} دقائق',
                  },
                  toggle: s.notifyEnabled.contains(k),
                  onToggle: (v) => ctrl.updateSettings(
                    s.copyWith(
                      notifyEnabled: v
                          ? {...s.notifyEnabled, k}
                          : ({...s.notifyEnabled}..remove(k)),
                    ),
                  ),
                ),
          ],
        ),
        SettingsGroup(
          title: 'عبارات تحفيزية',
          children: [
            SettingsRow(
              icon: Icons.format_quote_outlined,
              title: 'عبارة تشجعك',
              subtitle:
                  'الافتراضي: بس لما تغيب عن التطبيق (بعد يومين، ثم 5، ثم 10 أيام)، ومربوطة بعادتك أو هدفك',
              toggle: s.motivation.enabled,
              onToggle: (v) => ctrl.updateSettings(
                s.copyWith(motivation: s.motivation.copyWith(enabled: v)),
              ),
            ),
            if (s.motivation.enabled) ...[
              SettingsRow(
                title: 'كم مرة',
                value: s.motivation.freq.label,
                onTap: () async {
                  final v = await choose(
                    'كم مرة',
                    [for (final f in PhraseFreq.values) f.index],
                    (i) => PhraseFreq.values[i].label,
                    s.motivation.freq.index,
                  );
                  if (v != null) {
                    await ctrl.updateSettings(
                      s.copyWith(
                        motivation: s.motivation.copyWith(
                          freq: PhraseFreq.values[v],
                        ),
                      ),
                    );
                  }
                },
              ),
              SettingsRow(
                title: 'الوقت',
                value: fmtTime(s.motivation.minute),
                onTap: () async {
                  final t = await pickTime(
                    context,
                    initial: s.motivation.minute,
                    title: 'وقت العبارة',
                  );
                  if (t != null) {
                    await ctrl.updateSettings(
                      s.copyWith(motivation: s.motivation.copyWith(minute: t)),
                    );
                  }
                },
              ),
            ],
          ],
        ),
        SettingsGroup(
          title: 'كافئ نفسك',
          children: [
            SettingsRow(
              icon: Icons.card_giftcard_outlined,
              title: 'اقترح لي مكافأة',
              subtitle:
                  'لما تلتزم بشي، نقترح مكافأة بسيطة. مرة بالأسبوع بالأكثر',
              toggle: s.rewards.enabled,
              onToggle: (v) => ctrl.updateSettings(
                s.copyWith(rewards: s.rewards.copyWith(enabled: v)),
              ),
            ),
            if (s.rewards.enabled)
              SettingsRow(
                title: 'الميزانية',
                value: s.rewards.budget.label,
                onTap: () async {
                  final v = await choose(
                    'الميزانية',
                    [for (final b in RewardBudget.values) b.index],
                    (i) => RewardBudget.values[i].label,
                    s.rewards.budget.index,
                  );
                  if (v != null) {
                    await ctrl.updateSettings(
                      s.copyWith(
                        rewards: s.rewards.copyWith(
                          budget: RewardBudget.values[v],
                        ),
                      ),
                    );
                  }
                },
              ),
          ],
        ),
        SettingsGroup(
          title: 'التوقيت',
          children: [
            SettingsRow(
              title: 'قبل الموعد بـ',
              value: s.leadMinutes == 0
                  ? 'في وقته'
                  : '${nums(s.leadMinutes)} دقائق',
              onTap: () async {
                final v = await choose(
                  'قبل الموعد بـ',
                  const [0, 5, 10, 15, 30],
                  (v) => v == 0 ? 'في وقته' : '${nums(v)} دقائق',
                  s.leadMinutes,
                );
                if (v != null) {
                  await ctrl.updateSettings(s.copyWith(leadMinutes: v));
                }
              },
            ),
            SettingsRow(
              title: 'أوقات الهدوء',
              value: fmtRange(s.quietStart, s.quietEnd),
              onTap: () async {
                final a = await pickTime(
                  context,
                  initial: s.quietStart,
                  title: 'بداية الهدوء',
                );
                if (a == null || !context.mounted) return;
                final b = await pickTime(
                  context,
                  initial: s.quietEnd,
                  title: 'نهاية الهدوء',
                );
                if (b != null) {
                  await ctrl.updateSettings(
                    s.copyWith(quietStart: a, quietEnd: b),
                  );
                }
              },
            ),
            SettingsRow(
              title: 'الحد اليومي',
              subtitle:
                  'الصلاة خارج الحد. إذا زاد نشيل العبارات والاقتراحات أول، بعدها الماء',
              value: '${nums(s.dailyCap)} تنبيه',
              onTap: () async {
                final v = await choose(
                  'الحد اليومي',
                  const [6, 8, 12, 16, 24],
                  (v) => nums(v),
                  s.dailyCap,
                );
                if (v != null) {
                  await ctrl.updateSettings(s.copyWith(dailyCap: v));
                }
              },
            ),
            SettingsRow(
              title: 'التدوين قبل النوم بـ 20 د',
              subtitle: 'سؤال واحد، وما يدخل في الإنجاز',
              toggle: s.journal,
              onToggle: (v) => ctrl.updateSettings(s.copyWith(journal: v)),
            ),
            SettingsRow(
              title: '«راجع يومك» قبل النوم',
              toggle: s.eveningReview,
              onToggle: (v) =>
                  ctrl.updateSettings(s.copyWith(eveningReview: v)),
            ),
            SettingsRow(
              title: 'الحد اليومي للوقت الاختياري',
              value: fmtDuration(s.optionalCapMinutes),
              onTap: () async {
                final v = await choose(
                  'الوقت الاختياري',
                  const [60, 120, 180, 240, 300],
                  fmtDuration,
                  s.optionalCapMinutes,
                );
                if (v != null) {
                  await ctrl.updateSettings(s.copyWith(optionalCapMinutes: v));
                }
              },
            ),
          ],
        ),
        SettingsGroup(
          children: [
            SettingsRow(
              title: 'تنبيهات اليوم',
              subtitle: 'ما يُرسل وما أُسقط مع السبب',
              onTap: () => previewNotifications(context, ref),
            ),
            SettingsRow(
              title: 'إذن التنبيهات',
              onTap: () async {
                final ok = await NotificationService.instance
                    .requestPermissions();
                if (context.mounted) {
                  toast(
                    context,
                    ok
                        ? 'التنبيهات مفعّلة'
                        : 'الإذن مرفوض. فعّله من إعدادات الجهاز.',
                  );
                }
              },
            ),
          ],
        ),
      ],
    );
  }
}

/// المظهر: الثيم وحجم الخط والأرقام.
class AppearancePage extends ConsumerWidget {
  const AppearancePage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final s = ref.watch(appDataProvider.select((d) => d.settings));
    final ctrl = ref.read(appDataProvider.notifier);
    final scale = s.fontSize.factor;
    return SettingsPage(
      title: 'المظهر',
      children: [
        SettingsGroup(
          children: [
            SettingsRow(
              icon: Icons.palette_outlined,
              title: 'الثيم',
              value: s.theme.label,
              onTap: () async {
                final v = await pickOne<ThemePref>(
                  context,
                  title: 'الثيم',
                  values: ThemePref.values,
                  label: (v) => v.label,
                  selected: s.theme,
                );
                if (v != null) {
                  await ctrl.updateSettings(s.copyWith(theme: v));
                }
              },
            ),
            SettingsRow(
              icon: Icons.format_size,
              title: 'حجم الخط',
              value: s.fontSize.label,
              onTap: () async {
                final v = await pickOne<FontSize>(
                  context,
                  title: 'حجم الخط',
                  values: FontSize.values,
                  label: (v) => v.label,
                  selected: s.fontSize,
                );
                if (v != null) {
                  await ctrl.updateSettings(s.copyWith(fontSize: v));
                }
              },
            ),
            SettingsRow(
              icon: Icons.pin_outlined,
              title: 'الأرقام',
              value: s.arabicDigits ? '١٢٣' : '123',
              onTap: () async {
                final v = await pickOne<bool>(
                  context,
                  title: 'الأرقام',
                  values: const [false, true],
                  label: (v) => v ? '١٢٣' : '123',
                  selected: s.arabicDigits,
                );
                if (v != null) {
                  await ctrl.updateSettings(s.copyWith(arabicDigits: v));
                }
              },
            ),
            SettingsRow(
              icon: Icons.today_outlined,
              title: 'التاريخ في الرأس',
              value: s.headerDate.label,
              onTap: () async {
                final v = await pickOne<HeaderDate>(
                  context,
                  title: 'التاريخ في الرأس',
                  values: HeaderDate.values,
                  label: (v) => v.label,
                  selected: s.headerDate,
                );
                if (v != null) {
                  await ctrl.updateSettings(s.copyWith(headerDate: v));
                }
              },
            ),
          ],
        ),
        const SizedBox(height: 12),
        // معاينة حيّة لبطاقة بنفس الحجم المختار.
        MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(R.md),
              border: Border.all(color: c.line),
            ),
            child: Row(
              children: [
                const IconSquare(Icons.mosque_outlined),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('صلاة العصر', maxLines: 1, style: T.cardTitle),
                      Text(
                        '${fmtRange(15 * 60 + 15, 15 * 60 + 27)} · معاينة',
                        maxLines: 1,
                        style: T.meta.copyWith(color: c.muted),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 30,
                  height: 30,
                  margin: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: c.lineStrong, width: 1.5),
                  ),
                ),
              ],
            ),
          ),
        ),
        SettingsGroup(
          title: 'الجدول',
          children: [
            SettingsRow(
              icon: Icons.water_drop_outlined,
              title: 'عرض التذكيرات القصيرة في الجدول',
              toggle: s.showLines,
              onToggle: (v) => ctrl.updateSettings(s.copyWith(showLines: v)),
            ),
            SettingsRow(
              icon: Icons.density_small,
              title: 'عرض مضغوط',
              subtitle: 'بطاقات أقصر',
              toggle: s.compact,
              onToggle: (v) => ctrl.updateSettings(s.copyWith(compact: v)),
            ),
          ],
        ),
        SettingsGroup(
          title: 'الأصوات والحركات',
          children: [
            SettingsRow(
              icon: Icons.volume_up_outlined,
              title: 'الأصوات',
              subtitle: 'تمّ، اكتمال اليوم، الماء، الأوسمة',
              toggle: s.sounds,
              onToggle: (v) => ctrl.updateSettings(s.copyWith(sounds: v)),
            ),
            SettingsRow(
              icon: Icons.vibration,
              title: 'الاهتزاز',
              subtitle: 'خفيف مع «تمّ» والوسام',
              toggle: s.haptics,
              onToggle: (v) => ctrl.updateSettings(s.copyWith(haptics: v)),
            ),
            SettingsRow(
              icon: Icons.looks_one_outlined,
              title: 'رقم على أيقونة التطبيق',
              subtitle: 'كم شي باقي لك اليوم',
              toggle: badgeOn(ref.watch(appDataProvider).meta),
              onToggle: (v) => ctrl.setMeta(badgeKey, v ? '1' : '0'),
            ),
            SettingsRow(
              icon: Icons.animation,
              title: 'تقليل الحركة',
              subtitle:
                  'الرسومات والشعار ثابتة. تتوقف لحالها مع توفير البطارية أو «تقليل الحركة» في الجوال',
              toggle: !s.motion,
              onToggle: (v) => ctrl.updateSettings(s.copyWith(motion: !v)),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(
            'تسكت لحالها إذا الجوال على الصامت، ووقت الصلاة، ووقت النوم.',
            style: T.micro.copyWith(
              color: c.muted,
              fontWeight: FontWeight.w400,
            ),
          ),
        ),
      ],
    );
  }
}

/// بياناتك: النسخ الاحتياطي، الخصوصية، البدء من جديد.
class DataPage extends ConsumerWidget {
  const DataPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctrl = ref.read(appDataProvider.notifier);
    return SettingsPage(
      title: 'بياناتك',
      children: [
        SettingsGroup(
          title: 'النسخ الاحتياطي',
          children: [
            SettingsRow(
              icon: Icons.ios_share,
              title: 'صدّر نسخة',
              subtitle: 'ملف فيه كل بياناتك. احفظه في مكان آمن.',
              onTap: () => BackupService.export(
                ctrl.exportBackup(),
                ref.read(todayProvider),
              ),
            ),
            SettingsRow(
              icon: Icons.restore,
              title: 'استرجع من نسخة',
              subtitle: 'نعرض ملخصها قبل الاستبدال',
              onTap: () => importBackup(context, ref),
            ),
            SettingsRow(
              icon: Icons.history,
              title: 'النسخ التلقائية',
              subtitle: 'نسخة كل يوم على جهازك، آخر 7 أيام',
              onTap: () => restoreAuto(context, ref),
            ),
          ],
        ),
        SettingsGroup(
          title: 'الخصوصية',
          children: [
            const SettingsRow(
              icon: Icons.lock_outline,
              title: 'على جهازك فقط',
              subtitle:
                  'قاعدة مشفّرة. الحساب اختياري: لو دخلت، تنحفظ نسخة في السحابة، والأرقام والصحة واليوميات تتشفّر على جهازك قبل ما ترتفع.',
            ),
            SettingsRow(
              icon: Icons.insights_outlined,
              title: 'ساعدنا نحسّن مُتَّسَع',
              subtitle:
                  'أرقام يومية مجهولة: الإصدار، الدولة، وكم ميزة تستخدم. بدون اسمك ولا جدولك ولا أي شي كتبته.',
              toggle:
                  ref.watch(
                    appDataProvider.select((d) => d.meta[telemetryOffKey]),
                  ) !=
                  '1',
              onToggle: (v) => ctrl.setMeta(telemetryOffKey, v ? '' : '1'),
            ),
          ],
        ),
        SettingsGroup(
          children: [
            SettingsRow(
              icon: Icons.delete_forever_outlined,
              title: 'ابدأ من جديد',
              subtitle: 'يحذف كل البيانات من هذا الجهاز',
              danger: true,
              onTap: () => confirmReset(context, ref),
            ),
          ],
        ),
      ],
    );
  }
}

/// «إعادة ضبط التطبيق»: تأكيد ثم حذف كل البيانات والرجوع للتهيئة.
Future<void> confirmReset(BuildContext context, WidgetRef ref) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('نعيد ضبط التطبيق؟'),
      content: const Text(
        'روتينك وسجلاتك تنحذف من هذا الجهاز وتبدأ التهيئة من أول. صدّر نسخة قبل إذا تبغى.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('أعد الضبط'),
        ),
      ],
    ),
  );
  if (ok == true) {
    await ref.read(appDataProvider.notifier).resetAll();
    if (context.mounted) context.go('/onboarding');
  }
}

Future<String?> askText(BuildContext context, String title, String initial) {
  final ctl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(controller: ctl, autofocus: true),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, ctl.text.trim()),
          child: const Text('احفظ'),
        ),
      ],
    ),
  );
}

Future<void> pickCity(
  BuildContext context,
  WidgetRef ref,
  Defaults defaults,
  UserProfile p,
) async {
  final picked = await showAppSheet<(Country, City)>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(ctx).size.height * .8,
        ),
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: Icon(Icons.my_location, color: ctx.c.accent),
              title: const Text('استخدم موقعي'),
              subtitle: const Text('مرة واحدة، ولا نتتبّع موقعك'),
              onTap: () async {
                try {
                  final f = await locateMe(defaults);
                  if (ctx.mounted) Navigator.pop(ctx, (f.country, f.city));
                } catch (e) {
                  if (ctx.mounted) {
                    toast(
                      ctx,
                      e is LocationException
                          ? e.message
                          : 'ما قدرنا نحدد موقعك الحين',
                    );
                  }
                }
              },
            ),
            for (final co in defaults.countries) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(
                  co.name,
                  style: T.label.copyWith(color: ctx.c.muted),
                ),
              ),
              for (final ci in co.cities)
                ListTile(
                  title: Text(ci.name),
                  trailing: ci.name == p.city ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.pop(ctx, (co, ci)),
                ),
            ],
          ],
        ),
      ),
    ),
  );
  if (picked == null) return;
  final (co, ci) = picked;
  await ref
      .read(appDataProvider.notifier)
      .updateProfile(
        p.copyWith(
          country: co.code,
          city: ci.name,
          lat: ci.lat,
          lng: ci.lng,
          timezone: ci.tz,
          calcMethod: co.method,
          weekend: co.weekend,
          currency: co.currency,
        ),
      );
}

Future<void> previewNotifications(BuildContext context, WidgetRef ref) {
  final engine = ref.read(engineProvider);
  final today = ref.read(todayProvider);
  final now = ref.read(nowMinuteProvider);
  final s = ref.read(appDataProvider).settings;
  final plan = planNotifications(engine.day(today), s, today: today, now: now);
  return showAppSheet<void>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final c = ctx.c;
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * .8,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              const SheetHeader('تنبيهات اليوم'),
              FieldLabel('تُرسل (${nums(plan.send.length)})'),
              if (plan.send.isEmpty)
                Text('ما بقى شي اليوم.', style: TextStyle(color: c.muted)),
              for (final n in plan.send)
                ListTile(
                  dense: true,
                  leading: Text(fmtTime(n.minute)),
                  title: Text(n.title),
                  subtitle: Text(n.kind.label),
                ),
              FieldLabel('أُسقطت (${nums(plan.dropped.length)})'),
              if (plan.dropped.isEmpty)
                Text('ولا شي.', style: TextStyle(color: c.muted)),
              for (final d in plan.dropped)
                ListTile(
                  dense: true,
                  leading: Text(fmtTime(d.minute)),
                  title: Text(d.title),
                  subtitle: Text(d.reason),
                ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> importBackup(BuildContext context, WidgetRef ref) async {
  try {
    final d = await BackupService.pick();
    if (d == null || !context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('نستبدل بياناتك بهذه النسخة؟'),
        content: Text(BackupService.summary(d)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('استبدل'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(appDataProvider.notifier).importBackup(d);
    if (context.mounted) toast(context, 'استرجعنا النسخة');
  } on FormatException catch (e) {
    if (context.mounted) toast(context, e.message);
  } catch (_) {
    if (context.mounted) toast(context, 'تعذّر قراءة الملف');
  }
}

/// يختار نسخة تلقائية ويعرض ملخصها قبل الاستبدال.
Future<void> restoreAuto(BuildContext context, WidgetRef ref) async {
  final files = await BackupService.autoBackups();
  if (!context.mounted) return;
  if (files.isEmpty) {
    toast(context, 'ما فيه نسخ تلقائية للحين');
    return;
  }
  final f = await showAppSheet<File>(
    context: context,
    useRootNavigator: true,
    builder: (ctx) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          const SheetHeader('النسخ التلقائية'),
          for (final f in files)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.history),
              title: Text(
                nums(
                  RegExp(r'(\d{4}-\d{2}-\d{2})').firstMatch(f.path)?.group(1) ??
                      '',
                ),
              ),
              onTap: () => Navigator.pop(ctx, f),
            ),
        ],
      ),
    ),
  );
  if (f == null || !context.mounted) return;
  try {
    final d = await BackupService.readFile(f);
    if (!context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('نستبدل بياناتك بهذه النسخة؟'),
        content: Text(BackupService.summary(d)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('استبدل'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(appDataProvider.notifier).importBackup(d);
    if (context.mounted) toast(context, 'استرجعنا النسخة');
  } catch (_) {
    if (context.mounted) toast(context, 'تعذّر قراءة النسخة');
  }
}

/// «صحتي» و«الحمل والطفل»: تفعيل يفتح الإعداد، والإطفاء يوقفها من اليوم.
class _PackRow extends ConsumerWidget {
  const _PackRow({required this.packKey});
  final String packKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final rule = ref
        .watch(engineProvider)
        .rulesOn(today)
        .where((r) => r.key == packKey)
        .firstOrNull;
    final health = packKey == 'health';
    final initial =
        rule?.config ?? (health ? const HealthConfig() : const MotherConfig());
    Future<void> edit() async {
      final cfg = await editRuleConfig(context, initial);
      if (cfg == null || !context.mounted) return;
      if (cfg is HealthConfig && cfg.checks.isEmpty) {
        if (rule != null) {
          await ref
              .read(appDataProvider.notifier)
              .removeRule(packKey, from: today);
        }
        return;
      }
      await saveWithPreview(context, ref, rule, cfg, key: packKey);
    }

    // بلس: الإضافات المتخصصة. اللي مفعّلها من قبل تبقى له.
    if (rule == null && !ref.watch(plusUnlockedProvider)) {
      return SettingsRow(
        icon: health ? Icons.monitor_heart_outlined : Icons.child_care_outlined,
        title: health ? 'صحتي' : 'الحمل والطفل',
        subtitle: health
            ? 'تذكير وتسجيل قياس السكر والضغط'
            : 'مشي خفيف للحامل، وتذكير الرضعات',
        trailing: const PlusBadge(),
        onTap: () => requirePlus(context, ref),
      );
    }
    return SettingsRow(
      icon: health ? Icons.monitor_heart_outlined : Icons.child_care_outlined,
      title: health ? 'صحتي' : 'الحمل والطفل',
      subtitle: rule == null
          ? (health
                ? 'تذكير وتسجيل قياس السكر والضغط والدواء'
                : 'مشي خفيف للحامل، وتذكير الرضعات')
          : ruleSummary(rule.config),
      toggle: rule != null,
      onToggle: (v) async {
        if (v) return edit();
        await ref
            .read(appDataProvider.notifier)
            .removeRule(packKey, from: today);
      },
      onTap: rule == null ? null : edit,
    );
  }
}

Future<int?> _pickHours(BuildContext context, int current) => showAppSheet<int>(
  useRootNavigator: true,
  context: context,
  builder: (ctx) => SafeArea(
    child: Wrap(
      children: [
        for (final h in [4, 5, 6, 7, 8, 9])
          ListTile(
            title: Text('${nums(h)} ساعات'),
            trailing: current == h * 60 ? const Icon(Icons.check) : null,
            onTap: () => Navigator.pop(ctx, h * 60),
          ),
      ],
    ),
  ),
);

Future<int?> _pickMinutes(BuildContext context, int current) => pickDuration(
  context,
  title: 'كم تجلس صاحي؟',
  initial: current,
  options: const [20, 30, 45, 60, 90],
);
