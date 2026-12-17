-- المزامنة من التطبيق (2026-12-06):
-- 1) مفتاح تشفير لكل مستخدم: الجوال يشفّر به أرقام الناس والصحة واليوميات قبل الرفع.
--    محفوظ هنا عشان يرجع للمستخدم لو غيّر جواله، وما يقرأه غير صاحبه (ولا لوحة التحكم).
-- 2) التعديل اللي وقته يساوي الموجود يُتجاهل، عشان ما يرجع نفس الصف بين جهازين بلا نهاية.

create table if not exists public.user_keys (
  user_id    uuid primary key default auth.uid() references auth.users (id) on delete cascade,
  data_key   text not null check (char_length(data_key) between 40 and 64),
  created_at timestamptz not null default now()
);
comment on table public.user_keys is 'مفتاح تشفير بيانات المستخدم الحساسة. يُكتب مرة وحدة، وصاحبه فقط يقرأه.';

alter table public.user_keys enable row level security;
drop policy if exists user_keys_read on public.user_keys;
drop policy if exists user_keys_insert on public.user_keys;
create policy user_keys_read on public.user_keys for select to authenticated using (user_id = auth.uid());
create policy user_keys_insert on public.user_keys for insert to authenticated with check (user_id = auth.uid());
-- بدون تعديل ولا حذف: المفتاح ما يتغيّر، وينحذف مع الحساب.

create or replace function public.sync_records_before_write()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform pg_advisory_xact_lock(hashtextextended(new.user_id::text, 0));
  if tg_op = 'UPDATE' then
    if new.user_id <> old.user_id then
      raise exception 'user_id is immutable';
    end if;
    if new.updated_at <= old.updated_at then
      return null; -- نفس التعديل أو أقدم: يُتجاهل بدون خطأ.
    end if;
  end if;
  new.server_seq := nextval('public.sync_seq');
  return new;
end $$;

-- دوال الحماية والمشغّلات ما تُنادى من التطبيق مباشرة.
revoke all on function public.sync_records_before_write() from public, anon, authenticated;
revoke all on function public.is_owner() from public, anon;
grant execute on function public.is_owner() to authenticated;
-- is_admin تبقى متاحة للزوار لأن سياسات قراءة المكتبة تناديها (ترجع false لهم).
