-- «المحلّل»: سجل التحاليل لكل مستخدم (للحد الأسبوعي ولآخر نتيجة).
-- الدالة analyst تكتب هنا بمفتاح الخدمة؛ المستخدم يقرأ سجلاته بس.

create table if not exists public.analyst_runs (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  model text not null,
  input_tokens int,
  output_tokens int,
  result jsonb not null
);

create index if not exists analyst_runs_user_time
  on public.analyst_runs (user_id, created_at desc);

alter table public.analyst_runs enable row level security;

drop policy if exists analyst_runs_read_own on public.analyst_runs;
create policy analyst_runs_read_own on public.analyst_runs
  for select using ((select auth.uid()) = user_id);
-- ما فيه insert/update/delete للمستخدم: الدالة وحدها تكتب.
