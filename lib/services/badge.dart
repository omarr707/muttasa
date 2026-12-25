import 'package:app_badge_plus/app_badge_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:schedule_core/schedule_core.dart';

/// رقم على أيقونة التطبيق = كم شي باقي تسويه اليوم. اختياري (مطفي افتراضيًا).
const badgeKey = 'badge.on';

bool badgeOn(Map<String, String> meta) => meta[badgeKey] == '1';

/// كم باقي من اللي ينحسب في الإنجاز.
int badgeCount(DayPlan plan) {
  final p = dayProgress(plan);
  final left = p.total - p.done;
  return left < 0 ? 0 : left;
}

Future<void> syncBadge(Map<String, String> meta, DayPlan plan) async {
  if (kIsWeb) return;
  try {
    if (!await AppBadgePlus.isSupported()) return;
    await AppBadgePlus.updateBadge(badgeOn(meta) ? badgeCount(plan) : 0);
  } catch (_) {}
}
