import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:quick_actions/quick_actions.dart';

/// اختصارات أيقونة التطبيق (ضغطة مطوّلة على الأيقونة).
/// النوع اللي يوصل لـ [onPick]: 'sudden' أو 'add' أو 'sleep'.
class AppShortcuts {
  AppShortcuts._();
  static const _qa = QuickActions();

  /// Siri واختصارات iOS (AppDelegate.swift).
  static const _siri = MethodChannel('muttasa/shortcuts');

  /// اختصار Siri وصل قبل ما يجهز التطبيق: ناخذه مرة وحدة.
  static Future<String?> takePending() async {
    try {
      return await _siri.invokeMethod<String>('take');
    } catch (_) {
      return null;
    }
  }

  static Future<void> init(void Function(String type) onPick) async {
    _siri.setMethodCallHandler((call) async {
      if (call.method == 'open' && call.arguments is String) {
        onPick(call.arguments as String);
      }
    });
    final pending = await takePending();
    if (pending != null) onPick(pending);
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
