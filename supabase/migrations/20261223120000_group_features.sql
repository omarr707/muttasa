-- مُتَّسَع: «مشاركة» (umar 2026-12-23). كل مجموعة تختار وش تتشارك فيه،
-- ومن أي قالب جاهز بدأت (البيت، العائلة، الأصحاب…).
-- features = null: مجموعة قديمة (التطبيق يعرض الافتراضي حسب نوعها).

alter table public.groups
  add column if not exists features text[]
    check (features is null or features <@ array['request', 'shop', 'event', 'challenge']::text[]),
  add column if not exists icon text
    check (icon is null or icon in ('home', 'couple', 'family', 'friends', 'team', 'custom'));
