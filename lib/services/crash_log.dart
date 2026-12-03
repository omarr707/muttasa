import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// تقارير الأعطال: نحفظ آخر 20 خطأ على الجهاز (بدون أي بيانات شخصية من
/// جدولك)، وتنرسل مع «أرسل ملاحظة» إذا وافقت. لما نربط خدمة أعطال خارجية
/// (Sentry أو Crashlytics) نرسلها من هنا.
class CrashLog {
  CrashLog._();
  static File? _file;
  static const _max = 20;

  static Future<void> init() async {
    try {
      final dir = await getApplicationSupportDirectory();
      _file = File(p.join(dir.path, 'crash-log.jsonl'));
    } catch (_) {
      return;
    }
    final prevFlutter = FlutterError.onError;
    FlutterError.onError = (d) {
      record(d.exception, d.stack, where: d.library);
      prevFlutter?.call(d);
    };
    final prevPlatform = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (e, s) {
      record(e, s, where: 'platform');
      return prevPlatform?.call(e, s) ?? false;
    };
  }

  static void record(Object e, StackTrace? s, {String? where}) {
    final f = _file;
    if (f == null) return;
    try {
      final lines = f.existsSync() ? f.readAsLinesSync() : <String>[];
      lines.add(
        jsonEncode({
          't': DateTime.now().toIso8601String(),
          'w': where,
          'e': '$e'.split('\n').first,
          's': (s?.toString() ?? '').split('\n').take(8).join('\n'),
        }),
      );
      final keep = lines.length > _max
          ? lines.sublist(lines.length - _max)
          : lines;
      f.writeAsStringSync('${keep.join('\n')}\n');
    } catch (_) {}
  }

  /// آخر الأعطال كنص (للملاحظات).
  static String recent({int n = 5}) {
    final f = _file;
    if (f == null || !f.existsSync()) return '';
    final lines = f.readAsLinesSync().where((l) => l.trim().isNotEmpty);
    return lines
        .toList()
        .reversed
        .take(n)
        .map((l) {
          final j = jsonDecode(l) as Map;
          return '${j['t']} · ${j['e']}\n${j['s']}';
        })
        .join('\n\n');
  }

  static int get count {
    final f = _file;
    if (f == null || !f.existsSync()) return 0;
    return f.readAsLinesSync().where((l) => l.trim().isNotEmpty).length;
  }
}
