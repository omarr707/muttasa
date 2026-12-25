-- صورة المجموعة (مثل واتساب): مسارها في مخزن group-media.
-- الأعضاء يقدرون يغيّرونها (نفس سياسة تعديل الاسم groups_rename).
alter table public.groups add column if not exists photo text;
