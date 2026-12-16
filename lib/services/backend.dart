import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:schedule_core/schedule_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../features/settings/feedback_sheet.dart' show appVersion;
import '../data/repository.dart' show AppData;
import 'cloud/cloud.dart' show CloudController;
import 'plus.dart';

// ---------------------------------------------------------------------------
// اتصالنا بالسيرفر غير المزامنة (umar 2026-12-16):
// - معرّف جهاز عشوائي (ما فيه اسم ولا رقم).
// - قياس يومي مجهول للوحة التحكم، شغّال افتراضيًا وله زر إيقاف.
// - الملاحظات والردود.
// - إعدادات عن بُعد: رسالة للمستخدمين وأقل إصدار مدعوم.
// كل شي هنا يفشل بهدوء: بدون نت أو بدون سيرفر، التطبيق يكمل عادي.
// ---------------------------------------------------------------------------

/// القياس مقفول من الإعدادات.
const telemetryOffKey = 'telemetry.off';

/// آخر رسالة قفلها المستخدم.
const announceSeenKey = 'announce.seen';

/// عدد الردود اللي شافها في «ملاحظاتي».
const repliesSeenKey = 'feedback.repliesSeen';

class Backend {
  Backend._();

  static const _secure = FlutterSecureStorage();
  static const _idKey = 'install_id';
  static String? _id;
  static DateTime? _lastPing;

  /// السيرفر جاهز؟ (الاختبارات والتشغيل بدون نت: لا)
  static bool get ready => CloudController.available;

  static SupabaseClient get _client => Supabase.instance.client;

  /// معرّف هذا الجهاز: عشوائي، ينحفظ في المخزن الآمن، وما يتزامن.
  static Future<String> installId() async {
    if (_id != null) return _id!;
    try {
      _id = await _secure.read(key: _idKey);
    } catch (_) {}
    if (_id == null || _id!.isEmpty) {
      _id = _uuid();
      try {
        await _secure.write(key: _idKey, value: _id);
      } catch (_) {}
    }
    return _id!;
  }

  static String _uuid() {
    final r = Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
        '${h.substring(16, 20)}-${h.substring(20)}';
  }

  static String? get platform => kIsWeb
      ? null
      : switch (defaultTargetPlatform) {
          TargetPlatform.iOS => 'ios',
          TargetPlatform.android => 'android',
          _ => null,
        };

  static String? get _osVersion {
    try {
      return kIsWeb ? null : Platform.operatingSystemVersion;
    } catch (_) {
      return null;
    }
  }

  /// القياس اليومي. مرة كل 3 ساعات كحد أقصى.
  static Future<void> ping({
    required AppData data,
    required ScheduleEngine engine,
    required Day today,
    required bool account,
  }) async {
    if (!ready) return;
    if (!data.onboarded || data.meta[telemetryOffKey] == '1') return;
    final now = DateTime.now();
    if (_lastPing != null && now.difference(_lastPing!).inHours < 3) return;
    _lastPing = now;
    try {
      final payload = telemetryPayload(
        data,
        engine,
        today,
        account: account,
        plus: plusKindOf(data.meta, now),
      );
      payload['anon_id'] = await installId();
      payload['platform'] = platform;
      payload['os_version'] = _osVersion;
      await _client.rpc('ping', params: {'p': payload});
    } catch (_) {
      _lastPing = null;
    }
  }

  /// يرسل ملاحظة. يرجّع false لو ما وصلت (بدون نت مثلًا).
  static Future<bool> sendFeedback({
    required String category,
    required String body,
    String? crash,
  }) async {
    if (!ready) return false;
    try {
      await _client.rpc(
        'send_feedback',
        params: {
          'p_install': await installId(),
          'p_category': category,
          'p_body': body,
          'p_app_version': appVersion,
          'p_platform': platform,
          'p_locale': 'ar',
          'p_crash': crash,
        },
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// ملاحظاتي وردودكم.
  static Future<List<FeedbackItem>?> myFeedback() async {
    if (!ready) return null;
    try {
      final rows = await _client.rpc(
        'my_feedback',
        params: {'p_install': await installId()},
      );
      return [
        for (final r in (rows as List).cast<Map<String, dynamic>>())
          FeedbackItem.fromJson(r),
      ];
    } catch (_) {
      return null;
    }
  }

  /// إعدادات عن بُعد (key → value).
  static Future<Map<String, dynamic>> config() async {
    if (!ready) return const {};
    try {
      final rows = await _client.from('app_config').select('key, value');
      return {
        for (final r in (rows as List).cast<Map<String, dynamic>>())
          r['key'] as String: r['value'],
      };
    } catch (_) {
      return const {};
    }
  }
}

/// نوع الاشتراك اللي نرسله: tester / monthly / yearly / trial / none.
String plusKindOf(Map<String, String> meta, DateTime now) {
  if (testersFree) return 'tester';
  final p = meta[plusProductKey] ?? '';
  if (p.isEmpty) return 'none';
  if (plusTrialDaysLeft(meta, now) != null) return 'trial';
  return p == plusYearly ? 'yearly' : 'monthly';
}

/// الأرقام اليومية: أعداد ومفاتيح ميزات فقط، بدون أسماء ولا نصوص.
Map<String, dynamic> telemetryPayload(
  AppData data,
  ScheduleEngine engine,
  Day today, {
  required bool account,
  required String plus,
}) {
  final rules = engine.rulesOn(today);
  final features = <String>{};
  var habits = 0;
  for (final r in rules) {
    features.add(r.kind.name);
    final k = r.key;
    if (k.contains(':')) features.add(k.split(':').first);
    if (r.kind == RuleKind.habit) habits++;
  }
  final meta = data.meta;
  bool has(String prefix) => meta.keys.any((k) => k.startsWith(prefix));
  if (has('car.config')) features.add('car');
  if (has('shop.lists')) features.add('shop');
  if (has('journal.')) features.add('journal');
  if (meta['mood.enabled'] == '1') features.add('mood');
  if ((meta['analyst.consent'] ?? '').isNotEmpty) features.add('analyst');
  if (meta.values.contains('alarm')) features.add('alarm');
  if (data.quits.isNotEmpty) features.add('quit');
  if (data.people.isNotEmpty) features.add('people');
  if (data.goals.isNotEmpty) features.add('goals');

  final done = data.logs.values
      .where((l) => l.date == today && l.status == ItemStatus.done)
      .length;
  return {
    'app_version': appVersion,
    'country': data.profile?.country.toUpperCase(),
    'done': done,
    'onboarding_done': data.onboarded,
    'first_day': data.profile?.joinDay.key,
    'plus': plus,
    'account': account,
    'features': features.take(40).toList()..sort(),
    'counts': {
      'habits': habits,
      'goals': data.goals.length,
      'people': data.people.length,
      'quits': data.quits.length,
      'rules': rules.length,
    },
    'locale': 'ar',
  };
}

class FeedbackItem {
  const FeedbackItem({
    required this.id,
    required this.at,
    required this.category,
    required this.body,
    required this.status,
    this.reply,
    this.repliedAt,
  });

  final String id;
  final DateTime at;
  final String category;
  final String body;
  final String status;
  final String? reply;
  final DateTime? repliedAt;

  static FeedbackItem fromJson(Map<String, dynamic> j) => FeedbackItem(
    id: j['id'] as String,
    at: DateTime.parse(j['created_at'] as String).toLocal(),
    category: j['category'] as String? ?? 'other',
    body: j['body'] as String? ?? '',
    status: j['status'] as String? ?? 'new',
    reply: j['reply'] as String?,
    repliedAt: j['replied_at'] == null
        ? null
        : DateTime.parse(j['replied_at'] as String).toLocal(),
  );
}

/// ملاحظاتي (تتحدّث لما نرجع للصفحة).
final myFeedbackProvider = FutureProvider.autoDispose<List<FeedbackItem>?>(
  (ref) => Backend.myFeedback(),
);

/// الإعدادات عن بُعد، مرة في كل تشغيل.
final appConfigProvider = FutureProvider<Map<String, dynamic>>(
  (ref) => Backend.config(),
);

/// «0.36.0» أقل من «0.37.0»؟
bool versionLess(String a, String b) {
  List<int> p(String v) =>
      v.split('+').first.split('.').map((x) => int.tryParse(x) ?? 0).toList();
  final x = p(a), y = p(b);
  for (var i = 0; i < max(x.length, y.length); i++) {
    final m = i < x.length ? x[i] : 0, n = i < y.length ? y[i] : 0;
    if (m != n) return m < n;
  }
  return false;
}
