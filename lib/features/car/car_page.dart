import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/pickers.dart';
import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/fx.dart';
import '../../state/providers.dart';
import '../logs/log_page.dart' show openLogPage;
import 'car_model.dart';
import '../../data/library.dart' show libraryEntries;
import '../routine/labels.dart' show recurrenceLabel;
import '../routine/preview.dart' show saveWithPreview;
import '../routine/rule_editors.dart' show editRuleConfig;
import '../../core/app_sheet.dart';

// ---------------------------------------------------------------------------
// «سيارتي»: الصفحة، وأوراق الإدخال، وبطاقة يومي.
// ---------------------------------------------------------------------------

Future<void> openCarPage(BuildContext context) => Navigator.of(
  context,
  rootNavigator: true,
).push(MaterialPageRoute<void>(builder: (_) => const CarPage()));

Future<void> saveCar(WidgetRef ref, Car car) => ref
    .read(appDataProvider.notifier)
    .setMeta(carKey, jsonEncode(car.toJson()));

Future<void> saveCarTasks(WidgetRef ref, List<CarTask> tasks) => ref
    .read(appDataProvider.notifier)
    .setMeta(carTasksKey, jsonEncode([for (final t in tasks) t.toJson()]));

/// يضيف قيدًا للسجل، ويحدّث العداد وآخر مرة للبند لو فيه.
Future<void> addCarEntry(WidgetRef ref, CarEntry e) async {
  final meta = ref.read(appDataProvider).meta;
  final log = [e, ...carLogOf(meta)];
  await ref
      .read(appDataProvider.notifier)
      .setMeta(carLogKey, jsonEncode([for (final x in log) x.toJson()]));
  final car = carOf(meta);
  if (car != null && e.km != null && (car.km == null || e.km! >= car.km!)) {
    await saveCar(ref, car.copyWith(km: e.km, kmAt: e.date));
  }
  if (e.taskId != null) {
    final tasks = carTasksOf(meta);
    final km = e.km ?? car?.kmOn(e.date);
    await saveCarTasks(ref, [
      for (final t in tasks)
        t.id == e.taskId ? t.copyWith(lastKm: km, lastDate: e.date) : t,
    ]);
  }
}

/// «صار شي › السيارة»: بنزين، بنشر، عطل… يدخل سجل السيارة.
Future<void> logCarFromSudden(WidgetRef ref, String what, Day d, int at) =>
    addCarEntry(ref, CarEntry(id: newId(), date: d, at: at, title: what));

Future<void> deleteCarEntry(WidgetRef ref, String id) => ref
    .read(appDataProvider.notifier)
    .setMeta(
      carLogKey,
      jsonEncode([
        for (final x in carLogOf(ref.read(appDataProvider).meta))
          if (x.id != id) x.toJson(),
      ]),
    );

Widget _numField(
  TextEditingController c,
  String label, {
  String? suffix,
  bool autofocus = false,
}) => TextField(
  controller: c,
  autofocus: autofocus,
  keyboardType: TextInputType.number,
  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
  decoration: InputDecoration(labelText: label, suffixText: suffix),
);

/// إعداد السيارة: اسمها، العداد، وكم تمشي بالشهر.
Future<void> showCarSetup(BuildContext context, WidgetRef ref) {
  final car = carOf(ref.read(appDataProvider).meta);
  final name = TextEditingController(text: car?.name ?? 'سيارتي');
  final km = TextEditingController(text: car?.km?.toString() ?? '');
  var per = car?.perMonth ?? 1500;
  return showAppSheet<void>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => FormSheet(
        title: car == null ? 'أضف سيارتك' : 'سيارتك',
        subtitle: 'نذكّرك بالصيانة بالكيلو أو بالشهور، والأوراق بتاريخها',
        saveLabel: 'احفظ',
        onSave: () async {
          final today = ref.read(todayProvider);
          final k = int.tryParse(km.text);
          await saveCar(
            ref,
            Car(
              name: name.text.trim().isEmpty ? 'سيارتي' : name.text.trim(),
              km: k ?? car?.km,
              kmAt: k != null ? today : car?.kmAt,
              perMonth: per,
            ),
          );
          if (ref.read(appDataProvider).meta[carTasksKey] == null) {
            await saveCarTasks(ref, defaultCarTasks);
          }
          if (ctx.mounted) Navigator.pop(ctx);
        },
        children: [
          TextField(
            controller: name,
            decoration: const InputDecoration(labelText: 'اسمها'),
          ),
          const SizedBox(height: 10),
          _numField(km, 'العداد الحين', suffix: 'كم'),
          const SizedBox(height: 14),
          const Text('كم تمشي بالشهر تقريبًا؟', style: T.label),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final v in const [500, 1000, 1500, 2000, 3000, 4000])
                ChoiceChip(
                  label: Text(nums('${fmtThousands(v)} كم')),
                  selected: per == v,
                  showCheckmark: false,
                  onSelected: (_) => set(() => per = v),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'نقدّر العداد بين المرّات من هذا الرقم، ونسألك عنه مرة بالشهر.',
            style: T.meta.copyWith(color: ctx.c.muted),
          ),
        ],
      ),
    ),
  );
}

/// «كم العداد؟»
Future<void> showKmSheet(BuildContext context, WidgetRef ref) {
  final car = carOf(ref.read(appDataProvider).meta);
  if (car == null) return showCarSetup(context, ref);
  final today = ref.read(todayProvider);
  final km = TextEditingController();
  return showAppSheet<void>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) => FormSheet(
      title: 'كم العداد؟',
      subtitle: car.km == null
          ? null
          : nums('تقديرنا ${fmtThousands(car.kmOn(today)!)} كم'),
      saveLabel: 'احفظ',
      onSave: () async {
        final k = int.tryParse(km.text);
        if (k != null) {
          // معدّلك الشهري يتعدّل من الفرق الحقيقي.
          var per = car.perMonth;
          if (car.km != null && car.kmAt != null) {
            final days = today.difference(car.kmAt!);
            if (days >= 20 && k > car.km!) {
              per = ((k - car.km!) * 30 / days).round().clamp(100, 10000);
            }
          }
          await saveCar(ref, car.copyWith(km: k, kmAt: today, perMonth: per));
          Fx.tap();
        }
        if (ctx.mounted) Navigator.pop(ctx);
      },
      children: [_numField(km, 'العداد', suffix: 'كم', autofocus: true)],
    ),
  );
}

/// «سوّيتها»: متى، العداد، التكلفة، المكان.
Future<void> showCarDoneSheet(
  BuildContext context,
  WidgetRef ref, {
  CarTask? task,
  String? title,
}) {
  final meta = ref.read(appDataProvider).meta;
  final car = carOf(meta);
  final today = ref.read(todayProvider);
  final now = ref.read(nowMinuteProvider);
  final what = TextEditingController(text: task?.title ?? title ?? '');
  final km = TextEditingController(text: car?.kmOn(today)?.toString() ?? '');
  final cost = TextEditingController();
  final place = TextEditingController();
  var date = today;
  return showAppSheet<void>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => FormSheet(
        title: task == null ? 'سجّل في سيارتي' : task.title,
        subtitle: 'ينحفظ في سجل السيارة في «سجلّاتي»',
        saveLabel: 'سجّل',
        onSave: () async {
          final t = what.text.trim();
          if (t.isEmpty) return;
          // «تراجع» يرجّع السيارة كما كانت (السجل والعداد والمهام).
          final snap = {
            for (final k in const ['car.config', 'car.tasks', carLogKey])
              k: ref.read(appDataProvider).meta[k] ?? '',
          };
          await addCarEntry(
            ref,
            CarEntry(
              id: newId(),
              date: date,
              at: date == today ? now : 12 * 60,
              title: t,
              taskId: task?.id,
              km: int.tryParse(km.text),
              cost: int.tryParse(cost.text),
              place: place.text.trim(),
            ),
          );
          Fx.tap();
          if (ctx.mounted) Navigator.pop(ctx);
          if (context.mounted) {
            toast(
              context,
              'سجّلنا «$t» في سيارتي ✓',
              actionLabel: 'تراجع',
              onAction: () async {
                final ctrl = ref.read(appDataProvider.notifier);
                for (final e in snap.entries) {
                  await ctrl.setMeta(e.key, e.value);
                }
              },
            );
          }
        },
        children: [
          if (task == null) ...[
            TextField(
              controller: what,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'وش سوّيت؟'),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: [
                for (final x in const ['بنزين', 'غسيل', 'بنشر', 'ورشة'])
                  ActionChip(
                    label: Text(x),
                    onPressed: () => set(() => what.text = x),
                  ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          SmallButton(
            icon: Icons.event_outlined,
            label: date == today ? 'اليوم' : fmtDayLong(date),
            onTap: () async {
              final d = await pickDay(
                ctx,
                from: today,
                first: today.add(-730),
                last: today,
                initial: date,
                title: 'متى؟',
              );
              if (d != null) set(() => date = d);
            },
          ),
          const SizedBox(height: 10),
          _numField(km, 'العداد', suffix: 'كم'),
          const SizedBox(height: 10),
          _numField(cost, 'التكلفة (اختياري)', suffix: 'ر.س'),
          const SizedBox(height: 10),
          TextField(
            controller: place,
            decoration: const InputDecoration(labelText: 'المكان (اختياري)'),
          ),
        ],
      ),
    ),
  );
}

/// بند صيانة أو ورقة: كل كم، آخر مرة، أو تاريخ الانتهاء.
Future<void> showCarTaskSheet(
  BuildContext context,
  WidgetRef ref,
  CarTask task,
) {
  final everyKm = TextEditingController(text: task.everyKm?.toString() ?? '');
  final everyM = TextEditingController(
    text: task.everyMonths?.toString() ?? '',
  );
  final lastKm = TextEditingController(text: task.lastKm?.toString() ?? '');
  var lastDate = task.lastDate;
  var expires = task.expires;
  var on = task.on;
  final today = ref.read(todayProvider);
  return showAppSheet<void>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => FormSheet(
        title: task.title,
        subtitle: task.paper
            ? 'نذكّرك قبل أسبوعين وقبل يوم'
            : 'أيهما أول: الكيلو أو الشهور',
        saveLabel: 'احفظ',
        onSave: () async {
          final tasks = carTasksOf(ref.read(appDataProvider).meta);
          final ek = int.tryParse(everyKm.text);
          final em = int.tryParse(everyM.text);
          final updated = task.copyWith(
            everyKm: ek,
            clearKm: ek == null,
            everyMonths: em,
            clearMonths: em == null,
            lastKm: int.tryParse(lastKm.text),
            lastDate: lastDate,
            expires: expires,
            on: on,
          );
          await saveCarTasks(ref, [
            for (final t in tasks) t.id == task.id ? updated : t,
          ]);
          if (ctx.mounted) Navigator.pop(ctx);
        },
        children: [
          if (task.paper) ...[
            const Text('تنتهي في', style: T.label),
            const SizedBox(height: 6),
            SmallButton(
              icon: Icons.event_outlined,
              label: expires == null ? 'اختر التاريخ' : fmtDayLong(expires!),
              onTap: () async {
                final d = await pickDay(
                  ctx,
                  from: today,
                  first: today.add(-365),
                  last: today.add(3650),
                  initial: expires ?? today.add(30),
                  title: 'تاريخ الانتهاء',
                );
                if (d != null) set(() => expires = d);
              },
            ),
          ] else ...[
            Row(
              children: [
                Expanded(child: _numField(everyKm, 'كل', suffix: 'كم')),
                const SizedBox(width: 8),
                Expanded(child: _numField(everyM, 'أو كل', suffix: 'شهر')),
              ],
            ),
            const SizedBox(height: 14),
            const Text('آخر مرة', style: T.label),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(child: _numField(lastKm, 'على عداد', suffix: 'كم')),
                const SizedBox(width: 8),
                Expanded(
                  child: SmallButton(
                    icon: Icons.event_outlined,
                    label: lastDate == null
                        ? 'التاريخ'
                        : fmtDayShort(lastDate!),
                    onTap: () async {
                      final d = await pickDay(
                        ctx,
                        from: today,
                        first: today.add(-1825),
                        last: today,
                        initial: lastDate ?? today,
                        title: 'آخر مرة',
                      );
                      if (d != null) set(() => lastDate = d);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'الأرقام الافتراضية شائعة، والأدق اللي في دليل سيارتك.',
              style: T.meta.copyWith(color: ctx.c.muted),
            ),
          ],
          const SizedBox(height: 10),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('ذكّرني فيه'),
            value: on,
            onChanged: (v) => set(() => on = v),
          ),
        ],
      ),
    ),
  );
}

class CarPage extends ConsumerWidget {
  const CarPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final today = ref.watch(todayProvider);
    final car = carOf(meta);
    final tasks = carTasksOf(meta);
    final log = carLogOf(meta);
    if (car == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('سيارتي')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            MCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.directions_car_outlined,
                    size: 40,
                    color: c.accent,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'صيانة سيارتك بمواعيدها',
                    textAlign: TextAlign.center,
                    style: T.cardTitle,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'الزيت والكفرات والبطارية بالكيلو أو بالشهور، والاستمارة والتأمين والفحص بتاريخها. '
                    'العداد تكتبه أنت، بدون GPS.',
                    textAlign: TextAlign.center,
                    style: T.meta.copyWith(color: c.muted),
                  ),
                  const SizedBox(height: 12),
                  PrimaryButton(
                    label: 'أضف سيارتك',
                    onPressed: () => showCarSetup(context, ref),
                  ),
                ],
              ),
            ),
            if (log.isNotEmpty) ...[
              const SizedBox(height: 12),
              _LogLink(count: log.length),
            ],
          ],
        ),
      );
    }
    final kmNow = car.kmOn(today);
    Widget taskRow(CarTask t) {
      final d = dueOf(t, car, today);
      final hot = d != null && d.soon;
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: IconSquare(
          iconFor(t.icon),
          bg: hot ? c.nowSoft : null,
          fg: hot ? c.now : null,
        ),
        title: Text(t.title, style: T.body),
        subtitle: Text(
          !t.on
              ? 'موقف'
              : t.paper && t.expires == null
              ? 'حط تاريخ الانتهاء'
              : d?.text ?? 'سجّل آخر مرة',
          style: T.meta.copyWith(color: hot ? c.now : c.muted),
        ),
        trailing: t.paper
            ? EnterChevron(color: c.muted)
            : TextButton(
                onPressed: () => showCarDoneSheet(context, ref, task: t),
                child: const Text('خلّصتها'),
              ),
        onTap: () => showCarTaskSheet(context, ref, t),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(car.name),
        actions: [
          IconButton(
            tooltip: 'إعداد السيارة',
            onPressed: () => showCarSetup(context, ref),
            icon: const Icon(Icons.tune),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
        children: [
          MCard(
            onTap: () => showKmSheet(context, ref),
            child: Row(
              children: [
                Icon(Icons.speed_outlined, color: c.accent),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        kmNow == null
                            ? 'كم العداد؟'
                            : nums('${fmtThousands(kmNow)} كم'),
                        style: T.cardTitle,
                      ),
                      Text(
                        car.kmAt == null
                            ? 'اكتبه عشان نحسب الصيانة'
                            : car.kmAt == today
                            ? 'كتبته اليوم'
                            : nums(
                                'تقدير من آخر قراءة ${fmtDayShort(car.kmAt!)} · ${fmtThousands(car.perMonth)} كم بالشهر',
                              ),
                        style: T.meta.copyWith(color: c.muted),
                      ),
                    ],
                  ),
                ),
                Text('حدّثه', style: T.label.copyWith(color: c.accent)),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text('الصيانة', style: T.label.copyWith(color: c.muted)),
          for (final t in tasks.where((t) => !t.paper)) taskRow(t),
          const SizedBox(height: 8),
          Text('الأوراق', style: T.label.copyWith(color: c.muted)),
          for (final t in tasks.where((t) => t.paper)) taskRow(t),
          const SizedBox(height: 8),
          Text('الغسيل', style: T.label.copyWith(color: c.muted)),
          const _WashRow(),
          const SizedBox(height: 12),
          PillButton(
            label: 'سجّل شي ثاني (بنزين، غسيل…)',
            icon: Icons.add,
            soft: true,
            expand: true,
            onPressed: () => showCarDoneSheet(context, ref),
          ),
          const SizedBox(height: 12),
          _LogLink(count: log.length),
        ],
      ),
    );
  }
}

/// غسيل السيارة: موعد متكرر في جدولك مع سعر اختياري يدخل «تكلفة روتيني».
class _WashRow extends ConsumerWidget {
  const _WashRow();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    if (ref.watch(appDataProvider.select((d) => d.profile)) == null) {
      return const SizedBox.shrink();
    }
    final today = ref.watch(todayProvider);
    final rule = ref
        .watch(engineProvider)
        .rulesOn(today, includePaused: true)
        .where((r) => r.key == 'car:wash')
        .firstOrNull;
    final cfg = rule?.config;
    Future<void> edit() async {
      final initial =
          cfg ?? libraryEntries.firstWhere((e) => e.key == 'car:wash').build();
      final next = await editRuleConfig(
        context,
        initial,
        weekend: ref.read(appDataProvider).profile!.weekend,
      );
      if (next != null && context.mounted) {
        await saveWithPreview(context, ref, rule, next, key: 'car:wash');
      }
    }

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: IconSquare(iconFor('carwash')),
      title: const Text('غسيل السيارة', style: T.body),
      subtitle: Text(
        cfg is FlexConfig
            ? nums(
                '${recurrenceLabel(cfg.recurrence)}${cfg.price == null ? '' : ' · ${cfg.price} ر.س'}',
              )
            : 'حط له موعد بالأسبوع أو بالشهر، وسعره لو تبغى',
        style: T.meta.copyWith(color: c.muted),
      ),
      trailing: cfg == null
          ? TextButton(onPressed: edit, child: const Text('أضف'))
          : EnterChevron(color: c.muted),
      onTap: edit,
    );
  }
}

class _LogLink extends StatelessWidget {
  const _LogLink({required this.count});
  final int count;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return MCard(
      onTap: () =>
          openLogPage(context, id: 'car', title: 'سجل السيارة', icon: 'car'),
      child: Row(
        children: [
          Icon(Icons.insights_outlined, color: c.ink2),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              count == 0 ? 'سجل السيارة' : nums('سجل السيارة · $count'),
              style: T.body,
            ),
          ),
          EnterChevron(color: c.muted),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// بطاقة يومي: «كم العداد؟» مرة بالشهر، والمستحق في يوم بدون دوام.
// ---------------------------------------------------------------------------

/// أقرب يوم بدون دوام (خلال أسبوع) فيه ساعة فاضية بين 9 الصبح و8 الليل.
(Day, int)? carSlot(WidgetRef ref, Day from) {
  final today = ref.read(todayProvider);
  final now = ref.read(nowMinuteProvider);
  for (var k = 0; k <= 7; k++) {
    final d = from.add(k);
    final plan = ref.read(dayPlanProvider(d));
    if (!plan.workOff && plan.items.any((i) => i.kind == ItemKind.work)) {
      continue;
    }
    for (var t = 9 * 60; t + 60 <= 20 * 60; t += 15) {
      if (d == today && t <= now) continue;
      if (ScheduleEngine.isFree(plan.busy, t, t + 60)) return (d, t);
    }
  }
  return null;
}

class CarDayCard extends ConsumerWidget {
  const CarDayCard({super.key, required this.date});
  final Day date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    if (date != today) return const SizedBox.shrink();
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final car = carOf(meta);
    if (car == null) return const SizedBox.shrink();
    final c = context.c;
    final hide = meta['car.hide.${today.key}'] == '1';
    if (hide) return const SizedBox.shrink();
    final ctrl = ref.read(appDataProvider.notifier);
    final due = carDues(meta, today).where((d) => d.soon).firstOrNull;
    final plannedKey = due == null ? null : 'car.planned.${due.task.id}';
    final planned = plannedKey == null ? null : meta[plannedKey];
    final ask = car.askKm(today);
    if (due == null && !ask) return const SizedBox.shrink();
    if (due != null && planned != null) {
      // حطّيناه في يوم: ما نكرر البطاقة لين يجي يومه.
      final p = Day.parse(planned);
      if (today.isBefore(p)) return const SizedBox.shrink();
    }
    final title = due != null
        ? '${due.task.title} · ${due.text}'
        : 'كم عداد ${car.name}؟';
    final sub = due != null
        ? (due.task.paper
              ? 'جدّدها وحدّث التاريخ'
              : 'نحطها لك في أقرب وقت فاضي بدون دوام')
        : 'مرة بالشهر، عشان نحسب الصيانة صح';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: MCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconSquare(
                  due == null ? Icons.speed_outlined : iconFor(due.task.icon),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: T.cardTitle),
                      Text(sub, style: T.meta.copyWith(color: c.muted)),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'مو اليوم',
                  onPressed: () => ctrl.setMeta('car.hide.${today.key}', '1'),
                  icon: Icon(Icons.close, size: 18, color: c.muted),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (due == null)
                  SmallButton(
                    primary: true,
                    icon: Icons.edit_outlined,
                    label: 'اكتب العداد',
                    onTap: () => showKmSheet(context, ref),
                  )
                else if (due.task.paper)
                  SmallButton(
                    primary: true,
                    icon: Icons.event_available_outlined,
                    label: 'جدّدتها',
                    onTap: () => showCarTaskSheet(context, ref, due.task),
                  )
                else ...[
                  SmallButton(
                    primary: true,
                    icon: Icons.check,
                    label: 'خلّصتها',
                    onTap: () => showCarDoneSheet(context, ref, task: due.task),
                  ),
                  SmallButton(
                    icon: Icons.event_outlined,
                    label: 'حطها في يومي',
                    onTap: () async {
                      final slot = carSlot(ref, today);
                      if (slot == null) {
                        toast(context, 'ما لقينا ساعة فاضية هالأسبوع');
                        return;
                      }
                      await ctrl.addOneOff(
                        OneOff(
                          id: newId(),
                          kind: OneOffKind.task,
                          title: '${due.task.title} للسيارة',
                          date: slot.$1,
                          start: slot.$2,
                          duration: 60,
                          icon: 'car',
                          note: 'car:${due.task.id}',
                        ),
                      );
                      await ctrl.setMeta(plannedKey!, slot.$1.key);
                      if (context.mounted) {
                        toast(
                          context,
                          '${arabicWeekdays[slot.$1.weekday]} ${fmtTime(slot.$2)}',
                        );
                      }
                    },
                  ),
                ],
                SmallButton(
                  icon: Icons.directions_car_outlined,
                  label: 'سيارتي',
                  onTap: () => openCarPage(context),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
