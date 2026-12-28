import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../core/setting_row.dart';
import '../../state/providers.dart';
import '../day/add_sheet.dart' show showAppointmentForm;
import 'settings_screen.dart' show SettingsPage;

/// ملخص سطر الإعدادات: «الأصحاب كل أسبوعين · العائلة أسبوعيًا».
String outingsSummary(ContactsConfig c) {
  final on = [
    for (final k in OutingKind.values)
      if (c.outing(k).enabled) '${_short(k)} ${c.outing(k).frequencyLabel}',
  ];
  return on.isEmpty ? 'متوقفة' : on.join(' · ');
}

String _short(OutingKind k) => switch (k) {
  OutingKind.friends => 'الأصحاب',
  OutingKind.family => 'العائلة',
  OutingKind.shopping => 'التسوق',
  OutingKind.leisure => 'الترفيه',
  OutingKind.cafe => 'المقهى',
};

IconData outingIcon(OutingKind k) => switch (k) {
  OutingKind.friends => Icons.groups_outlined,
  OutingKind.family => Icons.family_restroom,
  OutingKind.shopping => Icons.shopping_bag_outlined,
  OutingKind.leisure => Icons.movie_outlined,
  OutingKind.cafe => Icons.local_cafe_outlined,
};

String _every(int w) => switch (w) {
  1 => 'كل أسبوع',
  2 => 'كل أسبوعين',
  _ => 'كل شهر',
};

/// الطلعات: تبويبان، خرجة الأصحاب وطلعة العائلة. كل واحدة بأيامها وفترتها
/// ومدتها وتكرارها، ثابتة أو مقترحة، ومع مين.
class OutingsPage extends ConsumerStatefulWidget {
  const OutingsPage({super.key});
  @override
  ConsumerState<OutingsPage> createState() => _OutingsPageState();
}

class _OutingsPageState extends ConsumerState<OutingsPage> {
  OutingKind _tab = OutingKind.friends;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final cfg = ref.watch(appDataProvider.select((d) => d.contacts));
    final people = ref.watch(appDataProvider.select((d) => d.people));
    final o = cfg.outing(_tab);
    final ctrl = ref.read(appDataProvider.notifier);
    void set(OutingConfig n) => ctrl.updateContacts(cfg.withOuting(n));
    Widget label(String t) => Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(4, 18, 4, 8),
      child: Text(t, style: T.label.copyWith(color: c.muted)),
    );

    return SettingsPage(
      title: 'الطلعات',
      children: [
        Text(
          'اقتراحات تدخل وقتك الفاضي، وأنت تعتمدها أو تأجلها.',
          style: T.meta.copyWith(color: c.muted),
        ),
        const SizedBox(height: 8),
        SettingsGroup(
          children: [
            SettingsRow(
              icon: Icons.category_outlined,
              title: 'نوع الطلعة',
              value: _tab.label,
              onTap: () async {
                final k = await pickOne<OutingKind>(
                  context,
                  title: 'نوع الطلعة',
                  subtitle: 'كل نوع له إعداده',
                  values: OutingKind.values,
                  label: (k) =>
                      cfg.outing(k).enabled ? '${k.label} ✓' : k.label,
                  selected: _tab,
                );
                if (k != null) setState(() => _tab = k);
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        SettingsGroup(
          children: [
            SettingsRow(
              icon: outingIcon(_tab),
              title: _tab.label,
              subtitle: 'نحجز لها وقتًا في يومك حسب إعدادك',
              toggle: o.enabled,
              onToggle: (v) => set(o.copyWith(enabled: v)),
            ),
            SettingsRow(
              icon: Icons.event_outlined,
              title: 'مرة وحدة بس',
              subtitle: 'تختار يومها ووقتها، وما تتكرر',
              onTap: () => showAppointmentForm(
                context,
                ref.read(todayProvider),
                title: _tab.label,
              ),
            ),
          ],
        ),
        if (o.enabled) ...[
          label('الأيام والفترة'),
          SettingsGroup(
            children: [
              SettingsRow(
                icon: Icons.calendar_today_outlined,
                title: 'الأيام',
                value: weekdaysLabel(o.days),
                onTap: () async {
                  final v = await pickWeekdays(context, initial: o.days);
                  if (v != null) set(o.copyWith(days: v));
                },
              ),
              SettingsRow(
                icon: Icons.schedule,
                title: 'من',
                value: fmtTime(o.windowStart),
                onTap: () async {
                  final t = await pickTime(
                    context,
                    initial: o.windowStart,
                    title: 'من',
                  );
                  if (t != null) set(o.copyWith(windowStart: t));
                },
              ),
              SettingsRow(
                icon: Icons.schedule,
                title: 'إلى',
                value: o.windowEnd <= o.windowStart
                    ? '${fmtTime(o.windowEnd)} (بعد نص الليل)'
                    : fmtTime(o.windowEnd),
                onTap: () async {
                  final t = await pickTime(
                    context,
                    initial: o.windowEnd,
                    title: 'إلى',
                  );
                  // بعد نص الليل لين 6 الصبح = سهرة.
                  if (t != null && (t > o.windowStart || t <= 6 * 60)) {
                    set(o.copyWith(windowEnd: t));
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          SettingsGroup(
            children: [
              SettingsRow(
                icon: Icons.timelapse,
                title: 'المدة',
                value: fmtDuration(o.duration),
                onTap: () async {
                  final v = await pickDurationRow(
                    context,
                    initial: o.duration,
                    options: const [60, 90, 120, 180, 240],
                  );
                  if (v != null) set(o.copyWith(duration: v));
                },
              ),
              SettingsRow(
                icon: Icons.repeat,
                title: 'كم مرة؟',
                value: _every(o.everyWeeks),
                onTap: () async {
                  final v = await pickOne<int>(
                    context,
                    title: 'كم مرة؟',
                    values: const [1, 2, 4],
                    label: _every,
                    selected: o.everyWeeks,
                  );
                  if (v != null) set(o.copyWith(everyWeeks: v));
                },
              ),
              SettingsRow(
                icon: Icons.push_pin_outlined,
                title: 'ثابتة أو مقترحة؟',
                value: o.suggested ? 'مقترحة' : 'ثابتة',
                onTap: () async {
                  final v = await pickOne<bool>(
                    context,
                    title: 'ثابتة أو مقترحة؟',
                    values: const [true, false],
                    label: (v) => v ? 'مقترحة' : 'ثابتة',
                    selected: o.suggested,
                  );
                  if (v != null) set(o.copyWith(suggested: v));
                },
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(4, 6, 4, 0),
            child: Text(
              o.suggested
                  ? 'تظهر «مقترحة» في يومك وتثبّتها بضغطة، أو تتركها.'
                  : 'تنحجز مباشرة في يومك.',
              style: T.meta.copyWith(color: c.muted),
            ),
          ),
          if ((o.windowEnd <= o.windowStart
                  ? o.windowEnd + minutesPerDay
                  : o.windowEnd) >
              ref.watch(engineProvider).bedtime)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(4, 8, 4, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.nights_stay_outlined, size: 16, color: c.muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      o.suggested
                          ? 'الفترة تعدّي موعد نومك. لو ثبّتها يومها، نحجزها كلها ونأخّر نومك لبعدها.'
                          : 'سهرة: نحجزها من بدايتها لآخرها، ونأخّر نومك لبعدها، وبكرة نأخّر صحيانك بنفس مدة نومك (قبل دوامك).',
                      style: T.meta.copyWith(color: c.muted),
                    ),
                  ),
                ],
              ),
            ),
          if (_tab == OutingKind.shopping) ...[
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(4, 8, 4, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.shopping_cart_outlined, size: 16, color: c.muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'هذي طلعة للسوق. قوائم المقاضي وميزانيتها في «حقيبتي › التسوّق».',
                      style: T.meta.copyWith(color: c.muted),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          if (people.isEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(4, 10, 4, 0),
              child: Text(
                'أضف أشخاصًا من روتيني › التواصل مع الناس، وتقدر تختارهم هنا.',
                style: T.meta.copyWith(color: c.muted),
              ),
            )
          else
            SettingsGroup(
              children: [
                SettingsRow(
                  icon: Icons.people_outline,
                  title: 'مع مين؟',
                  subtitle: 'إذا تمّت تنحسب تواصلًا معهم',
                  value: o.people.isEmpty
                      ? 'اختياري'
                      : [
                          for (final p in people)
                            if (o.people.contains(p.id)) p.name,
                        ].join('، '),
                  onTap: () async {
                    final v = await editInSheet<List<String>>(
                      context,
                      title: 'مع مين؟',
                      subtitle: 'إذا تمّت الطلعة تنحسب تواصلًا معهم',
                      initial: o.people,
                      builder: (ctx, sel, put) => ChoiceChips<String>(
                        values: [for (final p in people) p.id],
                        label: (id) =>
                            people.firstWhere((p) => p.id == id).name,
                        selected: sel.contains,
                        onSelected: (id) => put(
                          sel.contains(id)
                              ? sel.where((x) => x != id).toList()
                              : [...sel, id],
                        ),
                      ),
                    );
                    if (v != null) set(o.copyWith(people: v));
                  },
                ),
              ],
            ),
        ],
        const SizedBox(height: 24),
      ],
    );
  }
}
