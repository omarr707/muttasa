import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:uuid/uuid.dart';

import 'app.dart';
import 'data/database.dart';
import 'data/defaults.dart';
import 'data/repository.dart';
import 'services/background.dart';
import 'services/cloud/cloud.dart';
import 'features/settings/feedback_sheet.dart' show appVersion;
import 'services/crash_log.dart';
import 'services/notifications.dart';
import 'state/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await runWithCrashReports(release: 'muttasa@$appVersion', () async {
    await CrashLog.init();
    final List<Override> overrides;
    try {
      overrides = await boot();
    } catch (e, st) {
      // ما نخلي التطبيق معلّق على شاشة البداية: نعرض رسالة ونرسل العطل.
      CrashLog.record(e, st);
      runApp(const _BootFailed());
      rethrow;
    }
    // التنبيهات والخلفية والحساب: لو تأخر واحد منها ما يوقف فتح التطبيق.
    await _soft(NotificationService.instance.init());
    await _soft(registerBackgroundRefresh());
    await _soft(initCloud());

    runApp(ProviderScope(overrides: overrides, child: const MuttasaApp()));
  });
}

Future<void> _soft(Future<void> f) async {
  try {
    await f.timeout(const Duration(seconds: 4));
  } catch (_) {}
}

/// يجهّز المنطقة الزمنية وقاعدة البيانات (للتطبيق ولمهمة الخلفية).
/// [waitForUnlock]: لو الجوال مقفول وKeychain رافض، ننتظر (التطبيق) أو
/// نوقف على طول (مهمة الخلفية).
Future<List<Override>> boot({bool waitForUnlock = true}) async {
  tzdata.initializeTimeZones();
  try {
    final local = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(local.identifier));
  } catch (_) {
    // نبقى على UTC إن تعذّر، والجدول نفسه يعتمد على ساعة الجهاز.
  }

  final defaults = await Defaults.load();
  final key = await _databaseKey(waitForUnlock: waitForUnlock);
  final db = await AppDatabase.openEncrypted(key);
  final deviceId = await _deviceId(db);
  await _upgradeKeyAccess(db, key);
  final repo = Repository(db, deviceId);
  final data = await repo.loadAll();
  return [
    repositoryProvider.overrideWithValue(repo),
    defaultsProvider.overrideWithValue(defaults),
    initialDataProvider.overrideWithValue(data),
  ];
}

const _keyName = 'muttasa.db.key';
const _keyBackup = 'muttasa.db.key.bak';

/// المفتاح يتقرا «بعد أول فتح قفل» للجوال، عشان التشغيل في الخلفية (تحديث
/// التنبيهات) والجوال مقفول ما يطيح ويخلي التطبيق معلّق على شاشة البداية.
const _keyStore = FlutterSecureStorage(
  iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
);

/// المفتاح يُولّد عشوائيًا ويُحفظ في Keychain أو Keystore.
Future<String> _databaseKey({bool waitForUnlock = true}) async {
  String? existing;
  for (var i = 0; ; i++) {
    try {
      existing =
          await _keyStore.read(key: _keyName) ??
          await _keyStore.read(key: _keyBackup);
      break;
    } catch (_) {
      // الجوال مقفول: Keychain يرفض مؤقتًا. ننتظر لين ينفتح.
      if (!waitForUnlock) rethrow;
      await Future<void>.delayed(Duration(seconds: i < 20 ? 1 : 3));
    }
  }
  if (existing != null) return existing;
  final r = Random.secure();
  final key = List.generate(
    32,
    (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  await _keyStore.write(key: _keyName, value: key);
  return key;
}

/// النسخ القديمة حفظت المفتاح «وقت ما الجوال مفتوح» بس. ننقله مرة وحدة
/// لـ«بعد أول فتح قفل»، مع نسخة احتياطية لين نتأكد إنه انحفظ صح.
Future<void> _upgradeKeyAccess(AppDatabase db, String key) async {
  const flag = 'meta.keyAccess';
  try {
    final done = await (db.select(
      db.kvEntries,
    )..where((t) => t.key.equals(flag))).getSingleOrNull();
    if (done?.value == 'first_unlock') return;
    await _keyStore.write(key: _keyBackup, value: key);
    if (await _keyStore.read(key: _keyBackup) != key) return;
    // القديم انحفظ بالإعداد الافتراضي: نحذفه بنفس الإعداد ونكتبه من جديد.
    await const FlutterSecureStorage().delete(key: _keyName);
    await _keyStore.write(key: _keyName, value: key);
    if (await _keyStore.read(key: _keyName) != key) return;
    await _keyStore.delete(key: _keyBackup);
    await db
        .into(db.kvEntries)
        .insertOnConflictUpdate(
          KvEntriesCompanion.insert(
            key: flag,
            value: 'first_unlock',
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          ),
        );
  } catch (_) {
    // نحاول المرة الجاية. المفتاح القديم أو الاحتياطي يكفي للفتح.
  }
}

/// لو فشل التشغيل نفسه: رسالة بدل شاشة بداية معلّقة.
class _BootFailed extends StatelessWidget {
  const _BootFailed();
  @override
  Widget build(BuildContext context) => const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: Text(
              'ما قدرنا نفتح بياناتك الحين. سكّر التطبيق من قائمة التطبيقات وافتحه مرة ثانية.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 17, height: 1.6),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<String> _deviceId(AppDatabase db) async {
  final row = await (db.select(
    db.kvEntries,
  )..where((t) => t.key.equals('meta.deviceId'))).getSingleOrNull();
  if (row != null) return row.value;
  final id = const Uuid().v4();
  await db
      .into(db.kvEntries)
      .insert(
        KvEntriesCompanion.insert(
          key: 'meta.deviceId',
          value: id,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
  return id;
}
