-- مُتَّسَع: «مشاركة» المعتمدة (umar 2026-12-25).
-- • الطلبات: «عليّ» (status claim) و«رجّعه للمجموعة» (left).
-- • تفاعل بالإيموجي على البطاقة: واحد لكل شخص.
-- • بلّغ عن بطاقة، واحجب شخص (شرط آبل 1.2).
-- • الدعوة ترتبط ببطاقة (رابط واتساب يفتحها)، وتنلغي.
-- • الإشعارات: رموز الأجهزة، والكتم لكل مجموعة، وملخّص المقاضي (مقفول افتراضيًا).
-- • صور البطاقات: مخزن خاص لأعضاء المجموعة بس.
-- • تحديث فوري بين الأجهزة (Realtime).
-- آمن يتكرر.

-- ============================================================
-- الردود: «عليّ» للطلبات
-- ============================================================
alter table public.shared_responses drop constraint if exists shared_responses_status_check;
alter table public.shared_responses add constraint shared_responses_status_check
  check (status in ('going', 'sorry', 'joined', 'left', 'vote', 'claim'));

-- ============================================================
-- الإيموجي
-- ============================================================
create table if not exists public.shared_reactions (
  item_id     uuid not null references public.shared_items (id) on delete cascade,
  user_id     uuid not null references auth.users (id) on delete cascade,
  emoji       text not null check (char_length(emoji) between 1 and 16),
  created_at  timestamptz not null default now(),
  primary key (item_id, user_id)
);
alter table public.shared_reactions enable row level security;

drop policy if exists reactions_read on public.shared_reactions;
create policy reactions_read on public.shared_reactions for select
  using (exists (
    select 1 from public.shared_items i
    where i.id = item_id and public.is_group_member(i.group_id)
  ));
drop policy if exists reactions_write on public.shared_reactions;
create policy reactions_write on public.shared_reactions for insert
  with check (user_id = auth.uid() and exists (
    select 1 from public.shared_items i
    where i.id = item_id and public.is_group_member(i.group_id)
  ));
drop policy if exists reactions_update on public.shared_reactions;
create policy reactions_update on public.shared_reactions for update
  using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists reactions_delete on public.shared_reactions;
create policy reactions_delete on public.shared_reactions for delete
  using (user_id = auth.uid());

-- ============================================================
-- بلّغ واحجب
-- ============================================================
create table if not exists public.shared_reports (
  id          uuid primary key default gen_random_uuid(),
  item_id     uuid not null references public.shared_items (id) on delete cascade,
  reporter    uuid not null references auth.users (id) on delete cascade,
  reason      text check (char_length(reason) <= 200),
  created_at  timestamptz not null default now(),
  handled     boolean not null default false,
  unique (item_id, reporter)
);
alter table public.shared_reports enable row level security;
-- العضو يبلّغ بس، وما يقرأ البلاغات (تنقرأ من لوحة التحكم).
drop policy if exists reports_insert on public.shared_reports;
create policy reports_insert on public.shared_reports for insert
  with check (reporter = auth.uid() and exists (
    select 1 from public.shared_items i
    where i.id = item_id and public.is_group_member(i.group_id)
  ));

create table if not exists public.user_blocks (
  blocker     uuid not null references auth.users (id) on delete cascade,
  blocked     uuid not null references auth.users (id) on delete cascade,
  created_at  timestamptz not null default now(),
  primary key (blocker, blocked),
  check (blocker <> blocked)
);
alter table public.user_blocks enable row level security;
drop policy if exists blocks_own on public.user_blocks;
create policy blocks_own on public.user_blocks for all
  using (blocker = auth.uid()) with check (blocker = auth.uid());

-- ============================================================
-- الدعوة: ترتبط ببطاقة، وتنلغي
-- ============================================================
alter table public.group_invites add column if not exists item_id uuid
  references public.shared_items (id) on delete set null;

create or replace function public.create_invite(p_group uuid, p_item uuid default null)
returns text language plpgsql security definer set search_path = '' as $$
declare v_code text;
begin
  if not public.is_group_member(p_group) then
    raise exception 'not a member' using errcode = '42501';
  end if;
  -- نخلي المنتهية شهر: العضو اللي يفتح الرابط مرة ثانية يوصل للبطاقة.
  delete from public.group_invites where expires_at < now() - interval '30 days';
  loop
    v_code := lpad((floor(random() * 1000000))::int::text, 6, '0');
    exit when not exists (select 1 from public.group_invites where code = v_code);
  end loop;
  insert into public.group_invites (code, group_id, created_by, item_id)
    values (v_code, p_group, auth.uid(),
            (select id from public.shared_items where id = p_item and group_id = p_group));
  return v_code;
end;
$$;
drop function if exists public.create_invite(uuid);

-- يرجّع {group, item}. العضو الموجود يوصل حتى لو انتهى الكود.
create or replace function public.join_invite(p_code text, p_me text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v public.group_invites;
begin
  if auth.uid() is null then raise exception 'sign in' using errcode = '28000'; end if;
  select * into v from public.group_invites where code = btrim(p_code);
  if v.code is null then raise exception 'bad code' using errcode = 'P0002'; end if;
  if not exists (select 1 from public.group_members
                 where group_id = v.group_id and user_id = auth.uid()) then
    if v.expires_at <= now() then raise exception 'bad code' using errcode = 'P0002'; end if;
    if (select count(*) from public.group_members where group_id = v.group_id) >= 12 then
      raise exception 'group full' using errcode = '54000';
    end if;
    insert into public.group_members (group_id, user_id, name)
      values (v.group_id, auth.uid(), left(btrim(p_me), 30));
  end if;
  return jsonb_build_object('group', v.group_id, 'item', v.item_id);
end;
$$;

-- الكود القديم (بدون بطاقة) يمر من نفس الطريق.
create or replace function public.join_group(p_code text, p_me text)
returns uuid language plpgsql security definer set search_path = '' as $$
begin
  return (public.join_invite(p_code, p_me) ->> 'group')::uuid;
end;
$$;

-- «ألغِ الكود»: أي عضو يلغي أكواد مجموعته.
create or replace function public.revoke_invites(p_group uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_group_member(p_group) then
    raise exception 'not a member' using errcode = '42501';
  end if;
  delete from public.group_invites where group_id = p_group;
end;
$$;

revoke all on function public.create_invite(uuid, uuid) from public, anon;
revoke all on function public.join_invite(text, text) from public, anon;
revoke all on function public.revoke_invites(uuid) from public, anon;

-- ============================================================
-- الإشعارات
-- ============================================================
create table if not exists public.push_tokens (
  token        text primary key check (char_length(token) between 16 and 400),
  user_id      uuid not null references auth.users (id) on delete cascade,
  platform     text not null check (platform in ('ios', 'android')),
  hide_details boolean not null default false,
  updated_at   timestamptz not null default now()
);
create index if not exists push_tokens_user on public.push_tokens (user_id);
alter table public.push_tokens enable row level security;
drop policy if exists push_own on public.push_tokens;
create policy push_own on public.push_tokens for all
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- الكتم لكل مجموعة، وملخّص المقاضي (مقفول افتراضيًا).
alter table public.group_members
  add column if not exists muted boolean not null default false,
  add column if not exists shop_summary boolean not null default false;

-- ============================================================
-- صور البطاقات: group-media/<group_id>/<ملف>
-- ============================================================
do $$ begin
  if exists (select 1 from pg_namespace where nspname = 'storage') then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
      values ('group-media', 'group-media', false, 1500000, array['image/jpeg', 'image/png', 'image/webp'])
      on conflict (id) do nothing;
    execute 'drop policy if exists group_media_read on storage.objects';
    execute $p$create policy group_media_read on storage.objects for select
      using (bucket_id = 'group-media'
             and public.is_group_member(((storage.foldername(name))[1])::uuid))$p$;
    execute 'drop policy if exists group_media_insert on storage.objects';
    execute $p$create policy group_media_insert on storage.objects for insert
      with check (bucket_id = 'group-media'
                  and public.is_group_member(((storage.foldername(name))[1])::uuid))$p$;
    execute 'drop policy if exists group_media_delete on storage.objects';
    execute $p$create policy group_media_delete on storage.objects for delete
      using (bucket_id = 'group-media' and owner = auth.uid())$p$;
  end if;
end $$;

-- ============================================================
-- تحديث فوري بين الأجهزة
-- ============================================================
do $$
declare t text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['shared_items', 'shared_responses', 'shared_reactions'] loop
      if not exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
      ) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $$;
