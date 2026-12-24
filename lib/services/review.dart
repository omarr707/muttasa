import 'package:flutter/foundation.dart';
import 'package:in_app_review/in_app_review.dart';

/// طلب التقييم: بس في لحظة حلوة (اكتمل يومك بعد أسبوع قوي)، وبعد أسبوع
/// على الأقل من أول يوم، ومرة كل 120 يوم كحد أقصى. Apple نفسها تحدّه بـ3
/// مرات في السنة، وما يطلع أبد في TestFlight.
class ReviewAsk {
  ReviewAsk._();
  static const key = 'review.asked';

  /// يرجّع true لو الوقت مناسب حسب القواعد فوق.
  static bool due({
    required int daysSinceJoin,
    required int? daysSinceAsked,
    required bool strongWeek,
  }) =>
      daysSinceJoin >= 7 &&
      strongWeek &&
      (daysSinceAsked == null || daysSinceAsked >= 120);

  static bool enabled = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static Future<void> ask() async {
    if (!enabled) return;
    try {
      final r = InAppReview.instance;
      if (await r.isAvailable()) await r.requestReview();
    } catch (_) {}
  }
}
