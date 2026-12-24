import 'package:flutter/widgets.dart';
import 'package:quick_actions/quick_actions.dart';

/// اختصارات أيقونة التطبيق (ضغطة مطوّلة على الأيقونة).
/// النوع اللي يوصل لـ [onPick]: 'sudden' أو 'add' أو 'sleep'.
class AppShortcuts {
  AppShortcuts._();
  static const _qa = QuickActions();

  static Future<void> init(void Function(String type) onPick) async {
    try {
      await _qa.initialize(onPick);
      await _qa.setShortcutItems(const [
        ShortcutItem(type: 'sudden', localizedTitle: 'صار شي'),
        ShortcutItem(type: 'add', localizedTitle: 'أضف لجدولي'),
        ShortcutItem(type: 'sleep', localizedTitle: 'بنام الحين'),
      ]);
    } catch (e) {
      debugPrint('shortcuts: $e');
    }
  }
}
