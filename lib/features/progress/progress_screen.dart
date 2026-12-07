import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../day/night.dart' show JournalPage;
import '../day/stats_view.dart';
import '../goals/goals_screen.dart';
import '../logs/records_view.dart';

/// «تقدّمي»: كل شي عن وين وصلت في مكان واحد: إنجازك، أهدافك، سجلّاتك، ودفترك.
class ProgressScreen extends ConsumerStatefulWidget {
  const ProgressScreen({super.key});
  @override
  ConsumerState<ProgressScreen> createState() => _ProgressScreenState();
}

enum _Part { stats, goals, records, journal }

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
              child: Text(
                'تقدّمي',
                style: TextStyle(
                  fontFamily: fontDisplay,
                  fontWeight: FontWeight.w600,
                  fontSize: 19,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Segmented<_Part>(
                values: _Part.values,
                labels: const ['إنجازي', 'أهدافي', 'سجلّاتي', 'دفتري'],
                selected: _part,
                onChanged: (p) => setState(() => _part = p),
              ),
            ),
            Expanded(
              child: switch (_part) {
                _Part.stats => SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 120),
                  child: StatsView(date: today),
                ),
                _Part.goals => const GoalsScreen(embedded: true),
                _Part.records => const RecordsView(),
                _Part.journal => const JournalPage(embedded: true),
              },
            ),
          ],
        ),
      ),
    );
  }
}
