import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'package:schedule_core/schedule_core.dart' show nums;
import '../../services/notifications.dart';
import '../../state/providers.dart';

// ---------------------------------------------------------------------------
// أول تجربة: ثلاث تلميحات تطلع مرة وحدة، وإذن التنبيهات بعد ما يشوف جدوله.
// ---------------------------------------------------------------------------

/// '' = ما سألناه، '1' = سألناه، 'later' = «مو الحين»، 'off' = قال لا في البداية.
const notifAskedKey = 'notif.asked';
const tipsSeenKey = 'tips.seen';

/// التلميحات الثلاث: كيف تتعامل مع يومي بثلاث حركات بس.
const _tips = [
  (
    Icons.touch_app_outlined,
    'اضغط البطاقة = تمّ',
    'أي شي في جدولك: ضغطة وحدة تسجّله. اضغط مطوّل للتفاصيل (كمية، وقت ثاني).',
  ),
  (
    Icons.bolt,
    '«صار شي» تحت يمين',
    'لأي شي صار الحين وما كان في جدولك: قيلولة، ضيوف، دواء، أكلت شي.',
  ),
  (Icons.add, '«+» تحت يسار', 'لأي شي جاي: مهمة، موعد، دواء جديد، عادة.'),
];

/// بطاقة التلميحات: تطلع أول مرة بس، وتختفي بـ«يلا».
class FirstTipsCard extends ConsumerStatefulWidget {
  const FirstTipsCard({super.key});
  @override
  ConsumerState<FirstTipsCard> createState() => _FirstTipsCardState();
}

class _FirstTipsCardState extends ConsumerState<FirstTipsCard> {
  var _k = 0;

  @override
  Widget build(BuildContext context) {
    final seen = ref.watch(
      appDataProvider.select((d) => d.meta[tipsSeenKey] ?? ''),
    );
    if (seen.isNotEmpty) return const SizedBox.shrink();
    final c = context.c;
    final t = _tips[_k];
    final last = _k == _tips.length - 1;
    Future<void> done() =>
        ref.read(appDataProvider.notifier).setMeta(tipsSeenKey, '1');
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: MCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconSquare(t.$1, bg: c.accentSoft, fg: c.accent),
                const SizedBox(width: 10),
                Expanded(child: Text(t.$2, style: T.cardTitle)),
                Text(
                  nums('${_k + 1} من ${_tips.length}'),
                  style: T.micro.copyWith(color: c.muted),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(t.$3, style: T.meta.copyWith(color: c.ink2)),
            const SizedBox(height: 10),
            Row(
              children: [
                TextButton(onPressed: done, child: const Text('تخطَّ')),
                const Spacer(),
                SmallButton(
                  label: last ? 'يلا' : 'التالي',
                  primary: true,
                  onTap: last ? done : () => setState(() => _k++),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// إذن التنبيهات: بطاقة تشرح ليش قبل ما نطلبه، ولو رفض سطر هادئ.
class NotifPermissionCard extends ConsumerStatefulWidget {
  const NotifPermissionCard({super.key});
  @override
  ConsumerState<NotifPermissionCard> createState() =>
      _NotifPermissionCardState();
}

class _NotifPermissionCardState extends ConsumerState<NotifPermissionCard>
    with WidgetsBindingObserver {
  bool? _enabled;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // رجع من إعدادات الجهاز: نعيد الفحص.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final v = await NotificationService.instance.enabled();
    if (mounted) setState(() => _enabled = v);
  }

  Future<void> _ask() async {
    await ref.read(appDataProvider.notifier).setMeta(notifAskedKey, '1');
    try {
      await NotificationService.instance.requestPermissions();
    } catch (_) {}
    await _check();
  }

  @override
  Widget build(BuildContext context) {
    final asked = ref.watch(
      appDataProvider.select((d) => d.meta[notifAskedKey] ?? ''),
    );
    // ما نعرف (اختبارات/منصة ثانية) أو مفعّلة أو قال لا من البداية: لا شي.
    if (_enabled != false || asked == 'off') return const SizedBox.shrink();
    final c = context.c;
    if (asked.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: MCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconSquare(
                    Icons.notifications_active_outlined,
                    bg: c.accentSoft,
                    fg: c.accent,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text('نذكّرك بجدولك؟', style: T.cardTitle),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'تنبيه بوقت كل شي في جدولك، والصلاة، والدواء، وموعد نومك. '
                'تقدر تخففها أو تسكتها من الإعدادات.',
                style: T.meta.copyWith(color: c.ink2),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  TextButton(
                    onPressed: () => ref
                        .read(appDataProvider.notifier)
                        .setMeta(notifAskedKey, 'later'),
                    child: const Text('مو الحين'),
                  ),
                  const Spacer(),
                  SmallButton(
                    label: 'فعّل التنبيهات',
                    primary: true,
                    onTap: _ask,
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    // سألناه وما فعّلها: سطر هادئ يفتح إعدادات الجهاز.
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(R.md),
        onTap: () async {
          if (asked == 'later') return _ask();
          await launchUrl(Uri.parse('app-settings:'));
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: c.sunk,
            borderRadius: BorderRadius.circular(R.md),
          ),
          child: Row(
            children: [
              Icon(Icons.notifications_off_outlined, size: 18, color: c.muted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'التنبيهات مقفلة، ما راح نذكّرك بجدولك',
                  style: T.meta.copyWith(color: c.ink2),
                ),
              ),
              Text('فعّلها', style: T.meta.copyWith(color: c.accent)),
            ],
          ),
        ),
      ),
    );
  }
}
