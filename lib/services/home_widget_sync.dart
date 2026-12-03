import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';
import 'package:schedule_core/schedule_core.dart';

/// يحدّث ودجت «يومي» (أندرويد): الحين أو الجاي، وبعده، والإنجاز.
Future<void> syncHomeWidget(DayPlan plan, int now) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    final items =
        plan.items
            .where((i) => !i.partner && !i.companion && i.end > i.start)
            .toList()
          ..sort((a, b) => a.start.compareTo(b.start));
    final live = items
        .where((i) => i.start <= now && now < i.end && !i.isDoneLike)
        .toList();
    final next = items.where((i) => i.start > now).toList();
    String nowText;
    String nextText = '';
    if (live.isNotEmpty) {
      final i = live.last;
      nowText = 'الحين: ${i.title} · باقي ${fmtDuration(i.end - now)}';
      if (next.isNotEmpty) {
        nextText = 'بعده: ${next.first.title} ${fmtTime(next.first.start)}';
      }
    } else if (next.isNotEmpty) {
      nowText = 'الجاي: ${next.first.title} ${fmtTime(next.first.start)}';
      if (next.length > 1) {
        nextText = 'بعده: ${next[1].title} ${fmtTime(next[1].start)}';
      }
    } else {
      nowText = 'خلّصت يومك';
    }
    final p = dayProgress(plan);
    await HomeWidget.saveWidgetData('w_title', 'مُتَّسَع · اليوم');
    await HomeWidget.saveWidgetData('w_now', nums(nowText));
    await HomeWidget.saveWidgetData('w_next', nums(nextText));
    await HomeWidget.saveWidgetData(
      'w_ring',
      p.total == 0 ? '' : nums('${p.done} من ${p.total}'),
    );
    await HomeWidget.updateWidget(androidName: 'TodayWidgetProvider');
  } catch (e) {
    debugPrint('الودجت: $e');
  }
}
