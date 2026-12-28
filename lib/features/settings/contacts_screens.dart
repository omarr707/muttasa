import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_contact_picker/flutter_native_contact_picker.dart';
import 'people_bulk.dart' show openAddPeople;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/pickers.dart';
import '../../core/line_art.dart';
import '../../core/setting_row.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import 'contact_plan.dart';
import 'plus_page.dart' show FreeLimit, withinFreeLimit;
import 'settings_screen.dart';
import '../day/occasion.dart' show openOccasionPage, upcomingOccasions;

String _people(int n) => peopleCount(n);

/// الإعدادات › التواصل مع الناس: المفتاح والمستوى والأشخاص والجدولة.
class ContactsSettingsPage extends ConsumerWidget {
  const ContactsSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(appDataProvider);
    final cfg = data.contacts;
    final ctrl = ref.read(appDataProvider.notifier);
    final today = ref.watch(todayProvider);
    final week = ref.watch(engineProvider).contactWeek(today);
    final weekCount = week.values.fold<int>(0, (a, l) => a + l.length);
    void set(ContactsConfig n) => ctrl.updateContacts(n);

    return SettingsPage(
      title: 'التواصل مع الناس',
      children: [
        const SizedBox(height: 8),
        SettingsGroup(
          children: [
            SettingsRow(
              icon: Icons.forum_outlined,
              title: 'التواصل مع الناس',
              subtitle: 'اقتراحات الاتصال والرسائل في «يومي»',
              toggle: cfg.enabled,
              onToggle: (v) => set(cfg.copyWith(enabled: v)),
            ),
          ],
        ),
        if (cfg.enabled) ...[
          const SizedBox(height: 12),
          SettingsGroup(
            children: [
              SettingsRow(
                icon: Icons.group_outlined,
                title: 'الأشخاص',
                value: _people(data.people.length),
                onTap: () => pushPage(context, const PeoplePage()),
              ),
              SettingsRow(
                icon: Icons.favorite_outline,
                title: 'مناسباتنا',
                subtitle: 'الذكرى والميلاد والزيارة والطلعات',
                onTap: () => pushPage(context, const OccasionsPage()),
              ),
              SettingsRow(
                icon: Icons.view_week_outlined,
                title: 'جدول الأسبوع',
                value: '${nums(weekCount)} تواصلات',
                onTap: () => pushPage(context, const ContactWeekPage()),
              ),
            ],
          ),
          SettingsGroup(
            title: 'الاقتراحات',
            children: [
              SettingsRow(
                icon: Icons.speed_outlined,
                title: 'أقصى عدد في اليوم',
                subtitle: 'اللي تكراره يومي ما يدخل في هذا الحد',
                value: nums(cfg.maxPerDay),
                onTap: () async {
                  final v = await pickOne<int>(
                    context,
                    title: 'أقصى عدد اقتراحات في اليوم',
                    values: const [1, 2, 3, 5],
                    label: (n) => nums(n),
                    selected: cfg.maxPerDay,
                  );
                  if (v != null) set(cfg.copyWith(maxPerDay: v));
                },
              ),
              SettingsRow(
                icon: Icons.checklist,
                title: 'يشمل',
                value: _coversLabel(cfg),
                onTap: () async {
                  final v = await editInSheet<ContactsConfig>(
                    context,
                    title: 'وش تشمل الاقتراحات؟',
                    initial: cfg,
                    builder: (ctx, v, change) => SettingsGroup(
                      children: [
                        SettingsRow(
                          icon: Icons.call_outlined,
                          title: 'تذكير بالاتصال',
                          toggle: v.calls,
                          onToggle: (x) => change(v.copyWith(calls: x)),
                        ),
                        SettingsRow(
                          icon: Icons.chat_outlined,
                          title: 'تذكير بالرسائل ومسوداتها',
                          toggle: v.messages,
                          onToggle: (x) => change(v.copyWith(messages: x)),
                        ),
                        SettingsRow(
                          icon: Icons.celebration_outlined,
                          title: 'المناسبات والتهاني',
                          toggle: v.occasions,
                          onToggle: (x) => change(v.copyWith(occasions: x)),
                        ),
                        SettingsRow(
                          icon: Icons.redeem_outlined,
                          title: 'أفكار الهدايا حسب الميزانية',
                          toggle: v.gifts,
                          onToggle: (x) => change(v.copyWith(gifts: x)),
                        ),
                      ],
                    ),
                  );
                  if (v != null) set(v);
                },
              ),
            ],
          ),
          _SchedulingGroup(cfg: cfg),
        ],
      ],
    );
  }
}

/// «الاتصال، الرسائل، المناسبات»: المشمول في الاقتراحات.
String _coversLabel(ContactsConfig c) {
  final on = [
    if (c.calls) 'الاتصال',
    if (c.messages) 'الرسائل',
    if (c.occasions) 'المناسبات',
    if (c.gifts) 'الهدايا',
  ];
  return on.length == 4
      ? 'الكل'
      : on.isEmpty
      ? 'ولا شي'
      : on.join('، ');
}

class _SchedulingGroup extends ConsumerWidget {
  const _SchedulingGroup({required this.cfg, this.withVisits = false});
  final ContactsConfig cfg;
  final bool withVisits;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctrl = ref.read(appDataProvider.notifier);
    return SettingsGroup(
      title: withVisits ? 'كيف نختار الوقت' : 'الجدولة',
      children: [
        SettingsRow(
          icon: Icons.schedule,
          title: 'وقت الاقتراحات',
          value: 'المساء ${fmtRange(cfg.windowStart, cfg.windowEnd)}',
          onTap: () async {
            final a = await pickTime(
              context,
              initial: cfg.windowStart,
              title: 'من',
            );
            if (a == null || !context.mounted) return;
            final b = await pickTime(
              context,
              initial: cfg.windowEnd,
              title: 'إلى',
            );
            if (b == null || b <= a) return;
            await ctrl.updateContacts(
              cfg.copyWith(windowStart: a, windowEnd: b),
            );
          },
        ),
        SettingsRow(
          icon: Icons.work_outline,
          title: 'الرسائل وقت الدوام',
          subtitle:
              'رسالة قصيرة في الاستراحة أو بين المهام. المكالمات بعد الدوام.',
          toggle: cfg.messagesAtWork,
          onToggle: (v) => ctrl.updateContacts(cfg.copyWith(messagesAtWork: v)),
        ),
        SettingsRow(
          icon: Icons.event_busy_outlined,
          title: 'أيام بدون اقتراحات',
          value: cfg.excludedDays.isEmpty
              ? 'ولا يوم'
              : weekdaysLabel(cfg.excludedDays),
          onTap: () async {
            final v = await editInSheet<Set<int>>(
              context,
              title: 'أيام بدون اقتراحات',
              initial: {...cfg.excludedDays},
              builder: (ctx, v, set) =>
                  WeekdayPicker(selected: v, onChanged: set),
            );
            if (v != null) {
              await ctrl.updateContacts(cfg.copyWith(excludedDays: v));
            }
          },
        ),
        if (withVisits)
          SettingsRow(
            icon: Icons.weekend_outlined,
            title: 'الزيارات في الإجازة فقط',
            toggle: cfg.visitsWeekendOnly,
            onToggle: (v) =>
                ctrl.updateContacts(cfg.copyWith(visitsWeekendOnly: v)),
          ),
      ],
    );
  }
}

/// قائمة الأشخاص مع البحث.
class PeoplePage extends ConsumerStatefulWidget {
  const PeoplePage({super.key});
  @override
  ConsumerState<PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends ConsumerState<PeoplePage> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final data = ref.watch(appDataProvider);
    final today = ref.watch(todayProvider);
    final q = _q.text.trim();
    final list =
        data.people.where((p) => q.isEmpty || p.name.contains(q)).toList()
          ..sort((a, b) {
            if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
            return a.name.compareTo(b.name);
          });
    String last(Person p) {
      Day? d;
      for (final l in data.logs.values) {
        if (l.itemKey == p.itemKey && l.status == ItemStatus.done) {
          if (d == null || l.date.isAfter(d)) d = l.date;
        }
      }
      if (d == null) return 'ما تواصلت بعد';
      final n = today.difference(d);
      return switch (n) {
        0 => 'اليوم',
        1 => 'أمس',
        _ => 'قبل ${nums(n)} ${n <= 10 ? 'أيام' : 'يومًا'}',
      };
    }

    return Scaffold(
      appBar: AppBar(title: const Text('الأشخاص')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          if (await withinFreeLimit(
                context,
                ref,
                FreeLimit.people,
                data.people.length,
              ) &&
              context.mounted) {
            openAddPeople(context);
          }
        },
        icon: const Icon(Icons.group_add_outlined),
        label: const Text('أضف أشخاص'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
          children: [
            TextField(
              controller: _q,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'ابحث بالاسم',
                prefixIcon: Icon(Icons.search, size: 20),
              ),
            ),
            const SizedBox(height: 12),
            if (data.people.isEmpty)
              EmptyArt(
                kind: EmptyArtKind.people,
                title: 'أضف شخص يهمك',
                body: 'ونذكرك تتواصل معه على راحتك، في وقت يناسبك كل أسبوع.',
                action: PillButton(
                  label: 'اختر من جهات الاتصال',
                  onPressed: () => openAddPeople(context),
                ),
              )
            else
              SettingsGroup(
                children: [
                  for (final p in list)
                    InkWell(
                      onTap: () => pushPage(context, PersonEditPage(person: p)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 18,
                              backgroundColor: c.accentSoft,
                              child: Text(
                                p.initial,
                                style: T.section.copyWith(color: c.accent),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    p.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: T.cardTitle,
                                  ),
                                  Text(
                                    nums(
                                      '${p.relation.label} · ${p.freqLabel} · ${last(p)}',
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: T.meta.copyWith(color: c.muted),
                                  ),
                                ],
                              ),
                            ),
                            if (p.pinned) const _PinBadge(),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _PinBadge extends StatelessWidget {
  const _PinBadge();
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: c.accentSoft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.push_pin_outlined, size: 14, color: c.accent),
          const SizedBox(width: 4),
          Text('مثبّت', style: T.micro.copyWith(color: c.accent)),
        ],
      ),
    );
  }
}

/// إضافة شخص أو تعديله. نحفظ الاسم والرقم فقط.
class PersonEditPage extends ConsumerStatefulWidget {
  const PersonEditPage({super.key, this.person});
  final Person? person;
  @override
  ConsumerState<PersonEditPage> createState() => _PersonEditPageState();
}

class _PersonEditPageState extends ConsumerState<PersonEditPage> {
  late final _name = TextEditingController(text: widget.person?.name ?? '');
  late final _phone = TextEditingController(text: widget.person?.phone ?? '');
  late final _budget = TextEditingController(
    text: widget.person?.giftBudget?.toString() ?? '',
  );

  /// خطة التواصل (العلاقة والعدد والطرق والميزات) في نسخة قابلة للتعديل.
  late Person _plan =
      widget.person ??
      applyRelation(
        Person(id: newId(), name: '', addedAt: ref.read(todayProvider)),
        Relation.parent,
      );
  late bool _advanced = widget.person?.giftBudget != null;
  late List<Occasion> _occasions = [...?widget.person?.occasions];

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _budget.dispose();
    super.dispose();
  }

  /// منتقي النظام: المستخدم يختار شخصًا واحدًا، فننسخ اسمه ورقمه فقط.
  /// لا نقرأ دفتر العناوين ولا نطلب إذن جهات الاتصال على أندرويد.
  Future<void> _pickFromPhone() async {
    try {
      final picked = await FlutterNativeContactPicker().selectPhoneNumber();
      if (picked == null || !mounted) return;
      final phone =
          picked.selectedPhoneNumber ??
          ((picked.phoneNumbers?.isNotEmpty ?? false)
              ? picked.phoneNumbers!.first
              : null);
      setState(() {
        if ((picked.fullName ?? '').trim().isNotEmpty) {
          _name.text = picked.fullName!.trim();
        }
        if (phone != null) {
          _phone.text = phone.replaceAll(RegExp(r'[^0-9+ ]'), '').trim();
        }
      });
    } catch (_) {
      if (mounted) toast(context, 'ما قدرنا نفتح جهات الاتصال، اكتبه بنفسك');
    }
  }

  Future<void> _addOccasion(OccasionKind kind) async {
    final today = Day.fromDateTime(DateTime.now());
    final d = await pickDay(
      context,
      from: today,
      first: today.add(-365 * 100),
      last: today.add(365 * 5),
      title: kind.label,
    );
    if (d == null) return;
    setState(() {
      _occasions = [
        ..._occasions.where((o) => o.kind != kind),
        Occasion(
          kind: kind,
          month: d.month,
          day: d.day,
          year: kind == OccasionKind.wedding ? d.year : null,
        ),
      ];
    });
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      toast(context, 'اكتب الاسم');
      return;
    }
    final b = int.tryParse(_budget.text.trim());
    final p = _plan.copyWith(
      name: name,
      phone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
      occasions: _occasions,
      giftBudget: b,
      clearBudget: b == null,
    );
    await ref.read(appDataProvider.notifier).savePerson(p);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget label(String t) => Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(4, 18, 4, 8),
      child: Text(t, style: T.label.copyWith(color: c.muted)),
    );
    String occ(OccasionKind k) {
      final o = _occasions.where((o) => o.kind == k).firstOrNull;
      if (o == null) return 'أضف';
      return nums('${o.day}/${o.month}${o.year == null ? '' : '/${o.year}'}');
    }

    return FormPage(
      title: widget.person == null ? 'أضف شخصًا' : 'تعديل',
      saveLabel: 'احفظ',
      onSave: _save,
      actions: [
        if (widget.person != null)
          IconButton(
            tooltip: 'احذف',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              await ref
                  .read(appDataProvider.notifier)
                  .deletePerson(widget.person!.id);
              if (context.mounted) Navigator.pop(context);
            },
          ),
      ],
      children: [
        Text(
          'نحفظ الاسم والرقم فقط، على جهازك.',
          style: T.meta.copyWith(color: c.muted),
        ),
        const SizedBox(height: 12),
        PillButton(
          label: 'اختر من جهات الاتصال',
          icon: Icons.contacts_outlined,
          soft: true,
          expand: true,
          onPressed: _pickFromPhone,
        ),
        label('الاسم'),
        TextField(
          controller: _name,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(hintText: 'مثل: خالد'),
        ),
        label('الجوال'),
        TextField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          textDirection: TextDirection.ltr,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]')),
          ],
          decoration: const InputDecoration(hintText: '+966 5x xxx xxxx'),
        ),
        ContactPlanFields(
          person: _plan.copyWith(
            name: _name.text.trim(),
            occasions: _occasions,
          ),
          onChanged: (v) => setState(() => _plan = v),
          onPickDate: _addOccasion,
        ),
        const SizedBox(height: 8),
        InkWell(
          borderRadius: BorderRadius.circular(R.sm),
          onTap: () => setState(() => _advanced = !_advanced),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: Row(
              children: [
                Icon(Icons.tune, size: 18, color: c.accent),
                const SizedBox(width: 6),
                Text(
                  'المناسبات والهدايا',
                  style: T.label.copyWith(color: c.accent),
                ),
                Icon(
                  _advanced ? Icons.expand_less : Icons.expand_more,
                  color: c.accent,
                ),
              ],
            ),
          ),
        ),
        if (_advanced)
          SettingsGroup(
            title: 'مناسباته',
            children: [
              SettingsRow(
                icon: Icons.cake_outlined,
                title: 'عيد الميلاد',
                value: occ(OccasionKind.birthday),
                onTap: () => _addOccasion(OccasionKind.birthday),
              ),
              SettingsRow(
                icon: Icons.celebration_outlined,
                title: 'زواجه (تهنئة مرة وحدة)',
                value: occ(OccasionKind.wedding),
                onTap: () => _addOccasion(OccasionKind.wedding),
              ),
              if (_plan.relation.spouse)
                SettingsRow(
                  icon: Icons.favorite_outline,
                  title: 'ذكرى زواجنا',
                  value: occ(OccasionKind.anniversary),
                  onTap: () => _addOccasion(OccasionKind.anniversary),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    const IconSquare(Icons.redeem_outlined, size: 32),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'ميزانية الهدية',
                        style: T.body.copyWith(fontWeight: FontWeight.w500),
                      ),
                    ),
                    SizedBox(
                      width: 110,
                      child: TextField(
                        controller: _budget,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(suffixText: 'ر.س'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// جدول التواصل هذا الأسبوع: يوم بيوم.
class ContactWeekPage extends ConsumerWidget {
  const ContactWeekPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final engine = ref.watch(engineProvider);
    final cfg = ref.watch(appDataProvider.select((d) => d.contacts));
    final ws = today.weekStart;
    final rows = <Widget>[];
    var total = 0;
    for (var k = 0; k < 7; k++) {
      final d = ws.add(k);
      final plan = engine.day(d);
      final items = plan.items
          .where((i) => i.kind == ItemKind.contact)
          .toList();
      total += items.length;
      final workMins = plan.items
          .where((i) => i.kind == ItemKind.work)
          .fold<int>(0, (a, i) => a + i.duration);
      rows.add(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 72,
                child: Text(
                  arabicWeekdays[d.weekday]!,
                  style: T.body.copyWith(
                    fontWeight: d == today ? FontWeight.w600 : FontWeight.w500,
                    color: d == today ? c.accent : c.ink,
                  ),
                ),
              ),
              Expanded(
                child: items.isEmpty
                    ? Text(
                        workMins >= 8 * 60
                            ? 'لا شيء · يوم دوام طويل'
                            : 'لا شيء',
                        style: T.meta.copyWith(color: c.muted),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final i in items)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          i.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: T.cardTitle.copyWith(
                                            fontSize: 14,
                                            color: i.isDoneLike
                                                ? c.muted
                                                : c.ink,
                                          ),
                                        ),
                                        Text(
                                          fmtTime(i.start),
                                          style: T.meta.copyWith(
                                            color: c.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (ref
                                          .read(appDataProvider)
                                          .people
                                          .where((p) => p.id == i.personId)
                                          .firstOrNull
                                          ?.pinned ==
                                      true)
                                    const _PinBadge(),
                                ],
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      );
    }
    return SettingsPage(
      title: 'جدول التواصل',
      children: [
        Text(
          'هذا الأسبوع · ${nums(total)} تواصلات في فراغك',
          style: T.meta.copyWith(color: c.muted),
        ),
        const SizedBox(height: 8),
        SettingsGroup(children: rows),
        _SchedulingGroup(cfg: cfg, withVisits: true),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(46),
            shape: const StadiumBorder(),
            side: BorderSide(color: c.line),
            foregroundColor: c.ink,
            backgroundColor: c.card,
          ),
          onPressed: () async {
            await ref.read(appDataProvider.notifier).resetContactWeek(today);
            if (context.mounted) toast(context, 'وزّعنا الأسبوع من جديد');
          },
          icon: const Icon(Icons.auto_fix_high, size: 18),
          label: const Text('أعد توزيع الأسبوع'),
        ),
      ],
    );
  }
}

/// «مناسباتنا»: المناسبات القريبة من الأشخاص المضافين، وما يتكرر كل أسبوع.
class OccasionsPage extends ConsumerWidget {
  const OccasionsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final data = ref.watch(appDataProvider);
    final today = ref.watch(todayProvider);
    final soon = <(int, Person, Occasion)>[];
    for (final p in data.people) {
      for (final o in p.occasions) {
        for (var i = 0; i <= 120; i++) {
          if (o.on(today.add(i))) {
            soon.add((i, p, o));
            break;
          }
        }
      }
    }
    soon.sort((a, b) => a.$1.compareTo(b.$1));
    String title(Person p, Occasion o) => switch (o.kind) {
      OccasionKind.anniversary => 'ذكرى زواجنا',
      OccasionKind.birthday => 'ميلاد ${p.name}',
      OccasionKind.wedding => 'زواج ${p.name}',
      OccasionKind.other => 'مناسبة ${p.name}',
    };
    final weekly = <(IconData, String, String)>[
      for (final p in data.people)
        if (p.visitDay != null)
          (
            Icons.home_outlined,
            'زيارة ${p.name}',
            '${arabicWeekdays[p.visitDay]} بعد العصر · ثابتة',
          ),
      for (final p in data.people.where((p) => p.relation.spouse)) ...[
        if (p.features.contains('usTime'))
          (
            Icons.local_cafe_outlined,
            'وقت لنا',
            'اقتراح · الخميس مساءً · مع ${p.name}',
          ),
        if (p.features.contains('kindMsg'))
          (
            Icons.edit_note,
            'رسالة لطيفة إلى ${p.name}',
            'مرة بالأسبوع · مسودة جاهزة يوم الاثنين',
          ),
        if (p.features.contains('loveTouch'))
          (
            Icons.local_florist_outlined,
            'لفتة حب ل${p.name}',
            'الأحد في طريقك للبيت · الأربعاء اتصال أو ورقة',
          ),
      ],
      for (final o in data.contacts.outings.where((o) => o.enabled))
        (
          Icons.family_restroom,
          o.kind.label,
          '${o.suggested ? 'اقتراح' : 'ثابتة'} · ${o.frequencyLabel}',
        ),
    ];
    return SettingsPage(
      title: 'مناسباتنا',
      children: [
        Text(
          'من الأشخاص اللي أضفتهم. نحفظها على جوالك فقط.',
          style: T.meta.copyWith(color: c.muted),
        ),
        SettingsGroup(
          title: 'مناسبات جاية',
          children: [
            for (final o in upcomingOccasions(data, today))
              SettingsRow(
                icon: o.type.icon,
                title: o.o.title,
                subtitle: [
                  nums(fmtDayLong(o.o.date)),
                  if (o.o.start != null) fmtTime(o.o.start!),
                  if (o.place.isNotEmpty) o.place,
                ].join(' · '),
                value: o.o.date == today
                    ? 'اليوم'
                    : nums('بعد ${o.o.date.difference(today)} يوم'),
                onTap: () => openOccasionPage(context, edit: o),
              ),
            SettingsRow(
              icon: Icons.add,
              title: 'أضف مناسبة',
              subtitle: 'زواج، تخرّج، مولود، زيارة، عزاء…',
              onTap: () => openOccasionPage(context),
            ),
          ],
        ),
        SettingsGroup(
          title: 'قريبًا',
          children: [
            if (soon.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'ما فيه مناسبات خلال 4 شهور. أضف التواريخ من صفحة الشخص.',
                  style: T.meta.copyWith(color: c.muted),
                ),
              ),
            for (final (i, p, o) in soon)
              SettingsRow(
                icon: o.kind == OccasionKind.anniversary
                    ? Icons.favorite_outline
                    : Icons.cake_outlined,
                title: title(p, o),
                subtitle: nums(
                  '${o.day} ${arabicMonths[o.month - 1]}'
                  '${o.kind == OccasionKind.anniversary ? ' · نذكّرك قبلها بأسبوع' : ''}',
                ),
                value: i == 0 ? 'اليوم' : nums('بعد $i يوم'),
                onTap: () => pushPage(context, PersonEditPage(person: p)),
              ),
          ],
        ),
        if (weekly.isNotEmpty)
          SettingsGroup(
            title: 'كل أسبوع',
            children: [
              for (final (ic, t, s) in weekly)
                SettingsRow(icon: ic, title: t, subtitle: s),
            ],
          ),
      ],
    );
  }
}
