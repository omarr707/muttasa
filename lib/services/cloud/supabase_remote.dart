import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/sync_store.dart';
import 'sync_engine.dart';

/// جدول `sync_records` و `user_keys` في Supabase (supabase/migrations).
class SupabaseRemote implements RemoteStore {
  SupabaseRemote(this.client);

  final SupabaseClient client;

  @override
  String get userId => client.auth.currentUser!.id;

  @override
  Future<void> push(List<SyncRecord> records) async {
    if (records.isEmpty) return;
    await client
        .from('sync_records')
        .upsert(
          records.map((r) => r.toRemote(userId)).toList(),
          onConflict: 'user_id,collection,id',
        );
  }

  @override
  Future<(List<SyncRecord>, int)> pull(int cursor, {int limit = 500}) async {
    final rows = await client
        .from('sync_records')
        .select(
          'collection,id,day,item_key,payload,updated_at,deleted_at,device_id,server_seq',
        )
        .gt('server_seq', cursor)
        .order('server_seq')
        .limit(limit);
    if (rows.isEmpty) return (const <SyncRecord>[], cursor);
    final last = (rows.last['server_seq'] as num).toInt();
    return (rows.map(SyncRecord.fromRemote).toList(), last);
  }

  @override
  Future<bool> hasAnyRecord() async {
    final rows = await client.from('sync_records').select('id').limit(1);
    return rows.isNotEmpty;
  }

  @override
  Future<String> dataKey(String proposed) async {
    final existing = await client
        .from('user_keys')
        .select('data_key')
        .maybeSingle();
    if (existing != null) return existing['data_key'] as String;
    try {
      await client.from('user_keys').insert({
        'user_id': userId,
        'data_key': proposed,
      });
      return proposed;
    } on PostgrestException {
      // جهاز ثاني سبقنا: نقرأ اللي انحفظ.
      final row = await client
          .from('user_keys')
          .select('data_key')
          .single();
      return row['data_key'] as String;
    }
  }
}
