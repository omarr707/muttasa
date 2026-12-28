import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/widgets.dart';
import '../../services/plus.dart' show plusUnlockedProvider;
import '../../state/providers.dart';
import '../challenges/challenges.dart' show challengesOf;
import '../challenges/challenges_page.dart' show openChallenges;
import '../car/car_model.dart' show carDues, carOf;
import '../car/car_page.dart' show openCarPage;
import '../day/night.dart' show JournalPage, allJournal;
import '../home/sharing_page.dart' show SharedListsSection;
import '../lists/task_lists.dart' show taskListsProvider;
import '../settings/contacts_screens.dart'
    show ContactsSettingsPage, OccasionsPage;
import '../settings/plus_page.dart' show PlusBadge, requirePlus;
import '../settings/settings_gear.dart';
import '../settings/settings_screen.dart' show pushPage;
import '../shop/shop_page.dart' show ShopSection;

/// «حقيبتي»: اللي تشيله معك. التسوق أول، ثم قوائمك وسيارتك ودفترك
/// ومناسباتك. الأرقام والإحصائيات في «تقدّمي».
class BagScreen extends ConsumerWidget {
  const BagScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
          children: const [
            TabTitle('حقيبتي', subtitle: 'قوائمك وأغراضك في مكان واحد.'),
            SectionTitle('قوائم التسوّق · أنت بس تشوفها'),
            ShopSection(),
            SharedListsSection(),
            SectionTitle('أغراضي'),
            _Rows(),
          ],
        ),
      ),
    );
  }
}

class _Rows extends ConsumerWidget {
  const _Rows();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final today = ref.watch(todayProvider);
    final lists = ref.watch(taskListsProvider);
    final open = lists.fold<int>(
      0,
      (a, l) => a + l.real.where((e) => !e.done).length,
    );
    final car = carOf(meta);
    final due = carDues(meta, today).firstOrNull;
    final plus = ref.watch(plusUnlockedProvider);
    final notes = allJournal(meta).length;
    final people = ref.watch(appDataProvider.select((d) => d.people));
    final occasions = people.fold<int>(0, (a, p) => a + p.occasions.length);
    final live = challengesOf(meta).where((c) => !c.overOn(today)).length;
    return SettingsGroup(
      children: [
        SettingsRow(
          icon: Icons.people_outline,
          title: 'التواصل',
          subtitle: people.isEmpty
              ? 'أهلك وأصحابك: نذكّرك تتصل أو تزور'
              : nums(
                  '${people.length} ${people.length <= 10 ? 'أشخاص' : 'شخص'}',
                ),
          onTap: () => pushPage(context, const ContactsSettingsPage()),
        ),
        SettingsRow(
          icon: Icons.emoji_events_outlined,
          title: 'التحديات',
          subtitle: live == 0
              ? 'أسبوع مشي أو ماء أو ورد… وينحسب من تسجيلك'
              : nums('$live تحدي شغّال'),
          onTap: () => openChallenges(context),
        ),
        SettingsRow(
          icon: Icons.checklist,
          title: 'قوائمي',
          subtitle: open == 0
              ? 'مشاوير وفواتير ومهام بدون وقت'
              : nums('$open مهمة باقية'),
          onTap: () => context.push('/lists'),
        ),
        if (car == null && !plus)
          SettingsRow(
            icon: Icons.directions_car_outlined,
            title: 'سيارتي',
            subtitle: 'الزيت والكفرات والاستمارة بمواعيدها',
            trailing: const PlusBadge(),
            onTap: () => requirePlus(context, ref),
          )
        else
          SettingsRow(
            icon: Icons.directions_car_outlined,
            title: car?.name ?? 'سيارتي',
            subtitle: car == null
                ? 'الزيت والكفرات والاستمارة بمواعيدها'
                : due == null
                ? 'سجّل آخر صيانة عشان نذكّرك'
                : '${due.task.title} · ${due.text}',
            onTap: () => openCarPage(context),
          ),
        SettingsRow(
          icon: Icons.menu_book_outlined,
          title: 'دفتري',
          subtitle: notes == 0 ? 'سطر كل ليلة عن يومك' : nums('$notes صفحة'),
          onTap: () => pushPage(context, const JournalPage()),
        ),
        SettingsRow(
          icon: Icons.redeem_outlined,
          title: 'مناسباتي والهدايا',
          subtitle: occasions == 0
              ? 'الميلاد والذكرى والزيارات'
              : nums('$occasions مناسبة محفوظة'),
          onTap: () => pushPage(context, const OccasionsPage()),
        ),
      ],
    );
  }
}
