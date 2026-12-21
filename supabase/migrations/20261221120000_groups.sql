-- مُتَّسَع: «بيتنا» و«أصحابي» (umar 2026-12-21).
-- مجموعة = بيت أو أصحاب. الدخول بكود من 6 أرقام يصلح 48 ساعة، والمدعو يقبل بنفسه.
-- اللي ينشارك بس: المناسبات المشتركة (وردود «بحضر/أعتذر»)، الطلبات («جيب الحليب»)،
-- قائمة المقاضي المشتركة، والتحديات المشتركة (عدد الأيام بس، مو السجلات).
-- بيانات يومك الشخصية تبقى في المزامنة المشفّرة ولا تدخل هنا أبدًا.

-- ============================================================
-- الجداول
-- ============================================================

create table if not exists public.groups (
  id          uuid primary key default gen_random_uuid(),
  kind        text not null check (kind in ('home', 'friends')),
  name        text not null check (char_length(name) between 1 and 40),
  created_by  uuid not null references auth.users (id) on delete cascade,
  created_at  timestamptz not null default now()
);

create table if not exists public.group_members (
  group_id    uuid not null references public.groups (id) on delete cascade,
  user_id     uuid not null references auth.users (id) on delete cascade,
  name        text not null check (char_length(name) between 1 and 30),
  role        text not null default 'member' check (role in ('owner', 'member')),
  joined_at   timestamptz not null default now(),
  primary key (group_id, user_id)
);
create index if not exists group_members_user on public.group_members (user_id);

create table if not exists public.group_invites (
  code        text primary key check (code ~ '^[0-9]{6}$'),
  group_id    uuid not null references public.groups (id) on delete cascade,
  created_by  uuid not null references auth.users (id) on delete cascade,
  expires_at  timestamptz not null default now() + interval '48 hours'
);

create table if not exists public.shared_items (
  id          uuid primary key default gen_random_uuid(),
  group_id    uuid not null references public.groups (id) on delete cascade,
  kind        text not null check (kind in ('event', 'request', 'shop', 'challenge', 'cheer')),
  payload     jsonb not null default '{}'::jsonb check (pg_column_size(payload) <= 4000),
  created_by  uuid not null references auth.users (id) on delete cascade,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  done_by     uuid references auth.users (id) on delete set null,
  done_at     timestamptz,
  deleted     boolean not null default false
);
create index if not exists shared_items_group on public.shared_items (group_id, updated_at desc);

create table if not exists public.shared_responses (
  item_id     uuid not null references public.shared_items (id) on delete cascade,
  user_id     uuid not null references auth.users (id) on delete cascade,
  status      text not null check (status in ('going', 'sorry', 'joined', 'left')),
  value       jsonb check (pg_column_size(value) <= 2000),
  updated_at  timestamptz not null default now(),
  primary key (item_id, user_id)
);

-- ============================================================
-- الصلاحيات: الأعضاء بس يشوفون ويكتبون
-- ============================================================

create or replace function public.is_group_member(p_group uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.group_members m
    where m.group_id = p_group and m.user_id = auth.uid()
  );
$$;

alter table public.groups           enable row level security;
alter table public.group_members    enable row level security;
alter table public.group_invites    enable row level security;
alter table public.shared_items     enable row level security;
alter table public.shared_responses enable row level security;

drop policy if exists groups_read on public.groups;
create policy groups_read on public.groups for select
  using (public.is_group_member(id));
drop policy if exists groups_rename on public.groups;
create policy groups_rename on public.groups for update
  using (public.is_group_member(id)) with check (public.is_group_member(id));

drop policy if exists members_read on public.group_members;
create policy members_read on public.group_members for select
  using (public.is_group_member(group_id));
-- اسمك في المجموعة تعدّله أنت بس.
drop policy if exists members_self on public.group_members;
create policy members_self on public.group_members for update
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- الدعوات: بالدوال بس (ما أحد يقرأ الأكواد).

drop policy if exists items_read on public.shared_items;
create policy items_read on public.shared_items for select
  using (public.is_group_member(group_id));
drop policy if exists items_insert on public.shared_items;
create policy items_insert on public.shared_items for insert
  with check (public.is_group_member(group_id) and created_by = auth.uid());
-- أي عضو يعلّم «تمّ» أو يعدّل أو يحذف (حذف ناعم)، مثل ورقة على الثلاجة.
drop policy if exists items_update on public.shared_items;
create policy items_update on public.shared_items for update
  using (public.is_group_member(group_id))
  with check (public.is_group_member(group_id));

drop policy if exists responses_read on public.shared_responses;
create policy responses_read on public.shared_responses for select
  using (exists (
    select 1 from public.shared_items i
    where i.id = item_id and public.is_group_member(i.group_id)
  ));
drop policy if exists responses_write on public.shared_responses;
create policy responses_write on public.shared_responses for insert
  with check (user_id = auth.uid() and exists (
    select 1 from public.shared_items i
    where i.id = item_id and public.is_group_member(i.group_id)
  ));
drop policy if exists responses_update on public.shared_responses;
create policy responses_update on public.shared_responses for update
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- updated_at يتحدّث لحاله.
create or replace function public.touch_updated_at()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.updated_at := now();
  return new;
end;
$$;
drop trigger if exists shared_items_touch on public.shared_items;
create trigger shared_items_touch before update on public.shared_items
  for each row execute function public.touch_updated_at();
drop trigger if exists shared_responses_touch on public.shared_responses;
create trigger shared_responses_touch before update on public.shared_responses
  for each row execute function public.touch_updated_at();

-- ============================================================
-- الدوال
-- ============================================================

-- أنشئ بيت أو مجموعة أصحاب، وأنت أول عضو. حد: 5 مجموعات لكل شخص.
create or replace function public.create_group(p_kind text, p_name text, p_me text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'sign in' using errcode = '28000'; end if;
  if (select count(*) from public.group_members where user_id = auth.uid()) >= 5 then
    raise exception 'too many groups' using errcode = '54000';
  end if;
  insert into public.groups (kind, name, created_by)
    values (p_kind, left(btrim(p_name), 40), auth.uid()) returning id into v_id;
  insert into public.group_members (group_id, user_id, name, role)
    values (v_id, auth.uid(), left(btrim(p_me), 30), 'owner');
  return v_id;
end;
$$;

-- كود دعوة من 6 أرقام (48 ساعة). أي عضو يقدر يدعو.
create or replace function public.create_invite(p_group uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare v_code text;
begin
  if not public.is_group_member(p_group) then
    raise exception 'not a member' using errcode = '42501';
  end if;
  delete from public.group_invites where expires_at < now();
  loop
    v_code := lpad((floor(random() * 1000000))::int::text, 6, '0');
    exit when not exists (select 1 from public.group_invites where code = v_code);
  end loop;
  insert into public.group_invites (code, group_id, created_by) values (v_code, p_group, auth.uid());
  return v_code;
end;
$$;

-- المدعو يكتب الكود ويقبل بنفسه. حد: 12 عضو في المجموعة.
create or replace function public.join_group(p_code text, p_me text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_group uuid;
begin
  if auth.uid() is null then raise exception 'sign in' using errcode = '28000'; end if;
  select group_id into v_group from public.group_invites
    where code = btrim(p_code) and expires_at > now();
  if v_group is null then raise exception 'bad code' using errcode = 'P0002'; end if;
  if (select count(*) from public.group_members where group_id = v_group) >= 12 then
    raise exception 'group full' using errcode = '54000';
  end if;
  insert into public.group_members (group_id, user_id, name)
    values (v_group, auth.uid(), left(btrim(p_me), 30))
    on conflict (group_id, user_id) do update set name = excluded.name;
  return v_group;
end;
$$;

-- تطلع من المجموعة. لو كنت آخر واحد تنحذف بكل اللي فيها.
create or replace function public.leave_group(p_group uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  delete from public.group_members where group_id = p_group and user_id = auth.uid();
  if not exists (select 1 from public.group_members where group_id = p_group) then
    delete from public.groups where id = p_group;
  elsif not exists (select 1 from public.group_members where group_id = p_group and role = 'owner') then
    update public.group_members set role = 'owner'
      where group_id = p_group
        and user_id = (select user_id from public.group_members where group_id = p_group
                       order by joined_at limit 1);
  end if;
end;
$$;

revoke all on function public.create_group(text, text, text) from public, anon;
revoke all on function public.create_invite(uuid) from public, anon;
revoke all on function public.join_group(text, text) from public, anon;
revoke all on function public.leave_group(uuid) from public, anon;
grant execute on function public.create_group(text, text, text) to authenticated;
grant execute on function public.create_invite(uuid) to authenticated;
grant execute on function public.join_group(text, text) to authenticated;
grant execute on function public.leave_group(uuid) to authenticated;
grant execute on function public.is_group_member(uuid) to authenticated;

grant select, update on public.groups to authenticated;
grant select, update on public.group_members to authenticated;
grant select, insert, update on public.shared_items to authenticated;
grant select, insert, update on public.shared_responses to authenticated;
