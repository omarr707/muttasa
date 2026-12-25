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
select public.send_feedback('11111111-1111-1111-1111-111111111111', 'idea', 'فكرة حلوة', '0.15.0', 'ios');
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
select public.send_feedback('22222222-2222-2222-2222-222222222222', 'bug', 'من زائر', '0.36.0', 'ios', null, null, 'ar', 'crash');
select pg_temp.ok((select count(*) from public.my_feedback('22222222-2222-2222-2222-222222222222')) = 1, 'anon sees own feedback by install id');
select pg_temp.ok((select count(*) from public.my_feedback(gen_random_uuid())) = 0, 'anon sees nothing for another install');
select pg_temp.ok((select count(*) from public.feedback) = 0, 'anon cannot read feedback table');
do $$ begin
  insert into public.feedback (body) values ('direct');
  raise exception 'FAIL: anon inserted directly';
exception when insufficient_privilege then raise notice 'ok - direct feedback insert closed';
end $$;
do $$ begin
  for i in 1..11 loop perform public.send_feedback('33333333-3333-3333-3333-333333333333', 'idea', 'x'); end loop;
  raise exception 'FAIL: no daily limit';
exception when program_limit_exceeded then raise notice 'ok - feedback daily limit 10';
end $$;
select public.ping('{"anon_id":"44444444-4444-4444-4444-444444444444","app_version":"0.37.0","platform":"ios","country":"SA","plus":"monthly","account":true,"onboarding_done":true,"features":["health","car"],"counts":{"habits":5,"goals":1,"bad":"x"}}');
select public.ping('{"anon_id":"not-a-uuid"}');
select public.ping('{"anon_id":"55555555-5555-5555-5555-555555555555","platform":"windows","plus":"free?"}');
select pg_temp.ok((select count(*) from public.app_config) = 0, 'anon reads app_config (empty)');
do $$ begin
  insert into public.app_config (key, value) values ('min_version', '"9.9.9"');
  raise exception 'FAIL: anon wrote config';
exception when insufficient_privilege then raise notice 'ok - anon cannot write app_config';
end $$;
do $$ begin
  perform public.admin_overview();
  raise exception 'FAIL: anon overview';
exception when insufficient_privilege then raise notice 'ok - anon cannot run admin_overview';
end $$;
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
select public.admin_reply_feedback((select id from public.feedback where body = 'من زائر'), 'تم الإصلاح، شكرًا');
select pg_temp.ok((select (admin_overview()->>'installs_total')::int) = 3, 'overview counts installs');
select pg_temp.ok((select (admin_overview()->'plus_30d'->>'monthly')::int) = 1, 'overview counts plus');
select pg_temp.ok((select count(*) from public.admin_daily(7)) = 7, 'daily series 7 days');
select pg_temp.ok((select n from public.admin_breakdown('country') where value = 'SA') = 2, 'breakdown by country');
select pg_temp.ok((select n from public.admin_features() where feature = 'car') = 1, 'features adoption');
select pg_temp.ok((select (at_least->>'5')::int from public.admin_counts() where key = 'habits') = 1, 'counts at limit');
select pg_temp.ok((select count(*) from public.admin_counts() where key = 'bad') = 0, 'non-numeric counts dropped');
select pg_temp.ok((select size from public.admin_retention() limit 1) = 3, 'retention cohort');
do $$ begin
  perform public.admin_breakdown('anon_id');
  raise exception 'FAIL: bad field';
exception when invalid_parameter_value then raise notice 'ok - breakdown field whitelist';
end $$;
insert into public.app_config (key, value) values ('announcement', '{"id":"a1","title":"مرحبا","body":"نسخة جديدة"}');
select pg_temp.ok(public.admin_add('nobody@x.com') = false, 'admin_add unknown email');
select pg_temp.ok((select count(*) from public.admin_list()) = 1, 'admin list');
select pg_temp.ok((public.admin_whoami()->>'role') = 'owner', 'whoami owner');
update public.feedback set status = 'read', admin_note = 'شكرًا';
select pg_temp.ok((select count(*) from public.crash_groups) = 1, 'admin reads crash groups');
select pg_temp.ok((select count(*) from public.daily_metrics) = 3, 'metrics: only recent day accepted (+2 pings)');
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
set role anon;
set request.jwt.claim.sub = '';
select pg_temp.ok((select reply from public.my_feedback('22222222-2222-2222-2222-222222222222')) = 'تم الإصلاح، شكرًا', 'user sees admin reply');
select pg_temp.ok((select count(*) from public.app_config) = 1, 'anon reads announcement');
reset role;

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


-- ---------- «بيتنا»: مجموعات ودعوات وعناصر مشتركة ----------
insert into auth.users (id) values
  ('00000000-0000-0000-0000-0000000000d1'), ('00000000-0000-0000-0000-0000000000d2'),
  ('00000000-0000-0000-0000-0000000000d3');
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
create temp table if not exists t_grp (id uuid, code text);
grant all on t_grp to authenticated;
insert into t_grp (id) select public.create_group('home', 'بيتنا', 'أبو خالد');
update t_grp set code = public.create_invite((select id from t_grp));
select pg_temp.ok((select code from t_grp) ~ '^[0-9]{6}$', 'invite code is 6 digits');
insert into public.shared_items (group_id, kind, payload, created_by)
  values ((select id from t_grp), 'request', '{"text":"جيب الحليب"}', '00000000-0000-0000-0000-0000000000d1');
select pg_temp.ok((select count(*) from public.shared_items) = 1, 'A sees own group item');

-- C ما هو عضو: ما يشوف شي، وما يقدر يضيف.
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d3';
select pg_temp.ok((select count(*) from public.shared_items) = 0, 'outsider sees no items');
select pg_temp.ok((select count(*) from public.groups) = 0, 'outsider sees no groups');
select pg_temp.ok((select count(*) from public.group_invites) = 0, 'nobody reads invite codes');
do $$ begin
  insert into public.shared_items (group_id, kind, created_by)
    values ((select id from t_grp), 'shop', '00000000-0000-0000-0000-0000000000d3');
  raise exception 'FAIL: outsider inserted item';
exception when insufficient_privilege then raise notice 'ok - outsider cannot add items';
end $$;
do $$ begin
  perform public.create_invite((select id from t_grp));
  raise exception 'FAIL: outsider made invite';
exception when insufficient_privilege then raise notice 'ok - outsider cannot invite';
end $$;
do $$ begin
  perform public.join_group('999999x', 'غلط');
  raise exception 'FAIL: bad code joined';
exception when no_data_found then raise notice 'ok - bad code rejected';
end $$;

-- B يدخل بالكود ويعلّم الطلب «تمّ» ويرد على المناسبة.
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d2';
select pg_temp.ok(public.join_group((select code from t_grp), 'أم خالد') = (select id from t_grp), 'B joins with code');
select pg_temp.ok((select count(*) from public.group_members) = 2, 'B sees both members');
update public.shared_items set done_by = '00000000-0000-0000-0000-0000000000d2', done_at = now();
select pg_temp.ok((select done_by from public.shared_items) = '00000000-0000-0000-0000-0000000000d2', 'member marks request done');
insert into public.shared_responses (item_id, user_id, status)
  values ((select id from public.shared_items), '00000000-0000-0000-0000-0000000000d2', 'going');
do $$ begin
  insert into public.shared_responses (item_id, user_id, status)
    values ((select id from public.shared_items), '00000000-0000-0000-0000-0000000000d1', 'sorry');
  raise exception 'FAIL: B answered for A';
exception when insufficient_privilege then raise notice 'ok - cannot answer for someone else';
end $$;
update public.group_members set name = 'تغيير' where user_id = '00000000-0000-0000-0000-0000000000d1';
reset role;
select pg_temp.ok((select name from public.group_members where user_id = '00000000-0000-0000-0000-0000000000d1') = 'أبو خالد', 'cannot rename another member');

-- الأقسام: العضو يختارها، والقيم الغريبة مرفوضة.
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d2';
update public.groups set features = array['request', 'event'], icon = 'home';
select pg_temp.ok((select features from public.groups) = array['request', 'event'], 'member sets group features');
do $$ begin
  update public.groups set features = array['bank'];
  raise exception 'FAIL: unknown feature accepted';
exception when check_violation then raise notice 'ok - unknown feature rejected';
end $$;
reset role;

-- مشاركة v3: «عليّ»، الإيموجي، البلاغ، الحجب، والدعوة المرتبطة ببطاقة.
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d2';
update public.shared_responses set status = 'claim' where user_id = '00000000-0000-0000-0000-0000000000d2';
select pg_temp.ok((select status from public.shared_responses where user_id = '00000000-0000-0000-0000-0000000000d2') = 'claim', 'member claims a request');
insert into public.shared_reactions (item_id, user_id, emoji)
  values ((select id from public.shared_items limit 1), '00000000-0000-0000-0000-0000000000d2', '🔥');
do $$ begin
  insert into public.shared_reactions (item_id, user_id, emoji)
    values ((select id from public.shared_items limit 1), '00000000-0000-0000-0000-0000000000d1', '😂');
  raise exception 'FAIL: reacted for someone else';
exception when insufficient_privilege then raise notice 'ok - cannot react for someone else';
end $$;
insert into public.shared_reports (item_id, reporter, reason)
  values ((select id from public.shared_items limit 1), '00000000-0000-0000-0000-0000000000d2', 'مزعج');
select pg_temp.ok((select count(*) from public.shared_reports) = 0, 'reporter cannot read reports');
insert into public.user_blocks (blocker, blocked)
  values ('00000000-0000-0000-0000-0000000000d2', '00000000-0000-0000-0000-0000000000d1');
select pg_temp.ok((select count(*) from public.user_blocks) = 1, 'own block visible');
update public.group_members set muted = true, shop_summary = true where user_id = '00000000-0000-0000-0000-0000000000d2';
select pg_temp.ok((select muted from public.group_members where user_id = '00000000-0000-0000-0000-0000000000d2'), 'member mutes group');
insert into public.push_tokens (token, user_id, platform)
  values ('abcdef0123456789abcdef', '00000000-0000-0000-0000-0000000000d2', 'ios');
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select pg_temp.ok((select count(*) from public.user_blocks) = 0, 'other blocks hidden');
select pg_temp.ok((select count(*) from public.push_tokens) = 0, 'other push tokens hidden');
select pg_temp.ok((select count(*) from public.shared_reactions) = 1, 'member sees reactions');
-- دعوة لبطاقة: C يدخل ويرجع له رقم البطاقة. بعد الإلغاء الكود ما يصلح.
create temp table if not exists t_inv (code text, item uuid);
grant all on t_inv to authenticated;
insert into t_inv select public.create_invite((select id from t_grp), i.id), i.id from (select id from public.shared_items limit 1) i;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d3';
select pg_temp.ok((public.join_invite((select code from t_inv), 'فهد') ->> 'item')::uuid = (select item from t_inv), 'invite opens the card');
select pg_temp.ok((public.join_invite((select code from t_inv), 'فهد') ->> 'group')::uuid = (select id from t_grp), 'reopening the link works for a member');
reset role;
update public.group_invites set expires_at = now() - interval '1 day';
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d3';
select pg_temp.ok((public.join_invite((select code from t_inv), 'فهد') ->> 'group') is not null, 'member reopens expired link');
select public.leave_group((select id from t_grp));
do $$ begin
  perform public.join_invite((select code from t_inv), 'فهد');
  raise exception 'FAIL: expired code joined';
exception when no_data_found then raise notice 'ok - expired code rejected for new member';
end $$;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.revoke_invites((select id from t_grp));
reset role;
select pg_temp.ok((select count(*) from public.group_invites) = 0, 'invites revoked');

-- A يطلع: B يصير المالك. B يطلع: المجموعة تنحذف.
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.leave_group((select id from t_grp));
select pg_temp.ok((select count(*) from public.shared_items) = 0, 'A no longer sees items after leaving');
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d2';
select pg_temp.ok((select role from public.group_members) = 'owner', 'B becomes owner');
select public.leave_group((select id from t_grp));
reset role;
select pg_temp.ok(not exists (select 1 from public.groups where id = (select id from t_grp)), 'empty group deleted');

\echo ALL TESTS PASSED
