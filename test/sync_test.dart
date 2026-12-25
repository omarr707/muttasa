import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:muttasa/data/database.dart';
import 'package:muttasa/data/repository.dart';
import 'package:muttasa/data/sync_store.dart';
import 'package:muttasa/services/cloud/sync_codec.dart';
import 'package:muttasa/services/cloud/sync_engine.dart';
import 'package:schedule_core/schedule_core.dart';

/// سحابة وهمية بنفس قواعد sync_records: الأقدم أو المساوي يُتجاهل، و server_seq يزيد.
class FakeRemote implements RemoteStore {
  final rows = <String, (SyncRecord, int)>{};
  var _seq = 0;
  String? key;

  @override
  String get userId => 'u1';

  @override
  Future<void> push(List<SyncRecord> records) async {
    for (final r in records) {
      final k = '${r.collection}/${r.id}';
      final old = rows[k];
      if (old != null && r.updatedAt <= old.$1.updatedAt) continue;
      rows[k] = (r, ++_seq);
    }
  }

  @override
  Future<(List<SyncRecord>, int)> pull(int cursor, {int limit = 500}) async {
    final list = rows.values.where((e) => e.$2 > cursor).toList()
      ..sort((a, b) => a.$2.compareTo(b.$2));
    final page = list.take(limit).toList();
    if (page.isEmpty) return (const <SyncRecord>[], cursor);
    return (page.map((e) => e.$1).toList(), page.last.$2);
  }

  @override
  Future<bool> hasAnyRecord() async => rows.isNotEmpty;

  @override
  Future<String> dataKey(String proposed) async => key ??= proposed;
}

class Device {
  Device(this.name, FakeRemote remote, String key) : db = AppDatabase.memory() {
    repo = Repository(db, name);
    engine = SyncEngine(SyncStore(db, name), remote, SyncCodec.fromBase64(key));
  }
  final String name;
  final AppDatabase db;
  late final Repository repo;
  late final SyncEngine engine;
}

Future<void> tick() => Future<void>.delayed(const Duration(milliseconds: 3));

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late FakeRemote remote;
  late Device a;
  late Device b;

  setUp(() async {
    remote = FakeRemote();
    final key = await remote.dataKey(SyncCodec.newKey());
    a = Device('A', remote, key);
    b = Device('B', remote, key);
  });

  tearDown(() async {
    await a.db.close();
    await b.db.close();
  });

  test('ينقل البيانات من جهاز لجهاز ويشفّر الحساس', () async {
    await a.repo.setKv('settings', '{"x":1}');
    await a.repo.setKv(
      'people',
      '[{"id":"p1","name":"أمي","phone":"0500","addedAt":"2026-12-01"}]',
    );
    await a.repo.setKv('calendar', '{"on":true}');
    await a.repo.setKv('meta.sync.cursor', '0');
    await a.repo.upsertLog(
      const ItemLog(
        date: Day(2026, 12, 6),
        itemKey: 'walk',
        status: ItemStatus.done,
      ),
    );
    await a.engine.sync();

    // ما ارتفع: التقويم وحالة المزامنة.
    expect(remote.rows.keys, isNot(contains('kv/calendar')));
    expect(
      remote.rows.keys.where((k) => k.startsWith('kv/meta.sync')),
      isEmpty,
    );
    // الناس مشفّرين، والإعدادات لا.
    expect(remote.rows['kv/people']!.$1.payload, startsWith('enc:v1:'));
    expect(remote.rows['kv/settings']!.$1.payload, '{"x":1}');

    final r = await b.engine.sync();
    expect(r.pulled, greaterThanOrEqualTo(3));
    final data = await b.repo.loadAll();
    expect(data.people.length, 1);
    expect(data.logs.values.single.itemKey, 'walk');
    expect(data.meta['sync.cursor'], isNot('0'));
  });

  test('آخر تعديل يكسب، وما فيه ذهاب وإياب', () async {
    await a.repo.setKv('settings', '{"v":"a"}');
    await a.engine.sync();
    await b.engine.sync();
    await tick();
    await b.repo.setKv('settings', '{"v":"b"}');
    await b.engine.sync();
    await a.engine.sync();
    expect((await a.repo.loadAll()).settings, isNotNull);
    final aKv = await SyncStore(a.db, 'A').kv('settings');
    expect(aKv, '{"v":"b"}');

    // سحب بدون تعديل جديد ما يكتب شي.
    final again = await a.engine.sync();
    expect(again.pulled, 0);
  });

  test('الحذف ينتقل', () async {
    final log = const ItemLog(
      date: Day(2026, 12, 6),
      itemKey: 'read',
      status: ItemStatus.done,
    );
    await a.repo.upsertLog(log);
    await a.engine.sync();
    await b.engine.sync();
    expect((await b.repo.loadAll()).logs, isNotEmpty);
    await tick();
    await a.repo.deleteLog(log.date, log.itemKey);
    await a.engine.sync();
    await b.engine.sync();
    expect((await b.repo.loadAll()).logs, isEmpty);
  });

  test('خطط ترك العادة الخاصة ما ترتفع وتبقى على الجهاز', () async {
    await b.repo.setKv(
      'quits',
      jsonEncode([
        {'id': 'p2', 'kind': 'private'},
      ]),
    );
    await tick();
    await a.repo.setKv(
      'quits',
      jsonEncode([
        {'id': 'p1', 'kind': 'private'},
        {'id': 'q1', 'kind': 'public'},
      ]),
    );
    await a.repo.upsertLog(
      const ItemLog(
        date: Day(2026, 12, 6),
        itemKey: 'quit:p1',
        status: ItemStatus.done,
      ),
    );
    await a.engine.sync();
    expect(remote.rows.keys.where((k) => k.contains('quit:p1')), isEmpty);
    final enc = remote.rows['kv/quits']!.$1.payload;
    final codec = SyncCodec.fromBase64(remote.key!);
    expect(await codec.decrypt(enc), isNot(contains('p1')));

    await b.engine.sync();
    final merged =
        jsonDecode((await SyncStore(b.db, 'B').kv('quits'))!) as List;
    final ids = merged.map((e) => (e as Map)['id']).toSet();
    expect(ids, {'q1', 'p2'});
  });

  test('مفتاح غلط: الصف المشفّر يُتجاهل بدل ما يخرّب', () async {
    await a.repo.setKv('people', '[]');
    await a.engine.sync();
    final other = Device('C', remote, SyncCodec.newKey());
    final r = await other.engine.sync();
    expect(r.pulled, 0);
    await other.db.close();
  });

  test('حساسية القواعد والسجلات', () {
    SyncRecord rule(String kind) => SyncRecord(
      collection: 'rules',
      id: 'r',
      payload: jsonEncode({
        'json': jsonEncode({
          'config': {'kind': kind},
        }),
      }),
      updatedAt: 1,
      deviceId: 'A',
    );
    expect(SyncCodec.isSensitive(rule('meds')), isTrue);
    expect(SyncCodec.isSensitive(rule('walk')), isFalse);
    final log = const SyncRecord(
      collection: 'logs',
      id: 'l',
      itemKey: 'med:1',
      payload: '{}',
      updatedAt: 1,
      deviceId: 'A',
    );
    expect(SyncCodec.isSensitive(log), isTrue);
  });
}
