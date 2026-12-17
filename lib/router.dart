import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'features/bag/bag_screen.dart';
import 'features/day/day_screen.dart';
import 'features/lists/task_lists.dart';
import 'features/night/night_page.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/progress/progress_screen.dart';
import 'features/settings/profile_screen.dart';
import 'features/routine/routine_screen.dart';
import 'features/settings/settings_screen.dart';
import 'state/providers.dart';

/// يُعلم الموجّه بتغيّر حالة التهيئة.
class _OnboardedListenable extends ChangeNotifier {
  void ping() => notifyListeners();
}

final routerProvider = Provider<GoRouter>((ref) {
  final listenable = _OnboardedListenable();
  ref.listen(
    appDataProvider.select((d) => d.onboarded),
    (_, _) => listenable.ping(),
  );
  ref.onDispose(listenable.dispose);
  return GoRouter(
    initialLocation: '/day',
    refreshListenable: listenable,
    redirect: (context, state) {
      final onboarded = ref.read(appDataProvider).onboarded;
      final atOnboarding = state.matchedLocation == '/onboarding';
      if (!onboarded && !atOnboarding) return '/onboarding';
      if (onboarded && atOnboarding) return '/day';
      return null;
    },
    routes: [
      GoRoute(path: '/onboarding', builder: (_, _) => const OnboardingScreen()),
      GoRoute(path: '/profile', builder: (_, _) => const ProfileScreen()),
      GoRoute(
        path: '/night',
        builder: (_, s) =>
            NightPage(evening: s.uri.queryParameters['evening'] == '1'),
      ),
      GoRoute(path: '/lists', builder: (_, _) => const MyListsScreen()),
      // الإعدادات صفحة فوق (من أيقونة ⚙︎) بدل تبويب.
      GoRoute(
        path: '/settings',
        builder: (_, _) => const SettingsScreen(),
      ),
      GoRoute(path: '/goals', redirect: (_, _) => '/progress'),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => _Shell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/day',
                builder: (_, s) => DayScreen(
                  focusKey: s.uri.queryParameters['focus'],
                  focusNonce: s.uri.queryParameters['n'],
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(path: '/bag', builder: (_, _) => const BagScreen()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/routine',
                builder: (_, _) => const RoutineScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/progress',
                builder: (_, _) => const ProgressScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
});

/// أربعة تبويبات سفلية: يومي · حقيبتي · روتيني · تقدّمي.
/// الإعدادات أيقونة ⚙︎ فوق في كل تبويب.
class _Shell extends StatelessWidget {
  const _Shell({required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: shell,
    bottomNavigationBar: NavigationBar(
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      selectedIndex: shell.currentIndex,
      onDestinationSelected: (i) {
        // تغيّر التبويب = يختفي شريط «تراجع» اللي كان.
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        shell.goBranch(i, initialLocation: i == shell.currentIndex);
      },
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.calendar_today_outlined),
          selectedIcon: Icon(Icons.calendar_today),
          label: 'يومي',
        ),
        NavigationDestination(
          icon: Icon(Icons.work_outline),
          selectedIcon: Icon(Icons.work),
          label: 'حقيبتي',
        ),
        NavigationDestination(
          icon: Icon(Icons.tune_outlined),
          selectedIcon: Icon(Icons.tune),
          label: 'روتيني',
        ),
        NavigationDestination(
          icon: Icon(Icons.insights_outlined),
          selectedIcon: Icon(Icons.insights),
          label: 'تقدّمي',
        ),
      ],
    ),
  );
}
