import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'features/bag/bag_screen.dart';
import 'features/day/day_screen.dart';
import 'features/home/groups.dart' show groupsProvider, groupsRemoteProvider;
import 'features/home/sharing_page.dart'
    show SharingPage, shareNavKey, unreadOf;
import 'package:schedule_core/schedule_core.dart' show nums;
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
      GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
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
          // «مشاركة» بين روتيني وتقدّمي (umar 2026-12-25).
          StatefulShellBranch(
            navigatorKey: shareNavKey,
            routes: [
              GoRoute(path: '/share', builder: (_, _) => const SharingPage()),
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

/// خمسة تبويبات سفلية: يومي · حقيبتي · روتيني · مشاركة · تقدّمي.
/// الإعدادات أيقونة ⚙︎ فوق في كل تبويب. على «مشاركة» نقطة لو فيه جديد.
class _Shell extends ConsumerStatefulWidget {
  const _Shell({required this.shell});
  final StatefulNavigationShell shell;
  @override
  ConsumerState<_Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<_Shell> {
  @override
  void initState() {
    super.initState();
    // نعرف الجديد في المجموعات من أول ما يفتح التطبيق.
    Future.microtask(() {
      if (mounted && ref.read(groupsRemoteProvider) != null) {
        unawaited(ref.read(groupsProvider.notifier).refresh());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final shell = widget.shell;
    final snap = ref.watch(groupsProvider.select((s) => s.snap));
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final me = ref.watch(groupsRemoteProvider)?.myId;
    final today = ref.watch(todayProvider);
    var unread = 0;
    for (final g in snap.groups) {
      unread += unreadOf(snap, g, me, meta, today);
    }
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        selectedIndex: shell.currentIndex,
        onDestinationSelected: (i) {
          // تغيّر التبويب = يختفي شريط «تراجع» اللي كان.
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          shell.goBranch(i, initialLocation: i == shell.currentIndex);
        },
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.calendar_today_outlined),
            selectedIcon: Icon(Icons.calendar_today),
            label: 'يومي',
          ),
          const NavigationDestination(
            icon: Icon(Icons.work_outline),
            selectedIcon: Icon(Icons.work),
            label: 'حقيبتي',
          ),
          const NavigationDestination(
            icon: Icon(Icons.tune_outlined),
            selectedIcon: Icon(Icons.tune),
            label: 'روتيني',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: unread > 0,
              label: Text(nums(unread > 99 ? '99+' : '$unread')),
              child: const Icon(Icons.group_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: unread > 0,
              label: Text(nums(unread > 99 ? '99+' : '$unread')),
              child: const Icon(Icons.group),
            ),
            label: 'مشاركة',
          ),
          const NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights),
            label: 'تقدّمي',
          ),
        ],
      ),
    );
  }
}
