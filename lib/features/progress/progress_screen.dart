import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../settings/settings_gear.dart';
import '../challenges/challenges_page.dart' show ChallengesSummary;
import '../day/stats_view.dart';
import '../goals/goals_screen.dart';
import '../logs/records_view.dart';

/// «تقدّمي»: كل شي عن وين وصلت في مكان واحد: إنجازك، عاداتك، أهدافك، وسجلّاتك.
class ProgressScreen extends ConsumerStatefulWidget {
  const ProgressScreen({super.key});
  @override
  ConsumerState<ProgressScreen> createState() => _ProgressScreenState();
}

enum _Part { stats, habits, goals, records }

class _ProgressScreenState extends ConsumerState<ProgressScreen> {
  var _part = _Part.stats;

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: TabTitle('تقدّمي'),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Segmented<_Part>(
                values: _Part.values,
                labels: const ['إنجازي', 'عاداتي', 'أهدافي', 'سجلّاتي'],
                selected: _part,
                onChanged: (p) => setState(() => _part = p),
              ),
            ),
            Expanded(
              child: switch (_part) {
                _Part.stats => SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 120),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const ChallengesSummary(),
                      StatsView(date: today),
                    ],
                  ),
                ),
                _Part.habits => const GoalsScreen(
                  key: ValueKey('habits'),
                  embedded: true,
                  only: true,
                ),
                _Part.goals => const GoalsScreen(
                  key: ValueKey('goals'),
                  embedded: true,
                  only: false,
                ),
                _Part.records => const RecordsView(),
              },
            ),
          ],
        ),
      ),
    );
  }
}
