part of 'habits_view.dart';

// ---------------------------------------------------------------------------
// لمسة على يوم في «الأسبوع»: مكتمل = سجله، مجدول = وقته، سابق فاضي = «سجّل
// لهذا اليوم»، وجاي فاضي = «خطّط لجلسة». الأوقات من فراغات «يومي» نفسها.
// ---------------------------------------------------------------------------

String _dayName(Day d, Day today) => d == today
    ? 'اليوم'
    : d == today.next
    ? 'بكرة'
    : fmtDayLong(d);

Future<void> _tapDay(BuildContext context, WidgetRef ref, _Habit h, Day d) {
  switch (h.days[d]!) {
    case _DayState.done:
      return _showRecord(context, ref, h, d);
    case _DayState.planned:
      return _showSession(context, ref, h, d);
    case _DayState.none:
      if (d.isAfter(h.today)) return _planSession(context, ref, h, day: d);
      return _logPast(context, ref, h, d);
  }
}

/// ورقة بعنوان، صفوف، وأزرار. ترجّع اسم الزر.
Future<String?> _ask(
  BuildContext context, {
  required String title,
  required String subtitle,
  List<Widget> rows = const [],
  required List<(String, String)> actions,
  bool primary = true,
}) => showAppSheet<String>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  builder: (ctx) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetHeader(title, subtitle: subtitle),
          ...rows,
          for (final (k, (id, label)) in actions.indexed)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: PillButton(
                label: label,
                soft: !primary || k > 0,
                expand: true,
                onPressed: () => Navigator.pop(ctx, id),
              ),
            ),
        ],
      ),
    ),
  ),
);

Future<void> _logPast(
  BuildContext context,
  WidgetRef ref,
  _Habit h,
  Day d,
) async {
  if (d == h.today) return h.log(context, ref);
  final pick = await _ask(
    context,
    title: 'سجّل لهذا اليوم',
    subtitle: '${h.cfg.title} · ${fmtDayLong(d)}',
    actions: [('log', h.verb)],
  );
  if (pick == null || !context.mounted) return;
  await h.log(context, ref, day: d);
}

/// جلسات العادة المسجّلة في يوم.
List<PlanItem> _doneItems(WidgetRef ref, _Habit h, Day d) => [
  for (final i in sessionItemsOf(ref, d, h.rule.key))
    if (i.isDoneLike) i,
];

/// سجل يوم مكتمل: الكمية والساعة، والتصحيح والحذف.
Future<void> _showRecord(
  BuildContext context,
  WidgetRef ref,
  _Habit h,
  Day d,
) async {
  final items = _doneItems(ref, h, d);
  final at = [
    for (final i in items)
      if (i.log?.doneAt case final m?) fmtTime(m % minutesPerDay),
  ];
  final pick = await _ask(
    context,
    title: '${h.cfg.title} · ${h.resultOn(d)}',
    subtitle: [
      _dayName(d, h.today),
      if (at.isNotEmpty) 'انسجّلت ${at.join(' و')}',
    ].join(' · '),
    primary: false,
    actions: [
      if (h.hasAmount) ('edit', 'عدّل'),
      if (items.length == 1) ('time', 'غيّر الوقت'),
      ('delete', 'احذف التسجيل'),
    ],
  );
  if (pick == null || !context.mounted) return;
  switch (pick) {
    case 'edit':
      await _editRecord(context, ref, h, d);
    case 'time':
      final log = items.single.log!;
      final m = await pickTime(
        context,
        initial: (log.doneAt ?? items.single.start) % minutesPerDay,
        title: 'متى؟',
      );
      if (m == null || !context.mounted) return;
      if (d == h.today && m > ref.read(nowMinuteProvider)) {
        toast(context, 'هالوقت ما جا للحين.');
        return;
      }
      final snap = UndoSnap.take(context);
      await ref
          .read(appDataProvider.notifier)
          .restoreLog(log.copyWith(doneAt: m));
      if (context.mounted) {
        undoToast(context, snap, '${h.cfg.title}: صارت ${fmtTime(m)}.');
      }
    case 'delete':
      await _removeRecord(context, ref, h, d);
  }
}

/// تصحيح الكمية. لو اليوم فيه أكثر من جلسة تختار أي وحدة.
Future<void> _editRecord(
  BuildContext context,
  WidgetRef ref,
  _Habit h,
  Day d,
) async {
  if (_doneItems(ref, h, d).length > 1) {
    // كل جلسة برقمها: صفحة السجل تصحّح كل وحدة لحالها.
    await openLogPage(
      context,
      id: h.rule.key,
      title: h.cfg.title,
      icon: h.cfg.icon,
    );
    return;
  }
  await h.log(context, ref, day: d, replace: true);
}

Future<void> _removeRecord(
  BuildContext context,
  WidgetRef ref,
  _Habit h,
  Day d,
) async {
  final snap = UndoSnap.take(context);
  final ctrl = ref.read(appDataProvider.notifier);
  final extras = {
    for (final o in ref.read(appDataProvider).oneOffs)
      if (o.habitKey == h.rule.key && o.date == d) o.itemKey: o,
  };
  for (final i in _doneItems(ref, h, d)) {
    await ctrl.undo(d, i.key);
    // جلسة انضافت مع التسجيل نفسه (مو مخططة قبله) تروح معه.
    final o = extras[i.key];
    final at = i.log?.doneAt;
    if (o != null &&
        (d.isBefore(h.today) ||
            (at != null && (o.start ?? 0) + o.duration <= at))) {
      await ctrl.deleteOneOff(o.id);
    }
  }
  if (!context.mounted) return;
  undoToast(
    context,
    snap,
    d == h.today
        ? '${h.cfg.title}: رجعت لقائمة اليوم.'
        : '${h.cfg.title}: انحذف تسجيل ${fmtDayLong(d)}.',
  );
}

/// جلسة مجدولة: سجّلها، غيّر وقتها، أو شيلها.
Future<void> _showSession(
  BuildContext context,
  WidgetRef ref,
  _Habit h,
  Day d,
) async {
  final item = sessionItemsOf(
    ref,
    d,
    h.rule.key,
  ).where((i) => i.status == ItemStatus.pending).firstOrNull;
  if (item == null) return;
  final pick = await _ask(
    context,
    title: 'جلسة ${h.cfg.title}',
    subtitle:
        '${_dayName(d, h.today)} · ${fmtRange(item.start, item.end % minutesPerDay)}',
    primary: d == h.today,
    actions: [
      if (d == h.today) ('log', h.verb),
      ('time', 'غيّر الوقت'),
      ('remove', 'شيلها من الجدول'),
    ],
  );
  if (pick == null || !context.mounted) return;
  final ctrl = ref.read(appDataProvider.notifier);
  final one = ref
      .read(appDataProvider)
      .oneOffs
      .where((o) => o.itemKey == item.key)
      .firstOrNull;
  switch (pick) {
    case 'log':
      await h.log(context, ref);
    case 'time':
      final m = await pickTime(context, initial: item.start, title: 'متى؟');
      if (m == null || !context.mounted) return;
      if (d == h.today && m <= ref.read(nowMinuteProvider)) {
        toast(context, 'هالوقت فات. اختر وقت جاي.');
        return;
      }
      final old = item.start;
      if (one != null) {
        await ctrl.updateOneOff(OneOff.fromJson({...one.toJson(), 'start': m}));
      } else {
        await ctrl.moveOnce(d, item, m);
      }
      if (!context.mounted) return;
      toast(
        context,
        'جلسة ${h.cfg.title}: ${_dayName(d, h.today)} ${fmtTime(m)}.',
        actionLabel: 'تراجع',
        onAction: () async {
          if (one != null) {
            await ctrl.updateOneOff(one);
          } else {
            await ctrl.moveOnce(d, item, old);
          }
        },
      );
    case 'remove':
      if (one != null) {
        await ctrl.deleteOneOff(one.id);
      } else {
        await ctrl.setStatus(d, item, ItemStatus.skipped);
      }
      if (!context.mounted) return;
      toast(
        context,
        'انشالت جلسة ${h.cfg.title} من ${_dayName(d, h.today)}.',
        actionLabel: 'تراجع',
        onAction: () =>
            one != null ? ctrl.addOneOff(one) : ctrl.undo(d, item.key),
      );
  }
}

// -- «خطّط لجلسة» --------------------------------------------------------------

/// وقت فاضي يكفي الجلسة.
class _Slot {
  const _Slot(this.day, this.start, this.until);
  final Day day;
  final int start;
  final int until;
  String label(Day today) => '${_dayName(day, today)} ${fmtTime(start)}';
}

/// أقرب الأوقات الفاضية في «يومي» اللي تكفي الجلسة. بدون [day] وقت من كل
/// يوم، والأيام اللي فيها الجلسة نفسها آخر شي.
List<_Slot> _freeSlots(WidgetRef ref, _Habit h, {Day? day, int count = 3}) {
  final now = ref.watch(nowMinuteProvider);
  final dur = h.cfg.duration;
  // الفترة اللي اخترتها للعادة أول (الليل، الصباح…)، ثم أي وقت من صحوتك.
  List<_Slot> of(Day d) {
    final plan = ref.watch(dayPlanProvider(d));
    final gaps = freeGaps(
      plan,
      from: d == h.today ? now + 5 : 0,
      minLength: dur,
    );
    List<_Slot> within(Window w) {
      final span = ScheduleEngine.windowSpan(
        w,
        plan.prayers,
        plan.wake,
        plan.bedtime,
      );
      return [
        for (final g in gaps)
          if ((((g.start < span.start ? span.start : g.start) + 4) ~/ 5) * 5
              case final s when s + dur <= g.end && s + dur <= span.end)
            _Slot(d, s, g.end),
      ];
    }

    final own = within(h.cfg.windowFor(0));
    return own.isEmpty ? within(Window.any) : own;
  }

  if (day != null) return of(day).take(count).toList();
  final free = <_Slot>[], second = <_Slot>[];
  for (var k = 0; k < 7 && free.length < count; k++) {
    final d = h.today.add(k);
    final s = of(d).firstOrNull;
    if (s == null) continue;
    final has = (h.days[d] ?? _DayState.none) != _DayState.none;
    (has ? second : free).add(s);
  }
  return [...free, ...second].take(count).toList();
}

Future<void> _planSession(
  BuildContext context,
  WidgetRef ref,
  _Habit h, {
  Day? day,
}) async {
  final pick = await showAppSheet<Object>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (ctx) => Consumer(
      builder: (ctx, ref, _) {
        final c = ctx.c;
        final slots = _freeSlots(ref, h, day: day);
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SheetHeader(
                  'خطّط لجلسة ${h.cfg.title}',
                  subtitle: slots.isEmpty
                      ? 'ما لقينا وقت فاضي يكفي ${fmtDuration(h.cfg.duration)}'
                      : 'أوقات فاضية في يومك تكفي ${fmtDuration(h.cfg.duration)}',
                ),
                if (slots.isNotEmpty)
                  Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: c.card,
                      borderRadius: BorderRadius.circular(R.md),
                      border: Border.all(color: c.line),
                    ),
                    child: Column(
                      children: [
                        for (final (k, s) in slots.indexed) ...[
                          if (k > 0) Divider(height: 1, color: c.line),
                          InkWell(
                            onTap: () => Navigator.pop(ctx, s),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 11,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          s.label(h.today),
                                          style: T.cardTitle,
                                        ),
                                        Text(
                                          'فاضي لين ${fmtTime(s.until % minutesPerDay)}',
                                          style: T.meta.copyWith(
                                            color: c.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(Icons.add, color: c.accent),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: 10),
                PillButton(
                  label: 'وقت ثاني',
                  soft: true,
                  expand: true,
                  onPressed: () => Navigator.pop(ctx, true),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  if (pick == null || !context.mounted) return;
  if (pick is _Slot) return _addSession(context, ref, h, pick.day, pick.start);
  final r = await showAppSheet<(Day, int)>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (_) => _PlanSheet(
      cfg: h.cfg,
      today: h.today,
      now: ref.read(nowMinuteProvider),
      day: day,
    ),
  );
  if (r == null || !context.mounted) return;
  await _addSession(context, ref, h, r.$1, r.$2);
}

Future<void> _addSession(
  BuildContext context,
  WidgetRef ref,
  _Habit h,
  Day day,
  int start,
) async {
  final snap = UndoSnap.take(context);
  await ref
      .read(appDataProvider.notifier)
      .addOneOff(
        OneOff(
          id: newId(),
          kind: OneOffKind.habitSession,
          title: 'جلسة: ${h.cfg.title}',
          date: day,
          start: start,
          duration: h.cfg.duration,
          habitKey: h.rule.key,
          icon: h.cfg.icon,
        ),
      );
  if (!context.mounted) return;
  undoToast(
    context,
    snap,
    'انضافت جلسة ${h.cfg.title} لجدولك: ${_dayName(day, h.today)} ${fmtTime(start)}. تنحسب لما تسجّلها.',
  );
}

// -- ⋯ ------------------------------------------------------------------------

Future<void> _habitMenu(BuildContext context, WidgetRef ref, _Habit h) async {
  final pick = await showAppSheet<String>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetHeader(h.cfg.title, subtitle: ruleSummary(h.cfg)),
            for (final (id, icon, title, sub) in [
              ('edit', Icons.tune, 'إعدادات العادة', 'التكرار والمدة والوقت'),
              if (h.paused)
                ('resume', Icons.play_arrow, 'كمّلها', 'ترجع ليومك من اليوم')
              else
                (
                  'pause',
                  Icons.pause,
                  'وقّفها مؤقتًا',
                  'تختفي من يومك وما تنحسب عليك',
                ),
              ('log', Icons.history, 'سجلّها', 'كل المرات السابقة'),
            ])
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(icon, color: ctx.c.ink2),
                title: Text(title, style: T.body),
                subtitle: Text(sub, style: T.meta.copyWith(color: ctx.c.muted)),
                onTap: () => Navigator.pop(ctx, id),
              ),
          ],
        ),
      ),
    ),
  );
  if (pick == null || !context.mounted) return;
  final ctrl = ref.read(appDataProvider.notifier);
  switch (pick) {
    case 'edit':
      final next = await editRuleConfig(context, h.cfg);
      if (next != null && context.mounted) {
        await saveWithPreview(context, ref, h.rule, next);
      }
    case 'pause':
      final n = await pickOne<int>(
        context,
        title: 'توقّفها لمتى؟',
        values: const [7, 14, 30, 0],
        label: (d) => switch (d) {
          7 => 'أسبوع',
          14 => 'أسبوعين',
          30 => 'شهر',
          _ => 'لين أكمّلها',
        },
        selected: null,
      );
      if (n == null) return;
      await ctrl.pauseRule(
        h.rule.key,
        from: h.today,
        until: n == 0 ? null : h.today.add(n - 1),
      );
      if (!context.mounted) return;
      toast(
        context,
        '${h.cfg.title}: موقوفة مؤقتًا.',
        actionLabel: 'تراجع',
        onAction: () => ctrl.resumeRule(h.rule.key),
      );
    case 'resume':
      await ctrl.resumeRule(h.rule.key);
    case 'log':
      await openLogPage(
        context,
        id: h.rule.key,
        title: h.cfg.title,
        icon: h.cfg.icon,
      );
  }
}

/// يوم وساعة من اختيارك.
class _PlanSheet extends StatefulWidget {
  const _PlanSheet({
    required this.cfg,
    required this.today,
    required this.now,
    this.day,
  });
  final Day? day;
  final FlexConfig cfg;
  final Day today;
  final int now;
  @override
  State<_PlanSheet> createState() => _PlanSheetState();
}

class _PlanSheetState extends State<_PlanSheet> {
  late Day _day;
  late int _time;

  @override
  void initState() {
    super.initState();
    _time = widget.cfg.preferred ?? 18 * 60;
    // وقتها المعتاد فات اليوم: نقترح بكرة.
    _day =
        widget.day ?? (_time > widget.now ? widget.today : widget.today.next);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final past = _day == widget.today && _time <= widget.now;
    return FormSheet(
      title: 'جلسة ${widget.cfg.title}',
      saveLabel: 'أضفها للجدول',
      onSave: past ? null : () => Navigator.pop(context, (_day, _time)),
      children: [
        const FieldLabel('أي يوم؟'),
        OptionGrid(
          columns: 4,
          children: [
            for (var k = 0; k < 8; k++)
              OptionTile(
                label: switch (k) {
                  0 => 'اليوم',
                  1 => 'بكرة',
                  7 => nums(fmtDayShort(widget.today.add(k))),
                  _ => arabicWeekdays[widget.today.add(k).weekday]!,
                },
                selected: _day == widget.today.add(k),
                onTap: () => setState(() => _day = widget.today.add(k)),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TimeField(
          label: 'الساعة',
          value: _time,
          onChanged: (v) => setState(() => _time = v),
        ),
        if (past) ...[
          const SizedBox(height: 8),
          Text(
            'هالوقت فات. اختر وقت جاي، أو سجّلها من «اليوم».',
            style: T.meta.copyWith(color: c.amber),
          ),
        ],
      ],
    );
  }
}
