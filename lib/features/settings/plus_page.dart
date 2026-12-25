import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart' show nums;
import 'package:url_launcher/url_launcher.dart';

import '../../core/art/logo.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/plus.dart';
import '../../state/providers.dart';
import '../../core/app_sheet.dart';

/// ما يحصل عليه المشترك. الأساس يبقى مجاني.
const _features = [
  (
    Icons.all_inclusive,
    'بدون حدود',
    'عادات وأهداف وقوائم تسوّق وأشخاص بقدر ما تبغى',
  ),
  (
    Icons.auto_awesome_outlined,
    '«المحلّل»',
    'يقرأ أسبوعك ويطلع لك ملاحظات واقتراح، 3 مرات بالأسبوع',
  ),
  (
    Icons.monitor_heart_outlined,
    'صحتي، والحمل والطفل',
    'قياس السكر والضغط والوزن بوسوم واضحة، ومتابعة الحمل والرضعات',
  ),
  (
    Icons.directions_car_outlined,
    'سيارتي',
    'الزيت والكفرات والاستمارة بمواعيدها',
  ),
  (
    Icons.fitness_center,
    'خطة الرياضة',
    'تمارين كل يوم حسب هدفك، وتسجيل الجولات والأوزان',
  ),
  (Icons.alarm, 'المنبّه', 'صوت منبّه للمواعيد اللي ما تبغى تفوتها'),
  (
    Icons.account_balance_wallet_outlined,
    'تكلفة روتيني',
    'كم يكلّفك روتينك بالشهر',
  ),
  (
    Icons.insights_outlined,
    'إحصائيات وسجلّات أطول',
    'الشهر والسنة، وسجلّاتك كاملة من أول يوم',
  ),
  (
    Icons.picture_as_pdf_outlined,
    'تقرير PDF',
    'سجلّاتك في ملف واحد، تشاركه مع طبيبك أو مدربك',
  ),
  (Icons.devices_outlined, 'أكثر من جهاز', 'بياناتك تتزامن بين أجهزتك'),
];

/// المجاني دائمًا.
final _free =
    'الجدول والصلاة والدوام والنوم والماء والأدوية مع تذكيرها، '
    'و${FreeLimit.habits.max} عادات، وهدف واحد، وقائمة تسوّق وحدة، '
    'و${FreeLimit.people.max} أشخاص، ومجموعة مشاركة وحدة لين ${FreeLimit.groupSize.max} أشخاص (والانضمام لمجموعات غيرك مجاني)، '
    'وإحصائيات الأسبوع، وسجلّات آخر $freeLogDays يوم.';

/// السجلّات المجانية: آخر 30 يوم.
const freeLogDays = 30;

/// حدود المجاني. اللي عندك من قبل يبقى لك، الحد يوقف الإضافة الجديدة بس.
enum FreeLimit {
  habits(5, 'عادات', 'عادة'),
  goals(1, 'هدف واحد', 'هدف'),
  shopLists(1, 'قائمة تسوّق وحدة', 'قائمة'),
  people(5, 'أشخاص', 'شخص'),
  // الانضمام بدعوة مجاني دايمًا؛ الحد على إنشاء المجموعات وحجمها (umar 2026-12-25).
  groups(1, 'مجموعة وحدة تنشئها', 'مجموعة'),
  groupSize(6, 'أشخاص في مجموعتك', 'شخص');

  const FreeLimit(this.max, this.label, this.one);
  final int max;
  final String label;
  final String one;
}

/// يسمح بإضافة واحد جديد لو تحت الحد أو مشترك. غير كذا يعرض بلس بهدوء.
Future<bool> withinFreeLimit(
  BuildContext context,
  WidgetRef ref,
  FreeLimit l,
  int have,
) async {
  if (ref.read(plusUnlockedProvider) || have < l.max) return true;
  final ctrl = ref.read(appDataProvider.notifier);
  await ctrl.setMeta(plusLimitKey, DateTime.now().toIso8601String());
  if (!context.mounted) return false;
  final go = await showAppSheet<bool>(
    context: context,
    useRootNavigator: true,
    builder: (ctx) {
      final c = ctx.c;
      final n =
          l == FreeLimit.goals ||
              l == FreeLimit.shopLists ||
              l == FreeLimit.groups
          ? l.label
          : '${l.max} ${l.label}';
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.workspace_premium_outlined, color: c.accent, size: 32),
              const SizedBox(height: 10),
              Text(
                nums('المجاني فيه $n'),
                textAlign: TextAlign.center,
                style: T.cardTitle.copyWith(fontSize: 18),
              ),
              const SizedBox(height: 6),
              Text(
                'مع مُتَّسَع بلس تضيف بدون حدود. اللي عندك الحين يبقى لك، '
                'وتقدر تحذف ${l.one} وتضيف مكانه.',
                textAlign: TextAlign.center,
                style: T.body.copyWith(color: c.ink2),
              ),
              const SizedBox(height: 16),
              PillButton(
                label: nums('جرّب بلس 7 أيام مجانًا'),
                expand: true,
                onPressed: () => Navigator.pop(ctx, true),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('مو الحين'),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (go == true && context.mounted) {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const PlusPage()));
  }
  return ref.read(plusUnlockedProvider);
}

/// صفحة «مُتَّسَع بلس».
class PlusPage extends ConsumerStatefulWidget {
  const PlusPage({super.key});
  @override
  ConsumerState<PlusPage> createState() => _PlusPageState();
}

class _PlusPageState extends ConsumerState<PlusPage> {
  bool _yearly = true;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final s = ref.watch(plusProvider);
    final ctrl = ref.read(plusProvider.notifier);
    final product = ref.watch(
      appDataProvider.select((d) => d.meta[plusProductKey] ?? ''),
    );
    final subscribed = product.isNotEmpty;
    final pick = _yearly ? s.yearly : s.monthly;

    Widget plan({
      required bool yearly,
      required String title,
      required String price,
      String? note,
      String? badge,
    }) {
      final on = _yearly == yearly;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          child: GestureDetector(
            onTap: () => setState(() => _yearly = yearly),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: on ? c.accentSoft : c.card,
                borderRadius: BorderRadius.circular(R.lg),
                border: Border.all(
                  color: on ? c.accent : c.line,
                  width: on ? 1.5 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(title, style: T.label)),
                      if (badge != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: c.coral,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            badge,
                            style: T.micro.copyWith(color: Colors.white),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(nums(price), style: T.cardTitle.copyWith(fontSize: 18)),
                  if (note != null)
                    Text(nums(note), style: T.micro.copyWith(color: c.muted)),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            Center(child: LogoMark(size: 64, center: c.coral)),
            const SizedBox(height: 12),
            const Text(
              'مُتَّسَع بلس',
              textAlign: TextAlign.center,
              style: T.onboardTitle,
            ),
            const SizedBox(height: 4),
            Text(
              'الأساس مجاني دائمًا. بلس يعطيك نظرة أعمق على أيامك.',
              textAlign: TextAlign.center,
              style: T.body.copyWith(color: c.muted),
            ),
            const SizedBox(height: 16),
            if (testersFree && !subscribed)
              Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.goodSoft,
                  borderRadius: BorderRadius.circular(R.md),
                ),
                child: Row(
                  children: [
                    Icon(Icons.favorite_outline, color: c.good, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'أنت من المختبرين: كل مزايا بلس مفتوحة لك مجانًا، وشكرًا لك.',
                        style: T.meta.copyWith(color: c.ink),
                      ),
                    ),
                  ],
                ),
              ),
            MCard(
              child: Column(
                children: [
                  for (final f in _features)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          IconSquare(f.$1, bg: c.accentSoft, fg: c.accent),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(f.$2, style: T.cardTitle),
                                Text(
                                  nums(f.$3),
                                  style: T.meta.copyWith(color: c.muted),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              nums('المجاني دائمًا: $_free'),
              style: T.meta.copyWith(color: c.muted),
            ),
            const SizedBox(height: 16),
            if (subscribed)
              MCard(
                child: Row(
                  children: [
                    Icon(Icons.check_circle, color: c.good),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        product == plusYearly
                            ? 'مشترك في بلس السنوي'
                            : 'مشترك في بلس الشهري',
                        style: T.cardTitle,
                      ),
                    ),
                  ],
                ),
              )
            else ...[
              Row(
                children: [
                  plan(
                    yearly: true,
                    title: 'سنوي',
                    price: s.yearly?.price ?? '119.99 ر.س',
                    note: nums('أول سنة بخصم 33٪'),
                    badge: 'عرض الأوائل',
                  ),
                  const SizedBox(width: 10),
                  plan(
                    yearly: false,
                    title: 'شهري',
                    price: s.monthly?.price ?? '14.99 ر.س',
                    note: nums('أول 7 أيام مجانًا'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (s.error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    s.error!,
                    textAlign: TextAlign.center,
                    style: T.meta.copyWith(color: c.amber),
                  ),
                ),
              if (s.busy || s.loading)
                const Center(child: LogoLoader(size: 36))
              else
                PrimaryButton(
                  label: _yearly
                      ? nums('اشترك بخصم 33٪ أول سنة')
                      : 'جرّب ${nums(7)} أيام مجانًا',
                  onPressed: pick == null ? null : () => ctrl.buy(pick),
                ),
              const SizedBox(height: 8),
              Text(
                !s.storeOk && !s.loading
                    ? 'الاشتراك يفتح قريبًا في المتجر.'
                    : nums(
                        _yearly
                            ? 'أول سنة بسعر العرض، وبعدها يتجدد تلقائيًا كل سنة بالسعر العادي. تلغيه متى ما بغيت من إعدادات حسابك في Apple.'
                            : 'بعد 7 أيام يتجدد تلقائيًا كل شهر. تلغيه من إعدادات حسابك في Apple قبل نهاية التجربة وما ينخصم شي.',
                      ),
                textAlign: TextAlign.center,
                style: T.micro.copyWith(color: c.muted),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 4,
              children: [
                TextButton(
                  onPressed: s.busy ? null : ctrl.restore,
                  child: const Text('استرجع مشترياتي'),
                ),
                TextButton(
                  onPressed: () => launchUrl(
                    Uri.parse('https://muttasa.app/privacy.html'),
                    mode: LaunchMode.externalApplication,
                  ),
                  child: const Text('الخصوصية'),
                ),
                TextButton(
                  onPressed: () => launchUrl(
                    Uri.parse(
                      'https://www.apple.com/legal/internet-services/itunes/dev/stdeula/',
                    ),
                    mode: LaunchMode.externalApplication,
                  ),
                  child: const Text('شروط الاستخدام'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// يفتح بلس لو الميزة تحتاجه وما هو مشترك. يرجّع true لو مفتوح.
bool requirePlus(BuildContext context, WidgetRef ref) {
  if (ref.read(plusUnlockedProvider)) return true;
  Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const PlusPage()));
  return false;
}

/// علامة «بلس» على الميزة المقفولة (قفل صغير + «بلس»).
class PlusBadge extends StatelessWidget {
  const PlusBadge({super.key});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.accentSoft,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.lock_outline, size: 13, color: c.accent),
          const SizedBox(width: 3),
          Text(
            'بلس',
            style: T.micro.copyWith(
              color: c.accent,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
