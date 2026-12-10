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
// 2) بطاقة وحدة في «تقدّمي» بعد 7 أيام استخدام، وتختفي للأبد بأي زر.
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
      body:
          'تبغى تكمّل؟ ما تسوي شي. ما تبغاه؟ ألغِه من إعدادات Apple › الاشتراكات.',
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
        body:
            'بعدها يتجدد الاشتراك تلقائيًا. تلغيه من إعدادات Apple › الاشتراكات.',
        primary: ('تفاصيل', () => pushPage(context, const PlusPage())),
      );
    }

    final unlocked = ref.watch(plusUnlockedProvider);
    if (unlocked || join == null || (meta[plusOfferKey] ?? '').isNotEmpty) {
      return const SizedBox.shrink();
    }
    if (today.difference(join) < 7) return const SizedBox.shrink();
    return _card(
      c,
      title: nums('جرّب مُتَّسَع بلس 7 أيام مجانًا'),
      body:
          'صار لك أسبوع معنا. بلس يضيف «المحلّل» اللي يقرأ أسبوعك، وتقرير PDF، وأكثر من جهاز.',
      primary: (
        'جرّب مجانًا',
        () async {
          await ctrl.setMeta(plusOfferKey, 'seen');
          if (context.mounted) pushPage(context, const PlusPage());
        },
      ),
      secondary: ('مو الحين', () => ctrl.setMeta(plusOfferKey, 'later')),
    );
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
