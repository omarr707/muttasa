import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import '../../data/sync_store.dart';

/// وش يرتفع للسحابة، ووش يتشفّر قبل ما يرتفع.
///
/// - ما يرتفع أبدًا: معرّف الجهاز، حالة المزامنة، مواعيد التقويم (تُقرأ من الجهاز)،
///   وخطط «ترك عادة» الخاصة وسجلاتها (مثل النسخة الاحتياطية بالضبط).
/// - يتشفّر على الجهاز (AES-GCM 256): الناس وأرقامهم، شريك المشاوير، التواصل،
///   ترك العادات، اليوميات، والصحة والحمل والأدوية (قواعدها وسجلاتها).
/// - الباقي يرتفع كما هو، وتحميه صلاحيات القاعدة (ولا حتى لوحة التحكم تقرأه).
class SyncCodec {
  SyncCodec(this._key);

  final SecretKey _key;
  static final _algo = AesGcm.with256bits();
  static const _prefix = 'enc:v1:';

  static String newKey() {
    final r = Random.secure();
    return base64Encode(List<int>.generate(32, (_) => r.nextInt(256)));
  }

  static SyncCodec fromBase64(String k) =>
      SyncCodec(SecretKey(base64Decode(k)));

  // --------------------------------------------------------------------------
  // القواعد
  // --------------------------------------------------------------------------

  static bool isLocalOnlyKv(String key) =>
      key == 'meta.deviceId' ||
      key.startsWith('meta.sync.') ||
      key == 'calendar';

  static bool isSensitiveKv(String key) =>
      const {'people', 'partner', 'contacts', 'quits'}.contains(key) ||
      key.startsWith('meta.journal') ||
      key.startsWith('meta.quit');

  static const _sensitiveRuleKinds = {'health', 'mother', 'meds'};
  static const _sensitiveCategories = {'health', 'med', 'mother', 'quit'};

  static bool isSensitive(SyncRecord r) {
    switch (r.collection) {
      case 'kv':
        return isSensitiveKv(r.id);
      case 'rules':
        final j = _json(r.payload);
        final inner = j?['json'];
        final rule = inner is String ? _json(inner) : null;
        final config = rule?['config'];
        final kind = config is Map ? config['kind'] : null;
        return _sensitiveRuleKinds.contains(kind);
      case 'logs':
        final j = _json(r.payload);
        final key = (r.itemKey ?? j?['itemKey'] ?? '') as String;
        return _sensitiveCategories.contains(j?['category']) ||
            key.startsWith('quit') ||
            key.startsWith('med') ||
            key.startsWith('health') ||
            key.startsWith('mother');
      default:
        return false;
    }
  }

  static Map<String, Object?>? _json(String s) {
    try {
      final v = jsonDecode(s);
      return v is Map ? v.cast<String, Object?>() : null;
    } catch (_) {
      return null;
    }
  }

  /// مفاتيح سجلات «ترك عادة» الخاصة (ما ترتفع).
  static Set<String> privateQuitKeys(String? quitsJson) {
    if (quitsJson == null) return const {};
    try {
      final list = jsonDecode(quitsJson) as List;
      return {
        for (final q in list.cast<Map>())
          if (q['kind'] == 'private') ...[
            'quit:${q['id']}',
            'quiturge:${q['id']}',
          ],
      };
    } catch (_) {
      return const {};
    }
  }

  /// يشيل الخطط الخاصة من قائمة ترك العادات قبل الرفع.
  static String publicQuits(String quitsJson) {
    try {
      final list = (jsonDecode(quitsJson) as List).cast<Map>();
      return jsonEncode(list.where((q) => q['kind'] != 'private').toList());
    } catch (_) {
      return '[]';
    }
  }

  /// يدمج القائمة الجاية من السحابة مع الخطط الخاصة اللي على هذا الجهاز.
  static String mergeQuits(String remote, String? local) {
    final keep = <Map>[];
    if (local != null) {
      try {
        keep.addAll(
          (jsonDecode(local) as List).cast<Map>().where(
            (q) => q['kind'] == 'private',
          ),
        );
      } catch (_) {}
    }
    final r = (jsonDecode(remote) as List).cast<Map>();
    return jsonEncode([...r, ...keep]);
  }

  /// يجهّز صفوف الجهاز للرفع: يحذف المحلي فقط، ويشفّر الحساس.
  Future<List<SyncRecord>> encodeAll(
    List<SyncRecord> records, {
    required Set<String> privateKeys,
  }) async {
    final out = <SyncRecord>[];
    for (var r in records) {
      if (r.collection == 'kv' && isLocalOnlyKv(r.id)) continue;
      if (r.collection == 'logs' && privateKeys.contains(r.itemKey)) continue;
      if (r.collection == 'kv' && r.id == 'quits') {
        r = r.withPayload(publicQuits(r.payload));
      }
      out.add(isSensitive(r) ? r.withPayload(await encrypt(r.payload)) : r);
    }
    return out;
  }

  /// يفك تشفير صف جاي من السحابة. صف ما ينفك (مفتاح غلط) يُتجاهل.
  Future<SyncRecord?> decode(SyncRecord r) async {
    if (r.collection == 'kv' && isLocalOnlyKv(r.id)) return null;
    if (!r.payload.startsWith(_prefix)) return r;
    try {
      return r.withPayload(await decrypt(r.payload));
    } catch (_) {
      return null;
    }
  }

  Future<String> encrypt(String plain) async {
    final box = await _algo.encrypt(utf8.encode(plain), secretKey: _key);
    return _prefix + base64Encode(box.concatenation());
  }

  Future<String> decrypt(String enc) async {
    final bytes = base64Decode(enc.substring(_prefix.length));
    final box = SecretBox.fromConcatenation(
      bytes,
      nonceLength: _algo.nonceLength,
      macLength: _algo.macAlgorithm.macLength,
    );
    return utf8.decode(await _algo.decrypt(box, secretKey: _key));
  }
}
