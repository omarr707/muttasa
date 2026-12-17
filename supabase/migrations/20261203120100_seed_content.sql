-- البذور الأولى: أنواع الأماكن، الأدوار، مناسبات كل دولة (من assets/defaults/config.json)،
-- وباقة تجريبية «أوقات مع الزوجة» فيها مثالا «طلعة مع أم أسامة» و«فندق على البحر وقت الغروب».

insert into public.place_types (key, label, icon, sort) values
  ('quiet_cafe', 'كوفي هادي', 'coffee', 1),
  ('restaurant', 'مطعم', 'restaurant', 2),
  ('beach_hotel', 'فندق على البحر', 'hotel', 3),
  ('resort', 'منتجع أو شاليه', 'pool', 4),
  ('park', 'حديقة', 'park', 5),
  ('seafront', 'الواجهة البحرية', 'waves', 6),
  ('desert', 'بر وكشتة', 'terrain', 7),
  ('mall', 'مول', 'store', 8),
  ('museum', 'متحف أو معرض', 'museum', 9),
  ('home', 'في البيت', 'home', 10),
  ('family_home', 'بيت الأهل', 'family', 11),
  ('mosque', 'المسجد', 'mosque', 12);

insert into public.personas (key, label, sort) values
  ('student', 'طالب', 1),
  ('work', 'دوام', 2),
  ('university', 'دراسة جامعية', 3),
  ('school', 'مدرسة', 4),
  ('kids', 'أطفال', 5),
  ('freelance', 'عمل حر', 6),
  ('pregnant', 'حمل', 7),
  ('infant', 'طفل رضيع', 8),
  ('retired', 'متقاعد', 9),
  ('home', 'شؤون البيت', 10),
  ('field', 'عمل ميداني أو ورديات', 11),
  ('business', 'صاحب عمل', 12),
  ('jobseeker', 'أبحث عن عمل', 13);

insert into public.content_packs (slug, title, kind, country, sort) values ('holidays-sa', 'مناسبات السعودية', 'holidays', 'SA', 100);
insert into public.holidays (pack_id, country, name, calendar, month, day, days, is_day_off, sort) values
  ((select id from public.content_packs where slug = 'holidays-sa'), 'SA', 'يوم التأسيس', 'gregorian', 2, 22, 1, true, 1),
  ((select id from public.content_packs where slug = 'holidays-sa'), 'SA', 'يوم العلم', 'gregorian', 3, 11, 1, false, 2),
  ((select id from public.content_packs where slug = 'holidays-sa'), 'SA', 'اليوم الوطني', 'gregorian', 9, 23, 1, true, 3);
do $$ begin perform public._publish_pack((select id from public.content_packs where slug = 'holidays-sa'), 'من إعدادات التطبيق المدمجة (config_version 2)'); end $$;

insert into public.content_packs (slug, title, kind, country, sort) values ('holidays-ae', 'مناسبات الإمارات', 'holidays', 'AE', 101);
insert into public.holidays (pack_id, country, name, calendar, month, day, days, is_day_off, sort) values
  ((select id from public.content_packs where slug = 'holidays-ae'), 'AE', 'رأس السنة الميلادية', 'gregorian', 1, 1, 1, true, 1),
  ((select id from public.content_packs where slug = 'holidays-ae'), 'AE', 'رأس السنة الهجرية', 'hijri', 1, 1, 1, true, 2),
  ((select id from public.content_packs where slug = 'holidays-ae'), 'AE', 'عيد الاتحاد', 'gregorian', 12, 2, 2, true, 3);
do $$ begin perform public._publish_pack((select id from public.content_packs where slug = 'holidays-ae'), 'من إعدادات التطبيق المدمجة (config_version 2)'); end $$;

insert into public.content_packs (slug, title, kind, country, sort) values ('holidays-kw', 'مناسبات الكويت', 'holidays', 'KW', 102);
insert into public.holidays (pack_id, country, name, calendar, month, day, days, is_day_off, sort) values
  ((select id from public.content_packs where slug = 'holidays-kw'), 'KW', 'رأس السنة الميلادية', 'gregorian', 1, 1, 1, true, 1),
  ((select id from public.content_packs where slug = 'holidays-kw'), 'KW', 'العيد الوطني', 'gregorian', 2, 25, 1, true, 2),
  ((select id from public.content_packs where slug = 'holidays-kw'), 'KW', 'عيد التحرير', 'gregorian', 2, 26, 1, true, 3),
  ((select id from public.content_packs where slug = 'holidays-kw'), 'KW', 'رأس السنة الهجرية', 'hijri', 1, 1, 1, true, 4),
  ((select id from public.content_packs where slug = 'holidays-kw'), 'KW', 'المولد النبوي', 'hijri', 3, 12, 1, true, 5),
  ((select id from public.content_packs where slug = 'holidays-kw'), 'KW', 'الإسراء والمعراج', 'hijri', 7, 27, 1, true, 6);
do $$ begin perform public._publish_pack((select id from public.content_packs where slug = 'holidays-kw'), 'من إعدادات التطبيق المدمجة (config_version 2)'); end $$;

insert into public.content_packs (slug, title, kind, country, sort) values ('holidays-eg', 'مناسبات مصر', 'holidays', 'EG', 103);
insert into public.holidays (pack_id, country, name, calendar, month, day, days, is_day_off, sort) values
  ((select id from public.content_packs where slug = 'holidays-eg'), 'EG', 'عيد الميلاد المجيد', 'gregorian', 1, 7, 1, true, 1),
  ((select id from public.content_packs where slug = 'holidays-eg'), 'EG', 'عيد الشرطة وثورة يناير', 'gregorian', 1, 25, 1, true, 2),
  ((select id from public.content_packs where slug = 'holidays-eg'), 'EG', 'عيد تحرير سيناء', 'gregorian', 4, 25, 1, true, 3),
  ((select id from public.content_packs where slug = 'holidays-eg'), 'EG', 'عيد العمال', 'gregorian', 5, 1, 1, true, 4),
  ((select id from public.content_packs where slug = 'holidays-eg'), 'EG', 'ذكرى 30 يونيو', 'gregorian', 6, 30, 1, true, 5),
  ((select id from public.content_packs where slug = 'holidays-eg'), 'EG', 'عيد ثورة يوليو', 'gregorian', 7, 23, 1, true, 6),
  ((select id from public.content_packs where slug = 'holidays-eg'), 'EG', 'عيد القوات المسلحة', 'gregorian', 10, 6, 1, true, 7),
  ((select id from public.content_packs where slug = 'holidays-eg'), 'EG', 'رأس السنة الهجرية', 'hijri', 1, 1, 1, true, 8),
  ((select id from public.content_packs where slug = 'holidays-eg'), 'EG', 'المولد النبوي', 'hijri', 3, 12, 1, true, 9);
do $$ begin perform public._publish_pack((select id from public.content_packs where slug = 'holidays-eg'), 'من إعدادات التطبيق المدمجة (config_version 2)'); end $$;

insert into public.content_packs (slug, title, kind, country, sort) values ('holidays-jo', 'مناسبات الأردن', 'holidays', 'JO', 104);
insert into public.holidays (pack_id, country, name, calendar, month, day, days, is_day_off, sort) values
  ((select id from public.content_packs where slug = 'holidays-jo'), 'JO', 'رأس السنة الميلادية', 'gregorian', 1, 1, 1, true, 1),
  ((select id from public.content_packs where slug = 'holidays-jo'), 'JO', 'عيد العمال', 'gregorian', 5, 1, 1, true, 2),
  ((select id from public.content_packs where slug = 'holidays-jo'), 'JO', 'عيد الاستقلال', 'gregorian', 5, 25, 1, true, 3),
  ((select id from public.content_packs where slug = 'holidays-jo'), 'JO', 'عيد الميلاد', 'gregorian', 12, 25, 1, true, 4),
  ((select id from public.content_packs where slug = 'holidays-jo'), 'JO', 'رأس السنة الهجرية', 'hijri', 1, 1, 1, true, 5),
  ((select id from public.content_packs where slug = 'holidays-jo'), 'JO', 'المولد النبوي', 'hijri', 3, 12, 1, true, 6),
  ((select id from public.content_packs where slug = 'holidays-jo'), 'JO', 'الإسراء والمعراج', 'hijri', 7, 27, 1, true, 7);
do $$ begin perform public._publish_pack((select id from public.content_packs where slug = 'holidays-jo'), 'من إعدادات التطبيق المدمجة (config_version 2)'); end $$;

-- باقة تجريبية (مسودة): يراجعها عمر وينشرها من لوحة التحكم.
insert into public.content_packs (slug, title, description, kind, sort)
values ('wife-time', 'أوقات مع الزوجة', 'أفكار طلعات ورسائل بسيطة، كل فكرة بخطوات.', 'ideas', 10);

insert into public.message_templates (pack_id, body, relations, occasion, tone, sort) values
  ((select id from public.content_packs where slug = 'wife-time'),
   'شكرًا على الوقت الحلو يا {الاسم} ❤️', '{wife}', 'thanks', 'warm', 1);

insert into public.ideas (pack_id, type, title, summary, relations, conditions, cost_tier, duration_min, place_type, max_per_month, icon, sort) values
  ((select id from public.content_packs where slug = 'wife-time'), 'outing',
   'طلعة خاصة لكوفي', 'وقت لكم انتم الاثنين بس، بدون جوالات.',
   '{wife}', '[{"type":"weekend"},{"type":"after_salary","days":7}]', 2, 90, 'quiet_cafe', 2, 'coffee', 1),
  ((select id from public.content_packs where slug = 'wife-time'), 'stay',
   'ليلة في فندق على البحر وقت الغروب', 'احجز غرفة مطلة على البحر، وخلّ وصولكم قبل الغروب بساعة.',
   '{wife}', '[{"type":"weekend"},{"type":"sunset","before_min":60},{"type":"after_salary","days":7}]', 3, 1440, 'beach_hotel', 1, 'hotel', 2);

insert into public.idea_steps (idea_id, ord, kind, body, message_template_id, offset_min) values
  ((select id from public.ideas where title = 'طلعة خاصة لكوفي'), 1, 'say',
   'قل لها: بكرة مسوّي لك مفاجأة، جهزي نفسك الساعة 7', null, -1440),
  ((select id from public.ideas where title = 'طلعة خاصة لكوفي'), 2, 'go',
   'اطلعوا لكوفي هادي، وخلّ الجوال بعيد', null, 0),
  ((select id from public.ideas where title = 'طلعة خاصة لكوفي'), 3, 'send',
   'أرسل لها رسالة شكر بعد الطلعة',
   (select id from public.message_templates where body like 'شكرًا على الوقت الحلو%'), 120),
  ((select id from public.ideas where title = 'ليلة في فندق على البحر وقت الغروب'), 1, 'book',
   'احجز غرفة مطلة على البحر', null, -10080),
  ((select id from public.ideas where title = 'ليلة في فندق على البحر وقت الغروب'), 2, 'say',
   'قل لها تجهّز شنطة ليلة وحدة، وخلّ المكان مفاجأة', null, -1440),
  ((select id from public.ideas where title = 'ليلة في فندق على البحر وقت الغروب'), 3, 'go',
   'وصّلوا قبل الغروب بساعة، واقعدوا على البحر', null, 0);
