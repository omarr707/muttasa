import '../../data/sync_store.dart';
import 'sync_codec.dart';

/// الطرف البعيد (Supabase في التطبيق، ونسخة وهمية في الاختبارات).
abstract class RemoteStore {
  String get userId;

  /// يرفع الصفوف (upsert). السيرفر يتجاهل الأقدم أو المساوي للموجود.
  Future<void> push(List<SyncRecord> records);

  /// الصفوف بعد [cursor] بترتيب server_seq. يرجع الصفوف وآخر رقم.
  Future<(List<SyncRecord>, int)> pull(int cursor, {int limit = 500});

  Future<bool> hasAnyRecord();

  /// مفتاح التشفير: يقرأه، ولو ما فيه يحفظ [proposed] ويرجع اللي انحفظ فعلًا.
  Future<String> dataKey(String proposed);
}

class SyncResult {
  const SyncResult({required this.pushed, required this.pulled});
  final int pushed;
  final int pulled;
}

/// المزامنة: ترفع تعديلات الجهاز ثم تسحب الجديد. التطبيق يشتغل بدونها تمامًا.
class SyncEngine {
  SyncEngine(this.store, this.remote, this.codec);

  final SyncStore store;
  final RemoteStore remote;
  final SyncCodec codec;

  static const pushedKey = 'meta.sync.pushedAt';
  static const cursorKey = 'meta.sync.cursor';
  static const userKey = 'meta.sync.user';
  static const _batch = 200;

  Future<int> _int(String k) async =>
      int.tryParse(await store.kv(k) ?? '') ?? 0;

  Future<int> pushChanges() async {
    final since = await _int(pushedKey);
    final changes = await store.localChanges(since);
    if (changes.isEmpty) return 0;
    final private = SyncCodec.privateQuitKeys(await store.kv('quits'));
    final encoded = await codec.encodeAll(changes, privateKeys: private);
    for (var i = 0; i < encoded.length; i += _batch) {
      await remote.push(
        encoded.sublist(i, (i + _batch).clamp(0, encoded.length)),
      );
    }
    final top = changes.map((r) => r.updatedAt).reduce((a, b) => a > b ? a : b);
    if (top > since) await store.setLocal(pushedKey, '$top');
    return encoded.length;
  }

  Future<int> pullChanges() async {
    var cursor = await _int(cursorKey);
    var applied = 0;
    while (true) {
      final (rows, last) = await remote.pull(cursor);
      if (rows.isEmpty) break;
      final decoded = <SyncRecord>[];
      for (final r in rows) {
        final d = await codec.decode(r);
        if (d == null) continue;
        if (d.collection == 'kv' && d.id == 'quits') {
          decoded.add(
            d.withPayload(
              SyncCodec.mergeQuits(d.payload, await store.kv('quits')),
            ),
          );
        } else {
          decoded.add(d);
        }
      }
      applied += await store.apply(decoded);
      cursor = last;
      await store.setLocal(cursorKey, '$cursor');
      if (rows.length < 500) break;
    }
    return applied;
  }

  /// دورة كاملة: رفع ثم سحب.
  Future<SyncResult> sync() async {
    final pushed = await pushChanges();
    final pulled = await pullChanges();
    return SyncResult(pushed: pushed, pulled: pulled);
  }

  /// أول ربط لهذا الجهاز بالحساب: يبدأ العد من الصفر عشان يرفع كل شي ويسحب كل شي.
  Future<void> resetCursors() async {
    await store.setLocal(pushedKey, '0');
    await store.setLocal(cursorKey, '0');
  }
}
