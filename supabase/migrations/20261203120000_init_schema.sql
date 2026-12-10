-- مُتَّسَع: المخطط الأول للسحابة (اعتمده عمر 2026-12-03).
-- 17 جدول في 5 أجزاء: الحسابات، المزامنة، مكتبة المحتوى، الملاحظات والأعطال، الإدارة.
-- القاعدة: الصلاحيات كلها داخل القاعدة (RLS). لوحة التحكم ما تقرأ بيانات المستخدمين أبدًا.

create extension if not exists pgcrypto with schema extensions;

-- ============================================================
-- 0) أدوات مشتركة
-- ============================================================

create or replace function public.touch_updated_at()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.updated_at := now();
  return new;
end $$;

-- ============================================================
-- 5) الإدارة (أولًا لأن الصلاحيات تعتمد عليها)
-- ============================================================

create table public.admins (
  user_id    uuid primary key references auth.users (id) on delete cascade,
  role       text not null default 'editor' check (role in ('owner', 'editor')),
  created_at timestamptz not null default now()
);
comment on table public.admins is 'من يدخل لوحة التحكم: مالك أو محرر محتوى.';

create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.admins a where a.user_id = auth.uid());
$$;

create or replace function public.is_owner()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.admins a where a.user_id = auth.uid() and a.role = 'owner');
$$;

create table public.audit_log (
  id         bigint generated always as identity primary key,
  admin_id   uuid,
  action     text not null check (action in ('INSERT', 'UPDATE', 'DELETE', 'PUBLISH')),
  table_name text not null,
  row_id     text,
  diff       jsonb,
  at         timestamptz not null default now()
);
create index audit_log_at on public.audit_log (at desc);
comment on table public.audit_log is 'كل تعديل في لوحة التحكم: من، وش، ومتى.';

create or replace function public.audit_row()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  r jsonb;
begin
  r := case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end;
  insert into public.audit_log (admin_id, action, table_name, row_id, diff)
  values (
    auth.uid(), tg_op, tg_table_name,
    coalesce(r ->> 'id', r ->> 'key', r ->> 'slug'),
    case when tg_op = 'UPDATE' then jsonb_build_object('old', to_jsonb(old), 'new', to_jsonb(new)) else r end
  );
  return null;
end $$;

-- ============================================================
-- 1) الحسابات والأجهزة
-- ============================================================

create table public.profiles (
  id            uuid primary key references auth.users (id) on delete cascade,
  display_name  text check (char_length(display_name) <= 60),
  country       text check (country ~ '^[A-Z]{2}$'),
  city          text check (char_length(city) <= 80),
  language      text not null default 'ar' check (language in ('ar', 'en')),
  religion_pack text not null default 'islam' check (religion_pack in ('islam', 'none')),
  personas      text[] not null default '{}',
  created_at    timestamptz not null default now(),
  last_seen_at  timestamptz,
  updated_at    timestamptz not null default now()
);
comment on table public.profiles is 'ملف المستخدم. لا حالة اجتماعية ولا عمر دقيق.';

create trigger profiles_touch before update on public.profiles
  for each row execute function public.touch_updated_at();

-- ملف تلقائي لكل حساب جديد.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id) values (new.id) on conflict do nothing;
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

create table public.devices (
  user_id      uuid not null default auth.uid() references auth.users (id) on delete cascade,
  id           text not null check (char_length(id) between 8 and 64),
  platform     text not null check (platform in ('ios', 'android')),
  model        text check (char_length(model) <= 80),
  app_version  text check (char_length(app_version) <= 32),
  push_token   text,
  last_sync_at timestamptz,
  created_at   timestamptz not null default now(),
  primary key (user_id, id)
);
comment on table public.devices is 'كل جهاز مربوط بالحساب. id = deviceId المحلي.';

-- ============================================================
-- 2) مزامنة بيانات المستخدم: جدول واحد يعكس جداول Drift الست
-- ============================================================

create sequence public.sync_seq;

create table public.sync_records (
  user_id    uuid not null default auth.uid() references auth.users (id) on delete cascade,
  collection text not null check (collection in ('kv', 'rules', 'one_offs', 'overrides', 'carries', 'logs')),
  id         text not null check (char_length(id) between 1 and 200),
  day        date,
  item_key   text,
  payload    text not null check (octet_length(payload) <= 262144),
  updated_at bigint not null,
  deleted_at bigint,
  device_id  text not null,
  server_seq bigint not null default 0,
  primary key (user_id, collection, id)
);
create index sync_records_cursor on public.sync_records (user_id, server_seq);
create index sync_records_day on public.sync_records (user_id, collection, day);
comment on table public.sync_records is
  'نسخة من صفوف الجوال كما هي. payload نص JSON، والأجزاء الحساسة (أرقام الناس، الملاحظات الصحية) مشفرة من الجهاز.';
comment on column public.sync_records.server_seq is
  'رقم متسلسل من السيرفر؛ الجهاز يسحب كل شيء بعد آخر رقم وصله.';

-- آخر تعديل يكسب، والرقم المتسلسل يُعطى بترتيب الكتابة لكل مستخدم.
create or replace function public.sync_records_before_write()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  -- قفل لكل مستخدم: يضمن أن ترتيب server_seq = ترتيب الحفظ، فما يفوت الجهاز صف.
  perform pg_advisory_xact_lock(hashtextextended(new.user_id::text, 0));
  if tg_op = 'UPDATE' then
    if new.user_id <> old.user_id then
      raise exception 'user_id is immutable';
    end if;
    if new.updated_at < old.updated_at then
      return null; -- تعديل أقدم من الموجود: يُتجاهل بدون خطأ.
    end if;
  end if;
  new.server_seq := nextval('public.sync_seq');
  return new;
end $$;

create trigger sync_records_before_write before insert or update on public.sync_records
  for each row execute function public.sync_records_before_write();

-- الحذف الناعم يبقى 90 يوم ثم يُمسح (يُشغَّل يوميًا من pg_cron).
create or replace function public.purge_deleted_sync_records()
returns integer language sql security definer set search_path = '' as $$
  with d as (
    delete from public.sync_records
    where deleted_at is not null
      and deleted_at < (extract(epoch from now() - interval '90 days') * 1000)::bigint
    returning 1
  )
  select count(*)::int from d;
$$;
revoke all on function public.purge_deleted_sync_records() from public, anon, authenticated;

-- ============================================================
-- 3) مكتبة المحتوى
-- ============================================================

create table public.place_types (
  key   text primary key check (key ~ '^[a-z][a-z0-9_]*$'),
  label text not null,
  icon  text,
  sort  int not null default 0
);
comment on table public.place_types is 'أنواع الأماكن، مو أسماء محلات.';

create table public.personas (
  key           text primary key check (key ~ '^[a-z][a-z0-9_]*$'),
  label         text not null,
  description   text,
  default_packs text[] not null default '{}',
  age_min       smallint,
  age_max       smallint,
  active        boolean not null default true,
  sort          int not null default 0
);
comment on table public.personas is 'الأدوار (موظف، طالب، متقاعد…) وباقاتها الافتراضية.';

create table public.content_packs (
  id              uuid primary key default gen_random_uuid(),
  slug            text not null unique check (slug ~ '^[a-z0-9][a-z0-9_-]*$'),
  title           text not null,
  description     text,
  kind            text not null check (kind in ('ideas', 'messages', 'routines', 'holidays', 'mixed')),
  country         text check (country ~ '^[A-Z]{2}$'),  -- null = كل الدول
  language        text not null default 'ar' check (language in ('ar', 'en')),
  religion        text check (religion in ('islam', 'none')), -- null = للجميع
  addon           text,                                       -- الإضافة اللي تتبعها (اختياري)
  status          text not null default 'draft' check (status in ('draft', 'published', 'archived')),
  current_version int not null default 0,
  sort            int not null default 0,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);
create trigger content_packs_touch before update on public.content_packs
  for each row execute function public.touch_updated_at();

create table public.pack_versions (
  pack_id      uuid not null references public.content_packs (id) on delete cascade,
  version      int not null check (version > 0),
  published_at timestamptz not null default now(),
  published_by uuid,
  notes        text,
  snapshot     jsonb not null,
  primary key (pack_id, version)
);
comment on table public.pack_versions is 'نسخة منشورة مجمّدة؛ الجوال يحمّل snapshot كملف واحد.';

-- قوائم ثابتة يفهمها التطبيق.
create or replace function public.valid_relations(r text[])
returns boolean language sql immutable set search_path = '' as $$
  select r <@ array['self', 'parent', 'wife', 'husband', 'child', 'sibling', 'family', 'friend', 'colleague', 'neighbor']::text[];
$$;

-- الشروط: مصفوفة من {"type": ..., ...}. أنواع معروفة فقط.
create or replace function public.valid_conditions(c jsonb)
returns boolean language sql immutable set search_path = '' as $$
  select jsonb_typeof(c) = 'array'
     and not exists (
       select 1 from jsonb_array_elements(c) e
       where jsonb_typeof(e) <> 'object'
          or coalesce(e ->> 'type', '') not in (
            'sunset', 'sunrise', 'weekend', 'weekday', 'after_salary', 'season',
            'ramadan', 'eid', 'before_occasion', 'weather', 'time_window', 'month_day'
          )
     );
$$;

create table public.message_templates (
  id         uuid primary key default gen_random_uuid(),
  pack_id    uuid not null references public.content_packs (id) on delete cascade,
  body       text not null check (char_length(body) between 1 and 1000),
  relations  text[] not null default '{}' check (public.valid_relations(relations)),
  occasion   text not null default 'checkin' check (occasion in (
               'checkin', 'eid_fitr', 'eid_adha', 'ramadan', 'wedding', 'newborn', 'graduation',
               'birthday', 'job', 'recovery', 'condolence', 'travel', 'thanks', 'friday', 'other')),
  tone       text not null default 'warm' check (tone in ('formal', 'warm', 'light')),
  language   text not null default 'ar' check (language in ('ar', 'en')),
  active     boolean not null default true,
  sort       int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index message_templates_pack on public.message_templates (pack_id);
create trigger message_templates_touch before update on public.message_templates
  for each row execute function public.touch_updated_at();
comment on column public.message_templates.body is
  'نص بمتغيرات: {الاسم} {اسمي} {المناسبة}. التطبيق ما يرسل شيء بنفسه.';

create table public.ideas (
  id            uuid primary key default gen_random_uuid(),
  pack_id       uuid not null references public.content_packs (id) on delete cascade,
  type          text not null check (type in ('outing', 'message', 'gift', 'stay', 'home', 'routine', 'place')),
  title         text not null check (char_length(title) between 1 and 120),
  summary       text,
  relations     text[] not null default '{}' check (public.valid_relations(relations)),
  personas      text[] not null default '{}',
  conditions    jsonb not null default '[]' check (public.valid_conditions(conditions)),
  cost_tier     smallint not null default 0 check (cost_tier between 0 and 3),
  duration_min  int check (duration_min between 1 and 4320),
  place_type    text references public.place_types (key) on update cascade,
  max_per_month smallint check (max_per_month between 1 and 31),
  icon          text,
  active        boolean not null default true,
  sort          int not null default 0,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index ideas_pack on public.ideas (pack_id);
create trigger ideas_touch before update on public.ideas
  for each row execute function public.touch_updated_at();
comment on table public.ideas is 'الفكرة: طلعة، رسالة، هدية، إقامة… لمن، بأي شروط، وبكم.';

create table public.idea_steps (
  id                  uuid primary key default gen_random_uuid(),
  idea_id             uuid not null references public.ideas (id) on delete cascade,
  ord                 smallint not null check (ord between 1 and 20),
  kind                text not null check (kind in ('go', 'say', 'send', 'buy', 'book', 'remind')),
  body                text not null check (char_length(body) between 1 and 500),
  message_template_id uuid references public.message_templates (id) on delete set null,
  offset_min          int not null default 0, -- بالنسبة لوقت الفكرة: -1440 = قبلها بيوم
  unique (idea_id, ord)
);

create table public.holidays (
  id         uuid primary key default gen_random_uuid(),
  pack_id    uuid references public.content_packs (id) on delete cascade,
  country    text not null check (country ~ '^[A-Z]{2}$'),
  name       text not null,
  calendar   text not null check (calendar in ('gregorian', 'hijri', 'announced')),
  month      smallint check (month between 1 and 12),
  day        smallint check (day between 1 and 31),
  on_date    date,      -- للمناسبات اللي تُعلن كل سنة
  days       smallint not null default 1 check (days between 1 and 14),
  is_day_off boolean not null default true,
  sort       int not null default 0,
  check (
    (calendar in ('gregorian', 'hijri') and month is not null and day is not null)
    or (calendar = 'announced' and on_date is not null)
  )
);
create index holidays_country on public.holidays (country);

-- نشر باقة: يبني snapshot من محتواها ويزيد رقم الإصدار.
-- الدالة الداخلية بدون فحص (للبذور والسيرفر فقط)، والعامة تفحص أن المستدعي مشرف.
create or replace function public._publish_pack(p_pack uuid, p_notes text default null)
returns int language plpgsql security definer set search_path = '' as $$
declare
  v int;
  snap jsonb;
  p public.content_packs;
begin
  select * into p from public.content_packs where id = p_pack for update;
  if not found then
    raise exception 'pack not found';
  end if;
  v := p.current_version + 1;
  snap := jsonb_build_object(
    'slug', p.slug, 'version', v, 'title', p.title, 'kind', p.kind,
    'country', p.country, 'language', p.language, 'religion', p.religion, 'addon', p.addon,
    'templates', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', t.id, 'body', t.body, 'relations', t.relations, 'occasion', t.occasion, 'tone', t.tone
      ) order by t.sort, t.created_at)
      from public.message_templates t where t.pack_id = p_pack and t.active), '[]'),
    'ideas', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', i.id, 'type', i.type, 'title', i.title, 'summary', i.summary,
        'relations', i.relations, 'personas', i.personas, 'conditions', i.conditions,
        'cost', i.cost_tier, 'duration', i.duration_min, 'place', i.place_type,
        'maxPerMonth', i.max_per_month, 'icon', i.icon,
        'steps', coalesce((
          select jsonb_agg(jsonb_build_object(
            'ord', s.ord, 'kind', s.kind, 'body', s.body,
            'template', s.message_template_id, 'offset', s.offset_min
          ) order by s.ord)
          from public.idea_steps s where s.idea_id = i.id), '[]')
      ) order by i.sort, i.created_at)
      from public.ideas i where i.pack_id = p_pack and i.active), '[]'),
    'holidays', coalesce((
      select jsonb_agg(jsonb_build_object(
        'country', h.country, 'name', h.name, 'calendar', h.calendar, 'month', h.month,
        'day', h.day, 'date', h.on_date, 'days', h.days, 'off', h.is_day_off
      ) order by h.sort, h.name)
      from public.holidays h where h.pack_id = p_pack), '[]')
  );
  insert into public.pack_versions (pack_id, version, published_by, notes, snapshot)
  values (p_pack, v, auth.uid(), p_notes, snap);
  update public.content_packs set current_version = v, status = 'published' where id = p_pack;
  insert into public.audit_log (admin_id, action, table_name, row_id, diff)
  values (auth.uid(), 'PUBLISH', 'content_packs', p.slug, jsonb_build_object('version', v, 'notes', p_notes));
  return v;
end $$;

create or replace function public.publish_pack(p_pack uuid, p_notes text default null)
returns int language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then
    raise exception 'admins only' using errcode = '42501';
  end if;
  return public._publish_pack(p_pack, p_notes);
end $$;

-- ما يحتاجه الجوال ليعرف وش تغيّر: آخر إصدار من كل باقة منشورة.
create view public.content_manifest with (security_invoker = true) as
  select p.slug, p.current_version as version, p.kind, p.country, p.language, p.religion, p.addon,
         v.published_at
  from public.content_packs p
  join public.pack_versions v on v.pack_id = p.id and v.version = p.current_version
  where p.status = 'published';

-- ============================================================
-- 4) الملاحظات والأعطال والقياس
-- ============================================================

create table public.feedback (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid default auth.uid() references auth.users (id) on delete set null,
  device_id       text,
  app_version     text check (char_length(app_version) <= 32),
  platform        text check (platform in ('ios', 'android')),
  screen          text check (char_length(screen) <= 80),
  category        text not null default 'other' check (category in ('bug', 'idea', 'other')),
  body            text not null check (char_length(body) between 1 and 4000),
  rating          smallint check (rating between 1 and 5),
  attachment_path text,
  status          text not null default 'new' check (status in ('new', 'read', 'done')),
  admin_note      text,
  created_at      timestamptz not null default now()
);
create index feedback_status on public.feedback (status, created_at desc);

create table public.crash_reports (
  id          uuid primary key default gen_random_uuid(),
  fingerprint text not null check (char_length(fingerprint) <= 128),
  user_id     uuid default auth.uid() references auth.users (id) on delete set null,
  device_id   text,
  app_version text check (char_length(app_version) <= 32),
  platform    text check (platform in ('ios', 'android')),
  os_version  text check (char_length(os_version) <= 64),
  error       text not null check (char_length(error) <= 2000),
  stack       text check (char_length(stack) <= 20000),
  breadcrumbs jsonb,
  occurred_at timestamptz not null default now(),
  created_at  timestamptz not null default now()
);
create index crash_reports_fp on public.crash_reports (fingerprint, created_at desc);

-- للوحة التحكم: نفس العطل مجمّع.
create view public.crash_groups with (security_invoker = true) as
  select fingerprint, app_version, platform,
         min(error) as error, count(*) as count,
         count(distinct device_id) as devices,
         min(occurred_at) as first_seen, max(occurred_at) as last_seen
  from public.crash_reports
  group by fingerprint, app_version, platform;

create table public.daily_metrics (
  anon_id         uuid not null,
  day             date not null,
  app_version     text check (char_length(app_version) <= 32),
  platform        text check (platform in ('ios', 'android')),
  country         text check (country ~ '^[A-Z]{2}$'),
  opens           int not null default 0 check (opens between 0 and 1000),
  done_count      int not null default 0 check (done_count between 0 and 1000),
  onboarding_done boolean not null default false,
  first_day       date,
  primary key (anon_id, day)
);
comment on table public.daily_metrics is 'أرقام فقط، بموافقة المستخدم. لا أسماء مهام ولا ناس.';

-- الجوال يرسل ملخص اليوم (يُستبدل لو أرسله مرة ثانية نفس اليوم).
create or replace function public.record_daily_metrics(
  p_anon_id uuid, p_day date, p_app_version text, p_platform text, p_country text,
  p_opens int, p_done int, p_onboarding_done boolean, p_first_day date
) returns void language plpgsql security definer set search_path = '' as $$
begin
  -- نقبل آخر 7 أيام فقط، عشان ما ينكتب تاريخ قديم أو مستقبلي.
  if p_day is null or p_day not between current_date - 7 and current_date + 1 then
    return;
  end if;
  insert into public.daily_metrics as m
    (anon_id, day, app_version, platform, country, opens, done_count, onboarding_done, first_day)
  values
    (p_anon_id, p_day, p_app_version, p_platform, p_country, p_opens, p_done, p_onboarding_done, p_first_day)
  on conflict (anon_id, day) do update set
    app_version = excluded.app_version, platform = excluded.platform, country = excluded.country,
    opens = greatest(m.opens, excluded.opens), done_count = greatest(m.done_count, excluded.done_count),
    onboarding_done = m.onboarding_done or excluded.onboarding_done,
    first_day = coalesce(m.first_day, excluded.first_day);
end $$;

-- لوحة التحكم: أرقام مجمّعة عن المستخدمين، بدون أي بيانات شخصية.
create or replace function public.admin_user_overview()
returns table (country text, signups_7d bigint, signups_total bigint, active_7d bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then
    raise exception 'admins only' using errcode = '42501';
  end if;
  return query
    select coalesce(p.country, '--'),
           count(*) filter (where p.created_at > now() - interval '7 days'),
           count(*),
           count(*) filter (where p.last_seen_at > now() - interval '7 days')
    from public.profiles p
    group by 1 order by 3 desc;
end $$;

-- حذف الحساب بالكامل (شرط Apple وGoogle). الملاحظات تبقى بدون اسم.
create or replace function public.delete_my_account()
returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;
  delete from auth.users where id = auth.uid();
end $$;

-- ============================================================
-- الاشتراكات (فارغ الحين، للمرحلة الأخيرة). يكتب فيه السيرفر فقط.
-- ============================================================

create table public.subscriptions (
  id                      uuid primary key default gen_random_uuid(),
  user_id                 uuid not null references auth.users (id) on delete cascade,
  store                   text not null check (store in ('apple', 'google')),
  product_id              text not null,
  status                  text not null check (status in ('active', 'grace', 'expired', 'refunded', 'canceled')),
  expires_at              timestamptz,
  original_transaction_id text not null unique,
  updated_at              timestamptz not null default now()
);
create index subscriptions_user on public.subscriptions (user_id);

-- ============================================================
-- الصلاحيات (Row Level Security)
-- ============================================================

alter table public.admins            enable row level security;
alter table public.audit_log         enable row level security;
alter table public.profiles          enable row level security;
alter table public.devices           enable row level security;
alter table public.sync_records      enable row level security;
alter table public.place_types       enable row level security;
alter table public.personas          enable row level security;
alter table public.content_packs     enable row level security;
alter table public.pack_versions     enable row level security;
alter table public.message_templates enable row level security;
alter table public.ideas             enable row level security;
alter table public.idea_steps        enable row level security;
alter table public.holidays          enable row level security;
alter table public.feedback          enable row level security;
alter table public.crash_reports     enable row level security;
alter table public.daily_metrics     enable row level security;
alter table public.subscriptions     enable row level security;

-- الإدارة
create policy admins_read on public.admins for select to authenticated using (public.is_admin());
create policy admins_owner_write on public.admins for all to authenticated
  using (public.is_owner()) with check (public.is_owner());
create policy audit_read on public.audit_log for select to authenticated using (public.is_admin());

-- الملف والأجهزة: صاحبها فقط. (لوحة التحكم تشوف أرقام مجمّعة عبر admin_user_overview)
create policy profiles_own on public.profiles for all to authenticated
  using (id = auth.uid()) with check (id = auth.uid());
create policy devices_own on public.devices for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- المزامنة: صاحبها فقط، ولا أحد غيره، ولا حتى لوحة التحكم.
create policy sync_own on public.sync_records for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- المكتبة: الكل يقرأ المنشور، والمشرفون يقرؤون ويكتبون كل شيء.
create policy place_types_read on public.place_types for select to anon, authenticated using (true);
create policy place_types_admin on public.place_types for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy personas_read on public.personas for select to anon, authenticated using (active or public.is_admin());
create policy personas_admin on public.personas for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy packs_read on public.content_packs for select to anon, authenticated
  using (status = 'published' or public.is_admin());
create policy packs_admin on public.content_packs for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy versions_read on public.pack_versions for select to anon, authenticated
  using (exists (select 1 from public.content_packs p where p.id = pack_id and p.status = 'published')
         or public.is_admin());
-- الإصدارات تنكتب فقط عبر publish_pack (بدون سياسة كتابة).

-- المسودات (الأفكار والرسائل والمناسبات المفردة) للمشرفين فقط؛ الجوال يقرأ الـ snapshot.
create policy templates_admin on public.message_templates for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
create policy ideas_admin on public.ideas for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
create policy steps_admin on public.idea_steps for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
create policy holidays_admin on public.holidays for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- الملاحظات: أي أحد يرسل؛ المستخدم يشوف ملاحظاته؛ المشرفون يقرؤون ويردّون.
create policy feedback_insert on public.feedback for insert to anon, authenticated
  with check (status = 'new' and admin_note is null and (user_id is null or user_id = auth.uid()));
create policy feedback_own_read on public.feedback for select to authenticated
  using (user_id = auth.uid() or public.is_admin());
create policy feedback_admin_update on public.feedback for update to authenticated
  using (public.is_admin()) with check (public.is_admin());
create policy feedback_admin_delete on public.feedback for delete to authenticated
  using (public.is_admin());

create policy crash_insert on public.crash_reports for insert to anon, authenticated
  with check (user_id is null or user_id = auth.uid());
create policy crash_admin on public.crash_reports for select to authenticated using (public.is_admin());
create policy crash_admin_delete on public.crash_reports for delete to authenticated using (public.is_admin());

-- القياس: يُكتب عبر record_daily_metrics فقط، ويقرؤه المشرفون.
create policy metrics_admin on public.daily_metrics for select to authenticated using (public.is_admin());

-- الاشتراكات: المستخدم يقرأ اشتراكه؛ الكتابة من السيرفر (service_role) فقط.
create policy subs_own on public.subscriptions for select to authenticated using (user_id = auth.uid());

-- ============================================================
-- صلاحيات الدوال
-- ============================================================

revoke all on function public._publish_pack(uuid, text) from public, anon, authenticated;
revoke all on function public.publish_pack(uuid, text) from public, anon;
grant execute on function public.publish_pack(uuid, text) to authenticated;
revoke all on function public.admin_user_overview() from public, anon;
grant execute on function public.admin_user_overview() to authenticated;
revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
revoke all on function public.record_daily_metrics(uuid, date, text, text, text, int, int, boolean, date) from public;
grant execute on function public.record_daily_metrics(uuid, date, text, text, text, int, int, boolean, date) to anon, authenticated;
revoke all on function public.handle_new_user() from public, anon, authenticated;
revoke all on function public.audit_row() from public, anon, authenticated;

-- سجل التعديلات على جداول المحتوى.
create trigger audit_place_types after insert or update or delete on public.place_types
  for each row execute function public.audit_row();
create trigger audit_personas after insert or update or delete on public.personas
  for each row execute function public.audit_row();
create trigger audit_content_packs after insert or update or delete on public.content_packs
  for each row execute function public.audit_row();
create trigger audit_message_templates after insert or update or delete on public.message_templates
  for each row execute function public.audit_row();
create trigger audit_ideas after insert or update or delete on public.ideas
  for each row execute function public.audit_row();
create trigger audit_idea_steps after insert or update or delete on public.idea_steps
  for each row execute function public.audit_row();
create trigger audit_holidays after insert or update or delete on public.holidays
  for each row execute function public.audit_row();
create trigger audit_admins after insert or update or delete on public.admins
  for each row execute function public.audit_row();
