import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_contact_picker/flutter_native_contact_picker.dart';
import 'package:flutter_native_contact_picker/model/contact.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import 'contact_plan.dart';
import 'plus_page.dart' show FreeLimit, withinFreeLimit;
import 'settings_screen.dart' show pushPage;
import '../../core/app_sheet.dart';

// ---------------------------------------------------------------------------
// إضافة كذا شخص مرة وحدة (مثل الواتساب): تختارهم من جهات الاتصال
// اختيار متعدد، يطلعون فوق دوائر، وتحت كل واحد بعلاقته وعدد تواصله.
// تقدر تغيّر العلاقة للكل بلمسة، أو تفتح أي واحد لإعداداته، ثم «احفظ» مرة.
// ---------------------------------------------------------------------------

/// منتقي النظام (ينبدل في الاختبارات): يرجّع (الاسم، الرقم) للي اخترتهم.
/// ما نقرأ دفتر العناوين كله ولا نطلب إذن جهات الاتصال.
final contactPickerProvider =
    Provider<Future<List<(String, String?)>> Function()>(
      (ref) => () async {
        final picker = FlutterNativeContactPicker();
        List<Contact>? picked;
        try {
          picked = await picker.selectContacts();
        } on MissingPluginException {
          picked = null;
        } on PlatformException {
          picked = null;
        }
        // أندرويد ما يدعم الاختيار المتعدد: واحد واحد.
        picked ??= [?await picker.selectPhoneNumber()];
        return [
          for (final c in picked)
            if ((c.fullName ?? '').trim().isNotEmpty)
              (
                c.fullName!.trim(),
                (c.selectedPhoneNumber ??
                        ((c.phoneNumbers?.isNotEmpty ?? false)
                            ? c.phoneNumbers!.first
                            : null))
                    ?.replaceAll(RegExp(r'[^0-9+ ]'), '')
                    .trim(),
              ),
        ];
      },
    );

void openAddPeople(BuildContext context) =>
    pushPage(context, const AddPeoplePage());

class AddPeoplePage extends ConsumerStatefulWidget {
  const AddPeoplePage({super.key});
  @override
  ConsumerState<AddPeoplePage> createState() => _AddPeoplePageState();
}

class _AddPeoplePageState extends ConsumerState<AddPeoplePage> {
  final _drafts = <Person>[];
  final _name = TextEditingController();
  var _busy = false;
  var _opened = false;

  @override
  void initState() {
    super.initState();
    // نفتح جهات الاتصال على طول، مثل الواتساب.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_opened) _pick();
    });
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Person _draft(String name, String? phone) => applyRelation(
    Person(
      id: newId(),
      name: name,
      phone: phone == null || phone.isEmpty ? null : phone,
      addedAt: ref.read(todayProvider),
    ),
    _drafts.lastOrNull?.relation ?? Relation.friend,
  );

  bool _known(String name) =>
      _drafts.any((p) => p.name == name) ||
      ref.read(appDataProvider).people.any((p) => p.name == name);

  Future<void> _pick() async {
    _opened = true;
    try {
      final list = await ref.read(contactPickerProvider)();
      if (!mounted) return;
      var skipped = 0;
      setState(() {
        for (final (n, ph) in list) {
          if (_known(n)) {
            skipped++;
            continue;
          }
          _drafts.add(_draft(n, ph));
        }
      });
      if (skipped > 0) {
        toast(context, nums('$skipped موجودين عندك من قبل'));
      }
    } catch (_) {
      if (mounted) toast(context, 'ما قدرنا نفتح جهات الاتصال، اكتب الاسم');
    }
  }

  void _addTyped() {
    final n = _name.text.trim();
    if (n.isEmpty || _known(n)) return;
    setState(() => _drafts.add(_draft(n, null)));
    _name.clear();
  }

  Future<void> _relationFor(int? index) async {
    final cur = index == null ? null : _drafts[index].relation;
    final r = await showAppSheet<Relation>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(
                index == null
                    ? 'وش يكونون لك؟'
                    : 'وش يكون لك ${_drafts[index].name}؟',
                subtitle: index == null
                    ? nums(
                        'للـ${_drafts.length} كلهم. تقدر تغيّر أي واحد بعدين.',
                      )
                    : null,
              ),
              GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 2.4,
                children: [
                  for (final x in Relation.values)
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        backgroundColor: x == cur ? ctx.c.accent : null,
                        foregroundColor: x == cur ? ctx.c.onAccent : null,
                        padding: EdgeInsets.zero,
                      ),
                      onPressed: () => Navigator.pop(ctx, x),
                      child: Text(x.chip, maxLines: 1),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (r == null) return;
    setState(() {
      for (var i = 0; i < _drafts.length; i++) {
        if (index == null || i == index) {
          _drafts[i] = applyRelation(_drafts[i], r);
        }
      }
    });
  }

  Future<void> _edit(int i) async {
    final p = await Navigator.of(context).push<Person>(
      MaterialPageRoute(builder: (_) => _DraftPage(person: _drafts[i])),
    );
    if (p != null && mounted) setState(() => _drafts[i] = p);
  }

  Future<void> _save() async {
    if (_drafts.isEmpty) return;
    final have = ref.read(appDataProvider).people.length;
    if (!await withinFreeLimit(
          context,
          ref,
          FreeLimit.people,
          have + _drafts.length - 1,
        ) ||
        !mounted) {
      return;
    }
    setState(() => _busy = true);
    final ctrl = ref.read(appDataProvider.notifier);
    for (final p in _drafts) {
      await ctrl.savePerson(p);
    }
    if (!mounted) return;
    final n = _drafts.length;
    Navigator.pop(context);
    toast(
      context,
      nums(n == 1 ? 'انضاف ${_drafts.first.name}' : 'انضاف $n أشخاص'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _drafts.isEmpty ? 'أضف أشخاص' : nums('أضف أشخاص · ${_drafts.length}'),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: PrimaryButton(
            label: _drafts.isEmpty ? 'احفظ' : nums('احفظ (${_drafts.length})'),
            onPressed: _drafts.isEmpty || _busy ? null : _save,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          PillButton(
            label: _drafts.isEmpty
                ? 'اختر من جهات الاتصال'
                : 'زِد من جهات الاتصال',
            icon: Icons.contacts_outlined,
            expand: true,
            soft: _drafts.isNotEmpty,
            onPressed: _pick,
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _name,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _addTyped(),
            decoration: InputDecoration(
              hintText: 'أو اكتب اسم',
              suffixIcon: IconButton(
                tooltip: 'زِد',
                onPressed: _addTyped,
                icon: Icon(Icons.add_circle, color: c.accent),
              ),
            ),
          ),
          if (_drafts.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 30),
              child: Text(
                'اختر كذا شخص مرة وحدة، وبعدين نضبط لكل واحد كم مرة تتواصل معه.',
                textAlign: TextAlign.center,
                style: T.body.copyWith(color: c.ink2),
              ),
            )
          else ...[
            const SizedBox(height: 14),
            // اللي اخترتهم: دوائر فوق مثل الواتساب، ✕ تشيل.
            SizedBox(
              height: 86,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final (i, p) in _drafts.indexed)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 12),
                      child: SizedBox(
                        width: 60,
                        child: Column(
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                CircleAvatar(
                                  radius: 26,
                                  backgroundColor: c.accentSoft,
                                  child: Text(
                                    p.initial,
                                    style: T.section.copyWith(color: c.accent),
                                  ),
                                ),
                                PositionedDirectional(
                                  top: -4,
                                  start: -4,
                                  child: InkWell(
                                    onTap: () =>
                                        setState(() => _drafts.removeAt(i)),
                                    child: CircleAvatar(
                                      radius: 10,
                                      backgroundColor: c.muted,
                                      child: Icon(
                                        Icons.close,
                                        size: 13,
                                        color: c.card,
                                        semanticLabel: 'شيل ${p.name}',
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              p.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: T.micro,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            SectionTitle(
              'إعدادات كل شخص',
              trailing: _drafts.length < 2
                  ? null
                  : TextButton.icon(
                      onPressed: () => _relationFor(null),
                      icon: const Icon(Icons.done_all, size: 18),
                      label: const Text('العلاقة للكل'),
                    ),
            ),
            SettingsGroup(
              children: [
                for (final (i, p) in _drafts.indexed)
                  InkWell(
                    onTap: () => _edit(i),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 18,
                            backgroundColor: c.accentSoft,
                            child: Text(
                              p.initial,
                              style: T.label.copyWith(color: c.accent),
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
                                    [
                                      p.freqLabel,
                                      for (final w in p.waysOrLegacy) w.label,
                                    ].join(' · '),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: T.meta.copyWith(color: c.muted),
                                ),
                              ],
                            ),
                          ),
                          ActionChip(
                            label: Text(p.relation.chip),
                            onPressed: () => _relationFor(i),
                          ),
                          const EnterChevron(),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                'العلاقة تضبط العدد والطريقة تلقائيًا. المس أي شخص لتفاصيله.',
                style: T.meta,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// تفاصيل شخص قبل الحفظ: الاسم والرقم وخطة التواصل.
class _DraftPage extends StatefulWidget {
  const _DraftPage({required this.person});
  final Person person;
  @override
  State<_DraftPage> createState() => _DraftPageState();
}

class _DraftPageState extends State<_DraftPage> {
  late Person _p = widget.person;
  late final _name = TextEditingController(text: widget.person.name);
  late final _phone = TextEditingController(text: widget.person.phone ?? '');

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: _name.text.trim().isEmpty ? 'شخص' : _name.text.trim(),
    saveLabel: 'تمّ',
    onSave: _name.text.trim().isEmpty
        ? null
        : () => Navigator.pop(
            context,
            _p.copyWith(
              name: _name.text.trim(),
              phone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
            ),
          ),
    children: [
      const FieldLabel('الاسم'),
      TextField(controller: _name, onChanged: (_) => setState(() {})),
      const FieldLabel('الجوال'),
      TextField(
        controller: _phone,
        keyboardType: TextInputType.phone,
        textDirection: TextDirection.ltr,
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]')),
        ],
      ),
      ContactPlanFields(
        person: _p.copyWith(name: _name.text.trim()),
        onChanged: (v) => setState(() => _p = v),
      ),
    ],
  );
}
