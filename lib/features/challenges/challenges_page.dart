import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../core/pickers.dart';
import '../../core/setting_row.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../settings/settings_screen.dart' show pushPage;
import '../logs/logs.dart' show allSeries;
import 'challenges.dart';
import 'day_log.dart';

// ---------------------------------------------------------------------------
// صفحات التحديات: «الحالية» و«إنجازاتنا»، تحدي جديد، وتفاصيل التحدي.
// ---------------------------------------------------------------------------

FastingLookup fastingLookupOf(WidgetRef ref) {
  final e = ref.read(engineProvider);
  return (d) => e.fastingOn(d) != null;
}

Future<void> saveChallenges(WidgetRef ref, List<Challenge> list) => ref
    .read(appDataProvider.notifier)
    .setMeta(challengesKey, encodeChallenges(list));

IconData challengeIcon(String name) => switch (name) {
  'quit' => Icons.do_not_disturb_on_outlined,
  _ => iconFor(name),
};

String amountText(num v, ChallengeUnit u) {
  final n = u == ChallengeUnit.hours || u == ChallengeUnit.liters
      ? (v * 10).round() / 10
      : v.round();
  final t = n == n.roundToDouble() ? n.toInt().toString() : n.toString();
  final few = u.few;
  if (few != null && n == n.roundToDouble()) {
    return nums(countOf(n.toInt(), u.short, few));
  }
  return nums('$t ${u.short}');
}

/// كل تقدّم التحديات (الحالية أول).
final challengeProgressProvider = Provider<List<ChallengeProgress>>((ref) {
  final data = ref.watch(appDataProvider);
  final today = ref.watch(todayProvider);
  final list = challengesOf(data.meta);
  if (list.isEmpty) return const [];
  final engine = ref.watch(engineProvider);
  final series = {for (final s in allSeries(data)) s.id: s};
  return [
    for (final c in list)
      progressOf(
        c,
        data,
        today,
        series: series,
        fasting: (d) => engine.fastingOn(d) != null,
      ),
  ];
});

void openChallenges(BuildContext context) =>
    pushPage(context, const ChallengesPage());

void openNewChallenge(BuildContext context, {Challenge? again}) =>
    pushPage(context, NewChallengePage(again: again));

/// «التحديات»: الحالية، و«إنجازاتنا» للي انتهت.
class ChallengesPage extends ConsumerStatefulWidget {
  const ChallengesPage({super.key, this.showDone = false});
  final bool showDone;
  @override
  ConsumerState<ChallengesPage> createState() => _ChallengesPageState();
}

class _ChallengesPageState extends ConsumerState<ChallengesPage> {
  late var _done = widget.showDone;

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final all = ref.watch(challengeProgressProvider);
    final now = all.where((p) => !p.challenge.overOn(today)).toList()
      ..sort((a, b) => a.challenge.start.compareTo(b.challenge.start));
    final over = all.where((p) => p.challenge.overOn(today)).toList()
      ..sort(
        (a, b) => (b.challenge.stopped ?? b.challenge.end).compareTo(
          a.challenge.stopped ?? a.challenge.end,
        ),
      );
    return Scaffold(
      appBar: AppBar(title: const Text('التحديات')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
          children: [
            Segmented<bool>(
              values: const [false, true],
              labels: [
                nums('الحالية${now.isEmpty ? '' : ' (${now.length})'}'),
                'إنجازاتنا',
              ],
              selected: _done,
              onChanged: (v) => setState(() => _done = v),
            ),
            const SizedBox(height: 14),
            if (!_done) ...[
              for (final p in now) ...[
                ChallengeCard(progress: p),
                const SizedBox(height: 10),
              ],
              if (now.isEmpty) const _Ideas(),
              const SizedBox(height: 6),
              PillButton(
                label: 'تحدي جديد',
                icon: Icons.add,
                expand: true,
                onPressed: () => openNewChallenge(context),
              ),
              const SizedBox(height: 14),
              const _HowNote(),
            ] else ...[
              if (over.isEmpty)
                const EmptyHint(
                  icon: Icons.emoji_events_outlined,
                  title: 'إنجازاتنا',
                  when: 'لما يخلص أول تحدي، تلقاه هنا بنتيجته.',
                ),
              for (final p in over) ...[
                _DoneCard(progress: p),
                const SizedBox(height: 10),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// «كيف أسجّل؟»: سجّل مرة وحدة.
class _HowNote extends StatelessWidget {
  const _HowNote();
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline, size: 16, color: c.muted),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            'سجّل من هنا، أو من بطاقته في يومي أو «صار شي». كلها سجل واحد وتنحسب مرة وحدة.',
            style: T.meta.copyWith(color: c.muted),
          ),
        ),
      ],
    );
  }
}

/// اقتراحات سريعة لما ما عندك تحدي.
class _Ideas extends ConsumerWidget {
  const _Ideas();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(appDataProvider);
    final today = ref.watch(todayProvider);
    final srcs = challengeSources(data, today);
    final ideas = <(ChallengeSource, num?, int, String)>[
      for (final s in srcs.take(6))
        (
          s,
          s.unit == null ? null : s.targets[s.targets.length ~/ 2],
          s.id == 'quran:wird' ? 30 : (s.id.startsWith('quit:') ? 21 : 7),
          '',
        ),
    ];
    final c = context.c;
    return MCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconSquare(
                Icons.emoji_events_outlined,
                bg: c.accentSoft,
                fg: c.accent,
              ),
              const SizedBox(width: 10),
              const Expanded(child: Text('جرّب تحدي قصير', style: T.cardTitle)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'أسبوع واحد على شي تسويه أصلًا. اختر واحد ونبدأ من اليوم:',
            style: T.meta.copyWith(color: c.muted),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (s, n, d, _) in ideas)
                ActionChip(
                  avatar: Icon(challengeIcon(s.icon), size: 16),
                  label: Text(
                    nums(
                      n == null
                          ? '${s.title} · ${daysCount(d)}'
                          : '${s.title} ${amountText(n, s.unit!)} · ${daysCount(d)}',
                    ),
                  ),
                  onPressed: () async {
                    final list = challengesOf(data.meta);
                    final ch = Challenge(
                      id: 'c${DateTime.now().millisecondsSinceEpoch}',
                      src: s.id,
                      title: s.title,
                      icon: s.icon,
                      metric: n == null
                          ? ChallengeMetric.days
                          : ChallengeMetric.amount,
                      target: n,
                      unit: n == null ? null : s.unit,
                      days: d,
                      goal: d,
                      start: today,
                    );
                    await saveChallenges(ref, [...list, ch]);
                    if (context.mounted) {
                      toast(context, 'بدأ تحدي ${s.title}. بالتوفيق!');
                    }
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// نقاط الأيام: ✓ تمّ، نص تمّ، فات، اليوم، جاي.
class DayDots extends StatelessWidget {
  const DayDots({super.key, required this.marks, this.size = 12});
  final List<DayMark> marks;
  final double size;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Wrap(
      spacing: size / 2.4,
      runSpacing: size / 2.4,
      children: [
        for (final m in marks)
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: switch (m) {
                DayMark.met => c.good,
                DayMark.partial => c.amber,
                DayMark.missed => c.lineStrong,
                DayMark.today => c.accentSoft,
                DayMark.future => c.sunk,
              },
              border: m == DayMark.today
                  ? Border.all(color: c.accent, width: 1.5)
                  : null,
            ),
          ),
      ],
    );
  }
}

String challengeStatus(ChallengeProgress p) {
  final c = p.challenge;
  final day = nums('يوم ${p.dayNumber} من ${c.days}');
  if (p.todayMet) return '$day · اليوم تمّ ✓';
  final a = p.todayAmount;
  if (c.metric == ChallengeMetric.amount &&
      c.unit != null &&
      c.target != null &&
      a != null &&
      a > 0) {
    return '$day · باقي ${amountText(c.target! - a, c.unit!)} اليوم';
  }
  return p.todayIndex < 0 ? nums('يبدأ ${fmtDayShort(c.start)}') : day;
}

class ChallengeCard extends StatelessWidget {
  const ChallengeCard({super.key, required this.progress});
  final ChallengeProgress progress;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ch = progress.challenge;
    return MCard(
      onTap: () => pushPage(context, ChallengeDetailPage(id: ch.id)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconSquare(
                challengeIcon(ch.icon),
                bg: progress.todayMet ? c.goodSoft : c.accentSoft,
                fg: progress.todayMet ? c.good : c.accent,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('تحدي ${ch.title}', style: T.cardTitle),
                    Text(ch.goalText, style: T.meta.copyWith(color: c.muted)),
                  ],
                ),
              ),
              Text(
                fmtCount(progress.met, ch.goal),
                style: T.label.copyWith(color: progress.won ? c.good : c.ink),
              ),
              const SizedBox(width: 4),
              const EnterChevron(),
            ],
          ),
          const SizedBox(height: 10),
          DayDots(marks: progress.marks, size: ch.days > 21 ? 9 : 12),
          const SizedBox(height: 8),
          Text(
            challengeStatus(progress),
            style: T.meta.copyWith(color: progress.todayMet ? c.good : c.ink2),
          ),
        ],
      ),
    );
  }
}

class _DoneCard extends ConsumerWidget {
  const _DoneCard({required this.progress});
  final ChallengeProgress progress;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final ch = progress.challenge;
    final won = progress.won;
    return MCard(
      onTap: () => pushPage(context, ChallengeDetailPage(id: ch.id)),
      child: Row(
        children: [
          IconSquare(
            won ? Icons.emoji_events : Icons.flag_outlined,
            bg: won ? c.goodSoft : c.sunk,
            fg: won ? c.good : c.ink2,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('تحدي ${ch.title}', style: T.cardTitle),
                Text(
                  nums(
                    won
                        ? 'فزت · ${progress.met} من ${daysCount(ch.days)}'
                        : '${progress.met} من ${ch.goal} · قرّبت، المرة الجاية',
                  ),
                  style: T.meta.copyWith(color: won ? c.good : c.muted),
                ),
              ],
            ),
          ),
          SmallButton(
            label: 'نعيده',
            onTap: () => openNewChallenge(context, again: ch),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// تحدي جديد
// ---------------------------------------------------------------------------

class NewChallengePage extends ConsumerStatefulWidget {
  const NewChallengePage({super.key, this.again, this.src, this.onShare});
  final Challenge? again;
  final String? src;

  /// تحدي مشترك: بدل ما ينحفظ عندك بس، ينرسل للمجموعة.
  final Future<void> Function(Challenge c)? onShare;
  @override
  ConsumerState<NewChallengePage> createState() => _NewChallengePageState();
}

class _NewChallengePageState extends ConsumerState<NewChallengePage> {
  String? _src;
  var _amount = false;
  num? _target;
  var _days = 7;
  var _off = 0;
  var _tomorrow = false;
  var _compete = false;
  var _srcOpen = false;
  final _srcKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    final a = widget.again;
    if (a != null) {
      _src = a.src;
      _amount = a.metric == ChallengeMetric.amount;
      _target = a.target;
      _days = a.days;
      _off = a.days - a.goal;
    } else if (widget.src != null) {
      _src = widget.src;
    }
  }

  void _pick(ChallengeSource s) => setState(() {
    _src = s.id;
    _srcOpen = false;
    _amount = s.amountOnly || (s.unit != null && _amount);
    _target = s.unit == null ? null : s.targets[s.targets.length ~/ 2];
  });

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final data = ref.watch(appDataProvider);
    final today = ref.watch(todayProvider);
    final srcs = challengeSources(data, today);
    final src = _src == null ? null : sourceById(data, today, _src!);
    final offs = [0, if (_days >= 7) 1, if (_days >= 14) 2, if (_days >= 21) 4];
    if (!offs.contains(_off)) _off = 0;
    return FormPage(
      title: widget.again == null ? 'تحدي جديد' : 'نعيد التحدي',
      saveLabel: 'ابدأ التحدي',
      needs: [if (src == null) Need(_srcKey, 'النشاط')],
      onSave: src == null
          ? null
          : () async {
              final ch = Challenge(
                id: 'c${DateTime.now().millisecondsSinceEpoch}',
                src: src.id,
                title: src.title,
                icon: src.icon,
                metric: _amount && src.unit != null
                    ? ChallengeMetric.amount
                    : ChallengeMetric.days,
                target: _amount ? _target : null,
                unit: _amount ? src.unit : null,
                days: _days,
                goal: _days - _off,
                start: _tomorrow ? today.add(1) : today,
                mode: widget.onShare == null
                    ? ChallengeMode.solo
                    : (_compete && !src.coopOnly
                          ? ChallengeMode.compete
                          : ChallengeMode.coop),
              );
              if (widget.onShare != null) {
                await widget.onShare!(ch);
              } else {
                await saveChallenges(ref, [...challengesOf(data.meta), ch]);
              }
              if (!context.mounted) return;
              Navigator.of(context).pop();
              toast(
                context,
                _tomorrow
                    ? 'تحدي ${src.title} يبدأ بكرة.'
                    : 'بدأ تحدي ${src.title}. بالتوفيق!',
              );
            },
      children: [
        // بعد الاختيار تنطوي القائمة في صف، واللمسة ترجّعها.
        if (src == null || _srcOpen) ...[
          FieldLabel('وش تتحدى فيه؟', key: _srcKey),
          OptionGrid(
            columns: 2,
            children: [
              for (final s in srcs)
                OptionTile(
                  label: s.title,
                  icon: challengeIcon(s.icon),
                  selected: s.id == _src,
                  onTap: () => _pick(s),
                ),
            ],
          ),
        ],
        // الباقي صفوف بقيمتها الحالية، واللمسة تفتح الاختيار.
        SettingGroup(
          children: [
            if (src != null && !_srcOpen)
              SettingRow(
                icon: challengeIcon(src.icon),
                label: 'التحدي',
                value: src.title,
                onTap: () => setState(() => _srcOpen = true),
              ),
            if (src?.unit != null)
              SettingRow(
                label: 'هدف اليوم',
                value: _amount && _target != null
                    ? amountText(_target!, src!.unit!)
                    : 'سويتها وبس',
                onTap: () async {
                  final v = await pickOne<num>(
                    context,
                    title: src!.unit == ChallengeUnit.prayers
                        ? 'كم صلاة في وقتها؟'
                        : 'كم في اليوم؟',
                    // 0 = بدون كمية، «سويتها» تكفي.
                    values: [if (!src.amountOnly) 0, ...src.targets],
                    label: (n) =>
                        n == 0 ? 'سويتها وبس' : amountText(n, src.unit!),
                    selected: _amount ? _target : 0,
                  );
                  if (v == null) return;
                  setState(() {
                    _amount = v != 0;
                    if (v != 0) _target = v;
                  });
                },
              ),
            SettingRow(
              label: 'المدة',
              value: daysCount(_days),
              onTap: () async {
                final v = await pickOne<int>(
                  context,
                  title: 'كم يوم؟',
                  values: const [7, 14, 21, 30],
                  label: (d) => nums(daysCount(d)),
                  selected: _days,
                );
                if (v != null) setState(() => _days = v);
              },
            ),
            if (offs.length > 1)
              SettingRow(
                label: 'تسمح لنفسك تفوّت؟',
                value: _offLabel(_off),
                onTap: () async {
                  final v = await pickOne<int>(
                    context,
                    title: 'تسمح لنفسك تفوّت؟',
                    values: offs,
                    label: _offLabel,
                    selected: _off,
                  );
                  if (v != null) setState(() => _off = v);
                },
              ),
            if (widget.onShare != null && src != null)
              SettingRow(
                label: 'كيف نلعبها؟',
                value: _compete && !src.coopOnly ? 'نتنافس' : 'نتشجّع سوا',
                hint: src.coopOnly ? 'بدون ترتيب ولا فائز' : null,
                onTap: src.coopOnly
                    ? null
                    : () async {
                        final v = await pickOne<bool>(
                          context,
                          title: 'كيف نلعبها؟',
                          values: const [false, true],
                          label: (v) => v ? 'نتنافس' : 'نتشجّع سوا',
                          selected: _compete,
                        );
                        if (v != null) setState(() => _compete = v);
                      },
              ),
            SettingRow(
              label: 'البداية',
              value: _tomorrow ? 'بكرة' : 'اليوم',
              onTap: () async {
                final v = await pickOne<bool>(
                  context,
                  title: 'متى نبدأ؟',
                  values: const [false, true],
                  label: (v) => v ? 'بكرة' : 'اليوم',
                  selected: _tomorrow,
                );
                if (v != null) setState(() => _tomorrow = v);
              },
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (src != null)
          Text(_summary(src), style: T.body.copyWith(color: c.ink2)),
        const SizedBox(height: 10),
        const _HowNote(),
      ],
    );
  }

  static String _offLabel(int o) => switch (o) {
    0 => 'ولا يوم',
    1 => 'يوم واحد',
    2 => 'يومين',
    _ => nums('$o أيام'),
  };

  String _summary(ChallengeSource s) {
    final per = _amount && _target != null && s.unit != null
        ? '${amountText(_target!, s.unit!)} ${s.title} في اليوم'
        : '${s.title} كل يوم';
    final g = _off == 0
        ? 'كل الأيام'
        : '${_days - _off} من ${daysCount(_days)}';
    return nums('$per، لمدة ${daysCount(_days)}. تفوز لو كمّلت $g.');
  }
}

// ---------------------------------------------------------------------------
// تفاصيل التحدي
// ---------------------------------------------------------------------------

class ChallengeDetailPage extends ConsumerWidget {
  const ChallengeDetailPage({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final p = ref
        .watch(challengeProgressProvider)
        .where((p) => p.challenge.id == id)
        .firstOrNull;
    if (p == null) {
      return Scaffold(appBar: AppBar());
    }
    final ch = p.challenge;
    final over = ch.overOn(today);
    final ratio = ch.goal == 0 ? 0.0 : (p.met / ch.goal).clamp(0.0, 1.0);
    return Scaffold(
      appBar: AppBar(title: Text('تحدي ${ch.title}')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
          children: [
            MCard(
              child: Row(
                children: [
                  ProgressRing(
                    progress: ratio,
                    size: 84,
                    stroke: 7,
                    color: p.won ? c.good : c.accent,
                    child: p.won
                        ? Icon(Icons.emoji_events, color: c.good, size: 32)
                        : Text(
                            fmtCount(p.met, ch.goal),
                            style: T.label.copyWith(fontSize: 13),
                          ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(ch.goalText, style: T.cardTitle),
                        const SizedBox(height: 4),
                        Text(
                          over
                              ? (p.won
                                    ? nums(
                                        'فزت! ${p.met} من ${daysCount(ch.days)}',
                                      )
                                    : nums(
                                        'خلص بـ${p.met} من ${ch.goal}. ما عليه، نعيده.',
                                      ))
                              : challengeStatus(p),
                          style: T.meta.copyWith(color: c.ink2),
                        ),
                        if (p.streak > 1) ...[
                          const SizedBox(height: 2),
                          Text(
                            nums(
                              '${countOf(p.streak, 'يوم', 'أيام', two: 'يومين')} ورا بعض 🔥',
                            ),
                            style: T.meta.copyWith(color: c.good),
                          ),
                        ],
                        if (!over && !p.reachable) ...[
                          const SizedBox(height: 2),
                          Text(
                            'ما يمديك توصل الهدف هالمرة، بس كمّل للعادة.',
                            style: T.meta.copyWith(color: c.amber),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (!over)
              if (loggableDay(ch, today) case final d?) ...[
                const SizedBox(height: 12),
                MCard(
                  child: DayLogActions(
                    challenge: ch,
                    day: d,
                    mark: p.marks[d.difference(ch.start)],
                    amount: p.amounts[d.difference(ch.start)],
                  ),
                ),
              ],
            const SectionTitle('الأيام'),
            MCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _DayGrid(
                    progress: p,
                    onDay: over
                        ? null
                        : (d) => showDayLogSheet(context, ref, p, d),
                  ),
                  if (!over && p.dayNumber > 1) ...[
                    const SizedBox(height: 8),
                    Text(
                      'نسيت يوم؟ اضغط عليه وسجّله.',
                      style: T.meta.copyWith(color: c.muted),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      _Legend(color: c.good, label: 'تمّ'),
                      if (ch.metric == ChallengeMetric.amount ||
                          ch.src == 'fast')
                        _Legend(color: c.amber, label: 'ناقص'),
                      _Legend(color: c.lineStrong, label: 'فات'),
                      _Legend(color: c.sunk, label: 'جاي'),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const _HowNote(),
            const SizedBox(height: 14),
            SettingsGroup(
              children: [
                if (over)
                  SettingsRow(
                    icon: Icons.replay,
                    title: 'نعيده',
                    onTap: () => openNewChallenge(context, again: ch),
                  )
                else
                  SettingsRow(
                    icon: Icons.stop_circle_outlined,
                    title: 'أوقف التحدي',
                    subtitle: 'ينتقل لـ«إنجازاتنا» بنتيجته لين اليوم',
                    onTap: () async {
                      final ok = await _ask(
                        context,
                        'نوقف تحدي ${ch.title}؟',
                        'أوقفه',
                      );
                      if (!ok) return;
                      await saveChallenges(ref, [
                        for (final x in challengesOf(
                          ref.read(appDataProvider).meta,
                        ))
                          x.id == ch.id ? x.copyWith(stopped: today) : x,
                      ]);
                    },
                  ),
                SettingsRow(
                  icon: Icons.delete_outline,
                  title: 'احذف التحدي',
                  danger: true,
                  onTap: () async {
                    final ok = await _ask(
                      context,
                      'نحذف تحدي ${ch.title}؟ سجلاتك نفسها تبقى.',
                      'احذفه',
                    );
                    if (!ok) return;
                    await saveChallenges(ref, [
                      for (final x in challengesOf(
                        ref.read(appDataProvider).meta,
                      ))
                        if (x.id != ch.id) x,
                    ]);
                    if (context.mounted) Navigator.of(context).pop();
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Future<bool> _ask(BuildContext context, String q, String yes) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(q),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('لا'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(yes),
          ),
        ],
      ),
    ) ==
    true;

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});
  final Color color;
  final String label;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 4),
      Text(label, style: T.micro.copyWith(color: context.c.muted)),
    ],
  );
}

/// شبكة الأيام: رقم اليوم ولونه، وكمية اليوم تحته لو له كمية.
class _DayGrid extends StatelessWidget {
  const _DayGrid({required this.progress, this.onDay});
  final ChallengeProgress progress;

  /// لمسة على يوم مضى أو اليوم.
  final ValueChanged<Day>? onDay;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ch = progress.challenge;
    return LayoutBuilder(
      builder: (context, box) {
        const cols = 7;
        const gap = 6.0;
        final w = (box.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (var i = 0; i < progress.marks.length; i++)
              _cell(context, c, ch, i, w),
          ],
        );
      },
    );
  }

  Widget _cell(BuildContext context, MColors c, Challenge ch, int i, double w) {
    final m = progress.marks[i];
    final a = progress.amounts[i];
    final bg = switch (m) {
      DayMark.met => c.good,
      DayMark.partial => c.amber,
      DayMark.missed => c.lineStrong,
      DayMark.today => c.accentSoft,
      DayMark.future => c.sunk,
    };
    final fg = m == DayMark.met || m == DayMark.partial ? c.onAccent : c.ink2;
    final d = ch.start.add(i);
    final tap =
        onDay == null ||
            m == DayMark.future ||
            (m == DayMark.today && ch.src == 'sleep')
        ? null
        : () => onDay!(d);
    return Semantics(
      label:
          '${fmtDayShort(d)} ${switch (m) {
            DayMark.met => 'تمّ',
            DayMark.partial => 'ناقص',
            DayMark.missed => 'فات',
            DayMark.today => 'اليوم',
            DayMark.future => 'جاي',
          }}',
      excludeSemantics: true,
      button: tap != null,
      onTap: tap,
      child: GestureDetector(
        onTap: tap,
        child: Container(
          width: w,
          height: w,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(R.sm),
            border: m == DayMark.today
                ? Border.all(color: c.accent, width: 1.5)
                : null,
          ),
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                nums(i + 1),
                style: T.label.copyWith(color: fg, fontSize: 12.5),
              ),
              if (ch.unit != null &&
                  ch.metric == ChallengeMetric.amount &&
                  a != null &&
                  a > 0 &&
                  w > 36)
                Text(
                  amountText(a, ch.unit!).split(' ').first,
                  style: T.micro.copyWith(color: fg, fontSize: 9.5),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// في «تقدّمي › إنجازي»: التحديات الشغّالة، وآخر اللي خلص.
class ChallengesSummary extends ConsumerWidget {
  const ChallengesSummary({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final all = ref.watch(challengeProgressProvider);
    if (all.isEmpty) return const SizedBox.shrink();
    final live = all.where((p) => !p.challenge.overOn(today)).take(2);
    final done = all
        .where(
          (p) =>
              p.challenge.overOn(today) &&
              today.difference(p.challenge.stopped ?? p.challenge.end) <= 30,
        )
        .toList();
    final won = done.where((p) => p.won).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(
            'التحديات',
            trailing: TextButton(
              onPressed: () => openChallenges(context),
              child: const Text('الكل'),
            ),
          ),
          for (final p in live) ...[
            ChallengeCard(progress: p),
            const SizedBox(height: 8),
          ],
          if (done.isNotEmpty)
            SettingsGroup(
              children: [
                SettingsRow(
                  icon: Icons.emoji_events_outlined,
                  title: 'إنجازاتنا',
                  subtitle: nums(
                    won == 0
                        ? '${done.length} تحدي خلص هالشهر'
                        : 'فزت بـ$won من ${done.length} تحدي هالشهر',
                  ),
                  onTap: () =>
                      pushPage(context, const ChallengesPage(showDone: true)),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
