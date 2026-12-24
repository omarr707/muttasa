import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:schedule_core/schedule_core.dart';

import '../data/repository.dart' show AppData;
import '../features/day/sleep_now.dart' show activeSleepNow;

/// عدّاد الشاشة المقفلة والجزيرة الديناميكية (iOS 16.1+).
/// واحد بس: النوم أو القيلولة، وإلا المؤقّت الشغّال.
class LiveActivity {
  LiveActivity._();
  static const _ch = MethodChannel('muttasa/live');
  static String? _last;

  /// اللي المفروض يظهر الحين، أو null.
  static Map<String, Object?>? desired(AppData d, DateTime now) {
    final s = activeSleepNow(d.meta, now);
    if (s != null) {
      final nap = s.item != null;
      final wake = s.wake ?? s.alarm;
      return {
        'kind': 'sleep',
        'title': nap ? 'قيلولة' : 'نايم الحين',
        'subtitle': wake == null
            ? 'اضغط «صحيت» لما تقوم'
            : 'المنبّه ${fmtTime(wake.hour * 60 + wake.minute)}',
        'symbol': 'moon.zzz.fill',
        'start': s.start.millisecondsSinceEpoch,
        'end': wake?.millisecondsSinceEpoch,
      };
    }
    final running = d.logs.values.where((l) => l.timerRunning).firstOrNull;
    if (running != null && running.timerStartedAt != null) {
      return {
        'kind': 'timer:${running.itemKey}',
        'title': running.title ?? 'مؤقّت',
        'subtitle': 'شغّال من متّسع',
        'symbol': 'timer',
        'start': running.timerStartedAt! - running.timerAccumSeconds * 1000,
        'end': null,
      };
    }
    return null;
  }

  static Future<void> sync(AppData d) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;
    final want = desired(d, DateTime.now());
    final sig = want?.toString();
    if (sig == _last) return;
    _last = sig;
    try {
      if (want == null) {
        await _ch.invokeMethod('end');
      } else {
        await _ch.invokeMethod('show', want);
      }
    } catch (_) {}
  }
}
