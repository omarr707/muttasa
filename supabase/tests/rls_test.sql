-- اختبارات الصلاحيات والمزامنة. تشغيل: انظر supabase/README.md
\set ON_ERROR_STOP 1
set client_min_messages = warning;

insert into auth.users (id) values
  ('00000000-0000-0000-0000-00000000000a'),  -- مستخدم A
  ('00000000-0000-0000-0000-00000000000b'),  -- مستخدم B
  ('00000000-0000-0000-0000-0000000000ad');  -- المشرف
insert into public.admins (user_id, role) values ('00000000-0000-0000-0000-0000000000ad', 'owner');

create or replace function pg_temp.ok(cond boolean, msg text) returns void language plpgsql as $$
begin
  if not coalesce(cond, false) then raise exception 'FAIL: %', msg; end if;
  raise notice 'ok - %', msg;
end $$;
grant execute on function pg_temp.ok(boolean, text) to anon, authenticated;
set client_min_messages = notice;

-- ---------- مستخدم A ----------
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';

select pg_temp.ok((select count(*) from public.profiles) = 1, 'A sees only own profile (auto-created)');
insert into public.sync_records (collection, id, day, payload, updated_at, device_id)
values ('logs', 'l1', '2026-12-03', '{"s":"done"}', 1000, 'devA1');
insert into public.sync_records (collection, id, payload, updated_at, device_id)
values ('kv', 'settings', '{"x":1}', 1000, 'devA1');

-- آخر تعديل يكسب: تعديل أقدم يُتجاهل.
insert into public.sync_records (collection, id, payload, updated_at, device_id)
values ('kv', 'settings', '{"x":0}', 900, 'devA2')
on conflict (user_id, collection, id) do update set payload = excluded.payload, updated_at = excluded.updated_at, device_id = excluded.device_id;
select pg_temp.ok((select payload from public.sync_records where id = 'settings') = '{"x":1}', 'older write ignored');

insert into public.sync_records (collection, id, payload, updated_at, device_id)
values ('kv', 'settings', '{"x":9}', 1000, 'devA2')
on conflict (user_id, collection, id) do update set payload = excluded.payload, updated_at = excluded.updated_at, device_id = excluded.device_id;
select pg_temp.ok((select payload from public.sync_records where id = 'settings') = '{"x":1}', 'equal-time write ignored (no ping-pong)');

insert into public.sync_records (collection, id, payload, updated_at, device_id)
values ('kv', 'settings', '{"x":2}', 1100, 'devA2')
on conflict (user_id, collection, id) do update set payload = excluded.payload, updated_at = excluded.updated_at, device_id = excluded.device_id;
select pg_temp.ok((select payload from public.sync_records where id = 'settings') = '{"x":2}', 'newer write wins');
select pg_temp.ok((select server_seq from public.sync_records where id = 'settings')
                  > (select server_seq from public.sync_records where id = 'l1'), 'server_seq increases on update');

-- ما يقدر يكتب باسم غيره.
do $$ begin
  insert into public.sync_records (user_id, collection, id, payload, updated_at, device_id)
  values ('00000000-0000-0000-0000-00000000000b', 'kv', 'evil', '{}', 1, 'x');
  raise exception 'FAIL: A wrote as B';
exception when insufficient_privilege then raise notice 'ok - A cannot write rows for B';
end $$;

-- الأجهزة
insert into public.devices (id, platform, app_version) values ('devA1-uuid', 'ios', '0.15.0');
select pg_temp.ok((select count(*) from public.devices) = 1, 'A registers device');

-- المكتبة المنشورة مقروءة، والمسودات لا.
select pg_temp.ok((select count(*) from public.content_manifest) = 5, 'A reads manifest (5 published packs)');
select pg_temp.ok((select count(*) from public.content_packs where slug = 'wife-time') = 0, 'A cannot see draft pack');
select pg_temp.ok((select count(*) from public.ideas) = 0, 'A cannot read draft ideas');
do $$ begin
  perform public.publish_pack((select id from public.content_packs limit 1));
  raise exception 'FAIL: A published';
exception when insufficient_privilege then raise notice 'ok - A cannot publish';
end $$;
do $$ begin
  perform public.admin_user_overview();
  raise exception 'FAIL: A read overview';
exception when insufficient_privilege then raise notice 'ok - A cannot read admin overview';
end $$;

-- ملاحظة
insert into public.feedback (category, body, app_version, platform) values ('idea', 'فكرة حلوة', '0.15.0', 'ios');
select pg_temp.ok((select count(*) from public.feedback) = 1, 'A sees own feedback');
do $$ begin
  insert into public.feedback (body, status) values ('x', 'done');
  raise exception 'FAIL: A set status';
exception when insufficient_privilege then raise notice 'ok - A cannot set feedback status';
end $$;

-- مفتاح التشفير: مرة وحدة، وصاحبه فقط.
insert into public.user_keys (data_key) values ('AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=');
select pg_temp.ok((select count(*) from public.user_keys) = 1, 'A stores own data key');
update public.user_keys set data_key = 'BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB=';
select pg_temp.ok((select data_key from public.user_keys) like 'AAAA%', 'data key cannot be changed');

-- ---------- مستخدم B ----------
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
select pg_temp.ok((select count(*) from public.user_keys) = 0, 'B cannot read A key');
select pg_temp.ok((select count(*) from public.sync_records) = 0, 'B cannot see A sync rows');
select pg_temp.ok((select count(*) from public.devices) = 0, 'B cannot see A devices');
select pg_temp.ok((select count(*) from public.feedback) = 0, 'B cannot see A feedback');
update public.sync_records set payload = 'hacked';
reset role;
select pg_temp.ok((select count(*) from public.sync_records where payload = 'hacked') = 0, 'B cannot update A rows');
set role authenticated;

-- ---------- زائر بدون حساب ----------
set role anon;
set request.jwt.claim.sub = '';
select pg_temp.ok((select count(*) from public.content_manifest) = 5, 'anon reads manifest');
select pg_temp.ok((select count(*) from public.pack_versions) = 5, 'anon reads published snapshots');
select pg_temp.ok((select count(*) from public.sync_records) = 0, 'anon sees no user data');
insert into public.feedback (body) values ('من زائر');
insert into public.crash_reports (fingerprint, error, app_version) values ('fp1', 'Null check', '0.15.0');
select public.record_daily_metrics(gen_random_uuid(), current_date, '0.15.0', 'android', 'SA', 3, 2, true, current_date);
select public.record_daily_metrics(gen_random_uuid(), current_date - 30, '0.15.0', 'android', 'SA', 3, 2, true, null);
select pg_temp.ok((select count(*) from public.daily_metrics) = 0, 'anon cannot read metrics');

-- ---------- المشرف ----------
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000ad';
select pg_temp.ok((select count(*) from public.sync_records) = 0, 'admin CANNOT read user sync data');
select pg_temp.ok((select count(*) from public.user_keys) = 0, 'admin CANNOT read user keys');
select pg_temp.ok((select count(*) from public.profiles) = 1, 'admin sees only own profile');
select pg_temp.ok((select sum(signups_total) from public.admin_user_overview()) = 3, 'admin sees aggregated overview');
select pg_temp.ok((select count(*) from public.feedback) = 2, 'admin reads all feedback');
update public.feedback set status = 'read', admin_note = 'شكرًا';
select pg_temp.ok((select count(*) from public.crash_groups) = 1, 'admin reads crash groups');
select pg_temp.ok((select count(*) from public.daily_metrics) = 1, 'metrics: only recent day accepted');
select pg_temp.ok((select count(*) from public.ideas) = 2, 'admin reads draft ideas');
select pg_temp.ok(public.publish_pack((select id from public.content_packs where slug = 'wife-time'), 'أول نشر') = 1, 'admin publishes wife-time v1');
select pg_temp.ok((select jsonb_array_length(snapshot->'ideas'->0->'steps') from public.pack_versions v
                   join public.content_packs p on p.id = v.pack_id where p.slug = 'wife-time') = 3, 'snapshot carries steps');
select pg_temp.ok((select count(*) from public.audit_log where action = 'PUBLISH' and admin_id is not null) = 1, 'publish is audited');
do $$ begin
  insert into public.ideas (pack_id, type, title, conditions)
  values ((select id from public.content_packs where slug = 'wife-time'), 'outing', 'x', '[{"type":"full_moon"}]');
  raise exception 'FAIL: bad condition accepted';
exception when check_violation then raise notice 'ok - unknown condition rejected';
end $$;
do $$ begin
  insert into public.ideas (pack_id, type, title, relations)
  values ((select id from public.content_packs where slug = 'wife-time'), 'outing', 'x', '{boss}');
  raise exception 'FAIL: bad relation accepted';
exception when check_violation then raise notice 'ok - unknown relation rejected';
end $$;

-- ---------- حذف الحساب ----------
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select public.delete_my_account();
reset role;
select pg_temp.ok((select count(*) from public.sync_records where user_id = '00000000-0000-0000-0000-00000000000a') = 0, 'account delete wipes sync rows');
select pg_temp.ok((select count(*) from public.feedback where body = 'فكرة حلوة' and user_id is null) = 1, 'feedback kept without name');

-- ---------- التنظيف ----------
insert into public.sync_records (user_id, collection, id, payload, updated_at, deleted_at, device_id)
values ('00000000-0000-0000-0000-00000000000b', 'logs', 'old', '{}', 1, 1, 'd'),
       ('00000000-0000-0000-0000-00000000000b', 'logs', 'new', '{}', 1, (extract(epoch from now()) * 1000)::bigint, 'd');
select pg_temp.ok(public.purge_deleted_sync_records() = 1, 'purge removes only rows deleted > 90 days ago');

set role anon;
do $$ begin
  perform public.purge_deleted_sync_records();
  raise exception 'FAIL: anon ran purge';
exception when insufficient_privilege then raise notice 'ok - anon cannot run purge';
end $$;
do $$ begin
  perform public.is_owner();
  raise exception 'FAIL: anon ran is_owner';
exception when insufficient_privilege then raise notice 'ok - anon cannot run is_owner';
end $$;
select pg_temp.ok((select count(*) from public.personas) = 13, 'anon still reads personas after revokes');
do $$ begin
  perform public._publish_pack(gen_random_uuid());
  raise exception 'FAIL: anon ran _publish_pack';
exception when insufficient_privilege then raise notice 'ok - anon cannot run _publish_pack';
end $$;
reset role;

\echo ALL TESTS PASSED
