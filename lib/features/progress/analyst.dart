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
const analystLastKey = 'analyst.last';
const _dismissKey = 'analyst.dismissed';

/// السلاسل اللي ما ترسل أبدًا.
bool _private(LogSeries s) =>
    s.group == 'meds' ||
    s.group == 'car' ||
    s.id == 'contacts' ||
    s.id.startsWith('sudden');

/// ملخص الأسبوع: أرقام مجمّعة فقط.
Map<String, Object?> analystSummary(
  AppData data,
  ScheduleEngine engine,
  Day today,
) {
  final from = today.add(-6);
  final health = healthLookupOf(data);
  final series = allSeries(data, health: health);
  // الالتزام من الخطة: اللي تأكد من اللي ينحسب.
  var done = 0, total = 0;
  final per = <String, (int, int)>{};
  for (var d = from; !d.isAfter(today); d = d.next) {
    for (final i in engine.day(d).items) {
      if (!i.counted) continue;
      if (d == today && i.status == ItemStatus.pending) continue;
      if (i.category == 'contacts') continue;
      total++;
      if (i.isDoneLike) done++;
      final cur = per[i.title] ?? (0, 0);
      per[i.title] = (cur.$1 + (i.isDoneLike ? 1 : 0), cur.$2 + 1);
    }
  }
  String r(num? v) => v == null ? '' : (v is int ? '$v' : v.toStringAsFixed(1));
  final logs = <Map<String, Object?>>[];
  final health2 = <Map<String, Object?>>[];
  for (final s in series) {
    if (_private(s)) continue;
    final pts = s.between(from, today).where((p) => !p.missed).toList();
    if (pts.isEmpty) continue;
    if (s.health != null) {
      // الصحة: عدد القراءات حسب الوسم فقط، بدون الأرقام.
      int n(Set<ReadingLevel> l) =>
          pts.where((p) => p.level != null && l.contains(p.level)).length;
      health2.add({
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
    logs.add({
      'name': s.title,
      'unit': s.unit ?? s.kind.name,
      'days': st.days,
      'avg_per_day': r(st.avg),
    });
  }
  return {
    'period': '${from.key}..${today.key}',
    'days_since_start': data.profile == null
        ? null
        : today.difference(data.profile!.joinDay),
    'commitment': {
      'done': done,
      'planned': total,
      'percent': total == 0 ? null : (100 * done / total).round(),
    },
    'activities': [
      for (final e in per.entries.where((e) => e.value.$2 >= 2))
        {'name': e.key, 'done': e.value.$1, 'planned': e.value.$2},
    ],
    'logs': logs,
    'health_tags': health2,
    'app_noticed': insightsOf(data, today, health: health),
  };
}

/// النتيجة اللي ترجع من الدالة.
class AnalystResult {
  const AnalystResult(this.headline, this.observations, this.suggestion);
  final String headline;
  final List<(String, String)> observations;

  /// (العنوان، التفصيل، النشاط، الإجراء)
  final (String, String, String, String)? suggestion;

  static AnalystResult? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final r = m['result'] as Map<String, dynamic>;
      final s = r['suggestion'] as Map<String, dynamic>?;
      return AnalystResult(
        r['headline'] as String? ?? '',
        [
          for (final o in (r['observations'] as List? ?? const []))
            ('${(o as Map)['title']}', '${o['detail']}'),
        ],
        s == null
            ? null
            : (
                '${s['title']}',
                '${s['detail']}',
                '${s['target']}',
                '${s['action']}',
              ),
      );
    } catch (_) {
      return null;
    }
  }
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
                  'نرسل: أسماء أنشطتك، كم سوّيت من المخطط، متوسطات النوم '
                  'والماء والدقائق، وعدد قراءاتك الصحية حسب الوسم (طبيعي/مرتفع).',
                ),
                line(
                  Icons.block,
                  'ما نرسل: أسماء الناس، ملاحظاتك، أدويتك، أرقام القراءات، '
                  'مكانك، أو أي نص كتبته.',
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
    if (ok == true) {
      await ref
          .read(appDataProvider.notifier)
          .setMeta(analystConsentKey, DateTime.now().toIso8601String());
    }
    return ok == true;
  }

  Future<void> _run() async {
    final meta = ref.read(appDataProvider).meta;
    if ((meta[analystConsentKey] ?? '').isEmpty && !await _consent()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final summary = analystSummary(
        ref.read(appDataProvider),
        ref.read(engineProvider),
        ref.read(todayProvider),
      );
      final res = await Supabase.instance.client.functions.invoke(
        'analyst',
        body: {'summary': summary},
      );
      final body = res.data is Map ? res.data as Map : <String, dynamic>{};
      if (body['result'] == null) throw Exception('empty');
      await ref
          .read(appDataProvider.notifier)
          .setMeta(
            analystLastKey,
            jsonEncode({
              'at': DateTime.now().toIso8601String(),
              'result': body['result'],
              'used': body['used'],
              'limit': body['limit'],
            }),
          );
      await ref.read(appDataProvider.notifier).setMeta(_dismissKey, '');
    } on FunctionException catch (e) {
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
      setState(() => _error = 'ما قدرنا نحلل الحين. تأكد من النت وجرّب.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
    final left = info == null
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
      if (last != null) {
        children.addAll([
          const SizedBox(height: 10),
          Text(last.headline, style: T.body.copyWith(color: c.ink)),
          for (final o in last.observations) ...[
            const SizedBox(height: 8),
            Text(o.$1, style: T.label),
            Text(o.$2, style: T.meta.copyWith(color: c.ink2)),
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
                    'اقتراح: ${last.suggestion!.$1}',
                    style: T.label.copyWith(color: c.accent),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    last.suggestion!.$2,
                    style: T.meta.copyWith(color: c.ink),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (last.suggestion!.$4 != 'none')
                        SmallButton(
                          label: 'عدّله في روتيني',
                          primary: true,
                          onTap: () => context.go('/routine'),
                        ),
                      const SizedBox(width: 6),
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
                  onTap:
                      (left ?? 1) <= 0 &&
                          at != null &&
                          DateTime.now().difference(at).inDays < 7
                      ? null
                      : _run,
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
