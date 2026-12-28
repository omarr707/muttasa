import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:schedule_core/schedule_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/art/logo.dart' show LogoLoader;
import '../../core/theme.dart';
import '../../data/repository.dart' show AppData;
import '../../core/widgets.dart';
import '../../services/cloud/cloud.dart';
import '../../state/providers.dart';
import '../health/ranges.dart' show ReadingLevel;
import '../logs/log_page.dart' show healthLookupOf;
import '../logs/logs.dart';
import '../../services/plus.dart' show plusUnlockedProvider;
import '../settings/account_page.dart';
import '../settings/plus_page.dart' show PlusPage;
import '../settings/settings_screen.dart' show pushPage;
import 'week_summary.dart' show insightsOf;
import '../../core/app_sheet.dart';

// ---------------------------------------------------------------------------
// «المحلّل»: Claude يقرأ أرقام أسبوعك المجمّعة (بموافقتك) ويطلع 3 ملاحظات
// واقتراح واحد. يشتغل من دالة Supabase «analyst»، والتطبيق ما يشوف المفتاح.
// ما نرسل أسماء ناس ولا ملاحظات ولا أدوية ولا أرقام القراءات (الوسم بس).
// ---------------------------------------------------------------------------

const analystConsentKey = 'analyst.consent';

/// موافقة جديدة: صرنا نرسل وقت كل نشاط ومقارنة بالأسبوع اللي قبله.
const analystConsent2Key = 'analyst.consent2';
const analystLastKey = 'analyst.last';
const _dismissKey = 'analyst.dismissed';

/// السلاسل اللي ما ترسل أبدًا.
bool _private(LogSeries s) =>
    s.group == 'meds' ||
    s.group == 'car' ||
    s.group == 'money' ||
    s.kind == LogKind.entries ||
    s.id.startsWith('once:') ||
    s.id == 'contacts' ||
    s.id.startsWith('sudden');

/// النشاط اللي يرسل اسمه: من روتينك. اللي كتبته بنفسك (مهمة، موعد، دواء من
/// «صار شي») والمستورد والأشخاص ما ترسل أسماؤهم.
bool _named(PlanItem i) =>
    i.ruleKey != null &&
    i.personId == null &&
    i.source == null &&
    i.category != 'contacts' &&
    i.category != 'med' &&
    !i.ruleKey!.startsWith('kid') &&
    !i.key.startsWith('cal:') &&
    (i.oneOffId == null || i.isExtra);

String _hm(int m) {
  final x = m % minutesPerDay;
  return '${'${x ~/ 60}'.padLeft(2, '0')}:${'${x % 60}'.padLeft(2, '0')}';
}

class _Tally {
  int done = 0, total = 0, minutes = 0;
  final starts = <int>[];
  final missedOn = <String>[];
  void add(PlanItem i, Day d) {
    total++;
    minutes += i.duration;
    starts.add(i.start);
    if (i.isDoneLike) {
      done++;
    } else {
      missedOn.add(arabicWeekdays[d.weekday]!);
    }
  }

  int? get percent => total == 0 ? null : (100 * done / total).round();
}

/// ملخص أسبوعك واللي قبله: أرقام مجمّعة فقط، بنفس حساب «إنجازي».
Map<String, Object?> analystSummary(
  AppData data,
  ScheduleEngine engine,
  Day today, {
  int now = minutesPerDay,
}) {
  final from = today.add(-6);
  final prevTo = from.prev;
  final prevFrom = prevTo.add(-6);
  final health = healthLookupOf(data);
  final series = allSeries(data, health: health);

  final all = _Tally(), prevAll = _Tally(), added = _Tally();
  final per = <String, _Tally>{}, prevPer = <String, _Tally>{};
  final byDay = <Map<String, Object?>>[];
  final parts = {
    'الصبح (قبل 12)': _Tally(),
    'العصر (12-5)': _Tally(),
    'الليل (بعد 5)': _Tally(),
  };
  var activeDays = 0;
  for (var d = prevFrom; !d.isAfter(today); d = d.next) {
    final prev = d.isBefore(from);
    final day = _Tally();
    for (final i in engine.day(d).items) {
      if (!countsSoFar(i, d, today, now)) continue;
      if (i.category == 'contacts') continue;
      (prev ? prevAll : all).add(i, d);
      if (_named(i)) {
        ((prev ? prevPer : per)[i.title] ??= _Tally()).add(i, d);
      } else if (!prev) {
        added.add(i, d);
      }
      if (prev) continue;
      day.add(i, d);
      final h = i.start % minutesPerDay;
      parts.values.elementAt(h < 12 * 60 ? 0 : (h < 17 * 60 ? 1 : 2)).add(i, d);
    }
    if (prev) continue;
    if (day.done > 0) activeDays++;
    if (day.total > 0) {
      byDay.add({
        'day': arabicWeekdays[d.weekday],
        'done': day.done,
        'planned': day.total,
      });
    }
  }

  String? r(num? v) => v == null
      ? null
      : (v == v.round() ? '${v.round()}' : v.toStringAsFixed(1));
  final logs = <Map<String, Object?>>[];
  final tags = <Map<String, Object?>>[];
  for (final s in series) {
    if (_private(s)) continue;
    final pts = s.between(from, today).where((p) => !p.missed).toList();
    if (pts.isEmpty) continue;
    if (s.health != null) {
      // الصحة: عدد القراءات حسب الوسم فقط، بدون الأرقام.
      int n(Set<ReadingLevel> l) =>
          pts.where((p) => p.level != null && l.contains(p.level)).length;
      tags.add({
        'kind': s.title,
        'readings': pts.length,
        'normal': n({ReadingLevel.normal}),
        'borderline': n({ReadingLevel.borderline}),
        'high': n({ReadingLevel.high, ReadingLevel.veryHigh}),
        'low': n({ReadingLevel.low}),
      });
      continue;
    }
    final st = statsOf(s, pts, 7);
    final old = s.between(prevFrom, prevTo).where((p) => !p.missed).toList();
    final before = statsOf(s, old, 7);
    logs.add({
      'name': s.title,
      'days': st.days,
      'days_last_week': before.days,
      if (st.avg != null) ...{
        'unit': s.kind == LogKind.minutes ? 'دقيقة' : (s.unit ?? 'مرة'),
        'avg_per_day': r(st.avg),
        'avg_last_week': ?r(before.avg),
      },
    });
  }
  final last = AnalystResult.decode(data.meta[analystLastKey]);
  final sug = last?.suggestion;
  return {
    'version': 2,
    'period': '${from.key}..${today.key}',
    'days_since_start': data.profile == null
        ? null
        : today.difference(data.profile!.joinDay),
    'active_days': activeDays,
    'commitment': {
      'done': all.done,
      'planned': all.total,
      'percent': all.percent,
      'percent_last_week': prevAll.percent,
    },
    'by_day': byDay,
    'by_time': [
      for (final e in parts.entries)
        if (e.value.total > 0)
          {'part': e.key, 'done': e.value.done, 'planned': e.value.total},
    ],
    'activities': [
      for (final e in per.entries.where((e) => e.value.total >= 2))
        {
          'name': e.key,
          'done': e.value.done,
          'planned': e.value.total,
          if (prevPer[e.key] case final p?) ...{
            'done_last_week': p.done,
            'planned_last_week': p.total,
          },
          'usual_time': _hm(
            (e.value.starts..sort())[e.value.starts.length ~/ 2],
          ),
          'minutes': e.value.minutes ~/ e.value.total,
          if (e.value.missedOn.isNotEmpty) 'missed_on': e.value.missedOn,
        },
    ],
    if (added.total > 0)
      'one_time_items': {'done': added.done, 'planned': added.total},
    'logs': logs,
    'health_tags': tags,
    'app_noticed': insightsOf(data, today, health: health),
    if (sug != null)
      'last_suggestion': {
        'title': sug.title,
        'target': sug.target,
        'applied': last!.applied,
      },
  };
}

/// الأسبوع فيه ما يكفي عشان التحليل يستاهل؟
bool analystReady(Map<String, Object?> summary) =>
    (summary['active_days']! as int) >= 3 &&
    ((summary['commitment']! as Map)['planned'] as int) >= 8;

class AnalystNote {
  const AnalystNote(this.title, this.detail, this.good);
  final String title;
  final String detail;

  /// null = تحليل قديم بدون نوع.
  final bool? good;
}

class AnalystSuggestion {
  const AnalystSuggestion({
    required this.title,
    required this.detail,
    required this.target,
    required this.action,
    this.time,
    this.minutes,
  });
  final String title;
  final String detail;

  /// اسم النشاط كما هو في روتينك.
  final String target;
  final String action;

  /// الوقت المقترح (دقيقة من اليوم)، والمدة المقترحة.
  final int? time;
  final int? minutes;
}

/// النتيجة اللي ترجع من الدالة.
class AnalystResult {
  const AnalystResult(
    this.headline,
    this.notes,
    this.suggestion, {
    this.applied = false,
    this.percent,
    this.prevPercent,
  });
  final String headline;
  final List<AnalystNote> notes;
  final AnalystSuggestion? suggestion;
  final bool applied;
  final int? percent;
  final int? prevPercent;

  static AnalystResult? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final r = m['result'] as Map<String, dynamic>;
      final s = r['suggestion'] as Map<String, dynamic>?;
      int? time;
      if (RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch('${s?['time'] ?? ''}')
          case final t?) {
        final v = int.parse(t[1]!) * 60 + int.parse(t[2]!);
        if (v < minutesPerDay) time = v;
      }
      final mins = (s?['minutes'] as num?)?.round();
      return AnalystResult(
        r['headline'] as String? ?? '',
        [
          for (final o in (r['observations'] as List? ?? const []))
            AnalystNote(
              '${(o as Map)['title']}',
              '${o['detail']}',
              switch (o['tone']) {
                'good' => true,
                'watch' => false,
                _ => null,
              },
            ),
        ],
        s == null
            ? null
            : AnalystSuggestion(
                title: '${s['title']}',
                detail: '${s['detail']}',
                target: '${s['target'] ?? ''}'.trim(),
                action: '${s['action']}',
                time: time,
                minutes: mins == null || mins <= 0 ? null : mins,
              ),
        applied: m['applied'] == true,
        percent: (m['percent'] as num?)?.toInt(),
        prevPercent: (m['prev_percent'] as num?)?.toInt(),
      );
    } catch (_) {
      return null;
    }
  }
}

/// تعديل جاهز من الاقتراح على نشاط موجود: وش يتغيّر بالضبط، ومن أي يوم.
class AnalystChange {
  const AnalystChange(this.rule, this.item, this.day, {this.start, this.mins});
  final Rule rule;
  final PlanItem item;
  final Day day;
  final int? start;
  final int? mins;

  String get label => start != null
      ? 'خلّه ${fmtTime(start!)} بدل ${fmtTime(item.start)}'
      : 'خلّه ${nums(mins!)} د بدل ${nums(item.duration)} د';
}

/// يترجم الاقتراح لتعديل على أقرب مرة جاية، أو null لو ما ينطبق لحاله
/// (نشاط ثابت، اسم مو موجود، أو تذكير).
AnalystChange? analystChange(
  ScheduleEngine engine,
  Day today,
  int now,
  AnalystSuggestion s,
) {
  if (s.target.isEmpty) return null;
  for (var d = today; d.isBefore(today.add(8)); d = d.next) {
    for (final i in engine.day(d).items) {
      if (i.title != s.target || i.fixed || i.oneOffId != null) continue;
      if (i.isClosed || (d == today && i.start <= now)) continue;
      final rule = engine
          .rulesOn(d)
          .where((r) => r.key == i.ruleKey)
          .firstOrNull;
      if (rule == null || rule.config is! FlexConfig) continue;
      switch (s.action) {
        case 'move_earlier' || 'move_later':
          final early = s.action == 'move_earlier';
          var t = s.time ?? i.start + (early ? -60 : 60);
          // وقت عكس الاتجاه أو نفس الوقت: نرجع لساعة.
          if (early ? t >= i.start : t <= i.start) {
            t = i.start + (early ? -60 : 60);
          }
          // أقرب وقت فاضي فعلًا بنفس الاتجاه: ما نعرض وقت فيه صلاة أو موعد.
          final plan = engine.day(d);
          for (; t >= 4 * 60 && t + i.duration <= minutesPerDay;) {
            final free = !plan.busy.any(
              (b) => b.key != i.key && b.span.overlapsRange(t, t + i.duration),
            );
            if (free) {
              return AnalystChange(rule, i, d, start: t);
            }
            t += early ? -15 : 15;
          }
          return null;
        case 'shorten':
          final cur = i.duration;
          var m = s.minutes ?? (cur * .75 / 5).round() * 5;
          if (m >= cur) m = (cur * .75 / 5).round() * 5;
          if (m < 5 || m >= cur) return null;
          return AnalystChange(rule, i, d, mins: m);
      }
      return null;
    }
  }
  return null;
}

/// بطاقة «المحلّل» أعلى تقدّمي › الأسبوع.
class AnalystCard extends ConsumerStatefulWidget {
  const AnalystCard({super.key});
  @override
  ConsumerState<AnalystCard> createState() => _AnalystCardState();
}

class _AnalystCardState extends ConsumerState<AnalystCard> {
  var _busy = false;
  String? _error;

  Future<bool> _consent() async {
    final ok = await showAppSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (ctx) {
        final c = ctx.c;
        Widget line(IconData i, String t) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(i, size: 18, color: c.ink2),
              const SizedBox(width: 8),
              Expanded(
                child: Text(t, style: T.meta.copyWith(color: c.ink2)),
              ),
            ],
          ),
        );
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SheetHeader('المحلّل يقرأ أرقام أسبوعك'),
                line(
                  Icons.check_circle_outline,
                  'نرسل: أسماء أنشطة روتينك ووقتها، كم سوّيت منها هالأسبوع '
                  'واللي قبله، متوسطات النوم والماء والدقائق والمزاج، وعدد '
                  'قراءاتك الصحية حسب الوسم (طبيعي/مرتفع).',
                ),
                line(
                  Icons.block,
                  'ما نرسل: أسماء الناس، ملاحظاتك، أدويتك، مصاريفك، أرقام '
                  'القراءات، مكانك، ولا أسماء المهام والمواعيد اللي كتبتها.',
                ),
                line(
                  Icons.cloud_outlined,
                  'التحليل يتم عند Anthropic (صانع Claude) عن طريق خادمنا، '
                  'وما يُستخدم لتدريب النماذج.',
                ),
                line(
                  Icons.health_and_safety_outlined,
                  'مو نصيحة طبية. أي شي يخص صحتك راجعه مع طبيبك.',
                ),
                line(
                  Icons.touch_app_outlined,
                  'ما يتغير شي في جدولك إلا لو أنت عدّلته.',
                ),
                const SizedBox(height: 8),
                PrimaryButton(
                  label: 'موافق، حلّل أسبوعي',
                  onPressed: () => Navigator.pop(ctx, true),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('لا، شكرًا'),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (ok == true && mounted) {
      final ctrl = ref.read(appDataProvider.notifier);
      final at = DateTime.now().toIso8601String();
      await ctrl.setMeta(analystConsentKey, at);
      await ctrl.setMeta(analystConsent2Key, at);
    }
    return ok == true;
  }

  Future<void> _run() async {
    final meta = ref.read(appDataProvider).meta;
    final ctrl = ref.read(appDataProvider.notifier);
    final summary = analystSummary(
      ref.read(appDataProvider),
      ref.read(engineProvider),
      ref.read(todayProvider),
      now: ref.read(nowMinuteProvider),
    );
    if (!analystReady(summary)) {
      setState(
        () => _error =
            'الأيام اللي سجّلتها قليلة. سجّل ${nums(3)} أيام على الأقل وبيطلع '
            'لك تحليل يفيدك.',
      );
      return;
    }
    if ((meta[analystConsent2Key] ?? '').isEmpty && !await _consent()) return;
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await Supabase.instance.client.functions
          .invoke('analyst', body: {'summary': summary})
          .timeout(const Duration(seconds: 100));
      final body = res.data is Map ? res.data as Map : <String, dynamic>{};
      if (body['result'] == null) throw Exception('empty');
      final total = summary['commitment']! as Map;
      // [ctrl] مأخوذ من قبل: لو طلع من الصفحة وهو يحلل، النتيجة تنحفظ.
      await ctrl.setMeta(
        analystLastKey,
        jsonEncode({
          'percent': total['percent'],
          'prev_percent': total['percent_last_week'],
          'at': DateTime.now().toIso8601String(),
          'result': body['result'],
          'used': body['used'],
          'limit': body['limit'],
        }),
      );
      await ctrl.setMeta(_dismissKey, '');
    } on FunctionException catch (e) {
      if (!mounted) return;
      final code = e.details is Map ? (e.details as Map)['error'] : null;
      setState(
        () => _error = switch (code) {
          'limit' => 'خلصت تحاليل هالأسبوع (${nums(3)}). ترجع بعد أيام.',
          'not_configured' => 'المحلّل للحين ما تفعّل في الخادم.',
          'auth' => 'سجّل دخولك من جديد وجرّب.',
          'refusal' => 'ما قدر المحلّل يحلل هالمرة. جرّب بعدين.',
          _ => 'ما قدرنا نحلل الحين. جرّب بعد شوي.',
        },
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'ما قدرنا نحلل الحين. تأكد من النت وجرّب.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// «خلّه 5:00 بدل 6:00»: يتغيّر في روتينك من يومه الجاي، ومعه «تراجع».
  Future<void> _apply(AnalystChange x) async {
    final ctrl = ref.read(appDataProvider.notifier);
    final before = ref.read(appDataProvider).rules;
    final raw = ref.read(appDataProvider).meta[analystLastKey];
    if (x.start != null) {
      await ctrl.moveFromToday(x.day, x.item, x.start!);
    } else {
      await ctrl.saveRule(
        x.rule,
        (x.rule.config as FlexConfig).copyWith(duration: x.mins),
        from: x.day,
      );
    }
    if (raw != null) {
      await ctrl.setMeta(
        analystLastKey,
        jsonEncode({
          ...jsonDecode(raw) as Map<String, dynamic>,
          'applied': true,
        }),
      );
    }
    if (!mounted) return;
    toast(
      context,
      '${x.item.title}: تغيّر من ${fmtDayShort(x.day)}.',
      actionLabel: 'تراجع',
      onAction: () async {
        await ctrl.restoreRules(before);
        if (raw != null) await ctrl.setMeta(analystLastKey, raw);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final cloud = ref.watch(cloudProvider);
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final raw = meta[analystLastKey];
    final last = AnalystResult.decode(raw);
    Map<String, dynamic>? info;
    try {
      info = raw == null ? null : jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {}
    final at = DateTime.tryParse('${info?['at']}');
    // التحاليل ترجع بعد 7 أيام، فالباقي القديم ما يبقى معروض.
    final fresh = at != null && DateTime.now().difference(at).inDays < 7;
    final left = info == null || !fresh
        ? null
        : ((info['limit'] as num? ?? 3) - (info['used'] as num? ?? 0)).toInt();

    Widget head(String sub) => Row(
      children: [
        IconSquare(Icons.auto_awesome, bg: c.accentSoft, fg: c.accent),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('المحلّل', style: T.cardTitle),
              Text(sub, style: T.meta.copyWith(color: c.muted)),
            ],
          ),
        ),
      ],
    );

    final children = <Widget>[];
    if (!ref.watch(plusUnlockedProvider)) {
      children.addAll([
        head('يقرأ أسبوعك ويطلع لك 3 ملاحظات واقتراح'),
        const SizedBox(height: 10),
        Text(
          'من مزايا «مُتَّسَع بلس». جرّبه ${nums(7)} أيام مجانًا.',
          style: T.meta.copyWith(color: c.ink2),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: SmallButton(
            label: 'اعرف أكثر',
            primary: true,
            onTap: () => pushPage(context, const PlusPage()),
          ),
        ),
      ]);
    } else if (!CloudController.available || !cloud.signedIn) {
      children.addAll([
        head('يقرأ أسبوعك ويطلع لك 3 ملاحظات واقتراح'),
        const SizedBox(height: 10),
        Text(
          'يحتاج حساب عشان يشتغل من خادمنا. الحساب مجاني ويحفظ بياناتك بعد.',
          style: T.meta.copyWith(color: c.ink2),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: SmallButton(
            label: 'سجّل الدخول',
            primary: true,
            onTap: () => pushPage(context, const AccountPage()),
          ),
        ),
      ]);
    } else {
      children.add(
        head(
          at == null
              ? 'يقرأ أسبوعك ويطلع لك 3 ملاحظات واقتراح'
              : nums(
                  'آخر تحليل ${at.day}/${at.month}'
                  '${left == null ? '' : ' · باقي $left هالأسبوع'}',
                ),
        ),
      );
      final change = last?.suggestion == null || last!.applied
          ? null
          : analystChange(
              ref.watch(engineProvider),
              ref.watch(todayProvider),
              ref.watch(nowMinuteProvider),
              last.suggestion!,
            );
      if (last != null) {
        children.addAll([
          const SizedBox(height: 10),
          Text(nums(last.headline), style: T.body.copyWith(color: c.ink)),
          if (last.percent != null && last.prevPercent != null) ...[
            const SizedBox(height: 6),
            Text(
              nums(
                'إنجازك ${last.percent}٪، والأسبوع اللي قبله '
                '${last.prevPercent}٪',
              ),
              style: T.meta.copyWith(
                color: last.percent! >= last.prevPercent! ? c.good : c.ink2,
              ),
            ),
          ],
          for (final o in last.notes) ...[
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  switch (o.good) {
                    true => Icons.check_circle_outline,
                    false => Icons.flag_outlined,
                    null => Icons.circle_outlined,
                  },
                  size: 18,
                  color: switch (o.good) {
                    true => c.good,
                    false => c.amber,
                    null => c.muted,
                  },
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(nums(o.title), style: T.label),
                      Text(
                        nums(o.detail),
                        style: T.meta.copyWith(color: c.ink2),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
          if (last.suggestion != null && (meta[_dismissKey] ?? '').isEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: c.accentSoft,
                borderRadius: BorderRadius.circular(R.md),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'اقتراح: ${nums(last.suggestion!.title)}',
                    style: T.label.copyWith(color: c.accent),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    nums(last.suggestion!.detail),
                    style: T.meta.copyWith(color: c.ink),
                  ),
                  const SizedBox(height: 8),
                  if (last.applied)
                    Text(
                      'طبّقته ✓ وبنشوف أثره في التحليل الجاي.',
                      style: T.meta.copyWith(color: c.good),
                    )
                  else
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (change != null)
                          SmallButton(
                            label: change.label,
                            primary: true,
                            onTap: () => _apply(change),
                          )
                        else if (last.suggestion!.action != 'none')
                          SmallButton(
                            label: 'عدّله في روتيني',
                            primary: true,
                            onTap: () => context.go('/routine'),
                          ),
                        SmallButton(
                          label: 'لا',
                          onTap: () => ref
                              .read(appDataProvider.notifier)
                              .setMeta(_dismissKey, '1'),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            'من أرقام سجلّك، مو نصيحة طبية.',
            style: T.micro.copyWith(color: c.muted),
          ),
        ]);
      }
      if (_error != null) {
        children.addAll([
          const SizedBox(height: 8),
          Text(_error!, style: T.meta.copyWith(color: c.amber)),
        ]);
      }
      children.addAll([
        const SizedBox(height: 10),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: _busy
              ? const Padding(
                  padding: EdgeInsets.all(6),
                  child: SizedBox(width: 20, height: 20, child: LogoLoader()),
                )
              : SmallButton(
                  icon: Icons.auto_awesome,
                  label: last == null ? 'حلّل أسبوعي' : 'حلّل من جديد',
                  primary: last == null,
                  onTap: (left ?? 1) <= 0 ? null : _run,
                ),
        ),
      ]);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: MCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}
