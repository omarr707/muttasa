import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:go_router/go_router.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../services/fx.dart';
import '../../state/providers.dart';
import '../day/wake_reflow.dart' show reflowAfterWake;
import '../day/day_screen.dart' show endedFilter;
import '../day/night.dart' show journalOf, journalQuestionFor, saveJournal;
import '../day/light_day_sheet.dart'
    show reviewDayOf, reviewDoneKey, showWeeklyReview;
import '../day/sleep_log.dart';
import 'day_review.dart';
import '../day/nap.dart' show napMinutesOf;
import '../day/sleep_now.dart' show activeSleepNow, endSleepNow, setNapLying;

// ---------------------------------------------------------------------------
// صفحة الليل: تتفعل مع آخر مهمة في اليوم.
// المساء: ملخص يومك، تقييمه، سطر تدوين، اللي ما جاوبت عليه، بكرة، و«نمت».
// النوم: شاشة هادية فيها «صحيت» بس.
// الصباح: نمت كم، كيف صحيت، وأول يومك.
// ---------------------------------------------------------------------------

/// ألوان الليل ثابتة (داكن هادي في الوضعين).
class NightInk {
  static const bg = Color(0xFF1E1526);
  static const deep = Color(0xFF120C18);
  static const card = Color(0xFF2A1F33);
  static const ink = Color(0xFFF6E9DE);
  static const muted = Color(0xFFB5A6B0);
  static const line = Color(0xFF3A2C44);
  static const accent = Color(0xFFE3A6BD);
  static const moon = Color(0xFFF3D9C6);
  static const onAccent = Color(0xFF2A1222);
  static const good = Color(0xFF6FCB95);
  static const warn = Color(0xFFF2826A);
}

enum NightMode { evening, sleeping, morning }

/// «لسّا صاحي»: ما ندخل وضع النوم التلقائي لهالليلة.
String awakeKey(Day night) => 'sleep.awake.${night.key}';

/// أي ليلة وأي حالة الحين. [auto] = وضع النوم دخل لحاله بموعد النوم
/// (ما ضغط «نمت»).
({Day night, NightMode mode, bool auto}) nightStateOf(
  WidgetRef ref, {
  bool listen = true,
}) {
  V get<V>(ProviderListenable<V> p) => listen ? ref.watch(p) : ref.read(p);
  final today = get(todayProvider);
  final now = get(nowMinuteProvider);
  final meta = get(appDataProvider.select((d) => d.meta));
  final prev = sleepLogOf(meta, today.prev);
  final cur = sleepLogOf(meta, today);
  if (cur?.sleeping ?? false) {
    return (night: today, mode: NightMode.sleeping, auto: false);
  }
  if (prev?.sleeping ?? false) {
    return (night: today.prev, mode: NightMode.sleeping, auto: false);
  }
  // النوم التلقائي: داخل فترة نوم مخططة وما سجّل شي ولا قال «لسّا صاحي».
  // الفترات من المحرك: نوم الليل، نوم النهار بعد الوردية، أو فترتين.
  final plan = get(dayPlanProvider(today));
  bool free(Day n, SleepLog? log) => log == null && meta[awakeKey(n)] == null;
  final early = plan.busy
      .where((b) => b.kind == BusyKind.sleep && b.span.start < plan.wake)
      .where((b) => b.span.start <= now && now < b.span.end)
      .firstOrNull;
  // موعد نوم أمس بعد نص الليل (مثل 1:30 ص): ما نعتبره نايم قبله.
  final lateBed = get(dayPlanProvider(today.prev)).bedtime - minutesPerDay;
  final beforeBed = early != null && early.span.start == 0 && now < lateBed;
  if (early != null && !beforeBed && free(today.prev, prev)) {
    return (night: today.prev, mode: NightMode.sleeping, auto: true);
  }
  // نوم المساء من موعد النوم (ما فيه وردية ليلية الليلة).
  final evening = plan.busy.any(
    (b) => b.kind == BusyKind.sleep && b.span.end == minutesPerDay,
  );
  if (evening && now >= plan.bedtime && free(today, cur)) {
    return (night: today, mode: NightMode.sleeping, auto: true);
  }
  if ((prev?.complete ?? false) && now < 14 * 60) {
    return (night: today.prev, mode: NightMode.morning, auto: false);
  }
  // بعد منتصف الليل وقبل الصحيان (قال «لسّا صاحي»): الليلة ليلة أمس.
  final wake = get(dayPlanProvider(today)).wake;
  if (prev == null && now < wake - 60) {
    return (night: today.prev, mode: NightMode.evening, auto: false);
  }
  return (night: today, mode: NightMode.evening, auto: false);
}

/// هل لازم نفتح شاشة النوم مباشرة؟ (فتح التطبيق وهو نايم).
bool isAsleep(WidgetRef ref) =>
    activeSleepNow(ref.read(appDataProvider).meta, ref.read(clockProvider)) !=
        null ||
    nightStateOf(ref, listen: false).mode == NightMode.sleeping;

/// أول فتح بعد وقت الصحيان: إذا كان في النوم التلقائي نسجّل الليلة
/// (من موعد النوم لموعد الصحيان) ويقدر يعدّلها من «صباح الخير».
Future<void> autoWake(WidgetRef ref) async {
  final today = ref.read(todayProvider);
  final now = ref.read(nowMinuteProvider);
  final night = today.prev;
  final meta = ref.read(appDataProvider).meta;
  if (sleepLogOf(meta, night) != null || meta[awakeKey(night)] != null) {
    return;
  }
  final plan = ref.read(dayPlanProvider(today));
  final wake = plan.wake;
  // نوم النهار بعد الوردية يخلص متأخر، فنعطيه لين المغرب تقريبًا.
  if (now < wake || now >= (wake > 12 * 60 ? 20 * 60 : 14 * 60)) return;
  final spans = [
    for (final b in plan.busy)
      if (b.kind == BusyKind.sleep && b.span.start < wake) b.span,
  ]..sort((a, b) => a.start.compareTo(b.start));
  final base = DateTime(night.year, night.month, night.day);
  // من بداية أول فترة (من 12 = موعد نوم أمس) لين الصحيان، والفجوات صحيان.
  final first = spans.isEmpty ? 0 : spans.first.start;
  final startAbs = first == 0
      ? ref.read(dayPlanProvider(night)).bedtime
      : minutesPerDay + first;
  var awake = 0;
  for (var k = 1; k < spans.length; k++) {
    final gap = spans[k].start - spans[k - 1].end;
    if (gap > 0) awake += gap;
  }
  await saveSleepLog(
    ref,
    night,
    SleepLog(
      start: base.add(Duration(minutes: startAbs)),
      end: base.add(Duration(minutes: minutesPerDay + wake)),
      awake: awake,
    ),
  );
}

class NightPage extends ConsumerWidget {
  const NightPage({super.key, this.evening = false});

  /// من بطاقة «النوم»: صفحة المساء دايم (التقييم والتدوين).
  final bool evening;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    var s = nightStateOf(ref);
    if (evening && s.mode == NightMode.morning) {
      s = (
        night: ref.watch(todayProvider),
        mode: NightMode.evening,
        auto: false,
      );
    }
    // قيلولة أو «بنام الحين»: نفس وضع النوم.
    final nap = ref.watch(
      appDataProvider.select(
        (d) => activeSleepNow(d.meta, ref.read(clockProvider)) != null,
      ),
    );
    if (nap) {
      s = (night: s.night, mode: NightMode.sleeping, auto: false);
    }
    final body = nap
        ? const _NapSleeping()
        : switch (s.mode) {
            NightMode.evening => _Evening(night: s.night),
            NightMode.sleeping => _Sleeping(night: s.night, auto: s.auto),
            NightMode.morning => _Morning(night: s.night),
          };
    return Theme(
      data: Theme.of(context).copyWith(
        scaffoldBackgroundColor: s.mode == NightMode.sleeping
            ? NightInk.deep
            : NightInk.bg,
        iconTheme: const IconThemeData(color: NightInk.ink),
        textSelectionTheme: const TextSelectionThemeData(
          cursorColor: NightInk.accent,
        ),
      ),
      child: Builder(
        builder: (context) => Scaffold(
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            foregroundColor: NightInk.ink,
            elevation: 0,
            scrolledUnderElevation: 0,
            leading: BackButton(onPressed: () => _leave(context)),
          ),
          body: SafeArea(
            top: false,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 500),
              child: KeyedSubtree(key: ValueKey(s.mode), child: body),
            ),
          ),
        ),
      ),
    );
  }
}

void _leave(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go('/day');
  }
}

TextStyle get _h => const TextStyle(
  fontFamily: fontDisplay,
  fontSize: 24,
  fontWeight: FontWeight.w500,
  color: NightInk.ink,
  height: 1.4,
);

TextStyle get _sub => T.meta.copyWith(
  color: NightInk.muted,
  fontWeight: FontWeight.w400,
  height: 1.6,
);

class _Box extends StatelessWidget {
  const _Box({required this.title, required this.child, this.trailing});
  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
    decoration: BoxDecoration(
      color: NightInk.card,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: NightInk.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: T.label.copyWith(color: NightInk.muted),
              ),
            ),
            ?trailing,
          ],
        ),
        const SizedBox(height: 10),
        child,
      ],
    ),
  );
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.onTap,
    this.icon,
    this.primary = false,
  });
  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final bool primary;

  @override
  Widget build(BuildContext context) => Material(
    color: primary ? NightInk.accent : NightInk.bg,
    shape: StadiumBorder(
      side: BorderSide(color: primary ? NightInk.accent : NightInk.line),
    ),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 15,
                color: primary ? NightInk.onAccent : NightInk.accent,
              ),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: T.micro.copyWith(
                color: primary ? NightInk.onAccent : NightInk.ink,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// المساء
// ---------------------------------------------------------------------------

const _rates = [
  (Icons.sentiment_very_dissatisfied_outlined, 'صعب'),
  (Icons.sentiment_dissatisfied_outlined, 'متعب'),
  (Icons.sentiment_neutral_outlined, 'عادي'),
  (Icons.sentiment_satisfied_outlined, 'حلو'),
  (Icons.sentiment_very_satisfied_outlined, 'رائع'),
];

String dayRateKey(Day d) => 'day.rate.${d.key}';

class _Evening extends ConsumerStatefulWidget {
  const _Evening({required this.night});
  final Day night;
  @override
  ConsumerState<_Evening> createState() => _EveningState();
}

class _EveningState extends ConsumerState<_Evening> {
  late final _text = TextEditingController(
    text: journalOf(ref.read(appDataProvider).meta, widget.night)?.answer,
  );
  var _shift = 0;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final date = widget.night;
    final today = ref.watch(todayProvider);
    final now = ref.watch(nowMinuteProvider);
    final plan = ref.watch(dayPlanProvider(date));
    final tomorrow = ref.watch(dayPlanProvider(date.next));
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final name = ref.watch(
      appDataProvider.select((d) => d.profile?.name ?? ''),
    );
    final ctrl = ref.read(appDataProvider.notifier);
    final progress = dayProgress(plan);
    final ended = endedFilter(ref, date);
    final open = plan.items
        .where(
          (i) =>
              i.counted &&
              ended(i) &&
              (i.status == ItemStatus.pending || i.status == ItemStatus.missed),
        )
        .toList();
    final rate = int.tryParse(meta[dayRateKey(date)] ?? '');
    final reviewCount = reviewItemsOf(
      plan,
      ref.watch(appDataProvider.select((d) => d.settings)),
      wholeDay: date.isBefore(today),
      now: now,
    ).length;
    final old = journalOf(meta, date);
    final q = old != null && _shift == 0
        ? old.question
        : journalQuestionFor(date, shift: _shift);
    final saved = old != null && old.answer == _text.text.trim();

    // لو نمت الحين: كم ساعة لين صحيانك؟
    final nowAbs = date == today ? now : now + minutesPerDay;
    final wakeAbs = minutesPerDay + tomorrow.wake;
    final left = (wakeAbs - nowAbs).clamp(0, 24 * 60);
    final first = tomorrow.items
        .where((i) => i.start >= tomorrow.wake && !i.partner)
        .take(3)
        .toList();
    final ramadan = tomorrow.context?.ramadan ?? false;
    final suhoor = tomorrow.items
        .where((i) => i.kind == ItemKind.meal && i.title.contains('سحور'))
        .firstOrNull;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        const Icon(Icons.nightlight_round, color: NightInk.moon, size: 30),
        const SizedBox(height: 8),
        Text(name.isEmpty ? 'مساء الخير' : 'مساء الخير يا $name', style: _h),
        Text('يومك قرّب يخلص. دقيقة وحدة قبل النوم.', style: _sub),
        const SizedBox(height: 16),
        // خيار واضح: تراجع يومك بندًا بندًا، أو تروح للنوم على طول.
        Row(
          children: [
            Expanded(
              child: _BigChoice(
                icon: Icons.fact_check_outlined,
                title: 'راجع يومي',
                sub: reviewCount == 0
                    ? 'كل شي بدأ وقته'
                    : 'سوّيت ولا لا؟ · ${nums(reviewCount)}',
                primary: true,
                onTap: () => showDayReview(context, date),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _BigChoice(
                icon: Icons.bedtime_outlined,
                title: 'نوم على طول',
                sub: 'بدون مراجعة الليلة',
                onTap: () => startSleep(ref, date),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _Box(
          title: 'يومك',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                progress.total == 0
                    ? 'يوم خفيف'
                    : 'سوّيت ${nums(progress.done)} من ${nums(progress.total)}',
                style: T.cardTitle.copyWith(color: NightInk.ink),
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: progress.ratio,
                  minHeight: 6,
                  color: NightInk.accent,
                  backgroundColor: NightInk.line,
                ),
              ),
              if (progress.total > 0 && progress.ratio >= .5) ...[
                const SizedBox(height: 8),
                Text(
                  progress.ratio >= .8
                      ? 'يوم مليان. تستاهل ترتاح.'
                      : 'أكثر من النص. كل يوم خطوة.',
                  style: _sub,
                ),
              ],
            ],
          ),
        ),
        _Box(
          title: 'كيف كان يومك؟',
          child: Row(
            children: [
              for (var k = 0; k < _rates.length; k++)
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      Fx.tap();
                      ctrl.setMeta(dayRateKey(date), '${k + 1}');
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        children: [
                          Icon(
                            _rates[k].$1,
                            size: 28,
                            color: rate == k + 1
                                ? NightInk.accent
                                : NightInk.muted,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _rates[k].$2,
                            style: T.micro.copyWith(
                              color: rate == k + 1
                                  ? NightInk.ink
                                  : NightInk.muted,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        _Box(
          title: 'سطر واحد يكفي',
          trailing: GestureDetector(
            onTap: () => setState(() => _shift++),
            child: const Icon(Icons.autorenew, size: 18, color: NightInk.muted),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(q, style: T.cardTitle.copyWith(color: NightInk.ink)),
              const SizedBox(height: 8),
              TextField(
                controller: _text,
                minLines: 1,
                maxLines: 4,
                style: const TextStyle(color: NightInk.ink),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'اكتب هنا… (يبقى في جوالك بس)',
                  hintStyle: const TextStyle(color: NightInk.muted),
                  filled: true,
                  fillColor: NightInk.bg,
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: NightInk.line),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: NightInk.line),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: saved
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.check_circle,
                            size: 16,
                            color: NightInk.good,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'انحفظ',
                            style: T.micro.copyWith(color: NightInk.good),
                          ),
                        ],
                      )
                    : _Pill(
                        label: 'احفظ',
                        primary: true,
                        onTap: () async {
                          final a = _text.text.trim();
                          if (a.isEmpty) return;
                          FocusScope.of(context).unfocus();
                          final r = rate == null ? null : _rates[rate - 1].$2;
                          await saveJournal(ref, date, q, a, mood: r);
                          if (mounted) setState(() => _shift = 0);
                        },
                      ),
              ),
            ],
          ),
        ),
        if (open.isNotEmpty)
          _Box(
            title: 'ما جاوبت عليها · ${nums(open.length)}',
            child: Column(
              children: [
                for (final i in open)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                i.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: T.body.copyWith(color: NightInk.ink),
                              ),
                              Text(
                                fmtRange(i.start, i.end),
                                style: T.micro.copyWith(
                                  color: NightInk.muted,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                            ],
                          ),
                        ),
                        _Pill(
                          label: 'سوّيتها',
                          icon: Icons.check,
                          onTap: () => ctrl.markDone(date, i),
                        ),
                        const SizedBox(width: 6),
                        _Pill(
                          label: 'لا',
                          onTap: () =>
                              ctrl.setStatus(date, i, ItemStatus.notDone),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 4),
                Text('عادي، بكرة يوم جديد.', style: _sub),
              ],
            ),
          ),
        _Box(
          title: 'بكرة',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Line(Icons.wb_twilight, 'تصحى', fmtTime(tomorrow.wake)),
              if (ramadan && suhoor != null)
                _Line(Icons.restaurant, 'السحور', fmtTime(suhoor.start)),
              for (final i in first)
                if (i != suhoor) _Line(null, i.title, fmtTime(i.start)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 52,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: NightInk.accent,
              foregroundColor: NightInk.onAccent,
              textStyle: T.cardTitle,
            ),
            onPressed: () => startSleep(ref, date),
            icon: const Icon(Icons.bedtime),
            label: const Text('نمت'),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          left >= 7 * 60
              ? 'لو نمت الحين تاخذ ${fmtDurShort(left)} نوم.'
              : 'لو نمت الحين تاخذ ${fmtDurShort(left)}، أقل من ${nums(7)} ساعات.',
          textAlign: TextAlign.center,
          style: _sub.copyWith(
            color: left >= 7 * 60 ? NightInk.muted : NightInk.warn,
          ),
        ),
      ],
    );
  }
}

class _BigChoice extends StatelessWidget {
  const _BigChoice({
    required this.icon,
    required this.title,
    required this.sub,
    required this.onTap,
    this.primary = false,
  });
  final IconData icon;
  final String title;
  final String sub;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) => Material(
    color: primary ? NightInk.accent : NightInk.card,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: primary ? NightInk.accent : NightInk.line),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              icon,
              size: 22,
              color: primary ? NightInk.onAccent : NightInk.accent,
            ),
            const SizedBox(height: 6),
            Text(
              title,
              style: T.cardTitle.copyWith(
                color: primary ? NightInk.onAccent : NightInk.ink,
              ),
            ),
            Text(
              sub,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: T.micro.copyWith(
                color: primary
                    ? NightInk.onAccent.withValues(alpha: .75)
                    : NightInk.muted,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line(this.icon, this.title, this.time);
  final IconData? icon;
  final String title;
  final String time;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        SizedBox(
          width: 22,
          child: icon == null
              ? const Icon(Icons.circle, size: 6, color: NightInk.muted)
              : Icon(icon, size: 16, color: NightInk.accent),
        ),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: T.body.copyWith(color: NightInk.ink),
          ),
        ),
        Text(time, style: T.meta.copyWith(color: NightInk.muted)),
      ],
    ),
  );
}

// ---------------------------------------------------------------------------
// النوم
// ---------------------------------------------------------------------------

class _Sleeping extends ConsumerWidget {
  const _Sleeping({required this.night, this.auto = false});
  final Day night;
  final bool auto;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final now = ref.watch(nowMinuteProvider);
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final plan = ref.watch(dayPlanProvider(night));
    final next = ref.watch(dayPlanProvider(night.next));
    final log = sleepLogOf(meta, night);
    final base = DateTime(night.year, night.month, night.day);
    final startAbs = log?.start?.difference(base).inMinutes ?? plan.bedtime;
    final nowAbs = night == today ? now : now + minutesPerDay;
    final wakeAbs = minutesPerDay + next.wake;
    final left = (wakeAbs - nowAbs).clamp(0, 24 * 60);
    final slept = (nowAbs - startAbs).clamp(0, 24 * 60);
    final ramadan = next.context?.ramadan ?? false;
    final suhoor = next.items
        .where((i) => i.kind == ItemKind.meal && i.title.contains('سحور'))
        .firstOrNull;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Spacer(),
          const Icon(Icons.bedtime, size: 64, color: NightInk.moon),
          const SizedBox(height: 16),
          Text(
            auto ? 'وقت النوم' : 'تصبح على خير',
            textAlign: TextAlign.center,
            style: _h,
          ),
          const SizedBox(height: 6),
          Text(
            auto
                ? 'دخلنا وضع النوم ${fmtTime(startAbs % minutesPerDay)} تلقائي · تصحى ${fmtTime(next.wake)}'
                : 'نايم من ${fmtTime(startAbs % minutesPerDay)} · تصحى ${fmtTime(next.wake)}',
            textAlign: TextAlign.center,
            style: _sub,
          ),
          if (slept > 0 && !auto)
            Text(
              'نمت ${fmtDurShort(slept)} لين الحين · باقي ${fmtDurShort(left)}',
              textAlign: TextAlign.center,
              style: _sub,
            ),
          const Spacer(),
          if (isLyingAwake(meta, night)) ...[
            Text(
              'في السرير من ${fmtTime(startAbs % minutesPerDay)} وما جاك النوم. '
              'نحسب نومك من لما تضغط «نمت الحين».',
              textAlign: TextAlign.center,
              style: _sub,
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 52,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: NightInk.accent,
                  foregroundColor: NightInk.onAccent,
                  textStyle: T.cardTitle,
                ),
                onPressed: () => fellAsleep(ref, night),
                icon: const Icon(Icons.bedtime),
                label: const Text('نمت الحين'),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 48,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: NightInk.ink,
                  side: const BorderSide(color: NightInk.line),
                ),
                onPressed: () async {
                  await fellAsleep(ref, night);
                  await undoSleep(ref, night);
                  await ref
                      .read(appDataProvider.notifier)
                      .setMeta(awakeKey(night), '1');
                },
                icon: const Icon(Icons.wb_twilight),
                label: const Text('قمت من السرير'),
              ),
            ),
          ]
          // صحى بالليل: «برجع أنام» أو «صحيت، أبدأ يومي».
          else if (log?.paused ?? false) ...[
            Text(
              'صحيت ${fmtTime(log!.pausedAt!.hour * 60 + log.pausedAt!.minute)}'
              ' · نمت ${fmtDurShort(log.pausedAt!.difference(log.start!).inMinutes - log.awake)} لين الحين',
              textAlign: TextAlign.center,
              style: _sub,
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 52,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: NightInk.accent,
                  foregroundColor: NightInk.onAccent,
                  textStyle: T.cardTitle,
                ),
                onPressed: () => resumeSleep(ref, night),
                icon: const Icon(Icons.bedtime),
                label: const Text('برجع أنام'),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 52,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: NightInk.ink,
                  side: const BorderSide(color: NightInk.line),
                  textStyle: T.cardTitle,
                ),
                onPressed: () =>
                    endSleep(context, ref, night, plannedBed: plan.bedtime),
                icon: const Icon(Icons.wb_sunny_outlined),
                label: const Text('صحيت، أبدأ يومي'),
              ),
            ),
          ] else ...[
            if (auto) ...[
              SizedBox(
                height: 52,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: NightInk.accent,
                    foregroundColor: NightInk.onAccent,
                    textStyle: T.cardTitle,
                  ),
                  onPressed: () => ref
                      .read(appDataProvider.notifier)
                      .setMeta(awakeKey(night), '1'),
                  child: const Text('لسّا صاحي'),
                ),
              ),
              const SizedBox(height: 8),
            ],
            SizedBox(
              height: 52,
              child: auto
                  ? OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: NightInk.ink,
                        side: const BorderSide(color: NightInk.line),
                        textStyle: T.cardTitle,
                      ),
                      onPressed: () => endSleep(
                        context,
                        ref,
                        night,
                        plannedBed: plan.bedtime,
                        assumeStart: true,
                      ),
                      icon: const Icon(Icons.wb_sunny_outlined),
                      label: const Text('صحيت'),
                    )
                  : FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: NightInk.ink,
                        foregroundColor: const Color(0xFF3B1A30),
                        textStyle: T.cardTitle,
                      ),
                      onPressed: () => endSleep(
                        context,
                        ref,
                        night,
                        plannedBed: plan.bedtime,
                      ),
                      icon: const Icon(Icons.wb_sunny_outlined),
                      label: Text(
                        ramadan && suhoor != null && nowAbs < wakeAbs - 60
                            ? 'صحيت للسحور'
                            : 'صحيت',
                      ),
                    ),
            ),
            // نام وما جاه النوم (أرق): ما نحسبه نوم لين «نمت الحين».
            if (nowAbs < wakeAbs - 60 && slept < 120) ...[
              const SizedBox(height: 8),
              SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: NightInk.ink,
                    side: const BorderSide(color: NightInk.line),
                  ),
                  onPressed: () => lieAwake(ref, night),
                  icon: const Icon(Icons.visibility_outlined),
                  label: const Text('ما جاني النوم للحين'),
                ),
              ),
            ],
            // صحيان قصير بالليل قبل موعد الصحيان بساعة أو أكثر.
            if (!auto && nowAbs < wakeAbs - 60 && slept >= 120) ...[
              const SizedBox(height: 8),
              SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: NightInk.ink,
                    side: const BorderSide(color: NightInk.line),
                  ),
                  onPressed: () => pauseSleep(ref, night),
                  icon: const Icon(Icons.nights_stay_outlined),
                  label: const Text('صحيت شوي، برجع أنام'),
                ),
              ),
            ],
            const SizedBox(height: 6),
            if (!auto)
              TextButton(
                style: TextButton.styleFrom(foregroundColor: NightInk.muted),
                onPressed: () => undoSleep(ref, night),
                child: const Text('ضغطت «نمت» بالغلط'),
              ),
          ],
        ],
      ),
    );
  }
}

/// قيلولة أو «بنام الحين»: وضع النوم الكامل مع «صحيت» و«ما جاني النوم».
class _NapSleeping extends ConsumerWidget {
  const _NapSleeping();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(clockProvider);
    final s = ref.watch(
      appDataProvider.select((d) => activeSleepNow(d.meta, t)),
    );
    if (s == null) return const SizedBox.shrink();
    int m(DateTime d) => d.hour * 60 + d.minute;
    final slept = t.difference(s.start).inMinutes;
    final wake = s.alarm ?? s.wake;
    final left = wake?.difference(t).inMinutes;
    Widget big(String label, IconData icon, VoidCallback onTap) => SizedBox(
      height: 52,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: NightInk.accent,
          foregroundColor: NightInk.onAccent,
          textStyle: T.cardTitle,
        ),
        onPressed: onTap,
        icon: Icon(icon),
        label: Text(label),
      ),
    );
    Widget line(String label, IconData icon, VoidCallback onTap) => SizedBox(
      height: 48,
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: NightInk.ink,
          side: const BorderSide(color: NightInk.line),
        ),
        onPressed: onTap,
        icon: Icon(icon),
        label: Text(label),
      ),
    );

    Future<void> woke() async {
      final slept = s.start;
      final got = await endSleepNow(ref);
      // تأخرت على الدوام؟ نأخّره لصحيانك + الطريق.
      final moved = await reflowAfterWake(ref, slept);
      if (!context.mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      _leave(context);
      final parts = [
        if (got >= 3) 'نمت ${fmtDurShort(got)} · انحسبت في «نومك»',
        ?moved,
      ];
      if (parts.isNotEmpty) {
        messenger?.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 6),
            content: Text(parts.join('\n')),
          ),
        );
      }
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Spacer(),
          const Icon(Icons.hotel_outlined, size: 64, color: NightInk.moon),
          const SizedBox(height: 16),
          Text(
            s.item != null ? 'قيلولة' : 'نوم مؤقت',
            textAlign: TextAlign.center,
            style: _h,
          ),
          const SizedBox(height: 6),
          Text(
            [
              s.lying
                  ? 'في السرير من ${fmtTime(m(s.start))}'
                  : 'نايم من ${fmtTime(m(s.start))}',
              if (wake != null)
                '${s.alarm != null ? 'المنبه' : 'تصحى'} ${fmtTime(m(wake))}',
            ].join(' · '),
            textAlign: TextAlign.center,
            style: _sub,
          ),
          if (!s.lying && slept > 0)
            Text(
              [
                'نمت ${fmtDurShort(slept)} لين الحين',
                if (left != null && left > 0) 'باقي ${fmtDurShort(left)}',
              ].join(' · '),
              textAlign: TextAlign.center,
              style: _sub,
            ),
          const SizedBox(height: 4),
          const Text(
            'التنبيهات ساكتة إلا الصلاة، وتنحسب مع نوم الليل في «نومك».',
            textAlign: TextAlign.center,
            style: TextStyle(color: NightInk.muted, fontSize: 12.5),
          ),
          const Spacer(),
          if (s.lying) ...[
            big('نمت الحين', Icons.bedtime, () => setNapLying(ref, false)),
            const SizedBox(height: 8),
            line('قمت، ما بنام', Icons.wb_twilight, woke),
          ] else ...[
            big('صحيت', Icons.wb_sunny_outlined, woke),
            if (slept < 60) ...[
              const SizedBox(height: 8),
              line(
                'ما جاني النوم للحين',
                Icons.visibility_outlined,
                () => setNapLying(ref, true),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// الصباح
// ---------------------------------------------------------------------------

class _Morning extends ConsumerWidget {
  const _Morning({required this.night});
  final Day night;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final now = ref.watch(nowMinuteProvider);
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final last = ref.watch(dayPlanProvider(night));
    final plan = ref.watch(dayPlanProvider(today));
    final name = ref.watch(
      appDataProvider.select((d) => d.profile?.name ?? ''),
    );
    final log = sleepLogOf(meta, night);
    if (log == null || !log.complete) return const SizedBox.shrink();
    final nap = napMinutesOf(last, meta);
    final total = log.minutes + nap;
    final s = sleepScore(meta, night, log, plannedBed: last.bedtime, nap: nap);
    // الحين وبعده بالترتيب: اللي شغّال يكتب جنبه «الحين».
    final first =
        plan.items
            .where(
              (i) => i.end > now && !i.isClosed && !i.partner && !i.companion,
            )
            .toList()
          ..sort((a, b) => a.start.compareTo(b.start));

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        const Icon(Icons.wb_sunny_outlined, color: NightInk.moon, size: 30),
        const SizedBox(height: 8),
        Text(name.isEmpty ? 'صباح الخير' : 'صباح الخير يا $name', style: _h),
        Text(
          'نمت ${fmtDurShort(total)}'
          '${nap > 0 ? ' (الليل ${fmtDurShort(log.minutes)} + قيلولة ${fmtDurShort(nap)})' : ''}'
          '${log.awake > 0 ? ' على فترتين' : ''}'
          '${total < 7 * 60 ? '، أقل من المعتاد. خذها بهدوء اليوم.' : '. بداية حلوة.'}',
          style: _sub,
        ),
        const SizedBox(height: 16),
        _Box(
          title: 'نومك',
          trailing: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 1),
            decoration: BoxDecoration(
              color: scoreColor(s.score).withValues(alpha: .18),
              border: Border.all(color: scoreColor(s.score)),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              'جودة ${nums(s.score)} · ${scoreLabel(s.score)}',
              style: T.micro.copyWith(color: NightInk.ink),
            ),
          ),
          child: FeelPicker(
            night: night,
            ink: NightInk.ink,
            muted: NightInk.muted,
            bg: NightInk.bg,
            line: NightInk.line,
            accent: NightInk.accent,
          ),
        ),
        if (first.isNotEmpty)
          _Box(
            title: 'أول يومك',
            child: Column(
              children: [
                for (final i in first.take(3))
                  _Line(
                    null,
                    i.title,
                    i.start <= now ? 'الحين' : fmtTime(i.start),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        SizedBox(
          height: 52,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: NightInk.accent,
              foregroundColor: NightInk.onAccent,
              textStyle: T.cardTitle,
            ),
            onPressed: () => context.go('/day'),
            child: const Text('ابدأ يومي'),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// مدخل الليل في آخر يومي
// ---------------------------------------------------------------------------

/// آخر سطر في يومي: شريط داكن صغير يفتح صفحة الليل. يتلوّن «الحين» إذا
/// خلصت آخر مهمة أو قرب وقت النوم.
class NightEntry extends ConsumerWidget {
  const NightEntry({super.key, required this.plan});
  final DayPlan plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final now = ref.watch(nowMinuteProvider);
    final date = plan.date;
    if (plan.bedtime >= minutesPerDay || date != today) {
      return const SizedBox.shrink();
    }
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final next = ref.watch(dayPlanProvider(date.next));
    final len = minutesPerDay + next.wake - plan.bedtime;
    final lastEnd = plan.items
        .where((i) => !i.partner && i.end <= plan.bedtime)
        .fold<int>(0, (m, i) => i.end > m ? i.end : m);
    final active = now >= lastEnd || plan.bedtime - now <= 60;
    final rated = (meta['day.rate.${date.key}'] ?? '').isNotEmpty;
    final wrote = (meta['journal.d.${date.key}'] ?? '').isNotEmpty;
    // آخر الأسبوع: زر المراجعة (بعد أول أسبوع).
    final joined = ref.read(appDataProvider).profile?.joinedAt;
    final usedWeek =
        joined != null &&
        !Day(joined.year, joined.month, joined.day).add(7).isAfter(today);
    final review =
        usedWeek &&
        today.weekday == reviewDayOf(ref) &&
        meta[reviewDoneKey(today)] == null;
    Widget check(String t, bool done) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          done ? Icons.check_circle : Icons.radio_button_unchecked,
          size: 14,
          color: done ? NightInk.accent : NightInk.muted,
        ),
        const SizedBox(width: 4),
        Text(t, style: T.micro.copyWith(color: NightInk.ink)),
      ],
    );
    return Material(
      color: NightInk.bg,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: active ? context.c.now : NightInk.line,
          width: active ? 2 : 1,
        ),
      ),
      child: InkWell(
        onTap: () => context.push('/night?evening=1'),
        child: Stack(
          children: [
            const PositionedDirectional(
              end: 8,
              top: 6,
              child: Icon(
                Icons.nightlight_round,
                size: 40,
                color: NightInk.moon,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'النوم',
                    style: T.cardTitle.copyWith(color: NightInk.ink),
                  ),
                  Text(
                    'تنام ${fmtTime(plan.bedtime)} · تصحى ${fmtTime(next.wake)}'
                    ' · ${fmtDurShort(len)}',
                    style: T.micro.copyWith(
                      color: NightInk.muted,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'راجع يومك أو نام على طول، بكيفك.',
                    style: T.micro.copyWith(
                      color: NightInk.muted,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 14,
                    children: [
                      check('قيّمت يومك', rated),
                      check('كتبت سطر', wrote),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (review) ...[
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: NightInk.ink,
                            side: const BorderSide(color: NightInk.line),
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () => showWeeklyReview(context, ref),
                          child: const Text('مراجعة الأسبوع'),
                        ),
                        const SizedBox(width: 8),
                      ],
                      const Spacer(),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: active
                              ? NightInk.accent
                              : NightInk.card,
                          foregroundColor: active
                              ? NightInk.onAccent
                              : NightInk.ink,
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () => context.push('/night?evening=1'),
                        child: const Text('جهّز ليلتك'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
