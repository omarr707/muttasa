-- مُتَّسَع: «مشاركة» بتوزيع الواتساب (umar 2026-12-25).
-- أنواع جديدة داخل المجموعة: تصويت (poll)، جدول أدوار (rota)، وتعليق قصير
-- على أي بطاقة (comment). والرد «vote» على التصويت (value = {"o": رقم الخيار}).
-- آمن يتكرر.

alter table public.shared_items drop constraint if exists shared_items_kind_check;
alter table public.shared_items add constraint shared_items_kind_check
  check (kind in ('event', 'request', 'shop', 'challenge', 'cheer', 'poll', 'rota', 'comment'));

alter table public.shared_responses drop constraint if exists shared_responses_status_check;
alter table public.shared_responses add constraint shared_responses_status_check
  check (status in ('going', 'sorry', 'joined', 'left', 'vote'));

alter table public.groups drop constraint if exists groups_features_check;
alter table public.groups add constraint groups_features_check
  check (features is null or features <@ array['request', 'shop', 'event', 'challenge', 'poll', 'rota']::text[]);
