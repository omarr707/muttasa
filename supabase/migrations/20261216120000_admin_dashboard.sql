-- مُتَّسَع: لوحة التحكم (umar 2026-12-16).
-- 1) الملاحظات: ترسل من التطبيق عبر send_feedback (مع حد يومي)، والمستخدم يشوف ردّنا عبر my_feedback.
-- 2) القياس: ping يومي بأرقام مجهولة (بدون أسماء ولا نصوص)، شغّال افتراضيًا وله زر إيقاف.
-- 3) إعدادات عن بُعد: app_config (رسالة للمستخدمين، أقل إصدار مدعوم).
-- 4) دوال اللوحة: أرقام مجمّعة فقط، للمشرفين. اللوحة ما تقرأ بيانات المستخدمين أبدًا.

-- ============================================================
-- 1) الملاحظات
-- ============================================================

alter table public.feedback
  add column if not exists install_id uuid,
  add column if not exists locale     text check (char_length(locale) <= 16),
  add column if not exists crash_log  text check (char_length(crash_log) <= 20000),
  add column if not exists reply      text check (char_length(reply) <= 4000),
  add column if not exists replied_at timestamptz;

alter table public.feedback drop constraint if exists feedback_category_check;
alter table public.feedback add constraint feedback_category_check
  check (category in ('bug', 'idea', 'question', 'praise', 'other'));

create index if not exists feedback_install on public.feedback (install_id, created_at desc);

-- الإدخال المباشر يقفل: الإرسال عبر send_feedback بس (فيها الحد اليومي).
drop policy if exists feedback_insert on public.feedback;

create or replace function public.send_feedback(
  p_install uuid, p_category text, p_body text,
  p_app_version text default null, p_platform text default null,
  p_screen text default null, p_rating int default null,
  p_locale text default null, p_crash text default null
) returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
  v_body text := btrim(coalesce(p_body, ''));
begin
  if p_install is null or v_body = '' then
    raise exception 'empty feedback' using errcode = '22023';
  end if;
  -- حد بسيط ضد الإزعاج: 10 بالجهاز في اليوم.
  if (select count(*) from public.feedback f
      where f.install_id = p_install and f.created_at > now() - interval '1 day') >= 10 then
    raise exception 'too many' using errcode = '54000';
  end if;
  insert into public.feedback
    (user_id, install_id, category, body, app_version, platform, screen, rating, locale, crash_log)
  values (
    auth.uid(), p_install,
    case when p_category in ('bug', 'idea', 'question', 'praise', 'other') then p_category else 'other' end,
    left(v_body, 4000), left(p_app_version, 32),
    case when p_platform in ('ios', 'android') then p_platform end,
    left(p_screen, 80),
    case when p_rating between 1 and 5 then p_rating end,
    left(p_locale, 16), left(p_crash, 20000)
  ) returning id into v_id;
  return v_id;
end $$;

-- ملاحظاتي وردودكم: بمعرّف الجهاز (عشوائي، ما يعرفه غيره) أو بالحساب.
create or replace function public.my_feedback(p_install uuid)
returns table (id uuid, created_at timestamptz, category text, body text,
               status text, reply text, replied_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select f.id, f.created_at, f.category, f.body, f.status, f.reply, f.replied_at
  from public.feedback f
  where (p_install is not null and f.install_id = p_install)
     or (auth.uid() is not null and f.user_id = auth.uid())
  order by f.created_at desc
  limit 50;
$$;

-- ============================================================
-- 2) القياس اليومي المجهول
-- ============================================================

alter table public.daily_metrics
  add column if not exists plus       text check (plus in ('none', 'trial', 'monthly', 'yearly', 'tester')),
  add column if not exists account    boolean not null default false,
  add column if not exists features   text[] not null default '{}',
  add column if not exists counts     jsonb not null default '{}',
  add column if not exists os_version text check (char_length(os_version) <= 64),
  add column if not exists locale     text check (char_length(locale) <= 16);

create index if not exists daily_metrics_day on public.daily_metrics (day);

-- الجوال يرسل مرة باليوم (ولو أرسل أكثر يتحدّث نفس الصف). اليوم من السيرفر.
create or replace function public.ping(p jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
  v_features text[];
  v_counts jsonb;
begin
  begin
    v_id := (p->>'anon_id')::uuid;
  exception when others then
    return;
  end;
  if v_id is null then return; end if;

  select coalesce(array_agg(left(x, 32)), '{}') into v_features
  from (select jsonb_array_elements_text(
          case when jsonb_typeof(p->'features') = 'array' then p->'features' else '[]' end) x
        limit 40) s;

  -- أعداد فقط (عادات، أهداف، أشخاص…)، كل قيمة بين 0 و1000.
  select coalesce(jsonb_object_agg(left(k, 32), least(greatest(v::numeric, 0), 1000)), '{}') into v_counts
  from (select k, v from jsonb_each_text(
          case when jsonb_typeof(p->'counts') = 'object' then p->'counts' else '{}' end) e(k, v)
        where v ~ '^\d{1,6}$' limit 30) s;

  insert into public.daily_metrics as m
    (anon_id, day, app_version, platform, country, opens, done_count, onboarding_done, first_day,
     plus, account, features, counts, os_version, locale)
  values (
    v_id, current_date,
    left(p->>'app_version', 32),
    case when p->>'platform' in ('ios', 'android') then p->>'platform' end,
    case when p->>'country' ~ '^[A-Z]{2}$' then p->>'country' end,
    case when p->>'opens' ~ '^\d{1,4}$' then least((p->>'opens')::int, 1000) else 1 end,
    case when p->>'done' ~ '^\d{1,4}$' then least((p->>'done')::int, 1000) else 0 end,
    coalesce(p->>'onboarding_done' = 'true', false),
    case when p->>'first_day' ~ '^\d{4}-\d{2}-\d{2}$' then (p->>'first_day')::date end,
    case when p->>'plus' in ('none', 'trial', 'monthly', 'yearly', 'tester') then p->>'plus' else 'none' end,
    coalesce(p->>'account' = 'true', false),
    v_features, v_counts,
    left(p->>'os_version', 64), left(p->>'locale', 16)
  )
  on conflict (anon_id, day) do update set
    app_version = excluded.app_version, platform = excluded.platform,
    country = coalesce(excluded.country, m.country),
    opens = greatest(m.opens, excluded.opens), done_count = greatest(m.done_count, excluded.done_count),
    onboarding_done = m.onboarding_done or excluded.onboarding_done,
    first_day = coalesce(m.first_day, excluded.first_day),
    plus = excluded.plus, account = excluded.account, features = excluded.features,
    counts = excluded.counts, os_version = excluded.os_version, locale = excluded.locale;
end $$;

-- ============================================================
-- 3) إعدادات عن بُعد
-- ============================================================

create table if not exists public.app_config (
  key        text primary key check (key ~ '^[a-z_]{2,40}$'),
  value      jsonb not null,
  updated_at timestamptz not null default now()
);
comment on table public.app_config is 'يقرؤها التطبيق: announcement {id,title,body,until}، min_version "0.36.0".';
alter table public.app_config enable row level security;
drop policy if exists app_config_read on public.app_config;
create policy app_config_read on public.app_config for select to anon, authenticated using (true);
drop policy if exists app_config_admin on public.app_config;
create policy app_config_admin on public.app_config for all to authenticated
  using (public.is_owner()) with check (public.is_owner());
drop trigger if exists audit_app_config on public.app_config;
create trigger audit_app_config after insert or update or delete on public.app_config
  for each row execute function public.audit_row();
drop trigger if exists app_config_touch on public.app_config;
create trigger app_config_touch before update on public.app_config
  for each row execute function public.touch_updated_at();

-- ============================================================
-- 4) دوال اللوحة (مشرفين فقط، أرقام مجمّعة)
-- ============================================================

create or replace function public._require_admin()
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then
    raise exception 'admins only' using errcode = '42501';
  end if;
end $$;

-- من أنا في اللوحة؟ (يشتغل لأي حساب داخل، عشان اللوحة تعرض «حسابك مو مشرف»)
create or replace function public.admin_whoami()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'user_id', auth.uid(),
    'email', (select u.email from auth.users u where u.id = auth.uid()),
    'role', (select a.role from public.admins a where a.user_id = auth.uid()));
$$;

-- آخر حالة لكل جهاز خلال [p_days] يوم.
create or replace function public._latest_metrics(p_days int)
returns setof public.daily_metrics language sql stable security definer set search_path = '' as $$
  select distinct on (m.anon_id) m.*
  from public.daily_metrics m
  where m.day > current_date - p_days
  order by m.anon_id, m.day desc;
$$;

create or replace function public.admin_overview()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare r jsonb;
begin
  perform public._require_admin();
  with firsts as (
    select anon_id, min(day) as first from public.daily_metrics group by anon_id
  ), latest30 as (select * from public._latest_metrics(30))
  select jsonb_build_object(
    'installs_total', (select count(*) from firsts),
    'new_7d',  (select count(*) from firsts where first > current_date - 7),
    'new_30d', (select count(*) from firsts where first > current_date - 30),
    'dau', (select count(distinct anon_id) from public.daily_metrics where day = current_date),
    'wau', (select count(distinct anon_id) from public.daily_metrics where day > current_date - 7),
    'mau', (select count(distinct anon_id) from public.daily_metrics where day > current_date - 30),
    'onboarded_30d', (select count(*) from latest30 where onboarding_done),
    'with_account_30d', (select count(*) from latest30 where account),
    'plus_30d', (select coalesce(jsonb_object_agg(plus, n), '{}') from
                  (select coalesce(plus, 'none') plus, count(*) n from latest30 group by 1) s),
    'accounts_total', (select count(*) from auth.users),
    'accounts_7d', (select count(*) from public.profiles where created_at > now() - interval '7 days'),
    'feedback_new', (select count(*) from public.feedback where status = 'new'),
    'feedback_total', (select count(*) from public.feedback),
    'analyst_7d', (select count(*) from public.analyst_runs where created_at > now() - interval '7 days'),
    'analyst_30d', (select count(*) from public.analyst_runs where created_at > now() - interval '30 days'),
    'analyst_tokens_30d', (select jsonb_build_object('in', coalesce(sum(input_tokens), 0), 'out', coalesce(sum(output_tokens), 0))
                           from public.analyst_runs where created_at > now() - interval '30 days'),
    'done_avg_7d', (select round(avg(done_count), 1) from public.daily_metrics where day > current_date - 7)
  ) into r;
  return r;
end $$;

-- كل يوم: نشطين، جدد، حسابات جديدة، ملاحظات، تحاليل.
create or replace function public.admin_daily(p_days int default 30)
returns table (day date, active bigint, new_installs bigint, new_accounts bigint,
               feedback bigint, analyst bigint, done_avg numeric)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_admin();
  return query
  with days as (
    select generate_series(current_date - (least(greatest(p_days, 1), 365) - 1), current_date, interval '1 day')::date d
  ), firsts as (
    select anon_id, min(m.day) f from public.daily_metrics m group by anon_id
  )
  select d.d,
    (select count(*) from public.daily_metrics m where m.day = d.d),
    (select count(*) from firsts where f = d.d),
    (select count(*) from public.profiles p where p.created_at::date = d.d),
    (select count(*) from public.feedback f where f.created_at::date = d.d),
    (select count(*) from public.analyst_runs a where a.created_at::date = d.d),
    (select round(avg(m.done_count), 1) from public.daily_metrics m where m.day = d.d)
  from days d order by d.d;
end $$;

-- توزيع حسب حقل (الإصدار، المنصة، الدولة، الباقة، اللغة) لآخر حالة كل جهاز.
create or replace function public.admin_breakdown(p_field text, p_days int default 30)
returns table (value text, n bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_admin();
  if p_field not in ('app_version', 'platform', 'country', 'plus', 'locale', 'os_version') then
    raise exception 'bad field' using errcode = '22023';
  end if;
  return query execute format(
    'select coalesce(%I::text, ''—''), count(*) from public._latest_metrics($1) group by 1 order by 2 desc limit 30',
    p_field) using p_days;
end $$;

-- كم جهاز مفعّل كل ميزة.
create or replace function public.admin_features(p_days int default 30)
returns table (feature text, n bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_admin();
  return query
    select f, count(*) from public._latest_metrics(p_days) m, unnest(m.features) f
    group by 1 order by 2 desc;
end $$;

-- الأعداد: المتوسط، وكم جهاز وصل حد المجاني.
create or replace function public.admin_counts(p_days int default 30)
returns table (key text, avg numeric, max numeric, at_least jsonb)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_admin();
  return query
    select k, round(avg(v::numeric), 1), max(v::numeric),
      jsonb_build_object(
        '1', count(*) filter (where v::numeric >= 1),
        '3', count(*) filter (where v::numeric >= 3),
        '5', count(*) filter (where v::numeric >= 5))
    from public._latest_metrics(p_days) m, jsonb_each_text(m.counts) e(k, v)
    group by 1 order by 1;
end $$;

-- الرجوع: لكل أسبوع بداية، كم رجع بعد يوم، وبعد 7، وبعد 30.
create or replace function public.admin_retention(p_weeks int default 8)
returns table (week date, size bigint, d1 bigint, d7 bigint, d30 bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_admin();
  return query
  with firsts as (
    select anon_id, min(day) f from public.daily_metrics group by anon_id
  )
  select date_trunc('week', f)::date w, count(*),
    count(*) filter (where exists (select 1 from public.daily_metrics m where m.anon_id = firsts.anon_id and m.day >= f + 1)),
    count(*) filter (where exists (select 1 from public.daily_metrics m where m.anon_id = firsts.anon_id and m.day >= f + 7)),
    count(*) filter (where exists (select 1 from public.daily_metrics m where m.anon_id = firsts.anon_id and m.day >= f + 30))
  from firsts
  where f > current_date - 7 * least(greatest(p_weeks, 1), 52)
  group by 1 order by 1 desc;
end $$;

-- الرد على ملاحظة (يوصل للمستخدم في «ملاحظاتي»).
create or replace function public.admin_reply_feedback(p_id uuid, p_reply text, p_status text default 'done')
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public._require_admin();
  update public.feedback set
    reply = nullif(btrim(p_reply), ''),
    replied_at = case when nullif(btrim(p_reply), '') is null then null else now() end,
    status = case when p_status in ('new', 'read', 'done') then p_status else status end
  where id = p_id;
end $$;

-- المالك يضيف مشرف بالبريد (لازم يكون دخل مرة).
create or replace function public.admin_add(p_email text, p_role text default 'editor')
returns boolean language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  if not public.is_owner() then
    raise exception 'owner only' using errcode = '42501';
  end if;
  select id into v from auth.users where lower(email) = lower(btrim(p_email)) limit 1;
  if v is null then return false; end if;
  insert into public.admins (user_id, role)
  values (v, case when p_role = 'owner' then 'owner' else 'editor' end)
  on conflict (user_id) do update set role = excluded.role;
  return true;
end $$;

create or replace function public.admin_list()
returns table (user_id uuid, email text, role text, created_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_admin();
  return query select a.user_id, u.email::text, a.role, a.created_at
    from public.admins a join auth.users u on u.id = a.user_id order by a.created_at;
end $$;

-- ============================================================
-- صلاحيات الدوال
-- ============================================================

revoke all on function public.send_feedback(uuid, text, text, text, text, text, int, text, text) from public;
grant execute on function public.send_feedback(uuid, text, text, text, text, text, int, text, text) to anon, authenticated;
revoke all on function public.my_feedback(uuid) from public;
grant execute on function public.my_feedback(uuid) to anon, authenticated;
revoke all on function public.ping(jsonb) from public;
grant execute on function public.ping(jsonb) to anon, authenticated;

revoke all on function public._require_admin() from public, anon, authenticated;
revoke all on function public._latest_metrics(int) from public, anon, authenticated;
revoke all on function public.admin_whoami() from public, anon;
grant execute on function public.admin_whoami() to authenticated;
revoke all on function public.admin_overview() from public, anon;
grant execute on function public.admin_overview() to authenticated;
revoke all on function public.admin_daily(int) from public, anon;
grant execute on function public.admin_daily(int) to authenticated;
revoke all on function public.admin_breakdown(text, int) from public, anon;
grant execute on function public.admin_breakdown(text, int) to authenticated;
revoke all on function public.admin_features(int) from public, anon;
grant execute on function public.admin_features(int) to authenticated;
revoke all on function public.admin_counts(int) from public, anon;
grant execute on function public.admin_counts(int) to authenticated;
revoke all on function public.admin_retention(int) from public, anon;
grant execute on function public.admin_retention(int) to authenticated;
revoke all on function public.admin_reply_feedback(uuid, text, text) from public, anon;
grant execute on function public.admin_reply_feedback(uuid, text, text) to authenticated;
revoke all on function public.admin_add(text, text) from public, anon;
grant execute on function public.admin_add(text, text) to authenticated;
revoke all on function public.admin_list() from public, anon;
grant execute on function public.admin_list() to authenticated;
