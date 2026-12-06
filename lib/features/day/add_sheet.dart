import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../settings/contacts_screens.dart' show PersonEditPage;
import '../settings/outings_screen.dart' show OutingsPage;
import '../lists/task_lists.dart' show createTaskList;
import '../routine/preview.dart' show saveWithPreview;
import '../routine/rule_editors.dart' show editRuleConfig, FastListenPage;
import '../meds/meds.dart' show addMedFlow;
import 'fun.dart' show showFunSheet;
import 'item_sheet.dart';
import 'nap.dart';
import 'sleep_now.dart';
import 'sudden.dart' show showSuddenSheet;

enum _Extra { list, fun, outings, habit, fasting, nap, sudden, sleepNow, med }

class _Tile {
  const _Tile(this.title, this.icon, this.desc, {this.kind, this.extra});
  final String title;
  final IconData icon;

  /// وصف قصير تحت الاسم.
  final String desc;
  final OneOffKind? kind;
  final _Extra? extra;
}

/// الثلاثة الكبار فوق.
const _big = [
  _Tile('مهمة', Icons.task_alt, 'شي تخلّصه', kind: OneOffKind.task),
  _Tile('حدث', Icons.event_outlined, 'بوقت محدد', kind: OneOffKind.event),
  _Tile('عادة', Icons.auto_stories_outlined, 'تتكرر', extra: _Extra.habit),
];

/// الباقي صفوف بوصف قصير.
const _rows = [
  _Tile(
    'بنام الحين',
    Icons.bedtime_outlined,
    'نوم مؤقت بمنبه، والتنبيهات تسكت إلا الصلاة',
    extra: _Extra.sleepNow,
  ),
  _Tile(
    'صار شي الحين',
    Icons.bolt,
    'شي مفاجئ ما كان في جدولك، يبدأ الحين',
    extra: _Extra.sudden,
  ),
  _Tile(
    'دواء',
    Icons.medication_outlined,
    'دواء أو مكمّل بوقته وصوت خاص له',
    extra: _Extra.med,
  ),
  _Tile(
    'قائمة مهام',
    Icons.checklist,
    'مجموعة مهام لدوامك أو ليوم معيّن',
    extra: _Extra.list,
  ),
  _Tile(
    'تذكير قصير',
    Icons.notifications_none,
    'تنبيه بس، بدون وقت محجوز',
    kind: OneOffKind.reminder,
  ),
  _Tile('فترة', Icons.timelapse, 'وقت تحجزه لشي طويل', kind: OneOffKind.period),
  _Tile(
    'تواصل',
    Icons.call_outlined,
    'اتصال أو رسالة لشخص',
    kind: OneOffKind.contact,
  ),
  _Tile(
    'جلسة لعادة',
    Icons.menu_book_outlined,
    'جلسة وحدة اليوم لعادة عندك',
    kind: OneOffKind.habitSession,
  ),
  _Tile(
    'ترفيه',
    Icons.sports_esports_outlined,
    'لعبة، فيلم، وقت لك',
    extra: _Extra.fun,
  ),
  _Tile(
    'طلعة أو نشاط',
    Icons.local_mall_outlined,
    'طلعة عائلية أو مع الربع',
    extra: _Extra.outings,
  ),
  _Tile(
    'قيلولة',
    Icons.hotel_outlined,
    'نومة قصيرة بالنهار، تنجمع مع نومك',
    extra: _Extra.nap,
  ),
  _Tile(
    'صيام أو استماع',
    Icons.hourglass_bottom,
    'صيام متقطع، أو بودكاست مع نشاط',
    extra: _Extra.fasting,
  ),
];

/// «+ إضافة»: ثلاثة كبار، والباقي صفوف بوصف.
Future<void> showAddSheet(BuildContext context, WidgetRef ref, Day date) async {
  final picked = await showModalBottomSheet<_Tile>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final c = ctx.c;
      Widget big(_Tile t) => Expanded(
        child: Material(
          color: c.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: c.line),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Navigator.pop(ctx, t),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Column(
                children: [
                  Icon(t.icon, size: 26, color: c.accent),
                  const SizedBox(height: 6),
                  Text(t.title, style: T.cardTitle),
                  Text(
                    t.desc,
                    style: T.micro.copyWith(
                      color: c.muted,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      Widget row(_Tile t) => InkWell(
        onTap: () => Navigator.pop(ctx, t),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          child: Row(
            children: [
              Icon(t.icon, size: 21, color: c.ink2),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.title, style: T.body.copyWith(color: c.ink)),
                    Text(
                      t.desc,
                      style: T.micro.copyWith(
                        color: c.muted,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_left, size: 20, color: c.muted),
            ],
          ),
        ),
      );
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'وش تبغى تضيف؟',
                style: TextStyle(
                  fontFamily: fontDisplay,
                  fontWeight: FontWeight.w600,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  for (final (k, t) in _big.indexed) ...[
                    if (k > 0) const SizedBox(width: 8),
                    big(t),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              for (final (k, t) in _rows.indexed) ...[
                if (k > 0) Divider(height: 1, color: c.line),
                row(t),
              ],
            ],
          ),
        ),
      );
    },
  );
  if (picked == null || !context.mounted) return;
  final kind = picked.kind;
  final fun = picked.extra == _Extra.fun;
  final outings = picked.extra == _Extra.outings;
  switch (picked.extra) {
    case _Extra.list:
      return createTaskList(context, ref);
    case _Extra.habit:
      final cfg = await editRuleConfig(
        context,
        const FlexConfig(
          kind: RuleKind.habit,
          title: '',
          duration: 20,
          recurrence: TimesPerWeek(3),
          optional: true,
        ),
      );
      if (cfg != null && context.mounted) {
        await saveWithPreview(
          context,
          ref,
          null,
          cfg,
          key: 'habit:${newId().substring(0, 8)}',
        );
      }
      return;
    case _Extra.sudden:
      return showSuddenSheet(context, ref);
    case _Extra.sleepNow:
      return showSleepNowSheet(context, ref);
    case _Extra.med:
      return addMedFlow(context, ref);
    case _Extra.nap:
      final cfg = await editRuleConfig(context, napDefaults);
      if (cfg != null && context.mounted) {
        await saveWithPreview(
          context,
          ref,
          null,
          cfg,
          key: 'habit:nap-${newId().substring(0, 6)}',
        );
      }
      return;
    case _Extra.fasting:
      final existing = ref
          .read(engineProvider)
          .rulesOn(ref.read(todayProvider))
          .where((r) => r.kind == RuleKind.fasting)
          .firstOrNull;
      final cfg = await Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<RuleConfig>(
          fullscreenDialog: true,
          builder: (_) =>
              FastListenPage(fasting: existing?.config as FastingConfig?),
        ),
      );
      if (cfg == null || !context.mounted) return;
      if (cfg is FastingConfig) {
        await saveWithPreview(context, ref, existing, cfg, key: 'fasting');
      } else {
        await saveWithPreview(
          context,
          ref,
          null,
          cfg,
          key: 'habit:${newId().substring(0, 8)}',
        );
      }
      return;
    default:
  }
  if (fun && context.mounted) return showFunSheet(context, ref);
  if (outings && context.mounted) {
    await Navigator.of(
      context,
      rootNavigator: true,
    ).push(MaterialPageRoute<void>(builder: (_) => const OutingsPage()));
    return;
  }
  if (kind == null || !context.mounted) return;
  await showModalBottomSheet<void>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: _AddForm(kind: kind, date: date),
    ),
  );
}

class _AddForm extends ConsumerStatefulWidget {
  const _AddForm({required this.kind, required this.date});
  final OneOffKind kind;
  final Day date;
  @override
  ConsumerState<_AddForm> createState() => _AddFormState();
}

class _AddFormState extends ConsumerState<_AddForm> {
  final _title = TextEditingController();
  late Day _date = widget.date;
  // المهمة والجلسة والتواصل مرنة افتراضيًا: نلقى لها وقتًا فاضيًا بدل التعارض.
  late bool _timed =
      widget.kind != OneOffKind.task &&
      widget.kind != OneOffKind.habitSession &&
      widget.kind != OneOffKind.contact;
  int _start = 17 * 60;
  int _duration = 30;
  Window _window = Window.any;
  Rule? _habit;

  // التواصل.
  Person? _person;
  String _method = 'call';

  // البطاقة الأب (اختياري).
  PlanItem? _parent;

  // المناسبة: تذكير بالتهنئة قبلها.
  bool _congrats = false;
  Person? _congratsPerson;

  static const _methods = ['call', 'message', 'visit'];
  static const _methodLabels = {
    'call': 'اتصال',
    'message': 'رسالة',
    'visit': 'زيارة',
  };
  static const _methodMinutes = {'call': 15, 'message': 5, 'visit': 60};

  void _pickPerson(Person p) => setState(() {
    _person = p;
    _method = switch (p.method) {
      ContactMethod.visit => 'visit',
      ContactMethod.sms || ContactMethod.whatsapp => 'message',
      _ => 'call',
    };
    _duration = _methodMinutes[_method]!;
  });

  @override
  void initState() {
    super.initState();
    final now = ref.read(nowMinuteProvider);
    _start = ((now + 60) ~/ 30) * 30 % minutesPerDay;
    if (widget.kind == OneOffKind.period) _duration = 60;
    if (widget.kind == OneOffKind.event) _duration = 120;
    if (widget.kind == OneOffKind.contact) _duration = 15;
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final engine = ref.watch(engineProvider);
    final habits = engine
        .rulesOn(_date)
        .where(
          (r) =>
              r.config is FlexConfig &&
              (r.kind == RuleKind.habit || r.kind == RuleKind.quran),
        )
        .toList();
    final isHabit = widget.kind == OneOffKind.habitSession;
    final isReminder = widget.kind == OneOffKind.reminder;
    final isContact = widget.kind == OneOffKind.contact;
    final people = ref.watch(appDataProvider.select((d) => d.people));
    final canSave = isHabit
        ? _habit != null
        : (isContact ? _person != null : _title.text.trim().isNotEmpty);
    final canNest = widget.kind == OneOffKind.task || isContact;
    final parents = canNest
        ? ref
              .watch(dayPlanProvider(_date))
              .items
              .where((i) => i.kind != ItemKind.contact || i.oneOffId == null)
              .where((i) => !_isChild(i))
              .toList()
        : const <PlanItem>[];

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.kind.label,
              style: const TextStyle(
                fontFamily: fontDisplay,
                fontWeight: FontWeight.w600,
                fontSize: 17,
              ),
            ),
            if (isHabit) ...[
              const FieldLabel('أي عادة؟'),
              if (habits.isEmpty)
                Text(
                  'ما عندك عادات بعد. أضفها من «روتيني».',
                  style: TextStyle(color: c.ink2),
                ),
              ChoiceChips<Rule>(
                values: habits,
                label: (r) => (r.config as FlexConfig).title,
                selected: (r) => r.key == _habit?.key,
                onSelected: (r) => setState(() {
                  _habit = r;
                  _duration = (r.config as FlexConfig).duration;
                }),
              ),
            ] else if (isContact) ...[
              const FieldLabel('مع مين؟'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in people)
                    ChoiceChip(
                      label: Text(p.name),
                      selected: _person?.id == p.id,
                      showCheckmark: false,
                      onSelected: (_) => _pickPerson(p),
                    ),
                  ActionChip(
                    avatar: const Icon(Icons.person_add_alt, size: 18),
                    label: const Text('أضف شخصًا'),
                    onPressed: () async {
                      final before = people.map((p) => p.id).toSet();
                      await Navigator.of(context, rootNavigator: true).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const PersonEditPage(),
                        ),
                      );
                      if (!mounted) return;
                      final added = ref
                          .read(appDataProvider)
                          .people
                          .where((p) => !before.contains(p.id))
                          .firstOrNull;
                      if (added != null) _pickPerson(added);
                    },
                  ),
                ],
              ),
              const FieldLabel('الطريقة'),
              ChoiceChips<String>(
                values: _methods,
                label: (m) => _methodLabels[m]!,
                selected: (m) => m == _method,
                onSelected: (m) => setState(() {
                  _method = m;
                  _duration = _methodMinutes[m]!;
                }),
              ),
            ] else ...[
              const FieldLabel('العنوان'),
              TextField(
                controller: _title,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: switch (widget.kind) {
                    OneOffKind.task => 'مثل: تجديد الرخصة',
                    OneOffKind.period => 'مثل: جلسة مع عميل',
                    OneOffKind.event => 'مثل: دعوة زواج',
                    _ => 'مثل: خذ الدواء',
                  },
                ),
              ),
            ],
            const FieldLabel('اليوم'),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: Text(
                    nums(
                      '${arabicWeekdays[_date.weekday]} ${_date.day}/${_date.month}',
                    ),
                  ),
                  selected: true,
                  showCheckmark: false,
                ),
                ActionChip(
                  label: const Text('غيّر اليوم'),
                  onPressed: () async {
                    final d = await pickDay(
                      context,
                      from: ref.read(todayProvider),
                      days: 30,
                    );
                    if (d != null) setState(() => _date = d);
                  },
                ),
              ],
            ),
            if (widget.kind == OneOffKind.task || isHabit || isContact) ...[
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('بوقت محدد'),
                subtitle: Text(
                  _timed ? 'تثبت في وقتها' : 'مرنة: نلقى لها أقرب وقت فاضي',
                ),
                value: _timed,
                onChanged: (v) => setState(() => _timed = v),
              ),
            ],
            if (isReminder) ...[
              const SizedBox(height: 8),
              TimeField(
                label: 'وقت التذكير',
                value: _start,
                onChanged: (v) => setState(() => _start = v),
              ),
            ] else if (_timed) ...[
              const SizedBox(height: 8),
              // البداية والمدة في مكان واحد، والنهاية تنحسب.
              TimeRangeField(
                start: _start,
                end: (_start + _duration) % minutesPerDay,
                durations: const [10, 15, 30, 45, 60, 90, 120, 180],
                onChanged: (s, e) => setState(() {
                  _start = s;
                  final d = (e - s) % minutesPerDay;
                  _duration = d == 0 ? 15 : d;
                }),
              ),
            ] else ...[
              const FieldLabel('الفترة المفضلة'),
              ChoiceChips<Window>(
                values: const [
                  Window.morning,
                  Window.afternoon,
                  Window.night,
                  Window.any,
                ],
                label: (w) => w.label,
                selected: (w) => w == _window,
                onSelected: (w) => setState(() => _window = w),
              ),
            ],
            if (!isReminder && !_timed) ...[
              const FieldLabel('المدة'),
              ChoiceChips<int>(
                values: const [10, 15, 30, 45, 60, 90, 120, 180],
                label: fmtDuration,
                selected: (v) => v == _duration,
                onSelected: (v) => setState(() => _duration = v),
              ),
            ],
            if (parents.isNotEmpty) ...[
              const FieldLabel('تحت بطاقة (اختياري)'),
              Text(
                'يظهر داخل البطاقة الأب في «يومي» كعنصر فرعي.',
                style: TextStyle(color: c.muted, fontSize: 12),
              ),
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(
                        label: const Text('بدون'),
                        selected: _parent == null,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _parent = null),
                      ),
                    ),
                    for (final p in parents)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: ChoiceChip(
                          label: Text('${p.title} · ${fmtTime(p.start)}'),
                          selected: _parent?.key == p.key,
                          showCheckmark: false,
                          onSelected: (_) => setState(() {
                            _parent = p;
                            _timed = true;
                            _start = p.start;
                          }),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            if (widget.kind == OneOffKind.event) ...[
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('ذكّرني أهنّئ'),
                subtitle: const Text(
                  'رسالة تهنئة قبل المناسبة بساعة، تظهر داخل بطاقتها',
                ),
                value: _congrats,
                onChanged: (v) => setState(() => _congrats = v),
              ),
              if (_congrats && people.isNotEmpty) ...[
                const FieldLabel('لمين التهنئة؟ (اختياري)'),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final p in people)
                      ChoiceChip(
                        label: Text(p.name),
                        selected: _congratsPerson?.id == p.id,
                        showCheckmark: false,
                        onSelected: (on) =>
                            setState(() => _congratsPerson = on ? p : null),
                      ),
                  ],
                ),
              ],
            ],
            if (widget.kind == OneOffKind.period ||
                widget.kind == OneOffKind.event)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  'الفترات والأحداث خارج نسبة الإنجاز.',
                  style: TextStyle(color: c.muted, fontSize: 12),
                ),
              ),
            const SizedBox(height: 20),
            PrimaryButton(label: 'أضف', onPressed: canSave ? _save : null),
          ],
        ),
      ),
    );
  }

  bool _isChild(PlanItem i) {
    if (i.key.startsWith('once:friday-')) return true;
    if (i.oneOffId == null) return false;
    return ref
            .read(appDataProvider)
            .oneOffs
            .where((o) => o.id == i.oneOffId)
            .firstOrNull
            ?.parent !=
        null;
  }

  Future<void> _save() async {
    final isHabit = widget.kind == OneOffKind.habitSession;
    final isContact = widget.kind == OneOffKind.contact;
    final hc = _habit?.config as FlexConfig?;
    final timed = _timed || widget.kind == OneOffKind.reminder;
    final p = _person;
    final title = isHabit
        ? 'جلسة إضافية: ${hc!.title}'
        : isContact
        ? switch (_method) {
            'message' => 'أرسل إلى ${p!.name}',
            'visit' => 'زيارة ${p!.name}',
            _ => 'اتصل بـ${p!.name}',
          }
        : _title.text.trim();
    final o = OneOff(
      id: newId(),
      kind: widget.kind,
      title: title,
      date: _date,
      start: timed ? _start : null,
      duration: _duration,
      window: _window,
      habitKey: _habit?.key,
      icon: isContact ? _method : null,
      personId: p?.id,
      note: isContact && _method == 'message'
          ? contactDraft(p!, timed ? _start : 17 * 60)
          : (isContact ? p!.relation.label : null),
      parent: _parent?.key,
    );
    final ctrl = ref.read(appDataProvider.notifier);
    if (isContact &&
        ref
            .read(appDataProvider)
            .oneOffs
            .any(
              (x) =>
                  x.kind == OneOffKind.contact &&
                  x.personId == p!.id &&
                  x.date == _date,
            )) {
      toast(context, 'فيه تواصل مع ${p!.name} في هذا اليوم من قبل');
      return;
    }
    await ctrl.addOneOff(o);
    if (widget.kind == OneOffKind.event && _congrats) {
      final cp = _congratsPerson;
      final at = (_start - 60).clamp(0, minutesPerDay - 5);
      await ctrl.addOneOff(
        OneOff(
          id: newId(),
          kind: cp == null ? OneOffKind.reminder : OneOffKind.contact,
          title: cp == null ? 'هنّئ: $title' : 'هنّئ ${cp.name}',
          date: _date,
          start: at,
          duration: 5,
          icon: cp == null ? 'gift' : 'message',
          personId: cp?.id,
          note: cp == null ? null : contactDraft(cp, at),
          parent: o.itemKey,
        ),
      );
    }
    if (!mounted) return;
    var plan = ref.read(dayPlanProvider(_date));
    var placed = plan.byKey(o.itemKey);
    if (placed != null && timed && _parent == null) {
      final moves = await askReflow(context, plan, placed, placed.start);
      if (!mounted) return;
      if (moves == null) {
        await ctrl.deleteOneOff(o.id);
        return;
      }
      if (moves.isNotEmpty) await ctrl.applyRearrange(_date, moves);
      if (!mounted) return;
      plan = ref.read(dayPlanProvider(_date));
      placed = plan.byKey(o.itemKey);
    }
    if (!mounted) return;
    Navigator.pop(context);
    if (widget.kind == OneOffKind.reminder) {
      toast(context, 'انضاف التذكير ${fmtTime(_start)}');
    } else if (placed != null) {
      final conflict = plan.conflicts.any(
        (c) => c.a.key == o.itemKey || c.b.key == o.itemKey,
      );
      toast(
        context,
        conflict
            ? 'انضافت، لكن تتعارض مع موعد ثابت'
            : 'انضافت ${fmtTime(placed.start)}',
      );
    } else {
      toast(context, 'ما فيه وقت فاضي لها في هذا اليوم');
    }
  }
}
