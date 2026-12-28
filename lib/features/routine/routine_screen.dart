import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/library.dart';
import '../../state/providers.dart';
import '../settings/contacts_screens.dart' show ContactsSettingsPage;
import '../settings/season_screens.dart';
import '../settings/settings_screen.dart' show pushPage;
import '../settings/settings_gear.dart';
import '../meds/meds.dart';
import 'labels.dart';
import 'home_plan.dart';
import 'routine_cost.dart';
import '../day/add_sheet.dart' show showAppointmentForm;
import '../day/remind_before.dart' show setBeforeDays, beforeKeyForRule;
import 'preview.dart';
import 'rule_editors.dart';
import '../../core/app_sheet.dart';

enum _Tab { mine, library }

/// يفتح «روتيني» على «المكتبة» (من «+» في التقويم).
final routineOpenLibrary = ValueNotifier<bool>(false);

/// «روتيني»: تضبط فيه ما تسويه. كل تعديل مسودة تنتهي بمعاينة التغييرات.
class RoutineScreen extends ConsumerStatefulWidget {
  const RoutineScreen({super.key});
  @override
  ConsumerState<RoutineScreen> createState() => _RoutineScreenState();
}

class _RoutineScreenState extends ConsumerState<RoutineScreen> {
  _Tab _tab = _Tab.mine;

  @override
  void initState() {
    super.initState();
    _sync();
    routineOpenLibrary.addListener(_sync);
  }

  void _sync() {
    if (!routineOpenLibrary.value) return;
    routineOpenLibrary.value = false;
    if (mounted) setState(() => _tab = _Tab.library);
  }

  @override
  void dispose() {
    routineOpenLibrary.removeListener(_sync);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
          children: [
            const TabTitle(
              'روتيني',
              subtitle: 'تبني روتينك مرة، والتطبيق يحوّله لجدول كل يوم.',
            ),
            const SizedBox(height: 14),
            Segmented<_Tab>(
              values: _Tab.values,
              labels: const ['تشكيلتي', 'المكتبة'],
              selected: _tab,
              onChanged: (t) => setState(() => _tab = t),
            ),
            if (_tab == _Tab.mine) ..._mine(context) else ..._library(context),
          ],
        ),
      ),
    );
  }

  List<Widget> _mine(BuildContext context) {
    final engine = ref.watch(engineProvider);
    final today = ref.watch(todayProvider);
    final profile = ref.watch(appDataProvider.select((d) => d.profile))!;
    final rules = engine.rulesOn(today, includePaused: true);
    // القواعد التي تبدأ لاحقًا (مثل «ابدأ من بكرة»).
    final upcoming = ref
        .watch(appDataProvider.select((d) => d.rules))
        .where(
          (r) =>
              r.validFrom.isAfter(today) && !rules.any((x) => x.key == r.key),
        )
        .toList();
    final all = [...rules, ...upcoming];
    final fixedRules = all
        .where(
          (r) =>
              r.kind == RuleKind.work ||
              r.kind == RuleKind.kid ||
              r.kind == RuleKind.klass,
        )
        .toList();
    final habitRules =
        all
            .where((r) => !fixedRules.contains(r) && r.kind != RuleKind.meds)
            .toList()
          ..sort((a, b) => _order(a).compareTo(_order(b)));

    return [
      const SectionTitle('التزاماتي'),
      for (final r in fixedRules)
        _RuleTile(rule: r, today: today, city: profile.city),
      if (fixedRules.any((r) => r.kind == RuleKind.kid)) _PartnerTile(),
      if (fixedRules.isEmpty)
        MCard(
          dashed: true,
          color: context.c.bg,
          border: context.c.accent,
          child: Text(
            'الدوام، الجامعة، المدرسة، النادي، الدورات وتوصيل الأولاد. هذي تدخل الجدول أولًا، والباقي يترتب حولها.',
            style: TextStyle(color: context.c.ink2),
          ),
        ),
      const SizedBox(height: 10),
      PillButton(
        label: '+ أضف التزامًا',
        expand: true,
        onPressed: () => _addFixed(context, all),
      ),
      const SectionTitle('عاداتك وروتينك'),
      for (final r in habitRules)
        _RuleTile(rule: r, today: today, city: profile.city),
      _SleepTile(profile: profile),
      const SizedBox(height: 10),
      PillButton(
        label: '+ أضف من المكتبة',
        soft: true,
        expand: true,
        onPressed: () => setState(() => _tab = _Tab.library),
      ),
      const SizedBox(height: 10),
      const RoutineCostCard(),
      // صفحتين بسطر لكل وحدة (السيارة والتسوق صارت في «حقيبتي»).
      const SectionTitle('أدويتي وناسي'),
      SettingsGroup(children: [_MedsTile(), _PeopleTile()]),
      const SectionTitle('وش نتابع؟'),
      _TrackingGroup(rules: habitRules),
    ];
  }

  int _order(Rule r) => switch (r.kind) {
    RuleKind.prayers => 0,
    RuleKind.adhkar => 1,
    RuleKind.quran => 2,
    RuleKind.meal => 3,
    RuleKind.habit => 4,
    RuleKind.reminders => 5,
    _ => 6,
  };

  Future<void> _addFixed(BuildContext context, List<Rule> all) async {
    final weekend = ref.read(appDataProvider).profile!.weekend;
    final hasWork = all.any((r) => r.kind == RuleKind.work);
    final choice = await showAppSheet<String>(
      useRootNavigator: true,
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!hasWork)
                ListTile(
                  leading: Icon(iconFor('work')),
                  title: const Text('الدوام'),
                  subtitle: const Text(
                    'صباحي، مسائي، ليلي أو مخصص، والاستراحة',
                  ),
                  onTap: () => Navigator.pop(ctx, 'work'),
                ),
              ListTile(
                leading: Icon(iconFor('kid')),
                title: const Text('توصيل واستلام'),
                subtitle: const Text(
                  'اختر الطفل، وفعّل التوصيل أو الاستلام أو الاثنين',
                ),
                onTap: () => Navigator.pop(ctx, 'kid'),
              ),
              for (final t in CommitmentType.values)
                ListTile(
                  leading: Icon(iconFor(t.icon)),
                  title: Text(t.label),
                  subtitle: Text(switch (t) {
                    CommitmentType.university =>
                      'المحاضرات بأيامها وأوقاتها، ولو أكثر من محاضرة في اليوم',
                    CommitmentType.school => 'دوام المدرسة لك أو لطفلك',
                    CommitmentType.club => 'النادي أو التمرين بموعد ثابت',
                    CommitmentType.course => 'دورة أو حصة أسبوعية',
                    CommitmentType.other => 'أي موعد أسبوعي يتكرر',
                  }),
                  onTap: () => Navigator.pop(ctx, 'class:${t.name}'),
                ),
              ListTile(
                leading: const Icon(Icons.event_outlined),
                title: const Text('موعد مرة وحدة'),
                subtitle: const Text('يوم واحد بس، ما يدخل روتينك'),
                onTap: () => Navigator.pop(ctx, 'once'),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    if (choice == 'once') {
      return showAppointmentForm(context, ref.read(todayProvider));
    }
    final RuleConfig initial = switch (choice) {
      'work' => WorkConfig(
        days: {
          for (final d in workdays(weekend))
            d: [const WorkPeriod(450, 960, breakStart: 720, breakEnd: 750)],
        },
      ),
      'kid' => const KidConfig(child: '', days: {}),
      _ => _commitmentPreset(
        CommitmentType.values.byName(choice.substring(6)),
        weekend,
      ),
    };
    final cfg = await editRuleConfig(context, initial, weekend: weekend);
    if (cfg == null || !context.mounted) return;
    final key = switch (choice) {
      'work' => 'work',
      'kid' => 'kid:${newId().substring(0, 8)}',
      _ => 'class:${newId().substring(0, 8)}',
    };
    await saveWithPreview(context, ref, null, cfg, key: key);
  }

  List<Widget> _library(BuildContext context) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final engine = ref.watch(engineProvider);
    final profile = ref.watch(appDataProvider.select((d) => d.profile))!;
    final active = engine
        .rulesOn(today, includePaused: true)
        .map((r) => r.key)
        .toSet();
    final groups = {
      'faith': 'الصلاة والقرآن',
      'meals': 'الوجبات',
      'habits': 'العادات',
      'sport': 'الرياضة',
      'care': 'العناية الشخصية',
      'hobbies': 'الهوايات',
      'light': 'خفيفة',
      'home': 'البيت والعمل',
      'giving': 'العطاء',
      'money': 'المال',
    };
    bool fits(LibraryEntry e) =>
        (!e.islamOnly || profile.islam) &&
        (e.gender == null ||
            profile.gender == null ||
            e.gender == profile.gender);
    return [
      const SizedBox(height: 8),
      for (final g in groups.entries) ...[
        if (libraryEntries.any((e) => e.group == g.key && fits(e)))
          SectionTitle(g.value),
        if (g.key == 'home')
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: PillButton(
              label: 'خطة البيت كاملة',
              soft: true,
              expand: true,
              onPressed: () => pushPage(context, const HomePlanPage()),
            ),
          ),
        for (final e in libraryEntries.where(
          (e) => e.group == g.key && fits(e),
        ))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: MCard(
              child: Row(
                children: [
                  Icon(iconFor(e.icon), color: c.ink),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          e.title,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          e.description,
                          style: TextStyle(fontSize: 12, color: c.ink2),
                        ),
                      ],
                    ),
                  ),
                  if (active.contains(e.key))
                    Text(
                      'مضافة ✓',
                      style: TextStyle(
                        color: c.good,
                        fontWeight: FontWeight.w600,
                      ),
                    )
                  else
                    PillButton(
                      label: 'أضف',
                      dense: true,
                      onPressed: () async {
                        final cfg = await editRuleConfig(
                          context,
                          e.build(),
                          weekend: profile.weekend,
                        );
                        if (cfg != null && context.mounted) {
                          final ok = await saveWithPreview(
                            context,
                            ref,
                            null,
                            cfg,
                            key: e.key,
                          );
                          if (ok && e.before > 0) {
                            await setBeforeDays(
                              ref,
                              beforeKeyForRule(e.key),
                              e.before,
                            );
                          }
                        }
                      },
                    ),
                ],
              ),
            ),
          ),
      ],
      const SectionTitle('عادة من عندك'),
      PillButton(
        label: '+ عادة جديدة',
        expand: true,
        onPressed: () async {
          final cfg = await editRuleConfig(
            context,
            const FlexConfig(
              kind: RuleKind.habit,
              title: '',
              duration: 20,
              recurrence: TimesPerWeek(3),
              optional: true,
            ),
          );
          if (cfg != null && context.mounted) {
            await saveWithPreview(
              context,
              ref,
              null,
              cfg,
              key: 'habit:${newId().substring(0, 8)}',
            );
          }
        },
      ),
    ];
  }
}

class _RuleTile extends ConsumerWidget {
  const _RuleTile({
    required this.rule,
    required this.today,
    required this.city,
  });
  final Rule rule;
  final Day today;
  final String city;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final cfg = rule.config;
    final paused = rule.pausedOn(today);
    final starts = rule.validFrom.isAfter(today);
    final track = switch (cfg) {
      // الافتراضي («تأكيد سريع») ما نكتبه: نعرض بس الطرق المختلفة.
      FlexConfig(:final track) when track != TrackMode.confirm => trackLabel(
        track,
      ),
      PrayersConfig(:final track) when track != TrackMode.confirm => trackLabel(
        track,
      ),
      _ => null,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: MCard(
        color: paused ? c.bg : null,
        onTap: () => _actions(context, ref),
        child: Row(
          children: [
            Icon(iconFor(ruleIcon(cfg)), color: paused ? c.muted : c.ink),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ruleTitle(cfg),
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      color: paused ? c.muted : c.ink,
                    ),
                  ),
                  Text(
                    ruleSummary(cfg, city: city),
                    style: TextStyle(fontSize: 12, color: c.ink2),
                  ),
                  if (track != null || paused || starts)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        [
                          if (paused)
                            'موقوف مؤقتًا${rule.pausedUntil == null ? '' : ' حتى ${rule.pausedUntil!.day}/${rule.pausedUntil!.month}'}',
                          if (starts) 'يبدأ ${fmtDayLong(rule.validFrom)}',
                          ?track,
                        ].join(' · '),
                        style: TextStyle(
                          fontSize: 12,
                          color: paused ? c.warn : c.accent2,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Icon(Icons.tune, color: c.muted, size: 20),
          ],
        ),
      ),
    );
  }

  Future<void> _actions(BuildContext context, WidgetRef ref) async {
    final ctrl = ref.read(appDataProvider.notifier);
    final paused = rule.pausedOn(today);
    final choice = await showAppSheet<String>(
      useRootNavigator: true,
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                ruleTitle(rule.config),
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.tune),
              title: const Text('عدّل'),
              onTap: () => Navigator.pop(ctx, 'edit'),
            ),
            if (rule.kind != RuleKind.work && rule.kind != RuleKind.prayers)
              paused
                  ? ListTile(
                      leading: const Icon(Icons.play_arrow),
                      title: const Text('استأنف'),
                      onTap: () => Navigator.pop(ctx, 'resume'),
                    )
                  : ListTile(
                      leading: const Icon(Icons.pause),
                      title: const Text('أوقف مؤقتًا'),
                      subtitle: const Text('يختفي من جدولك ولا يُحسب'),
                      onTap: () => Navigator.pop(ctx, 'pause'),
                    ),
            ListTile(
              leading: Icon(Icons.delete_outline, color: Colors.red.shade400),
              title: Text(
                'احذف من روتيني',
                style: TextStyle(color: Colors.red.shade400),
              ),
              subtitle: const Text('الأيام السابقة تبقى كما هي'),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    switch (choice) {
      case 'edit':
        final cfg = await editRuleConfig(
          context,
          rule.config,
          weekend: ref.read(appDataProvider).profile!.weekend,
        );
        if (cfg != null && context.mounted) {
          await saveWithPreview(context, ref, rule, cfg);
        }
      case 'pause':
        final until = await showAppSheet<int>(
          useRootNavigator: true,
          context: context,
          builder: (ctx) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: const Text('أسبوع'),
                  onTap: () => Navigator.pop(ctx, 7),
                ),
                ListTile(
                  title: const Text('أسبوعين'),
                  onTap: () => Navigator.pop(ctx, 14),
                ),
                ListTile(
                  title: const Text('شهر'),
                  onTap: () => Navigator.pop(ctx, 30),
                ),
                ListTile(
                  title: const Text('حتى أستأنف'),
                  onTap: () => Navigator.pop(ctx, 0),
                ),
              ],
            ),
          ),
        );
        if (until != null) {
          await ctrl.pauseRule(
            rule.key,
            from: today,
            until: until == 0 ? null : today.add(until - 1),
          );
        }
      case 'resume':
        await ctrl.resumeRule(rule.key);
      case 'delete':
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('نحذف «${ruleTitle(rule.config)}»؟'),
            content: const Text(
              'يختفي من اليوم فصاعدًا. الأيام السابقة وسجلاتها تبقى.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('احذف'),
              ),
            ],
          ),
        );
        if (ok == true) await ctrl.removeRule(rule.key, from: today);
    }
  }
}

class _SleepTile extends ConsumerWidget {
  const _SleepTile({required this.profile});
  final UserProfile profile;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: MCard(
        onTap: () async {
          final wake = await pickTime(
            context,
            initial: profile.wake,
            title: 'وقت الصحيان',
          );
          if (wake == null || !context.mounted) return;
          final sleep = await pickTime(
            context,
            initial: profile.sleep,
            title: 'وقت النوم',
          );
          if (sleep == null) return;
          await ref
              .read(appDataProvider.notifier)
              .updateProfile(profile.copyWith(wake: wake, sleep: sleep));
        },
        child: Row(
          children: [
            Icon(iconFor('sleep'), color: c.ink),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'النوم',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  Text(
                    'الصحيان ${fmtTime(profile.wake)} · النوم ${fmtTime(profile.sleep)}',
                    style: TextStyle(fontSize: 12, color: c.ink2),
                  ),
                  Text(
                    'نحجز وقت النوم ولا نحط فيه شي',
                    style: TextStyle(
                      fontSize: 12,
                      color: c.accent2,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.tune, color: c.muted, size: 20),
          ],
        ),
      ),
    );
  }
}

/// «مشاركة مع الزوج/الزوجة» تحت مشاوير الأولاد.
class _PartnerTile extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final share = ref.watch(appDataProvider.select((d) => d.partner));
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: c.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(R.md),
          side: BorderSide(color: c.line),
        ),
        child: ListTile(
          leading: Icon(Icons.people_outline, color: c.ink2),
          title: const Text('مشاركة مع الزوج/الزوجة', style: T.cardTitle),
          subtitle: Text(
            share.active
                ? 'مع ${share.name} · ${nums(share.runs.values.where((r) => r.who != RunWho.me).length)} مشاوير عليه'
                : 'وزّعوا المشاوير، وأرسل جدول الأسبوع بواتساب',
            style: T.meta.copyWith(color: c.muted),
          ),
          trailing: EnterChevron(color: c.muted),
          onTap: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => const PartnerPage())),
        ),
      ),
    );
  }
}

/// قيم أولية معقولة لكل نوع التزام.
ClassConfig _commitmentPreset(CommitmentType t, Set<int> weekend) {
  final weekdays = {
    for (final d in weekOrder)
      if (!weekend.contains(d)) d,
  };
  return switch (t) {
    CommitmentType.university => ClassConfig(
      title: t.defaultTitle,
      type: t,
      weekdays: weekdays,
      start: 8 * 60,
      end: 10 * 60,
    ),
    CommitmentType.school => ClassConfig(
      title: t.defaultTitle,
      type: t,
      weekdays: weekdays,
      start: 7 * 60,
      end: 13 * 60 + 30,
    ),
    CommitmentType.club => ClassConfig(
      title: t.defaultTitle,
      type: t,
      weekdays: const {DateTime.sunday, DateTime.tuesday},
      start: 18 * 60,
      end: 19 * 60,
    ),
    CommitmentType.course => ClassConfig(
      title: t.defaultTitle,
      type: t,
      weekdays: const {DateTime.monday},
      start: 17 * 60,
      end: 18 * 60 + 30,
    ),
    CommitmentType.other => ClassConfig(
      title: '',
      type: t,
      weekdays: const {DateTime.tuesday},
      start: 17 * 60,
      end: 18 * 60,
    ),
  };
}

/// «ناسي»: الأشخاص وتكرار التواصل معهم (كانت في الإعدادات).
class _MedsTile extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(engineProvider);
    final meds = medsOf(ref).where((m) => !m.paused).toList();
    return SettingsRow(
      icon: Icons.medication_outlined,
      title: 'أدويتي ومكمّلاتي',
      subtitle: meds.isEmpty
          ? 'ذكّرني بدوائي في وقته، بصوت خاص له'
          : meds.map((m) => m.name).take(3).join('، '),
      onTap: () => openMeds(context),
    );
  }
}

/// «سيارتي»: الصيانة بالكيلو أو بالشهور، والأوراق بتاريخها.
class _PeopleTile extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final people = ref.watch(appDataProvider.select((d) => d.people));
    final on = ref.watch(appDataProvider.select((d) => d.contacts.enabled));
    return SettingsRow(
      icon: Icons.forum_outlined,
      title: 'التواصل مع الناس',
      subtitle: !on
          ? 'متوقف'
          : people.isEmpty
          ? 'ما أضفت أحد بعد'
          : people.map((p) => p.name).take(3).join('، '),
      onTap: () => pushPage(context, const ContactsSettingsPage()),
    );
  }
}

/// المتابعة: الصلوات والوجبات تنبيه فقط افتراضيًا، ونسبة إنجازك تحسب
/// اللي اخترته يهمك (3 إلى 5 أشياء) أو كل شي.
class _TrackingGroup extends ConsumerWidget {
  const _TrackingGroup({required this.rules});
  final List<Rule> rules;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appDataProvider.select((d) => d.settings));
    final ctrl = ref.read(appDataProvider.notifier);
    void flip(String k, bool track) {
      final next = {...s.remindOnly};
      track ? next.remove(k) : next.add(k);
      ctrl.updateSettings(s.copyWith(remindOnly: next));
    }

    final names = [
      for (final r in rules)
        if (s.focus.contains(r.key)) ruleTitle(r.config),
    ];
    return SettingsGroup(
      children: [
        SettingsRow(
          icon: Icons.mosque_outlined,
          title: 'سجّل الصلوات',
          subtitle: s.remindOnly.contains('prayer')
              ? 'تنبيه فقط، ما تدخل في نسبتك'
              : 'تسأل «صليت؟» وتدخل في نسبتك',
          toggle: !s.remindOnly.contains('prayer'),
          onToggle: (v) => flip('prayer', v),
        ),
        SettingsRow(
          icon: Icons.restaurant_outlined,
          title: 'سجّل الوجبات',
          subtitle: s.remindOnly.contains('meal')
              ? 'تنبيه فقط'
              : 'تسأل «أكلت؟» وتدخل في نسبتك',
          toggle: !s.remindOnly.contains('meal'),
          onToggle: (v) => flip('meal', v),
        ),
        SettingsRow(
          icon: Icons.center_focus_strong_outlined,
          title: 'اللي يهمني',
          subtitle: s.focus.isEmpty
              ? 'نسبتك تحسب كل شي'
              : 'نسبتك تحسب: ${names.join('، ')}',
          onTap: () => _pickFocus(context, ref, rules),
        ),
      ],
    );
  }
}

Future<void> _pickFocus(
  BuildContext context,
  WidgetRef ref,
  List<Rule> rules,
) => showAppSheet<void>(
  useRootNavigator: true,
  context: context,
  isScrollControlled: true,
  builder: (ctx) => Consumer(
    builder: (ctx, ref, _) {
      final c = ctx.c;
      final s = ref.watch(appDataProvider.select((d) => d.settings));
      final pickable = rules
          .where(
            (r) =>
                r.kind != RuleKind.reminders &&
                !(r.kind == RuleKind.prayers &&
                    s.remindOnly.contains('prayer')) &&
                !(r.kind == RuleKind.meal && s.remindOnly.contains('meal')),
          )
          .toList();
      void toggle(String k) {
        final next = {...s.focus};
        if (!next.remove(k)) {
          if (next.length >= 5) return;
          next.add(k);
        }
        ref
            .read(appDataProvider.notifier)
            .updateSettings(s.copyWith(focus: next));
      }

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetHeader('وش أكثر شي يهمك؟'),
              Text(
                'اختر من ${nums(3)} إلى ${nums(5)}. نسبتك تحسبها هي بس، والباقي يبقى في جدولك بدون ضغط.',
                style: TextStyle(color: c.ink2),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final r in pickable)
                    FilterChip(
                      label: Text(ruleTitle(r.config)),
                      selected: s.focus.contains(r.key),
                      onSelected: (_) => toggle(r.key),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  TextButton(
                    onPressed: () => ref
                        .read(appDataProvider.notifier)
                        .updateSettings(s.copyWith(focus: const {})),
                    child: const Text('احسب كل شي'),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('تمام'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  ),
);
