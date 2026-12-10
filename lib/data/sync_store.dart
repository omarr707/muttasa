import 'dart:convert';

import 'package:drift/drift.dart';

import 'database.dart';

/// صف واحد بالشكل اللي يروح للسحابة، بغض النظر عن الجدول المحلي.
/// [collection] يطابق عمود `collection` في `sync_records`.
class SyncRecord {
  const SyncRecord({
    required this.collection,
    required this.id,
    required this.payload,
    required this.updatedAt,
    required this.deviceId,
    this.day,
    this.itemKey,
    this.deletedAt,
  });

  final String collection;
  final String id;
  final String? day;
  final String? itemKey;

  /// نص JSON (أو مشفّر بعد [SyncCodec]).
  final String payload;
  final int updatedAt;
  final int? deletedAt;
  final String deviceId;

  SyncRecord withPayload(String p) => SyncRecord(
    collection: collection,
    id: id,
    day: day,
    itemKey: itemKey,
    payload: p,
    updatedAt: updatedAt,
    deletedAt: deletedAt,
    deviceId: deviceId,
  );

  Map<String, Object?> toRemote(String userId) => {
    'user_id': userId,
    'collection': collection,
    'id': id,
    'day': day,
    'item_key': itemKey,
    'payload': payload,
    'updated_at': updatedAt,
    'deleted_at': deletedAt,
    'device_id': deviceId,
  };

  static SyncRecord fromRemote(Map<String, Object?> m) => SyncRecord(
    collection: m['collection']! as String,
    id: m['id']! as String,
    day: m['day'] as String?,
    itemKey: m['item_key'] as String?,
    payload: m['payload']! as String,
    updatedAt: (m['updated_at']! as num).toInt(),
    deletedAt: (m['deleted_at'] as num?)?.toInt(),
    deviceId: m['device_id']! as String,
  );
}

/// قراءة وكتابة الجداول المحلية الست كصفوف مزامنة.
/// القاعدة: الصف المحلي ينكتب فقط لو الصف الجاي أحدث منه (آخر تعديل يكسب).
class SyncStore {
  SyncStore(this.db, this.deviceId);

  final AppDatabase db;
  final String deviceId;

  static const collections = [
    'kv',
    'rules',
    'one_offs',
    'overrides',
    'carries',
    'logs',
  ];

  static Map<String, Object?> _strip(Map<String, Object?> j) => Map.of(j)
    ..remove('updatedAt')
    ..remove('deletedAt')
    ..remove('deviceId');

  /// الصفوف اللي تغيّرت على هذا الجهاز بعد [since].
  /// صفوف المفاتيح (kv) ما فيها جهاز، فتُرسل كلها بعد [since]؛ والسيرفر يتجاهل المكرر.
  Future<List<SyncRecord>> localChanges(int since) async {
    final out = <SyncRecord>[];
    for (final r in await (db.select(
      db.kvEntries,
    )..where((t) => t.updatedAt.isBiggerThanValue(since))).get()) {
      out.add(
        SyncRecord(
          collection: 'kv',
          id: r.key,
          payload: r.value,
          updatedAt: r.updatedAt,
          deviceId: deviceId,
        ),
      );
    }
    for (final r
        in await (db.select(db.ruleRows)..where(
              (t) =>
                  t.updatedAt.isBiggerThanValue(since) &
                  t.deviceId.equals(deviceId),
            ))
            .get()) {
      out.add(_rec('rules', r.id, r.toJson(), r.updatedAt, r.deletedAt));
    }
    for (final r
        in await (db.select(db.oneOffRows)..where(
              (t) =>
                  t.updatedAt.isBiggerThanValue(since) &
                  t.deviceId.equals(deviceId),
            ))
            .get()) {
      out.add(
        _rec(
          'one_offs',
          r.id,
          r.toJson(),
          r.updatedAt,
          r.deletedAt,
          day: r.date,
        ),
      );
    }
    for (final r
        in await (db.select(db.overrideRows)..where(
              (t) =>
                  t.updatedAt.isBiggerThanValue(since) &
                  t.deviceId.equals(deviceId),
            ))
            .get()) {
      out.add(
        _rec(
          'overrides',
          r.id,
          r.toJson(),
          r.updatedAt,
          r.deletedAt,
          day: r.date,
          itemKey: r.itemKey,
        ),
      );
    }
    for (final r
        in await (db.select(db.carryRows)..where(
              (t) =>
                  t.updatedAt.isBiggerThanValue(since) &
                  t.deviceId.equals(deviceId),
            ))
            .get()) {
      out.add(
        _rec(
          'carries',
          r.id,
          r.toJson(),
          r.updatedAt,
          r.deletedAt,
          day: r.toDate,
        ),
      );
    }
    for (final r
        in await (db.select(db.logRows)..where(
              (t) =>
                  t.updatedAt.isBiggerThanValue(since) &
                  t.deviceId.equals(deviceId),
            ))
            .get()) {
      out.add(
        _rec(
          'logs',
          r.id,
          r.toJson(),
          r.updatedAt,
          r.deletedAt,
          day: r.date,
          itemKey: r.itemKey,
        ),
      );
    }
    return out;
  }

  SyncRecord _rec(
    String c,
    String id,
    Map<String, Object?> json,
    int updatedAt,
    int? deletedAt, {
    String? day,
    String? itemKey,
  }) => SyncRecord(
    collection: c,
    id: id,
    day: day,
    itemKey: itemKey,
    payload: jsonEncode(_strip(json)),
    updatedAt: updatedAt,
    deletedAt: deletedAt,
    deviceId: deviceId,
  );

  /// أكبر وقت تعديل محلي (لبداية العدّ بعد الاسترجاع).
  Future<int> maxUpdatedAt() async {
    var m = 0;
    for (final r in await localChanges(0)) {
      if (r.updatedAt > m) m = r.updatedAt;
    }
    return m;
  }

  Future<int?> _localUpdatedAt(SyncRecord r) async {
    switch (r.collection) {
      case 'kv':
        return (await (db.select(
          db.kvEntries,
        )..where((t) => t.key.equals(r.id))).getSingleOrNull())?.updatedAt;
      case 'rules':
        return (await (db.select(
          db.ruleRows,
        )..where((t) => t.id.equals(r.id))).getSingleOrNull())?.updatedAt;
      case 'one_offs':
        return (await (db.select(
          db.oneOffRows,
        )..where((t) => t.id.equals(r.id))).getSingleOrNull())?.updatedAt;
      case 'overrides':
        return (await (db.select(
          db.overrideRows,
        )..where((t) => t.id.equals(r.id))).getSingleOrNull())?.updatedAt;
      case 'carries':
        return (await (db.select(
          db.carryRows,
        )..where((t) => t.id.equals(r.id))).getSingleOrNull())?.updatedAt;
      case 'logs':
        return (await (db.select(
          db.logRows,
        )..where((t) => t.id.equals(r.id))).getSingleOrNull())?.updatedAt;
    }
    return null;
  }

  /// يكتب الصفوف الجاية (بعد فك التشفير). يرجع عدد اللي انكتب فعلًا.
  Future<int> apply(Iterable<SyncRecord> records) async {
    var n = 0;
    await db.transaction(() async {
      for (final r in records) {
        final local = await _localUpdatedAt(r);
        if (local != null && local >= r.updatedAt) continue;
        await _write(r);
        n++;
      }
    });
    return n;
  }

  Future<void> _write(SyncRecord r) async {
    if (r.collection == 'kv') {
      await db
          .into(db.kvEntries)
          .insertOnConflictUpdate(
            KvEntry(key: r.id, value: r.payload, updatedAt: r.updatedAt),
          );
      return;
    }
    final j = {
      ...(jsonDecode(r.payload) as Map).cast<String, Object?>(),
      'updatedAt': r.updatedAt,
      'deletedAt': r.deletedAt,
      'deviceId': r.deviceId,
    };
    switch (r.collection) {
      case 'rules':
        await db.into(db.ruleRows).insertOnConflictUpdate(RuleRow.fromJson(j));
      case 'one_offs':
        await db
            .into(db.oneOffRows)
            .insertOnConflictUpdate(OneOffRow.fromJson(j));
      case 'overrides':
        await db
            .into(db.overrideRows)
            .insertOnConflictUpdate(OverrideRow.fromJson(j));
      case 'carries':
        await db
            .into(db.carryRows)
            .insertOnConflictUpdate(CarryRow.fromJson(j));
      case 'logs':
        await db.into(db.logRows).insertOnConflictUpdate(LogRow.fromJson(j));
    }
  }

  Future<String?> kv(String key) async => (await (db.select(
    db.kvEntries,
  )..where((t) => t.key.equals(key))).getSingleOrNull())?.value;

  /// حالة المزامنة نفسها تنحفظ محليًا ولا ترتفع (مفاتيحها تبدأ بـ meta.sync.).
  Future<void> setLocal(String key, String value) => db
      .into(db.kvEntries)
      .insertOnConflictUpdate(
        KvEntry(
          key: key,
          value: value,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
}
