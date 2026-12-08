import 'dart:convert';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import 'nap.dart' show recordNap;
import '../night/night_page.dart' show NightMode, nightStateOf;
import 'wake_reflow.dart' show napWorkWarning;
import 'sleep_log.dart' show startSleep;

// ---------------------------------------------------------------------------
// «بنام الحين»: نوم مؤقت من زر +. الصفحة تحط شريط «نوم مؤقت» فوق مع
// «صحيت»، والتنبيهات تسكت إلا الصلاة، والمنبه (20د/45د/ساعة…) يرن بتنبيه.
// قرب وقت النوم أو بعد نص الليل يصير نومة الليل نفسها (شاشة النوم).
// ---------------------------------------------------------------------------

const sleepNowKey = 'sleepnow';

class SleepNow {
  const SleepNow(
    this.start,
    this.alarm, {
    this.wake,
    this.tone,
    this.item,
    this.lying = false,
  });
  final DateTime start;

  /// القيلولة من الجدول ('يوم|مفتاح'): «صحيت» تسجّلها منجزة بمدتها.
  final String? item;

  /// «ما جاني النوم للحين»: في السرير وما نام، والعدّ يبدأ من «نمت الحين».
  final bool lying;

  SleepNow copyWith({DateTime? start, bool? lying}) => SleepNow(
    start ?? this.start,
    alarm,
    wake: wake,
    tone: tone,
    item: item,
    lying: lying ?? this.lying,
  );

  /// وقت المنبه بصوت، أو null لو اخترت «لا، بس سجّل».
  final DateTime? alarm;

  /// متى ناوي تصحى (حتى بدون منبه): نهاية السكوت.
  final DateTime? wake;

  /// صوت المنبه (ملف بدون امتداد)، أو null لصوت الجوال.
  final String? tone;

  String encode() => jsonEncode({
    's': start.toIso8601String(),
    if (alarm != null) 'a': alarm!.toIso8601String(),
    if (wake != null) 'w': wake!.toIso8601String(),
    if (tone != null) 't': tone,
    if (item != null) 'i': item,
    if (lying) 'l': true,
  });

  static SleepNow? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final s = DateTime.tryParse(j['s'] as String? ?? '');
      if (s == null) return null;
      return SleepNow(
        s,
        DateTime.tryParse(j['a'] as String? ?? ''),
        wake: DateTime.tryParse(j['w'] as String? ?? ''),
        tone: j['t'] as String?,
        item: j['i'] as String?,
        lying: j['l'] == true,
      );
    } catch (_) {
      return null;
    }
  }

  /// نهاية السكوت: المنبه، أو وقت الصحيان، أو 3 ساعات.
  DateTime get quietUntil =>
      alarm ?? wake ?? start.add(const Duration(hours: 3));
}

SleepNow? sleepNowOf(Map<String, String> meta) =>
    SleepNow.decode(meta[sleepNowKey]);

/// نايم الحين بقيلولة أو «بنام الحين» (وما نسي «صحيت» من أكثر من 12 ساعة).
SleepNow? activeSleepNow(Map<String, String> meta, DateTime t) {
  final s = sleepNowOf(meta);
  if (s == null || t.difference(s.start).inHours >= 12) return null;
  return s;
}

/// «نمت» على بطاقة القيلولة: نفس وضع النوم الكامل، وتصحى على مدتها.
Future<void> startNapSleep(WidgetRef ref, Day date, PlanItem i) async {
  final t = ref.read(clockProvider);
  await ref
      .read(appDataProvider.notifier)
      .setMeta(
        sleepNowKey,
        SleepNow(
          t,
          null,
          wake: t.add(Duration(minutes: i.duration)),
          item: '${date.key}|${i.key}',
        ).encode(),
      );
}

/// «ما جاني النوم للحين» / «نمت الحين» في القيلولة.
Future<void> setNapLying(WidgetRef ref, bool lying) async {
  final meta = ref.read(appDataProvider).meta;
  final s = sleepNowOf(meta);
  if (s == null) return;
  final next = lying
      ? s.copyWith(lying: true)
      : s.copyWith(lying: false, start: ref.read(clockProvider));
  await ref.read(appDataProvider.notifier).setMeta(sleepNowKey, next.encode());
}

String _napsKey(Day d) => 'naps.${d.key}';

/// القيلولات اللي سجّلتها بـ«بنام الحين» في يوم: مجموع الدقائق.
int adhocNapMinutes(Map<String, String> meta, Day d) {
  final raw = meta[_napsKey(d)];
  if (raw == null || raw.isEmpty) return 0;
  try {
    final list = jsonDecode(raw) as List<dynamic>;
    return list.fold<int>(0, (t, e) => t + ((e as Map)['m'] as num).toInt());
  } catch (_) {
    return 0;
  }
}

/// قرب وقت نومك (ساعة ونص قبله) أو قبل صحيانك: نومة الليل.
bool isNightTime(DayPlan plan, int now) {
  final bed = plan.bedtime % minutesPerDay;
  final afterBed = bed >= 12 * 60 ? now >= bed - 90 : now >= bed + 22 * 60;
  return afterBed || now < plan.wake;
}

Future<void> showSleepNowSheet(BuildContext context, WidgetRef ref) async {
  final today = ref.read(todayProvider);
  final now = ref.read(nowMinuteProvider);
  final plan = ref.read(dayPlanProvider(today));
  if (isNightTime(plan, now)) {
    // نومة الليل: نفس شاشة النوم و«صحيت».
    final night = now < plan.wake ? today.prev : today;
    await startSleep(ref, night);
    if (context.mounted) await context.push('/night');
    return;
  }
  await showModalBottomSheet<void>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _SleepNowSheet(plan: plan, now: now),
  );
  // ضغط «نمت»: التطبيق كله يدخل وضع النوم مثل الليل.
  final on = activeSleepNow(
    ref.read(appDataProvider).meta,
    ref.read(clockProvider),
  );
  if (on != null && context.mounted) await context.push('/night');
}

const _lastKey = 'sleepnow.last';

class _SleepNowSheet extends ConsumerStatefulWidget {
  const _SleepNowSheet({required this.plan, required this.now});
  final DayPlan plan;
  final int now;
  @override
  ConsumerState<_SleepNowSheet> createState() => _SleepNowSheetState();
}

class _SleepNowSheetState extends ConsumerState<_SleepNowSheet> {
  /// true = «أختار الساعة»، false = «بعد مدة».
  bool _clock = false;
  int _dur = 20;
  late int _at = (widget.now + 60) ~/ 5 * 5 % minutesPerDay;
  bool _alarm = true;
  String? _tone = 'med_calm';

  /// صحّني للصلاة اللي داخل النومة: اختيارك (مطفأ افتراضيًا).
  bool _forPrayer = false;

  static const _choices = [20, 45, 60, 120];
  static const _tones = [
    ('med_calm', 'هادي'),
    ('med_bell', 'جرس ناعم'),
    ('med_clear', 'واضح'),
    (null, 'صوت الجوال'),
  ];
  AudioPlayer? _player;

  @override
  void initState() {
    super.initState();
    // نتذكّر آخر اختيار لك.
    final raw = ref.read(appDataProvider).meta[_lastKey];
    if (raw == null || raw.isEmpty) return;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      _clock = j['clock'] == true;
      _dur = (j['dur'] as num?)?.toInt() ?? 20;
      if (!_choices.contains(_dur)) _dur = 20;
      _alarm = j['alarm'] != false;
      _tone = j.containsKey('tone') ? j['tone'] as String? : 'med_calm';
      _forPrayer = j['prayer'] == true;
    } catch (_) {}
  }

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  String _label(int m) => switch (m) {
    60 => 'ساعة',
    90 => 'ساعة ونص',
    120 => 'ساعتين',
    _ => '${nums(m)} د',
  };

  /// كم دقيقة لين الصحيان.
  int get _minutes {
    if (!_clock) return _dur;
    var d = _at - widget.now;
    if (d <= 0) d += minutesPerDay;
    return d;
  }

  Future<void> _pickClock() async {
    final v = await pickTime(context, initial: _at, title: 'متى تصحى؟');
    if (v != null) setState(() => _at = v);
  }

  Future<void> _preview(String? f) async {
    if (f == null) return;
    try {
      final p = _player ??= AudioPlayer();
      await p.stop();
      await p.play(AssetSource('sounds/$f.wav'));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final now = widget.now;
    final mins = _minutes;
    final end = now + mins;
    final prayer = widget.plan.items
        .where((i) => i.kind == ItemKind.prayer)
        .where((i) => i.start > now && i.start < end)
        .firstOrNull;
    var wakeAt = end;
    if (prayer != null && _forPrayer) wakeAt = prayer.start - 10;
    final napMins = wakeAt - now;

    Widget chip(String label, bool on, VoidCallback tap, {IconData? icon}) =>
        ChoiceChip(
          avatar: icon == null ? null : Icon(icon, size: 16),
          label: Text(label),
          selected: on,
          showCheckmark: false,
          onSelected: (_) => tap(),
        );
    final toneLabel = _tones
        .firstWhere((t) => t.$1 == _tone, orElse: () => _tones.first)
        .$2;

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      IconSquare(Icons.bedtime, bg: c.accentSoft, fg: c.accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'بنام الحين',
                              style: T.section.copyWith(color: c.ink),
                            ),
                            Text(
                              'التنبيهات تسكت إلا الصلاة',
                              style: T.meta.copyWith(color: c.muted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text('متى تصحى؟', style: T.cardTitle.copyWith(color: c.ink)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final m in _choices)
                        chip(
                          'بعد ${_label(m)}',
                          !_clock && _dur == m,
                          () => setState(() {
                            _clock = false;
                            _dur = m;
                          }),
                        ),
                      chip(
                        _clock ? 'الساعة ${fmtTime(_at)}' : 'ساعة محددة…',
                        _clock,
                        () async {
                          await _pickClock();
                          setState(() => _clock = true);
                        },
                        icon: Icons.schedule,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // ملخص + الصلاة داخل النومة + المنبه، في بطاقة وحدة.
                  Container(
                    decoration: BoxDecoration(
                      color: c.card,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: c.line),
                    ),
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                          child: Row(
                            children: [
                              Icon(
                                Icons.wb_sunny_outlined,
                                size: 18,
                                color: c.accent,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'تصحى ${fmtTime(wakeAt % minutesPerDay)} · نومة ${fmtDurShort(napMins)}',
                                      style: T.label.copyWith(
                                        color: c.ink,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    // الغفوة بتدخل على الدوام؟
                                    if (napWorkWarning(ref, now, wakeAt)
                                        case final warn?)
                                      Text(
                                        '$warn. بنأخّر دوامك لما تصحى.',
                                        style: T.meta.copyWith(color: c.amber),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        Divider(height: 1, color: c.line),
                        Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(
                            12,
                            2,
                            4,
                            2,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                _alarm
                                    ? Icons.notifications_active_outlined
                                    : Icons.notifications_off_outlined,
                                size: 18,
                                color: _alarm ? c.accent : c.muted,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'صحّني بصوت',
                                  style: T.label.copyWith(color: c.ink),
                                ),
                              ),
                              if (_alarm)
                                PopupMenuButton<String?>(
                                  tooltip: 'الصوت',
                                  initialValue: _tone,
                                  onSelected: (f) {
                                    setState(() => _tone = f);
                                    _preview(f);
                                  },
                                  itemBuilder: (_) => [
                                    for (final (f, l) in _tones)
                                      PopupMenuItem(value: f, child: Text(l)),
                                  ],
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 8,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          toneLabel,
                                          style: T.micro.copyWith(
                                            color: c.accent,
                                          ),
                                        ),
                                        Icon(
                                          Icons.expand_more,
                                          size: 16,
                                          color: c.accent,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              Switch(
                                value: _alarm,
                                onChanged: (v) => setState(() => _alarm = v),
                              ),
                            ],
                          ),
                        ),
                        if (prayer != null) ...[
                          Divider(height: 1, color: c.line),
                          Padding(
                            padding: const EdgeInsetsDirectional.fromSTEB(
                              12,
                              2,
                              4,
                              2,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.mosque_outlined,
                                  color: c.prayer,
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'صحّني لـ${prayer.title} ${fmtTime(prayer.start)}',
                                    style: T.label.copyWith(color: c.ink),
                                  ),
                                ),
                                Switch(
                                  value: _forPrayer,
                                  onChanged: (v) =>
                                      setState(() => _forPrayer = v),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: SizedBox(
              height: 52,
              child: FilledButton.icon(
                onPressed: () async {
                  final t = ref.read(clockProvider);
                  final wake = t.add(Duration(minutes: wakeAt - now));
                  final ctrl = ref.read(appDataProvider.notifier);
                  await ctrl.setMeta(
                    _lastKey,
                    jsonEncode({
                      'clock': _clock,
                      'dur': _dur,
                      'alarm': _alarm,
                      'tone': _tone,
                      'prayer': _forPrayer,
                    }),
                  );
                  await ctrl.setMeta(
                    sleepNowKey,
                    SleepNow(
                      t,
                      _alarm ? wake : null,
                      wake: wake,
                      tone: _alarm ? _tone : null,
                    ).encode(),
                  );
                  if (context.mounted) Navigator.pop(context);
                },
                icon: const Icon(Icons.bedtime),
                label: Text(
                  _alarm
                      ? 'نمت · المنبه ${fmtTime(wakeAt % minutesPerDay)}'
                      : 'نمت · بدون منبه',
                  style: T.label.copyWith(fontSize: 15),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// «صحيت»: نسجّل المدة في قيلولات اليوم ونطفي الوضع.
Future<int> endSleepNow(WidgetRef ref) async {
  final data = ref.read(appDataProvider);
  final s = sleepNowOf(data.meta);
  final ctrl = ref.read(appDataProvider.notifier);
  if (s == null) return 0;
  final t = ref.read(clockProvider);
  final minutes = s.lying
      ? 0
      : t.difference(s.start).inMinutes.clamp(0, 12 * 60);
  final day = Day.fromDateTime(s.start);
  // قيلولة من الجدول: تنحسب منجزة بمدتها الفعلية.
  final link = s.item?.split('|');
  if (link != null && link.length == 2) {
    await ctrl.setMeta(sleepNowKey, '');
    if (minutes >= 3) {
      final d = Day.parse(link[0]);
      final i = ref.read(dayPlanProvider(d)).byKey(link[1]);
      if (i != null) await recordNap(ref, d, i, minutes);
    }
    return minutes;
  }
  final key = _napsKey(day);
  List<dynamic> list;
  try {
    list = jsonDecode(data.meta[key] ?? '[]') as List<dynamic>;
  } catch (_) {
    list = [];
  }
  if (minutes >= 3) {
    list.add({'s': s.start.toIso8601String(), 'm': minutes});
    await ctrl.setMeta(key, jsonEncode(list));
  }
  await ctrl.setMeta(sleepNowKey, '');
  return minutes;
}

/// الشريط الثابت فوق يومي يتبع وضع النوم: «نايم الحين» (قيلولة أو ليل)
/// مع «صحيت»، وقرب موعد النوم «ادخل وضع النوم». غير كذا [fallback].
class SleepBanner extends ConsumerWidget {
  const SleepBanner({super.key, required this.fallback});
  final Widget fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final t = ref.watch(clockProvider);
    final now = ref.watch(nowMinuteProvider);
    final today = ref.watch(todayProvider);
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final nap = activeSleepNow(meta, t);
    final night = nightStateOf(ref);
    int m(DateTime d) => d.hour * 60 + d.minute;

    Widget bar({
      required IconData icon,
      required String title,
      String? sub,
      required String action,
      required VoidCallback onTap,
      bool strong = true,
    }) => Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: c.accentSoft,
        borderRadius: BorderRadius.circular(R.md),
        border: strong ? Border.all(color: c.accent, width: 1.5) : null,
      ),
      child: Row(
        children: [
          Icon(icon, color: c.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: T.cardTitle.copyWith(fontSize: 14)),
                if (sub != null)
                  Text(sub, style: T.meta.copyWith(color: c.ink2)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SmallButton(label: action, primary: strong, onTap: onTap),
        ],
      ),
    );

    void openNight() => context.push('/night');

    if (nap != null) {
      final wake = nap.alarm ?? nap.wake;
      final mins = t.difference(nap.start).inMinutes;
      return bar(
        icon: Icons.hotel_outlined,
        title: nap.lying
            ? 'في السرير · ما جاك النوم للحين'
            : 'نايم الحين · ${nap.item != null ? 'قيلولة' : 'نوم مؤقت'} ${fmtDurShort(mins < 1 ? 1 : mins)}',
        sub: wake == null ? null : 'تصحى ${fmtTime(m(wake))}',
        action: 'صحيت',
        onTap: openNight,
      );
    }
    if (night.mode == NightMode.sleeping) {
      final wake = ref.watch(dayPlanProvider(night.night.next)).wake;
      return bar(
        icon: Icons.bedtime,
        title: night.auto ? 'في وضع النوم' : 'نايم الحين',
        sub: 'تصحى ${fmtTime(wake)}',
        action: 'صحيت',
        onTap: openNight,
      );
    }
    // قرب موعد النوم (40 دقيقة قبله): «ادخل وضع النوم».
    final plan = ref.watch(dayPlanProvider(today));
    final bed = plan.bedtime;
    if (bed < minutesPerDay && now >= bed - 40 && now < bed) {
      return bar(
        icon: Icons.nights_stay_outlined,
        title: 'قرب وقت نومك ${fmtTime(bed)}',
        sub:
            'التنبيهات تسكت وتصحى ${fmtTime(ref.watch(dayPlanProvider(today.next)).wake)}',
        action: 'ادخل وضع النوم',
        strong: false,
        onTap: () async {
          await startSleep(ref, today);
          if (context.mounted) openNight();
        },
      );
    }
    return fallback;
  }
}
