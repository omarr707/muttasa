import 'package:flutter/material.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/setting_row.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

/// يطبّق افتراضات العلاقة على الشخص: العدد والطرق وميزات العائلة.
Person applyRelation(Person p, Relation r) {
  final def = relationDefaults(r).$1;
  final weights = relationWeights(r);
  final feats = {
    for (final f in familyFeatures(r))
      if (f.$4) f.$1,
  };
  return p.copyWith(
    relation: r,
    // نحافظ على العدد (كل أسبوعين للأصحاب والأقارب)، واليومي يصير أسبوعي.
    freq: def.unit == EveryUnit.day
        ? const ContactEvery(1, EveryUnit.week)
        : ContactEvery(def.n, def.unit),
    times: relationTimes(r),
    ways: {
      for (final w in ContactWay.values)
        if ((weights[w] ?? 0) > 0) w,
    },
    autoSplit: true,
    split: const {},
    features: feats,
    visitDay: feats.contains('visit') ? DateTime.friday : null,
    clearVisitDay: !feats.contains('visit'),
  );
}

/// تفعيل ميزة عائلية أو إطفاؤها، مع أثرها على خطة التواصل.
Person toggleFeature(Person p, String key, bool on) {
  final f = {...p.features};
  on ? f.add(key) : f.remove(key);
  var out = p.copyWith(features: f);
  if (key == 'visit') {
    out = on
        ? out.copyWith(
            visitDay: p.visitDay ?? DateTime.friday,
            ways: {...p.waysOrLegacy, ContactWay.visit},
          )
        : out.copyWith(clearVisitDay: true);
  }
  if (key == 'dailyCall') {
    out = on
        ? out.copyWith(
            times: 7,
            freq: const ContactEvery(1, EveryUnit.week),
            autoSplit: true,
          )
        : out.copyWith(times: relationTimes(p.relation));
  }
  return out;
}

Color wayColor(MColors c, ContactWay w) => switch (w) {
  ContactWay.call => c.accent,
  ContactWay.message => c.water,
  ContactWay.visit => c.good,
};

IconData wayIcon(ContactWay w) => switch (w) {
  ContactWay.call => Icons.call_outlined,
  ContactWay.message => Icons.chat_outlined,
  ContactWay.visit => Icons.home_outlined,
};

/// خطة التواصل مع شخص: العلاقة، العدد، الطرق، التوزيع، الزيارة الثابتة،
/// وميزات العائلة. تعدّل نسخة من [person] وتعيدها في [onChanged].
class ContactPlanFields extends StatelessWidget {
  const ContactPlanFields({
    super.key,
    required this.person,
    required this.onChanged,
    this.onPickDate,
  });
  final Person person;
  final ValueChanged<Person> onChanged;

  /// لاختيار تاريخ مناسبة (ذكرى الزواج، عيد الميلاد).
  final Future<void> Function(OccasionKind)? onPickDate;

  @override
  Widget build(BuildContext context) {
    final p = person;
    final r = p.relation;
    final ways = p.waysOrLegacy;
    final dist = p.distribution;
    final feats = familyFeatures(r);
    String occ(OccasionKind k) {
      final o = p.occasions.where((o) => o.kind == k).firstOrNull;
      if (o == null) return 'أضف التاريخ';
      return nums('${o.day}/${o.month}');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        SettingGroup(
          children: [
            SettingRow(
              label: 'وش يكون لك؟',
              value: r.chip,
              onTap: () async {
                final x = await pickOne<Relation>(
                  context,
                  title: 'وش يكون لك؟',
                  values: Relation.values,
                  label: (x) => x.chip,
                  selected: r,
                );
                if (x != null && x != r) onChanged(applyRelation(p, x));
              },
            ),
            if (feats.isNotEmpty)
              SettingRow(
                label: 'يتفعّل معه',
                value: _featsLabel(p, feats),
                onTap: () async {
                  final x = await editInSheet<Person>(
                    context,
                    title: 'يتفعّل مع ${p.name.isEmpty ? 'الشخص' : p.name}',
                    initial: p,
                    builder: (ctx, v, set) => SettingsGroup(
                      children: [
                        for (final f in feats)
                          SettingsRow(
                            icon: _featIcon(f.$1),
                            title: f.$2,
                            subtitle: f.$3,
                            toggle: v.features.contains(f.$1),
                            onToggle: (on) => set(toggleFeature(v, f.$1, on)),
                          ),
                      ],
                    ),
                  );
                  if (x != null) onChanged(x);
                },
              ),
            if (onPickDate != null)
              for (final (key, kind, label) in const [
                ('anniversary', OccasionKind.anniversary, 'تاريخ الزواج'),
                ('birthday', OccasionKind.birthday, 'تاريخ الميلاد'),
              ])
                if (feats.any((f) => f.$1 == key) && p.features.contains(key))
                  SettingRow(
                    label: label,
                    value: occ(kind),
                    onTap: () => onPickDate!(kind),
                  ),
            if (!(r.household && p.times <= 0)) ...[
              SettingRow(
                label: 'كم مرة تتواصل؟',
                value: timesLabel(p),
                onTap: () => _editTimes(context),
              ),
              SettingRow(
                label: 'الطريقة',
                value: [
                  for (final w in ContactWay.values)
                    if (ways.contains(w)) w.label,
                ].join('، '),
                onTap: () => _editWays(context),
              ),
              SettingRow(
                label: 'التوزيع',
                value: p.autoSplit ? 'نوزّعها لك' : 'بنفسك',
                hint: _distLabel(dist),
                onTap: () => _editSplit(context),
              ),
              if (ways.contains(ContactWay.visit))
                SettingRow(
                  label: 'زيارة ثابتة',
                  value: p.visitDay == null
                      ? 'بدون'
                      : 'كل ${arabicWeekdays[p.visitDay]}',
                  hint: p.visitDay == null ? null : 'محسوبة من العدد',
                  onTap: () async {
                    final d = await pickOne<int>(
                      context,
                      title: 'زيارة ثابتة كل أسبوع',
                      subtitle: 'محسوبة من العدد، والباقي يتوزّع حولها',
                      values: [0, ...weekOrder],
                      label: (d) => d == 0 ? 'بدون' : arabicWeekdays[d]!,
                      selected: p.visitDay ?? 0,
                    );
                    if (d == null) return;
                    onChanged(
                      d == 0
                          ? p.copyWith(
                              clearVisitDay: true,
                              features: {...p.features}..remove('visit'),
                            )
                          : p.copyWith(visitDay: d),
                    );
                  },
                ),
            ],
          ],
        ),
        if (r.household && p.times <= 0) ...[
          const SizedBox(height: 10),
          _Note(
            icon: Icons.home_outlined,
            text:
                'ما نقترح «اتصل» لأنه معك في البيت. تقدر تضيف تواصل دوري لو تبغى.',
            action: 'أضف',
            onAction: () => onChanged(p.copyWith(times: 1)),
          ),
        ] else ...[
          const SizedBox(height: 10),
          const _Note(
            icon: Icons.info_outline,
            text:
                'ما نكرر نفس الطريقة مرتين ورا بعض إذا فيه بديل. والزيارة تجي في الإجازة، وتقدر تبدّل الطريقة من البطاقة نفسها.',
          ),
        ],
      ],
    );
  }

  static String timesLabel(Person p) {
    final per = p.freq.unit == EveryUnit.month ? 'كل شهر' : 'كل أسبوع';
    return p.times == 1
        ? 'مرة $per'
        : '${countOf(p.times, 'مرة', 'مرات', two: 'مرتين')} $per';
  }

  static String _featsLabel(
    Person p,
    List<(String, String, String, bool)> feats,
  ) {
    final on = [
      for (final f in feats)
        if (p.features.contains(f.$1)) f.$2,
    ];
    return on.isEmpty
        ? 'ولا شي'
        : on.length <= 2
        ? on.join('، ')
        : nums('${on.length} من ${feats.length}');
  }

  static String _distLabel(Map<ContactWay, int> dist) => nums(
    [
      for (final w in ContactWay.values)
        if ((dist[w] ?? 0) > 0) '${w.label} ${dist[w]}',
    ].join(' · '),
  );

  /// «كم مرة؟»: العدد، وكل أسبوع أو كل شهر.
  Future<void> _editTimes(BuildContext context) async {
    final x = await editInSheet<Person>(
      context,
      title:
          'كم مرة تتواصل مع${person.name.isEmpty ? 'ه' : ' ${person.name}'}؟',
      initial: person,
      builder: (ctx, p, onChanged) {
        final c = ctx.c;
        final monthly = p.freq.unit == EveryUnit.month;
        final maxTimes = monthly ? 30 : 14;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: c.sunk,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              _Step(
                icon: Icons.remove,
                label: 'أقل',
                onTap: p.times > 1
                    ? () => onChanged(_setTimes(p, p.times - 1))
                    : null,
              ),
              SizedBox(
                width: 34,
                child: Text(
                  nums(p.times),
                  textAlign: TextAlign.center,
                  style: T.section.copyWith(fontSize: 15),
                ),
              ),
              _Step(
                icon: Icons.add,
                label: 'أكثر',
                onTap: p.times < maxTimes
                    ? () => onChanged(_setTimes(p, p.times + 1))
                    : null,
              ),
              const SizedBox(width: 8),
              Text(
                p.times <= 10 && p.times > 2 ? 'مرات كل' : 'مرة كل',
                style: T.label.copyWith(fontSize: 13),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Segmented<EveryUnit>(
                  values: const [EveryUnit.week, EveryUnit.month],
                  labels: const ['أسبوع', 'شهر'],
                  selected: monthly ? EveryUnit.month : EveryUnit.week,
                  onChanged: (u) => onChanged(
                    p.copyWith(
                      freq: ContactEvery(1, u),
                      times: u == EveryUnit.week
                          ? p.times.clamp(1, 14)
                          : p.times,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
    if (x != null) onChanged(x);
  }

  Future<void> _editWays(BuildContext context) async {
    final x = await editInSheet<Person>(
      context,
      title: 'الطرق المتاحة',
      subtitle: 'اختر وحدة أو أكثر',
      initial: person,
      builder: (ctx, p, onChanged) {
        final ways = p.waysOrLegacy;
        return Row(
          children: [
            for (final w in ContactWay.values) ...[
              if (w != ContactWay.call) const SizedBox(width: 6),
              Expanded(
                child: _WayChip(
                  way: w,
                  on: ways.contains(w),
                  onTap: () {
                    final s = {...ways};
                    if (s.contains(w)) {
                      if (s.length == 1) return;
                      s.remove(w);
                    } else {
                      s.add(w);
                    }
                    var np = p.copyWith(ways: s);
                    if (!s.contains(ContactWay.visit)) {
                      np = np.copyWith(
                        clearVisitDay: true,
                        features: {...p.features}..remove('visit'),
                      );
                    }
                    onChanged(np);
                  },
                ),
              ),
            ],
          ],
        );
      },
    );
    if (x != null) onChanged(x);
  }

  /// «التوزيع»: نوزّعها لك أو بنفسك، وترتيب الدورة تحتها.
  Future<void> _editSplit(BuildContext context) async {
    final x = await editInSheet<Person>(
      context,
      title: 'توزيع التواصل',
      initial: person,
      builder: (ctx, p, onChanged) {
        final c = ctx.c;
        final r = p.relation;
        final ways = p.waysOrLegacy;
        final dist = p.distribution;
        final monthly = p.freq.unit == EveryUnit.month;
        final total = dist.values.fold<int>(0, (a, b) => a + b);
        final pattern = wayPattern(dist);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 16, bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'التوزيع',
                      style: T.label.copyWith(color: c.muted),
                    ),
                  ),
                  SizedBox(
                    width: 170,
                    child: Segmented<bool>(
                      values: const [true, false],
                      labels: const ['وزّع لي', 'بنفسي'],
                      selected: p.autoSplit,
                      onChanged: (v) => onChanged(
                        v
                            ? p.copyWith(autoSplit: true)
                            : p.copyWith(autoSplit: false, split: dist),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            _DistBar(dist: dist),
            if (!p.autoSplit)
              for (final w in ways.where(
                (w) => !(w == ContactWay.visit && p.visitDay != null),
              ))
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      Icon(wayIcon(w), size: 18, color: wayColor(c, w)),
                      const SizedBox(width: 6),
                      Expanded(child: Text(w.label, style: T.label)),
                      _Step(
                        icon: Icons.remove,
                        label: 'أقل',
                        onTap: (dist[w] ?? 0) > 0
                            ? () => onChanged(_manual(p, dist, w, -1))
                            : null,
                      ),
                      SizedBox(
                        width: 30,
                        child: Text(
                          nums(dist[w] ?? 0),
                          textAlign: TextAlign.center,
                          style: T.section.copyWith(fontSize: 14),
                        ),
                      ),
                      _Step(
                        icon: Icons.add,
                        label: 'أكثر',
                        onTap: () => onChanged(_manual(p, dist, w, 1)),
                      ),
                    ],
                  ),
                ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  p.autoSplit ? Icons.auto_awesome : Icons.tune,
                  size: 16,
                  color: c.accent,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    nums(
                      p.autoSplit
                          ? 'مع ${r.label} ${_heavy(r)}.'
                                '${!monthly && r != Relation.colleague ? ' الزيارة بحد أقصى مرتين بالأسبوع.' : ''}'
                          : 'العدد صار ${p.times} من مجموع الطرق.',
                    ),
                    style: T.meta.copyWith(color: c.ink2),
                  ),
                ),
              ],
            ),
            if (total > 1) ...[
              const FieldLabel('ترتيب الدورة'),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    if (p.visitDay != null)
                      const _SeqTile(way: ContactWay.visit, sub: 'ثابتة'),
                    for (final w in pattern.take(8)) _SeqTile(way: w),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
    if (x != null) onChanged(x);
  }

  static Person _setTimes(Person p, int n) {
    if (p.autoSplit) return p.copyWith(times: n);
    return p.copyWith(times: n, autoSplit: true);
  }

  static Person _manual(
    Person p,
    Map<ContactWay, int> dist,
    ContactWay w,
    int d,
  ) {
    final m = {...dist};
    m[w] = ((m[w] ?? 0) + d).clamp(0, 30);
    final sum = m.values.fold<int>(0, (a, b) => a + b) + p.lockedVisits;
    return p.copyWith(autoSplit: false, split: m, times: sum.clamp(0, 60));
  }

  static String _heavy(Relation r) => switch (r) {
    Relation.parent || Relation.neighbor => 'تكثر الزيارات',
    Relation.family || Relation.sibling => 'تكثر الاتصالات',
    _ => 'تكثر الرسائل',
  };

  static IconData _featIcon(String k) => switch (k) {
    'anniversary' => Icons.favorite_outline,
    'usTime' => Icons.local_cafe_outlined,
    'kindMsg' => Icons.edit_note,
    'loveTouch' => Icons.local_florist_outlined,
    'outing' => Icons.family_restroom,
    'birthday' => Icons.cake_outlined,
    'visit' => Icons.home_outlined,
    'dailyCall' => Icons.call_outlined,
    _ => Icons.star_outline,
  };
}

class _DistBar extends StatelessWidget {
  const _DistBar({required this.dist});
  final Map<ContactWay, int> dist;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final parts = [
      for (final w in ContactWay.values)
        if ((dist[w] ?? 0) > 0) w,
    ];
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        height: 30,
        child: parts.isEmpty
            ? Container(
                color: c.sunk,
                alignment: Alignment.center,
                child: Text(
                  'اختر طريقة',
                  style: T.micro.copyWith(color: c.muted),
                ),
              )
            : Row(
                children: [
                  for (var i = 0; i < parts.length; i++) ...[
                    if (i > 0) const SizedBox(width: 2),
                    Expanded(
                      flex: dist[parts[i]]!,
                      child: Container(
                        color: wayColor(c, parts[i]),
                        alignment: Alignment.center,
                        child: Text(
                          nums('${parts[i].label} ${dist[parts[i]]}'),
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          style: T.micro.copyWith(color: c.onAccent),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}

class _WayChip extends StatelessWidget {
  const _WayChip({required this.way, required this.on, required this.onTap});
  final ContactWay way;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: on ? c.accentSoft : c.sunk,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(999),
          side: BorderSide(color: on ? c.accent : Colors.transparent),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: SizedBox(
            height: 38,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(wayIcon(way), size: 17, color: on ? c.accent : c.ink2),
                const SizedBox(width: 5),
                Text(
                  way.label,
                  style: T.label.copyWith(
                    fontSize: 12.5,
                    color: on ? c.accent : c.ink2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SeqTile extends StatelessWidget {
  const _SeqTile({required this.way, this.sub});
  final ContactWay way;
  final String? sub;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      width: 62,
      margin: const EdgeInsetsDirectional.only(end: 6),
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      decoration: BoxDecoration(
        color: c.sunk,
        borderRadius: BorderRadius.circular(12),
        border: sub != null ? Border.all(color: c.good) : null,
      ),
      child: Column(
        children: [
          Icon(wayIcon(way), size: 18, color: wayColor(c, way)),
          Text(way.label, style: T.micro.copyWith(color: c.ink)),
          if (sub != null) Text(sub!, style: T.micro.copyWith(color: c.muted)),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.icon, required this.label, this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: c.card,
        shape: CircleBorder(side: BorderSide(color: c.line)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 32,
            height: 32,
            child: Icon(icon, size: 18, color: onTap == null ? c.line : c.ink),
          ),
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({
    required this.icon,
    required this.text,
    this.action,
    this.onAction,
  });
  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: c.sunk,
        borderRadius: BorderRadius.circular(R.md),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: c.muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: T.meta.copyWith(color: c.ink2)),
          ),
          if (action != null) SmallButton(label: action!, onTap: onAction),
        ],
      ),
    );
  }
}
