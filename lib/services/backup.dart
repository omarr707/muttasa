import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:schedule_core/schedule_core.dart';
import 'package:share_plus/share_plus.dart';

import '../data/repository.dart';

/// النسخ الاحتياطي: تصدير واستيراد ملف JSON برقم إصدار للمخطط عبر share_plus.
class BackupService {
  static Future<void> export(Map<String, Object?> json, Day today) async {
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, 'muttasa-${today.key}.json'));
    await file.writeAsString(const JsonEncoder.withIndent(' ').convert(json));
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/json')],
        subject: 'نسخة مُتَّسَع ${today.key}',
      ),
    );
  }

  /// يقرأ الملف ويتحقق منه، ولا يكتب شيئًا. null عند الإلغاء.
  static Future<AppData?> pick() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (files.isEmpty) return null;
    final raw = await files.first.xFile.readAsString();
    return Repository.parseBackup(
      (jsonDecode(raw) as Map).cast<String, Object?>(),
    );
  }

  // -------------------------------------------------------------------------
  // النسخ التلقائي: نسخة كل يوم داخل ملفات التطبيق (آخر 7)، وتدخل في نسخ
  // الجهاز (iCloud أو Google). تسترجعها من «بياناتك».
  // -------------------------------------------------------------------------

  static Future<Directory> _autoDir() async {
    final base = await getApplicationDocumentsDirectory();
    final d = Directory(p.join(base.path, 'auto-backup'));
    if (!d.existsSync()) await d.create(recursive: true);
    return d;
  }

  /// يكتب نسخة اليوم إذا ما انكتبت، ويخلي آخر 7.
  static Future<void> autoBackup(Map<String, Object?> json, Day today) async {
    try {
      final dir = await _autoDir();
      final file = File(p.join(dir.path, 'muttasa-${today.key}.json'));
      await file.writeAsString(jsonEncode(json));
      final all = await autoBackups();
      for (final f in all.skip(7)) {
        await f.delete();
      }
    } catch (_) {
      // النسخ التلقائي ما يوقف التطبيق.
    }
  }

  /// النسخ التلقائية، الأحدث أول.
  static Future<List<File>> autoBackups() async {
    final dir = await _autoDir();
    final files =
        dir
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.json'))
            .toList()
          ..sort((a, b) => b.path.compareTo(a.path));
    return files;
  }

  static Future<AppData> readFile(File f) async => Repository.parseBackup(
    (jsonDecode(await f.readAsString()) as Map).cast<String, Object?>(),
  );

  /// ملخص يُعرض قبل الاستبدال.
  static String summary(AppData d) {
    final days = d.logs.values.map((l) => l.date).toSet();
    final sorted = days.toList()..sort();
    final span = sorted.isEmpty
        ? 'بدون سجلات'
        : 'سجلات ${sorted.length} يوم، من ${sorted.first.key} إلى ${sorted.last.key}';
    return [
      if (d.profile != null)
        'الاسم: ${d.profile!.name.isEmpty ? '—' : d.profile!.name} · ${d.profile!.city}',
      'القواعد: ${d.rules.length}',
      'الإضافات: ${d.oneOffs.length}',
      span,
    ].join('\n');
  }
}
