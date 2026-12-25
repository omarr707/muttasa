import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/plus.dart';
import '../../state/providers.dart';
import '../settings/plus_page.dart';
import '../settings/settings_screen.dart' show pushPage;

// متى يظهر عرض الاشتراك (umar 2026-12-08: «عند الحاجة + بعد أسبوع»):
// 1) لما يضغط ميزة من بلس (المحلّل، تقرير PDF): requirePlus.
// 2) بطاقة في «تقدّمي» بعد 7 أيام، ثم «شهرك معنا» بعد 30 يوم، ثم مرة كل
//    30 يوم كحد أقصى وبس بعد أسبوع قوي (umar 2026-12-15). داخل التطبيق بس،
//    بدون إشعارات ترويجية. ولما يوصل حد المجاني: withinFreeLimit.
// 3) قبل نهاية التجربة بيومين: تنبيه + سطر هنا يقول متى تنتهي وكيف تلغيها.
// ما فيه شاشة اشتراك بعد التهيئة، والأساس مجاني دائمًا.

/// تنبيه «التجربة تنتهي بعد يومين».
List<PlannedNotification> plusNotifications(
  Map<String, String> meta,
  Day today,
) {
  final since = plusSince(meta);
  if (testersFree || since == null || (meta[plusProductKey] ?? '').isEmpty) {
    return const [];
  }
  final d = Day.fromDateTime(since).add(plusTrialDays - 2);
  if (d.isBefore(today)) return const [];
  const key = 'plus:trial';
  return [
    PlannedNotification(
      id: notificationId(d, key),
      date: d,
      minute: 10 * 60,
      kind: NotifyKind.appointments,
      itemKey: key,
      title: 'تجربة مُتَّسَع بلس تنتهي بعد يومين',
      body: g(
        'تبغى تكمّل؟ ما تسوي شي. ما تبغاه؟ ألغِه من إعدادات Apple › الاشتراكات.',
        'تبغين تكمّلين؟ ما تسوين شي. ما تبغينه؟ ألغيه من إعدادات Apple › الاشتراكات.',
      ),
    ),
  ];
}

/// بطاقة بلس في «تقدّمي»: عرض بعد أسبوع، أو تذكير نهاية التجربة.
class PlusOfferCard extends ConsumerWidget {
  const PlusOfferCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final join = ref.watch(appDataProvider.select((d) => d.profile?.joinDay));
    final today = ref.watch(todayProvider);
    final ctrl = ref.read(appDataProvider.notifier);

    final left = plusTrialDaysLeft(meta, DateTime.now());
    if (left != null && left <= 2) {
      return _card(
        c,
        title: left == 0
            ? 'تجربة بلس تنتهي اليوم'
            : nums('تجربة بلس تنتهي بعد $left ${left == 1 ? 'يوم' : 'أيام'}'),
        body: g(
          'بعدها يتجدد الاشتراك تلقائيًا. تلغيه من إعدادات Apple › الاشتراكات.',
          'بعدها يتجدد الاشتراك تلقائيًا. تلغينه من إعدادات Apple › الاشتراكات.',
        ),
        primary: ('تفاصيل', () => pushPage(context, const PlusPage())),
      );
    }

    final unlocked = ref.watch(plusUnlockedProvider);
    if (unlocked || join == null) return const SizedBox.shrink();
    final days = today.difference(join);
    final lastRaw = meta[plusLastOfferKey] ?? '';
    final last = lastRaw.isEmpty ? null : Day.parse(lastRaw);
    final sinceLast = last == null ? 999 : today.difference(last);

    Future<void> seen(String key) async {
      await ctrl.setMeta(key, 'seen');
      await ctrl.setMeta(plusLastOfferKey, today.key);
    }

    (String, VoidCallback) tryIt(String key) => (
      'جرّب مجانًا',
      () async {
        await seen(key);
        if (context.mounted) pushPage(context, const PlusPage());
      },
    );

    // 1) بعد أسبوع: مرة وحدة.
    if (days >= 7 && (meta[plusOfferKey] ?? '').isEmpty) {
      return _card(
        c,
        title: nums('جرّب مُتَّسَع بلس 7 أيام مجانًا'),
        body:
            'صار لك أسبوع معنا. بلس يفتح لك بدون حدود، و«المحلّل» اللي يقرأ أسبوعك، وصحتي وسيارتي وخطة الرياضة.',
        primary: tryIt(plusOfferKey),
        secondary: ('مو الحين', () => seen(plusOfferKey)),
      );
    }

    // 2) بعد شهر: «شهرك معنا» مرة وحدة، بعد أسبوع على الأقل من آخر عرض.
    if (days >= 30 && (meta[plusMonthKey] ?? '').isEmpty && sinceLast >= 7) {
      final logs = ref.read(appDataProvider).logs.values;
      final done = logs
          .where(
            (l) => l.status == ItemStatus.done && today.difference(l.date) < 30,
          )
          .length;
      return _card(
        c,
        title: 'شهرك معنا',
        body: done > 0
            ? nums(
                g(
                  'خلّصت $done نشاط في 30 يوم. مع بلس تشوف شهرك وسنتك كاملة، وسجلّاتك من أول يوم، وبدون حدود.',
                  'خلّصتي $done نشاط في 30 يوم. مع بلس تشوفين شهرك وسنتك كاملة، وسجلّاتك من أول يوم، وبدون حدود.',
                ),
              )
            : g(
                'صار لك شهر معنا. مع بلس تشوف شهرك وسنتك كاملة، وسجلّاتك من أول يوم، وبدون حدود.',
                'صار لك شهر معنا. مع بلس تشوفين شهرك وسنتك كاملة، وسجلّاتك من أول يوم، وبدون حدود.',
              ),
        primary: tryIt(plusMonthKey),
        secondary: ('مو الحين', () => seen(plusMonthKey)),
      );
    }

    // 3) بعدها: مرة كل 30 يوم كحد أقصى، وبس بعد أسبوع قوي (70٪ وأكثر).
    if (days >= 30 && sinceLast >= 30 && _strongWeek(ref, today)) {
      return _card(
        c,
        title: 'أسبوعك كان قوي',
        body:
            'ما شاء الله، التزامك هالأسبوع عالي. تبغى «المحلّل» يقرأه لك ويقترح خطوتك الجاية؟ جرّب بلس 7 أيام مجانًا.',
        primary: tryIt(plusLastOfferKey),
        secondary: (
          'مو الحين',
          () => ctrl.setMeta(plusLastOfferKey, today.key),
        ),
      );
    }
    return const SizedBox.shrink();
  }

  /// الأسبوع اللي فات: 70٪ وأكثر، و10 أنشطة على الأقل.
  static bool _strongWeek(WidgetRef ref, Day today) {
    final week = ref.read(engineProvider).week(today.add(-7));
    final p = week.map(dayProgress).fold(Progress.zero, (a, b) => a + b);
    return p.total >= 10 && p.ratio >= .7;
  }

  Widget _card(
    MColors c, {
    required String title,
    required String body,
    required (String, VoidCallback) primary,
    (String, VoidCallback)? secondary,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
    child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.accentSoft,
        borderRadius: BorderRadius.circular(R.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.workspace_premium_outlined, color: c.accent),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: T.cardTitle)),
            ],
          ),
          const SizedBox(height: 6),
          Text(body, style: T.meta.copyWith(color: c.ink2)),
          const SizedBox(height: 10),
          Row(
            children: [
              SmallButton(label: primary.$1, primary: true, onTap: primary.$2),
              if (secondary != null) ...[
                const SizedBox(width: 8),
                SmallButton(label: secondary.$1, onTap: secondary.$2),
              ],
            ],
          ),
        ],
      ),
    ),
  );
}
