# قاعدة بيانات مُتَّسَع (Supabase)

المخطط المعتمد (2026-12-03): https://claude.ai/artifact/293DxWHuNkJQgt42VivzAm

## الملفات

| الملف | المحتوى |
| --- | --- |
| `migrations/20261203120000_init_schema.sql` | الجداول الـ17، الدوال، والصلاحيات (RLS) |
| `migrations/20261203120100_seed_content.sql` | أنواع الأماكن، الأدوار، مناسبات 5 دول (منشورة)، وباقة تجريبية «أوقات مع الزوجة» (مسودة) |
| `tests/rls_test.sql` | 38 فحص: عزل بيانات كل مستخدم، آخر تعديل يكسب، المشرف ما يقرأ بيانات المستخدمين، النشر، حذف الحساب |

## الأجزاء

- **الحسابات:** `profiles` (ينشأ تلقائيًا مع كل حساب)، `devices`.
- **المزامنة:** `sync_records` جدول واحد يعكس جداول Drift الست (`kv`, `rules`, `one_offs`, `overrides`, `carries`, `logs`).
  - الرفع: upsert على `(user_id, collection, id)`. التعديل الأقدم (`updated_at` أصغر) يُتجاهل بصمت.
  - السحب: `select * from sync_records where server_seq > :cursor order by server_seq limit 500`.
  - `server_seq` يُعطى بقفل لكل مستخدم، فترتيبه = ترتيب الحفظ.
  - الحذف ناعم (`deleted_at`) ويُمسح بعد 90 يوم عبر `purge_deleted_sync_records()` (تُجدول يوميًا بـ pg_cron).
- **المكتبة:** `content_packs` → `pack_versions` (snapshot مجمّد)، `ideas` + `idea_steps`، `message_templates`، `place_types`، `personas`، `holidays`.
  - الجوال يقرأ `content_manifest` ثم يحمّل `pack_versions.snapshot` للباقات اللي تغيّر رقمها.
  - المسودات للمشرفين فقط. النشر عبر `publish_pack(pack_id, notes)`.
  - الشروط المسموحة: `sunset`, `sunrise`, `weekend`, `weekday`, `after_salary`, `season`, `ramadan`, `eid`, `before_occasion`, `weather`, `time_window`, `month_day`.
- **الملاحظات والأعطال:** `feedback`, `crash_reports` (+ عرض `crash_groups`)، `daily_metrics` عبر `record_daily_metrics(...)` فقط.
- **الإدارة:** `admins` (owner/editor)، `audit_log` لكل تعديل في المحتوى، `subscriptions` (فارغ للمرحلة الأخيرة).

## الاختبار محليًا

```bash
supabase/tests/run.sh   # يحتاج Postgres محلي، ويستخدم بديل بسيط لـ auth (tests/supabase_stub.sql)
```

## أول مشرف

بعد ما يسجّل عمر دخول أول مرة، من SQL Editor:

```sql
insert into public.admins (user_id, role)
select id, 'owner' from auth.users where email = '<إيميل عمر>';
```

## المشروع الحي

- المشروع: **Muttasa** (`ozlbggwvicktxxmpzkgr`، منطقة طوكيو ap-northeast-1). طُبّق عليه الملفان يدويًا من SQL Editor بتاريخ 2026-12-06.
- الرابط: `https://ozlbggwvicktxxmpzkgr.supabase.co`
- المفتاح العام (آمن داخل التطبيق والموقع، تحميه الصلاحيات): `sb_publishable_CJwDfpRCq-U8eq0b7aa5oQ_6yon1Tq9`
- مفتاح `service_role` ما ينحط أبدًا في التطبيق أو الموقع.
- تحذيرات Supabase الأمنية الباقية (11) مقصودة: دوال يناديها التطبيق (`publish_pack` و`admin_user_overview` تفحص المشرف داخلها، `delete_my_account` تحذف حساب المتصل فقط، `record_daily_metrics` للقياس بدون حساب).
