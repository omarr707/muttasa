import 'package:flutter/material.dart';
import 'package:flutter_native_contact_picker/flutter_native_contact_picker.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart' show newId;

/// «كل كم تتواصل معه؟»: خمسة اختيارات جاهزة بشبكة ثابتة، و«عدد مخصص»
/// يفتح «كل N يوم/أسبوع/شهر».
class FreqPicker extends StatelessWidget {
  const FreqPicker({super.key, required this.value, required this.onChanged});
  final ContactEvery value;
  final ValueChanged<ContactEvery> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final custom = !value.isPreset;
    Widget tile(String label, bool on, VoidCallback onTap) => Semantics(
      button: true,
      selected: on,
      child: Material(
        color: on ? c.accentSoft : c.sunk,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: on ? c.accent : Colors.transparent),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(
            height: 42,
            child: Center(
              child: Text(
                label,
                maxLines: 1,
                style: T.label.copyWith(
                  fontSize: 12.5,
                  color: on ? c.accent : c.ink2,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final cells = [
      for (final p in ContactEvery.presets)
        tile(p.label, value == p, () => onChanged(p)),
      tile(
        'عدد مخصص',
        custom,
        () => onChanged(
          custom ? value : ContactEvery(value.n.clamp(3, 12), EveryUnit.day),
        ),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var r = 0; r < 2; r++)
          Padding(
            padding: EdgeInsets.only(top: r == 0 ? 0 : 6),
            child: Row(
              children: [
                for (var k = 0; k < 3; k++) ...[
                  if (k > 0) const SizedBox(width: 6),
                  Expanded(child: cells[r * 3 + k]),
                ],
              ],
            ),
          ),
        if (custom) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: c.sunk,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Text('كل', style: T.label.copyWith(fontSize: 13)),
                const SizedBox(width: 6),
                _RoundBtn(
                  icon: Icons.remove,
                  label: 'أقل',
                  onTap: value.n > 1
                      ? () => onChanged(ContactEvery(value.n - 1, value.unit))
                      : null,
                ),
                SizedBox(
                  width: 34,
                  child: Text(
                    nums(value.n),
                    textAlign: TextAlign.center,
                    style: T.section.copyWith(fontSize: 15),
                  ),
                ),
                _RoundBtn(
                  icon: Icons.add,
                  label: 'أكثر',
                  onTap: value.n < 30
                      ? () => onChanged(ContactEvery(value.n + 1, value.unit))
                      : null,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Segmented<EveryUnit>(
                    values: EveryUnit.values,
                    labels: [for (final u in EveryUnit.values) u.label],
                    selected: value.unit,
                    onChanged: (u) => onChanged(ContactEvery(value.n, u)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _RoundBtn extends StatelessWidget {
  const _RoundBtn({required this.icon, required this.label, this.onTap});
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

/// الطريقة في ورقة الشخص: «التطبيق يختار» = حسب العلاقة.
enum _How { call, message, visit, auto }

/// سطر «كل أسبوع · تقريبًا 4 مرات في الشهر».
String freqHint(ContactEvery f) {
  final m = f.perMonth;
  final times = m == 1
      ? 'مرة'
      : m == 2
      ? 'مرتين'
      : '${nums(m)} ${m <= 10 ? 'مرات' : 'مرة'}';
  return '${nums(f.label)} · تقريبًا $times في الشهر. نحطها في وقت فاضي ونذكّرك، والقرار لك.';
}

/// ورقة الشخص: الاسم والعلاقة وكل كم تتواصل معه، في مكان واحد.
Future<Person?> showPersonSheet(
  BuildContext context, {
  Person? initial,
  required Day today,
  bool pickFirst = false,
}) async {
  var name = initial?.name ?? '';
  var phone = initial?.phone;
  if (pickFirst) {
    try {
      final picked = await FlutterNativeContactPicker().selectPhoneNumber();
      if (picked == null) return null;
      final n =
          picked.selectedPhoneNumber ??
          ((picked.phoneNumbers?.isNotEmpty ?? false)
              ? picked.phoneNumbers!.first
              : null);
      name = (picked.fullName ?? '').trim();
      phone = n?.replaceAll(RegExp(r'[^0-9+ ]'), '').trim();
    } catch (_) {
      if (context.mounted) {
        toast(context, 'ما قدرنا نفتح جهات الاتصال، اكتب الاسم');
      }
    }
  }
  if (!context.mounted) return null;
  var relation = initial?.relation ?? Relation.family;
  var freq = initial?.freq ?? relationDefaults(relation).$1;
  var freqTouched = initial != null && relationDefaults(relation).$1 != freq;
  var how = initial == null
      ? _How.auto
      : switch (initial.method) {
          ContactMethod.call => _How.call,
          ContactMethod.visit => _How.visit,
          _ => _How.message,
        };
  final res = await showModalBottomSheet<Person>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _WithController(
      text: name,
      builder: (ctrl) => StatefulBuilder(
        builder: (ctx, setState) {
          final c = ctx.c;
          Widget label(String t) => Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 8),
            child: Text(t, style: T.section.copyWith(fontSize: 13)),
          );
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SheetHeader(
                      initial == null ? 'شخص جديد' : 'تعديل ${initial.name}',
                    ),
                    TextField(
                      controller: ctrl,
                      autofocus: initial == null && name.isEmpty,
                      textInputAction: TextInputAction.done,
                      decoration: const InputDecoration(
                        hintText: 'الاسم، مثل: أمي',
                      ),
                    ),
                    label('العلاقة'),
                    Segmented<Relation>(
                      values: Relation.values,
                      labels: [for (final r in Relation.values) r.label],
                      selected: relation,
                      onChanged: (r) => setState(() {
                        relation = r;
                        if (!freqTouched) freq = relationDefaults(r).$1;
                      }),
                    ),
                    label('كل كم تتواصل معه؟'),
                    FreqPicker(
                      value: freq,
                      onChanged: (f) => setState(() {
                        freq = f;
                        freqTouched = true;
                      }),
                    ),
                    label('الطريقة (اختياري)'),
                    Segmented<_How>(
                      values: _How.values,
                      labels: const [
                        'اتصال',
                        'رسالة',
                        'زيارة',
                        'التطبيق يختار',
                      ],
                      selected: how,
                      onChanged: (v) => setState(() => how = v),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.event_repeat, size: 16, color: c.accent),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            freqHint(freq),
                            style: T.meta.copyWith(color: c.ink2),
                          ),
                        ),
                      ],
                    ),
                    if (how == _How.visit && freq.days < 7)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          'الزيارة اليومية صعبة، فنقترحها اتصالًا في الأيام العادية.',
                          style: T.meta.copyWith(color: c.muted),
                        ),
                      ),
                    const SizedBox(height: 16),
                    PrimaryButton(
                      label: initial == null ? 'أضف للقائمة' : 'احفظ',
                      onPressed: () {
                        final n = ctrl.text.trim();
                        if (n.isEmpty) {
                          toast(ctx, 'اكتب الاسم');
                          return;
                        }
                        final method = switch (how) {
                          _How.call => ContactMethod.call,
                          _How.message => ContactMethod.whatsapp,
                          _How.visit => ContactMethod.visit,
                          _How.auto => relationDefaults(relation).$2,
                        };
                        Navigator.pop(
                          ctx,
                          initial == null
                              ? Person(
                                  id: newId(),
                                  name: n,
                                  phone: phone,
                                  relation: relation,
                                  freq: freq,
                                  method: method,
                                  addedAt: today,
                                )
                              : initial.copyWith(
                                  name: n,
                                  relation: relation,
                                  freq: freq,
                                  method: method,
                                ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
  return res;
}

/// يملك متحكم النص ويتخلص منه بعد ما تنقفل الورقة فعليًا.
class _WithController extends StatefulWidget {
  const _WithController({required this.text, required this.builder});
  final String text;
  final Widget Function(TextEditingController) builder;
  @override
  State<_WithController> createState() => _WithControllerState();
}

class _WithControllerState extends State<_WithController> {
  late final _ctrl = TextEditingController(text: widget.text);
  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_ctrl);
}

/// سطر شخص في القائمة: الحرف الأول، الاسم، العلاقة والطريقة، والتكرار.
class PersonRow extends StatelessWidget {
  const PersonRow({super.key, required this.person, this.onTap, this.trailing});
  final Person person;
  final VoidCallback? onTap;
  final String? trailing;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final p = person;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(
          children: [
            CircleAvatar(
              radius: 17,
              backgroundColor: c.accentSoft,
              child: Text(
                p.initial,
                style: T.section.copyWith(color: c.accent, fontSize: 14),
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
                    style: T.cardTitle.copyWith(fontSize: 14),
                  ),
                  Text(
                    trailing ?? '${p.relation.label} · ${p.method.label}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.meta.copyWith(color: c.muted),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
              decoration: BoxDecoration(
                color: c.accentSoft,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                nums(p.freq.label),
                style: T.micro.copyWith(color: c.accent),
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 4),
              Icon(Icons.chevron_right, size: 18, color: c.lineStrong),
            ],
          ],
        ),
      ),
    );
  }
}
