import 'package:flutter/material.dart';
import 'alert_mode.dart' show AlertMode, AlertModeChips, setAlertMode;
import '../../core/usage.dart';
import '../../core/reveal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';
import '../challenges/challenges_page.dart' show NewChallengePage;

import '../../core/theme.dart';
import '../../core/pickers.dart';
import '../../core/widgets.dart';
import '../../core/setting_row.dart';
import '../../state/providers.dart';
import '../settings/contacts_screens.dart' show PersonEditPage;
import '../settings/outings_screen.dart' show OutingsPage;
import '../home/groups.dart' show GroupFeature, groupsProvider;
import '../home/sharing_page.dart' show openRequestForm;
import '../lists/task_lists.dart' show createTaskList;
import '../routine/preview.dart' show saveWithPreview;
import '../routine/rule_editors.dart' show editRuleConfig, FastListenPage;
import '../meds/meds.dart' show addMedFlow;
import '../car/car_model.dart' show carOf;
import '../routine/home_plan.dart' show HomePlanPage;
import '../routine/library_add.dart'
    show addOrEditLibraryEntry, pickFromLibraryGroup;
import '../settings/settings_screen.dart' show pushPage;
import 'fun.dart' show showFunSheet;
import 'item_sheet.dart';
import 'nap.dart';
import 'remind_before.dart';
import 'series.dart';
import 'sleep_now.dart';
import '../routine/study.dart' show StudyHubPage;
import 'sudden.dart' show showSuddenSheet;
import 'occasion.dart' show openOccasionPage, lateNote, NoteBox;
import '../../core/app_sheet.dart';

enum _Extra {
  request,
  list,
  fun,
  outings,
  habit,
  fasting,
  nap,
  sudden,
  sleepNow,
  med,
  sport,
  study,
  occasion,
  care,
  hobby,
  home,
  carwash,
  challenge,
}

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
  _Tile('حدث', Icons.event_outlined, 'موعد أو متكرر', kind: OneOffKind.event),
  _Tile('عادة', Icons.auto_stories_outlined, 'تتكرر', extra: _Extra.habit),
];

/// الباقي صفوف بوصف قصير. «+» للي جاي بس؛ اللي صار الحين (غفوة، مفاجئ)
/// بابه «صار شي» (المنهجية: المداخل).
/// «أضف لروتينك»: إعداد الأشياء المتكررة (التسجيل نفسه في «صار شي»).
const _setup = [
  _Tile('رياضة', Icons.fitness_center, 'خطة وتمارين', extra: _Extra.sport),
  _Tile('مذاكرة', Icons.school_outlined, 'مواد واختبارات', extra: _Extra.study),
  _Tile('عناية', Icons.spa_outlined, 'حلاقة، بشرة…', extra: _Extra.care),
  _Tile('هواية', Icons.palette_outlined, 'جلسات ومشروع', extra: _Extra.hobby),
  _Tile(
    'تحدي',
    Icons.emoji_events_outlined,
    'أسبوع أو شهر على عادة',
    extra: _Extra.challenge,
  ),
  _Tile('دواء', Icons.medication_outlined, 'بجدول وصوت', extra: _Extra.med),
  _Tile(
    'خطة البيت',
    Icons.home_work_outlined,
    'أعمال البيت',
    extra: _Extra.home,
  ),
  _Tile(
    'غسيل السيارة',
    Icons.local_car_wash_outlined,
    'موعد وسعر',
    extra: _Extra.carwash,
  ),
];

const _rows = [
  _Tile(
    'مناسبة',
    Icons.celebration_outlined,
    'زواج، تخرّج، مولود، زيارة، عزاء…',
    extra: _Extra.occasion,
  ),
  // نفس نموذج «مشاركة»؛ يطلع لو عندك مجموعة فيها طلبات.
  _Tile(
    'طلب من مجموعتك',
    Icons.checklist_rtl,
    'جيب، ودّ، مرّ… لشخص أو لأي أحد',
    extra: _Extra.request,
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
    'صيام أو استماع',
    Icons.hourglass_bottom,
    'صيام متقطع، أو بودكاست مع نشاط',
    extra: _Extra.fasting,
  ),
];

/// «+ إضافة»: ثلاثة كبار، والباقي صفوف بوصف.
/// «+»: وش تبغى تضيف. [start]/[end]: من لمسة على فراغ في يومي
/// («أضف في هذا الوقت»): الحدث أو المهمة يبدأ بهالوقت، ويتعدّل.
Future<void> showAddSheet(
  BuildContext context,
  WidgetRef ref,
  Day date, {
  int? start,
  int? end,
}) async {
  final picked = await showAppSheet<_Tile>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final c = ctx.c;
      final meta = ref.read(appDataProvider).meta;
      final hasCar = carOf(meta) != null;
      final setup = byUsage(meta, 'add', _setup, (t) => t.title);
      final canAsk = ref
          .read(groupsProvider)
          .snap
          .groups
          .any((g) => g.has(GroupFeature.request));
      final rows = byUsage(meta, 'add', [
        for (final t in _rows)
          if (t.extra != _Extra.request || canAsk) t,
      ], (t) => t.title);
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
              EnterChevron(size: 20, color: c.muted),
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
              Text(
                start == null ? 'وش تبغى تضيف؟' : 'أضف في هذا الوقت',
                style: const TextStyle(
                  fontFamily: fontDisplay,
                  fontWeight: FontWeight.w600,
                  fontSize: 17,
                ),
              ),
              if (start != null)
                Text(
                  nums(
                    '${fmtDayLong(date)} · ${fmtRange(start, (end ?? start + 60) % minutesPerDay)}',
                  ),
                  style: T.meta.copyWith(color: c.muted),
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
              const SizedBox(height: 14),
              Text('أضف لروتينك', style: T.label.copyWith(color: c.muted)),
              const SizedBox(height: 6),
              OptionGrid(
                columns: 3,
                children: [
                  for (final t in setup)
                    if (t.extra != _Extra.carwash || hasCar)
                      Material(
                        color: c.card,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(color: c.line),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => Navigator.pop(ctx, t),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 10,
                              horizontal: 4,
                            ),
                            child: Column(
                              children: [
                                Icon(t.icon, size: 22, color: c.ink2),
                                const SizedBox(height: 4),
                                Text(
                                  t.title,
                                  maxLines: 1,
                                  style: T.label.copyWith(color: c.ink),
                                ),
                                Text(
                                  t.desc,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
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
                ],
              ),
              const SizedBox(height: 14),
              Text('لمرة وحدة', style: T.label.copyWith(color: c.muted)),
              const SizedBox(height: 4),
              for (final (k, t) in rows.indexed) ...[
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
  await noteUse(ref, 'add', picked.title);
  if (!context.mounted) return;
  final kind = picked.kind;
  final fun = picked.extra == _Extra.fun;
  final outings = picked.extra == _Extra.outings;
  switch (picked.extra) {
    case _Extra.request:
      return openRequestForm(context, ref);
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
    case _Extra.sport:
      return pickFromLibraryGroup(context, ref, 'sport', 'وش رياضتك؟');
    case _Extra.study:
      return pushPage(context, const StudyHubPage());
    case _Extra.occasion:
      return openOccasionPage(context, date: date);
    case _Extra.care:
      return pickFromLibraryGroup(context, ref, 'care', 'العناية الشخصية');
    case _Extra.hobby:
      return pickFromLibraryGroup(context, ref, 'hobbies', 'وش هوايتك؟');
    case _Extra.home:
      return pushPage(context, const HomePlanPage());
    case _Extra.challenge:
      return pushPage(context, const NewChallengePage());
    case _Extra.carwash:
      return addOrEditLibraryEntry(context, ref, 'car:wash');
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
  await showAppSheet<void>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _AddForm(kind: kind, date: date, start: start, end: end),
  );
}

/// موعد بيوم ووقت (مرة وحدة، أو يتكرر) من أي صفحة إعدادها متكرر بس.
Future<void> showAppointmentForm(
  BuildContext context,
  Day date, {
  String? title,
}) => showAppSheet<void>(
  useRootNavigator: true,
  context: context,
  isScrollControlled: true,
  builder: (ctx) => _AddForm(kind: OneOffKind.event, date: date, title: title),
);

class _AddForm extends ConsumerStatefulWidget {
  const _AddForm({
    required this.kind,
    required this.date,
    this.start,
    this.end,
    this.title,
  });
  final String? title;
  final OneOffKind kind;
  final Day date;

  /// من لمسة على فراغ: الوقت جاهز (ويتعدّل).
  final int? start;
  final int? end;
  @override
  ConsumerState<_AddForm> createState() => _AddFormState();
}

class _AddFormState extends ConsumerState<_AddForm> {
  late final _title = TextEditingController(text: widget.title);
  final _titleFocus = FocusNode();
  final _whatKey = GlobalKey();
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

  // ذكّرني قبلها (بيوم/بيومين/بأسبوع).
  int _before = 0;

  /// التذكير في وقته: إشعار أو منبّه.
  AlertMode _alert = AlertMode.notify;

  /// مرة وحدة أو تتكرر.
  RepeatChoice _repeat = RepeatChoice.once;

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
    final s = widget.start;
    if (s != null) {
      _start = s % minutesPerDay;
      _timed = true;
      final e = widget.end;
      if (e != null && e > s) {
        final d = e - s;
        if (_duration > d || widget.kind != OneOffKind.contact) {
          _duration = d < 15 ? 15 : (d > 180 ? 60 : d);
        }
      }
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _titleFocus.dispose();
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

    final today = ref.read(todayProvider);
    final flexible = widget.kind == OneOffKind.task || isHabit || isContact;
    final needs = <Need>[
      if (isHabit && _habit == null) Need(_whatKey, 'العادة'),
      if (isContact && _person == null) Need(_whatKey, 'الشخص'),
      if (!isHabit && !isContact && _title.text.trim().isEmpty)
        Need(_whatKey, 'العنوان', focus: _titleFocus),
    ];
    Widget chip(String label, bool on, VoidCallback tap) => ChoiceChip(
      label: Text(label),
      selected: on,
      showCheckmark: false,
      onSelected: (_) => tap(),
    );

    return FormSheet(
      title: widget.kind.label,
      saveLabel: 'أضف',
      saveIcon: Icons.add,
      needs: needs,
      onSave: canSave ? _save : null,
      children: [
        KeyedSubtree(
          key: _whatKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isHabit) ...[
                if (habits.isEmpty)
                  Text(
                    'ما عندك عادات بعد. أضفها من «روتيني».',
                    style: TextStyle(color: c.ink2),
                  ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final r in habits)
                      chip(
                        (r.config as FlexConfig).title,
                        r.key == _habit?.key,
                        () => setState(() {
                          _habit = r;
                          _duration = (r.config as FlexConfig).duration;
                        }),
                      ),
                  ],
                ),
              ] else if (isContact) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final p in people)
                      chip(p.name, _person?.id == p.id, () => _pickPerson(p)),
                    ActionChip(
                      avatar: const Icon(Icons.person_add_alt, size: 18),
                      label: const Text('شخص جديد'),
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
                const SizedBox(height: 10),
                Segmented<String>(
                  values: _methods,
                  labels: [for (final m in _methods) _methodLabels[m]!],
                  selected: _method,
                  small: true,
                  onChanged: (m) => setState(() {
                    _method = m;
                    _duration = _methodMinutes[m]!;
                  }),
                ),
              ] else
                TextField(
                  controller: _title,
                  focusNode: _titleFocus,
                  autofocus: true,
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: switch (widget.kind) {
                      OneOffKind.task => 'وش المهمة؟ مثل: تجديد الرخصة',
                      OneOffKind.period => 'وش الفترة؟ مثل: جلسة مع عميل',
                      OneOffKind.event => 'وش الحدث؟ مثل: موعد أو اجتماع',
                      _ => 'وش نذكّرك فيه؟',
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        // اليوم: اليوم / بكرة / تقويم.
        DayChooser(
          value: _date,
          today: today,
          onChanged: (d) => setState(() {
            _date = d;
            _repeat = _repeat.movedTo(d);
          }),
        ),
        const SizedBox(height: 12),
        if (flexible) ...[
          Segmented<bool>(
            values: const [false, true],
            labels: const ['أي وقت فاضي', 'بوقت محدد'],
            selected: _timed,
            small: true,
            onChanged: (v) => setState(() => _timed = v),
          ),
          const SizedBox(height: 10),
        ],
        if (isReminder)
          TimeField(
            label: 'الساعة',
            value: _start,
            onChanged: (v) => setState(() => _start = v),
          )
        else if (_timed)
          // البداية والنهاية بسطر واحد، والمدة تنحسب.
          TimeRangeField(
            compact: true,
            start: _start,
            end: (_start + _duration) % minutesPerDay,
            onChanged: (s, e) => setState(() {
              _start = s;
              final d = (e - s) % minutesPerDay;
              _duration = d == 0 ? 15 : d;
            }),
          ),
        if (!isReminder && _timed)
          if (lateNote(ref.watch(engineProvider), _start, _duration)
              case final n?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: NoteBox(n, icon: Icons.nights_stay_outlined),
            ),
        // صفوف تعرض القيمة، واللمسة تفتح الاختيار (umar 2026-12-28).
        SettingGroup(
          children: [
            if (!isHabit && !isContact && _parent == null)
              SettingRow(
                label: widget.kind == OneOffKind.task ? 'تتكرر؟' : 'يتكرر؟',
                value: _repeat.labelFor(_date),
                onTap: () async {
                  final r = await pickRepeat(
                    context,
                    title: widget.kind == OneOffKind.task ? 'تتكرر؟' : 'يتكرر؟',
                    initial: _repeat,
                    date: _date,
                  );
                  if (r == null) return;
                  setState(() {
                    _repeat = r;
                    _date = r.firstOn(_date);
                  });
                },
              ),
            if (!isReminder && !_timed) ...[
              SettingRow(
                label: 'الوقت',
                value: _window.label,
                hint: 'التطبيق يختار وقت فاضي مناسب داخلها',
                onTap: () async {
                  final w = await pickOne<Window>(
                    context,
                    title: 'أي فترة؟',
                    subtitle: 'التطبيق يختار وقت فاضي مناسب داخلها',
                    values: const [
                      Window.any,
                      Window.morning,
                      Window.afternoon,
                      Window.night,
                    ],
                    label: (w) => w.label,
                    selected: _window,
                  );
                  if (w != null) setState(() => _window = w);
                },
              ),
              SettingRow(
                label: 'المدة',
                value: fmtDuration(_duration),
                onTap: () async {
                  final d = await pickDurationRow(
                    context,
                    initial: _duration,
                    title: 'كم تاخذ؟',
                    options: const [15, 30, 45, 60, 120],
                  );
                  if (d != null) setState(() => _duration = d);
                },
              ),
            ],
            if (widget.kind != OneOffKind.reminder &&
                widget.kind != OneOffKind.contact &&
                _date.isAfter(ref.read(todayProvider)))
              SettingRow(
                label: 'ذكّرني قبلها',
                value: beforeLabel(_before),
                onTap: () async {
                  final v = await pickOne<int>(
                    context,
                    title: 'ذكّرني قبلها',
                    values: beforeOptions,
                    label: beforeLabel,
                    selected: _before,
                  );
                  if (v != null) setState(() => _before = v);
                },
              ),
          ],
        ),
        if (parents.isNotEmpty || widget.kind == OneOffKind.event)
          MoreOptions(
            summary: widget.kind == OneOffKind.event
                ? 'تذكير بالتهنئة'
                : 'تحت بطاقة',
            children: [
              if (parents.isNotEmpty) ...[
                const FieldLabel('تحت بطاقة'),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    chip('بدون', _parent == null, () {
                      setState(() => _parent = null);
                    }),
                    for (final p in parents)
                      chip(
                        '${p.title} · ${fmtTime(p.start)}',
                        _parent?.key == p.key,
                        () => setState(() {
                          _parent = p;
                          _timed = true;
                          _start = p.start;
                        }),
                      ),
                  ],
                ),
              ],
              if (widget.kind == OneOffKind.event) ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('ذكّرني أهنّئ'),
                  subtitle: const Text('قبل المناسبة بساعة'),
                  value: _congrats,
                  onChanged: (v) => setState(() => _congrats = v),
                ),
                if (_congrats && people.isNotEmpty)
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final p in people)
                        chip(
                          p.name,
                          _congratsPerson?.id == p.id,
                          () => setState(
                            () => _congratsPerson = _congratsPerson?.id == p.id
                                ? null
                                : p,
                          ),
                        ),
                    ],
                  ),
              ],
            ],
          ),
        if (widget.kind != OneOffKind.contact) ...[
          const FieldLabel('كيف أذكّرك في وقته؟'),
          AlertModeChips(
            value: _alert,
            onChanged: (m) => setState(() => _alert = m),
          ),
        ],
      ],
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
    // جلسة أو مهمة بدون وقت لليوم: أول فراغ من الحين، مو وقت فات.
    int? at = timed ? _start : null;
    final today = ref.read(todayProvider);
    if (!timed &&
        _date == today &&
        (isHabit || widget.kind == OneOffKind.task)) {
      at = firstFreeAfter(
        ref.read(dayPlanProvider(today)),
        _duration,
        ref.read(nowMinuteProvider),
      );
      if (at == null && isHabit) {
        toast(context, 'ما بقى وقت فاضي يكفيها اليوم. اختر وقت أو يوم ثاني');
        return;
      }
    }
    final o = OneOff(
      id: newId(),
      kind: widget.kind,
      title: title,
      date: _date,
      start: at,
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
    if (_alert != AlertMode.notify) {
      await setAlertMode(ref, o.itemKey, _alert);
    }
    if (_before > 0) {
      await setBeforeDays(ref, beforeKeyForOneOff(o.id), _before);
    }
    String? sid;
    if (!_repeat.isOnce && _parent == null) {
      sid = await startSeries(
        ref,
        kind: 'oneoff',
        repeat: _repeat,
        from: _date,
        firstId: o.id,
        payload: oneOffPayload(o, alert: _alert, before: _before),
      );
    }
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
        if (sid != null) {
          await stopSeries(
            ref,
            sid,
            from: _date,
            remove: (id) => removeOneOff(ref, id),
          );
        }
        await ctrl.deleteOneOff(o.id);
        return;
      }
      if (moves.isNotEmpty) await ctrl.applyRearrange(_date, moves);
      if (!mounted) return;
      plan = ref.read(dayPlanProvider(_date));
      placed = plan.byKey(o.itemKey);
    }
    if (!mounted) return;
    // ننقلك لمكانه في يومي ونبرزه.
    if (placed != null) {
      ref.read(selectedDayProvider.notifier).set(_date);
      ref.read(revealProvider.notifier).show(o.itemKey);
    }
    Navigator.pop(context);
    final rep = sid == null ? '' : '، وتتكرر ${_repeat.labelFor(_date)}';
    if (widget.kind == OneOffKind.reminder) {
      toast(context, 'انضاف التذكير ${fmtTime(_start)}$rep');
    } else if (placed != null) {
      final conflict = plan.conflicts.any(
        (c) => c.a.key == o.itemKey || c.b.key == o.itemKey,
      );
      toast(
        context,
        conflict
            ? 'انضافت، لكن تتعارض مع موعد ثابت$rep'
            : 'انضافت ${fmtTime(placed.start)}$rep',
      );
    } else {
      toast(context, 'ما فيه وقت فاضي لها في هذا اليوم');
    }
  }
}
