import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';

/// «ترك عادة»: عادتين على الأكثر في نفس الوقت، أكثر من كذا يشتّت.
const maxQuits = 2;

IconData quitIcon(QuitKind k) => switch (k) {
  QuitKind.smoking => Icons.smoke_free,
  QuitKind.sleep => Icons.bedtime_outlined,
  QuitKind.phone => Icons.smartphone,
  QuitKind.sugar => Icons.cookie_outlined,
  QuitKind.spending => Icons.payments_outlined,
  QuitKind.private => Icons.lock_outline,
  QuitKind.custom => Icons.flag_outlined,
};

/// «1,050».
String money(int n) {
  final s = n.abs().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return '${n < 0 ? '-' : ''}$b';
}

/// بدائل «ترك عادة» ليوم معيّن، بأوقات يوم المستخدم نفسه.
List<QuitLine> dayQuitLines(WidgetRef ref, Day d, DayPlan plan) {
  final quits = ref.watch(appDataProvider.select((x) => x.quits));
  if (quits.isEmpty) return const [];
  final profile = ref.watch(appDataProvider.select((x) => x.profile));
  if (profile == null) return const [];
  final engine = ref.watch(engineProvider);
  final work = plan.items.where((i) => i.kind == ItemKind.work);
  final lunch = plan.items
      .where((i) => i.key == 'prayer:dhuhr' || i.key == 'prayer:jumuah')
      .firstOrNull;
  return quitLines(
    quits,
    d,
    wake: profile.wake,
    bedtime: engine.bedtimeOn(d),
    workEnd: work.isEmpty
        ? null
        : work.map((i) => i.end).reduce((a, b) => a > b ? a : b),
    lunch: lunch?.start,
  );
}

/// قفل العادة الخاصة: البصمة أو رمز الجوال، كل ما تنفتح.
Future<bool> unlockPrivate(BuildContext context) async {
  final auth = LocalAuthentication();
  bool supported;
  try {
    supported = await auth.isDeviceSupported();
  } catch (_) {
    supported = false;
  }
  // جوال بدون قفل شاشة: ما عندنا شي نتحقق منه.
  if (!supported) return true;
  try {
    return await auth.authenticate(localizedReason: 'افتح العادة الخاصة');
  } catch (_) {
    if (context.mounted) toast(context, 'ما قدرنا نتحقق، جرّب مرة ثانية');
    return false;
  }
}

Future<void> openQuit(BuildContext context, QuitPlan q) async {
  if (q.isPrivate && !await unlockPrivate(context)) return;
  if (!context.mounted) return;
  await Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => QuitDetailPage(id: q.id)));
}

Future<void> openQuitSetup(
  BuildContext context, {
  QuitPlan? initial,
  QuitKind? kind,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => QuitSetupPage(initial: initial, kind: kind),
  ),
);

/// «جاتني رغبة» من أي مكان: عادة وحدة تفتح مباشرة، وعادتين نسأل أيهم.
Future<void> urgeFor(BuildContext context, WidgetRef ref, Day date) async {
  final quits = ref.read(appDataProvider).quits.where((q) => q.active).toList();
  if (quits.isEmpty) return;
  var q = quits.first;
  if (quits.length > 1) {
    final picked = await showModalBottomSheet<QuitPlan>(
      useRootNavigator: true,
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SheetHeader('أي عادة؟'),
            for (final p in quits)
              ListTile(
                leading: Icon(quitIcon(p.kind)),
                title: Text(p.isPrivate ? 'وقت الهدوء' : p.title),
                onTap: () => Navigator.pop(ctx, p),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (picked == null) return;
    q = picked;
  }
  if (!context.mounted) return;
  await showUrgeSheet(context, ref, q, date);
}

// ---------------------------------------------------------------------------
// أهدافي: قسم «ترك عادة» أعلى الصفحة
// ---------------------------------------------------------------------------

class QuitSection extends ConsumerWidget {
  const QuitSection({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final quits = ref.watch(appDataProvider.select((d) => d.quits));
    final today = ref.watch(todayProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          'ترك عادة',
          trailing: quits.isEmpty
              ? null
              : Text(
                  quits.length == 1 ? 'خطة واحدة' : 'خطتين',
                  style: T.meta.copyWith(color: c.muted),
                ),
        ),
        if (quits.isEmpty)
          MCard(
            dashed: true,
            color: c.page,
            onTap: () => openQuitSetup(context),
            child: Row(
              children: [
                const IconSquare(Icons.spa_outlined),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'فيه عادة تبغى تخففها أو تتركها؟',
                        style: T.cardTitle,
                      ),
                      Text(
                        'نحط لها خطة صغيرة داخل يومك، بدون تصفير عند أي زلّة.',
                        style: T.meta.copyWith(color: c.muted),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: c.lineStrong),
              ],
            ),
          ),
        for (final q in quits) _QuitCard(plan: q, today: today),
        if (quits.isNotEmpty && quits.length < maxQuits)
          PillButton(
            label: '+ ترك عادة',
            soft: true,
            expand: true,
            onPressed: () => openQuitSetup(context),
          ),
      ],
    );
  }
}

/// أهم رقم للعادة في سطر واحد.
String quitMetric(QuitPlan q, QuitProgress p, String currency) {
  if (!q.active) return 'موقوفة مؤقتًا';
  if (q.kind == QuitKind.smoking && p.saved > 0) {
    return nums(
      '${p.clean} يومًا ${q.kind.cleanLabel} · وفّرت ${money(p.saved)} $currency',
    );
  }
  if (q.kind == QuitKind.phone && q.limit > 0) {
    return nums(
      'حدّك ${q.limit == 1 ? 'ساعة' : '${q.limit} ساعات'} · ${p.clean} من ${p.elapsed} يومًا ضمن الحد',
    );
  }
  return nums('${p.clean} من ${p.elapsed} يومًا ${q.kind.cleanLabel}');
}

class _QuitCard extends ConsumerWidget {
  const _QuitCard({required this.plan, required this.today});
  final QuitPlan plan;
  final Day today;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final logs = ref.watch(appDataProvider.select((d) => d.logs));
    final currency =
        ref.watch(appDataProvider.select((d) => d.profile?.currency)) ?? 'ريال';
    final p = quitProgress(plan, logs, today);
    final n = p.dayNumber.clamp(1, 9999);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: MCard(
        onTap: () => openQuit(context, plan),
        child: Row(
          children: [
            if (plan.isPrivate)
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: c.sunk,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.fingerprint, color: c.ink2),
              )
            else
              _Ring(value: n / p.stage.days, label: '$n/${p.stage.days}'),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    plan.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.cardTitle,
                  ),
                  Text(
                    plan.isPrivate
                        ? 'مقفلة · افتحها بالبصمة'
                        : quitMetric(plan, p, currency),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: T.meta.copyWith(color: c.muted),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: c.lineStrong),
          ],
        ),
      ),
    );
  }
}

class _Ring extends StatelessWidget {
  const _Ring({required this.value, required this.label});
  final double value;
  final String label;
  static const double size = 46;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox.expand(
            child: CircularProgressIndicator(
              value: value.clamp(0.0, 1.0),
              strokeWidth: 4,
              backgroundColor: c.sunk,
              color: c.accent,
              strokeCap: StrokeCap.round,
            ),
          ),
          Text(
            nums(label),
            textDirection: TextDirection.ltr,
            style: T.micro.copyWith(
              color: c.ink,
              fontSize: size > 50 ? 13 : 10.5,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// صفحة العادة
// ---------------------------------------------------------------------------

class QuitDetailPage extends ConsumerStatefulWidget {
  const QuitDetailPage({super.key, required this.id});
  final String id;
  @override
  ConsumerState<QuitDetailPage> createState() => _QuitDetailPageState();
}

class _QuitDetailPageState extends ConsumerState<QuitDetailPage> {
  int _monthOffset = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final q = ref.watch(
      appDataProvider.select(
        (d) => d.quits.where((e) => e.id == widget.id).firstOrNull,
      ),
    );
    if (q == null) {
      return Scaffold(appBar: AppBar());
    }
    final today = ref.watch(todayProvider);
    final logs = ref.watch(appDataProvider.select((d) => d.logs));
    final currency =
        ref.watch(appDataProvider.select((d) => d.profile?.currency)) ?? 'ريال';
    final p = quitProgress(q, logs, today);
    final n = p.dayNumber.clamp(1, 9999);
    final ctrl = ref.read(appDataProvider.notifier);

    // أكثر وقت تصير فيه الزلّة: من سبب الزلّة المسجّل.
    final causes = <String, int>{};
    for (final l in logs.values) {
      if (l.itemKey != q.checkKey || l.status == ItemStatus.done) continue;
      final t = l.title;
      if (t != null && t.isNotEmpty) causes[t] = (causes[t] ?? 0) + 1;
    }
    final topCause = causes.entries.isEmpty
        ? null
        : (causes.entries.toList()..sort((a, b) => b.value - a.value)).first;

    return Scaffold(
      appBar: AppBar(
        title: Text(q.title),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_horiz),
            onSelected: (v) async {
              switch (v) {
                case 'edit':
                  await openQuitSetup(context, initial: q);
                case 'pause':
                  await ctrl.saveQuit(q.copyWith(active: !q.active));
                case 'delete':
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('تحذف الخطة؟'),
                      content: Text(
                        q.isPrivate
                            ? 'تنحذف الخطة وكل سجلاتها من الجوال.'
                            : 'تنحذف الخطة، وتبقى سجلات الأيام الماضية.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('لا'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('احذف'),
                        ),
                      ],
                    ),
                  );
                  if (ok == true) {
                    await ctrl.deleteQuit(q.id);
                    if (context.mounted) Navigator.pop(context);
                  }
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'edit',
                child: Text('عدّل الأوقات والبدائل'),
              ),
              PopupMenuItem(
                value: 'pause',
                child: Text(q.active ? 'أوقفها مؤقتًا' : 'رجّعها'),
              ),
              const PopupMenuItem(value: 'delete', child: Text('احذف الخطة')),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            Text(
              nums('${p.clean} من ${p.elapsed} يومًا'),
              style: T.onboardTitle.copyWith(fontSize: 26),
            ),
            Text(
              '${q.kind.cleanLabel} من بداية الخطة. الزلّة ما تصفّر العداد.',
              style: T.meta.copyWith(color: c.muted),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                for (final s in QuitStage.values) ...[
                  if (s != QuitStage.start) const SizedBox(width: 6),
                  Expanded(
                    child: _StageBox(
                      stage: s,
                      day: n,
                      current: s == p.stage && n <= s.days,
                    ),
                  ),
                ],
              ],
            ),
            if (q.kind == QuitKind.smoking && q.perDay > 0) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(Icons.flag_outlined, size: 16, color: c.accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      q.targetOn(today) == 0
                          ? 'هدف اليوم: بدون تدخين'
                          : nums(
                              'حد اليوم: ${q.targetOn(today)} سيجارة أو أقل',
                            ),
                      style: T.meta.copyWith(color: c.ink2),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            _CheckInRow(plan: q, date: today, progress: p),
            const SizedBox(height: 14),
            _MonthCalendar(
              plan: q,
              logs: logs,
              today: today,
              offset: _monthOffset,
              onOffset: (o) => setState(() => _monthOffset = o),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                if (q.kind == QuitKind.smoking && q.packPrice > 0) ...[
                  Expanded(
                    child: _Stat(
                      value: money(p.saved),
                      label: '$currency وفّرتها',
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: _Stat(value: '${p.urges}', label: 'رغبة قاومتها'),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _Stat(value: '${p.bestStreak}', label: 'أطول سلسلة'),
                ),
              ],
            ),
            if (topCause != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.sunk,
                  borderRadius: BorderRadius.circular(R.md),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.schedule, size: 18, color: c.ink2),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'أكثر زلّاتك «${topCause.key}». جرّب بديلًا قصيرًا في هذا الوقت من «عدّل الأوقات والبدائل».',
                        style: T.meta.copyWith(color: c.ink2),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (q.cravings.isNotEmpty) ...[
              const SectionTitle('البدائل في يومك'),
              for (final cr in q.cravings)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Icon(
                        iconFor(cr.when.icon),
                        size: 18,
                        color: c.lineStrong,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${cr.when.label}: ${cr.altText}',
                          style: T.body.copyWith(fontSize: 13.5),
                        ),
                      ),
                    ],
                  ),
                ),
              Text(
                'اختيارية، وما تدخل في نسبة الإنجاز.',
                style: T.meta.copyWith(color: c.muted),
              ),
            ],
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: PrimaryButton(
                    label: 'جاتني رغبة',
                    onPressed: () => showUrgeSheet(context, ref, q, today),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: PillButton(
                    label: 'سجّل زلّة',
                    expand: true,
                    onPressed: () => showSlipSheet(context, ref, q, today),
                  ),
                ),
              ],
            ),
            if (q.kind == QuitKind.smoking) ...[
              const SizedBox(height: 14),
              Text(
                'ما نقدّم نصائح طبية. لبدائل النيكوتين أو الأدوية، راجع طبيبك أو عيادة الإقلاع من التدخين.',
                style: T.meta.copyWith(color: c.muted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StageBox extends StatelessWidget {
  const _StageBox({
    required this.stage,
    required this.day,
    required this.current,
  });
  final QuitStage stage;
  final int day;
  final bool current;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final done = day > stage.days;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
      decoration: BoxDecoration(
        color: current ? c.accentSoft : c.sunk,
        borderRadius: BorderRadius.circular(R.sm),
        border: Border.all(color: current ? c.accent : Colors.transparent),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (done) ...[
                Icon(Icons.check, size: 14, color: c.good),
                const SizedBox(width: 4),
              ],
              Text(
                stage.label,
                style: T.label.copyWith(
                  fontSize: 12.5,
                  color: current ? c.accent : c.ink2,
                ),
              ),
            ],
          ),
          Text(
            nums(current ? '$day/${stage.days}' : '${stage.days}'),
            textDirection: TextDirection.ltr,
            style: T.micro.copyWith(
              color: c.muted,
              fontWeight: FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final String value;
  final String label;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(R.md),
        border: Border.all(color: c.line),
      ),
      child: Column(
        children: [
          Text(nums(value), style: T.section.copyWith(fontSize: 17)),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: T.micro.copyWith(
              color: c.muted,
              fontWeight: FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}

/// التقويم: يوم نظيف دائرة ممتلئة، والزلّة دائرة فاضية (بدون أحمر).
class _MonthCalendar extends StatelessWidget {
  const _MonthCalendar({
    required this.plan,
    required this.logs,
    required this.today,
    required this.offset,
    required this.onOffset,
  });
  final QuitPlan plan;
  final Map<String, ItemLog> logs;
  final Day today;
  final int offset;
  final ValueChanged<int> onOffset;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    var y = today.year, m = today.month + offset;
    while (m < 1) {
      m += 12;
      y--;
    }
    while (m > 12) {
      m -= 12;
      y++;
    }
    final first = Day(y, m, 1);
    final days = DateTime.utc(y, m + 1, 0).day;
    // الأسبوع يبدأ السبت.
    final lead = (first.weekday + 1) % 7;
    final startMonth = plan.startDay.year * 12 + plan.startDay.month;
    final canBack = y * 12 + m > startMonth;
    var slips = 0;
    for (var d = 1; d <= days; d++) {
      final l = logs[recordKey(Day(y, m, d), plan.checkKey)];
      if (l != null && l.status != ItemStatus.done) slips++;
    }
    final cells = <Widget>[
      for (final l in const ['س', 'ح', 'ن', 'ث', 'ر', 'خ', 'ج'])
        Center(
          child: Text(
            l,
            style: T.micro.copyWith(
              color: c.muted,
              fontWeight: FontWeight.w400,
            ),
          ),
        ),
      for (var i = 0; i < lead; i++) const SizedBox(),
      for (var d = 1; d <= days; d++)
        Builder(
          builder: (_) {
            final day = Day(y, m, d);
            final log = logs[recordKey(day, plan.checkKey)];
            final inPlan = !day.isBefore(plan.startDay) && !day.isAfter(today);
            final clean = log?.status == ItemStatus.done;
            final slip = log != null && !clean;
            final isToday = day == today;
            return Center(
              child: Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: clean ? c.accent : null,
                  border: isToday
                      ? Border.all(color: c.accent, width: 2)
                      : slip
                      ? Border.all(color: c.lineStrong)
                      : null,
                ),
                child: Text(
                  '$d',
                  style: T.micro.copyWith(
                    fontWeight: FontWeight.w400,
                    color: clean
                        ? c.onAccent
                        : inPlan
                        ? c.ink
                        : c.line,
                  ),
                ),
              ),
            );
          },
        ),
    ];
    return MCard(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'الشهر السابق',
                onPressed: canBack ? () => onOffset(offset - 1) : null,
                icon: const Icon(Icons.chevron_left),
                visualDensity: VisualDensity.compact,
              ),
              Expanded(
                child: Text(
                  nums('${arabicMonths[m - 1]} $y'),
                  textAlign: TextAlign.center,
                  style: T.section.copyWith(fontSize: 14),
                ),
              ),
              IconButton(
                tooltip: 'الشهر التالي',
                onPressed: offset < 0 ? () => onOffset(offset + 1) : null,
                icon: const Icon(Icons.chevron_right),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 1.1,
            children: cells,
          ),
          Text(
            slips == 0
                ? 'بدون زلّة هالشهر'
                : nums(
                    '$slips ${slips <= 10 && slips > 2 ? 'زلّات' : 'زلّة'} هالشهر',
                  ),
            style: T.meta.copyWith(color: c.muted),
          ),
        ],
      ),
    );
  }
}

/// تسجيل اليوم بضغطة: نظيف أو زلّة، مع تراجع.
class _CheckInRow extends ConsumerWidget {
  const _CheckInRow({
    required this.plan,
    required this.date,
    required this.progress,
  });
  final QuitPlan plan;
  final Day date;
  final QuitProgress progress;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final state = progress.checkedToday;
    final ctrl = ref.read(appDataProvider.notifier);
    if (state != null) {
      return Row(
        children: [
          Icon(
            state ? Icons.check_circle : Icons.favorite_border,
            size: 18,
            color: state ? c.good : c.ink2,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              state
                  ? 'سجّلت اليوم: ${plan.kind.cleanLabel}'
                  : 'سجّلت زلّة اليوم. بكرة يوم جديد.',
              style: T.meta.copyWith(color: c.ink2),
            ),
          ),
          TextButton(
            onPressed: () => ctrl.undoQuitCheck(plan, date),
            child: const Text('تراجع'),
          ),
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: Text('كيف كان يومك؟', style: T.label.copyWith(color: c.ink2)),
        ),
        SmallButton(
          label: plan.kind.cleanLabel,
          primary: true,
          onTap: () => ctrl.checkInQuit(plan, date, clean: true),
        ),
        const SizedBox(width: 6),
        SmallButton(
          label: 'صارت زلّة',
          onTap: () => showSlipSheet(context, ref, plan, date),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// يومي: بطاقة آخر الليل، وسطر البديل
// ---------------------------------------------------------------------------

/// «كيف كان يومك مع التدخين؟» قرب وقت النوم. ما يدخل في الإنجاز.
class QuitCheckInCard extends ConsumerWidget {
  const QuitCheckInCard({super.key, required this.date});
  final Day date;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final quits = ref.watch(
      appDataProvider.select((d) => d.quits.where((q) => q.active).toList()),
    );
    if (quits.isEmpty) return const SizedBox.shrink();
    final today = ref.watch(todayProvider);
    final now = ref.watch(nowMinuteProvider);
    final bed = ref.watch(engineProvider).bedtimeOn(date);
    // اليوم: من قبل النوم بساعتين. أمس: إذا ما سجّله نعطيه فرصة الصبح.
    final show = date == today
        ? now >= bed - 120
        : date == today.prev && now < 12 * 60;
    if (!show) return const SizedBox.shrink();
    final logs = ref.watch(appDataProvider.select((d) => d.logs));
    final ctrl = ref.read(appDataProvider.notifier);
    final pending = [
      for (final q in quits)
        if (!date.isBefore(q.startDay) &&
            logs[recordKey(date, q.checkKey)] == null)
          q,
    ];
    if (pending.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        for (final q in pending)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(R.md),
              border: Border.all(color: c.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(quitIcon(q.kind), size: 20, color: c.ink2),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        q.isPrivate
                            ? 'كيف كان يومك؟'
                            : 'كيف كان يومك مع ${q.title}؟',
                        style: T.cardTitle.copyWith(fontSize: 14),
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 8),
                  child: Text(
                    q.isPrivate
                        ? nums('يوم ${q.dayNumber(date)}')
                        : nums(
                            'يوم ${q.dayNumber(date)} من ${q.stageOn(date).days} · ما يدخل في نسبة الإنجاز',
                          ),
                    style: T.meta.copyWith(color: c.muted),
                  ),
                ),
                Row(
                  children: [
                    SmallButton(
                      label: q.kind.cleanLabel,
                      primary: true,
                      icon: Icons.check,
                      onTap: () async {
                        await ctrl.checkInQuit(q, date, clean: true);
                        if (context.mounted) {
                          toast(
                            context,
                            'سجّلناه. يوم ${nums('${q.dayNumber(date)}')}.',
                            actionLabel: 'تراجع',
                            onAction: () => ctrl.undoQuitCheck(q, date),
                          );
                        }
                      },
                    ),
                    const SizedBox(width: 8),
                    SmallButton(
                      label: 'صارت زلّة',
                      onTap: () => showSlipSheet(context, ref, q, date),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// سطر البديل في الجدول: رفيع ومنقّط، اختياري. الضغط يفتح «جاتني رغبة».
class QuitAltTile extends ConsumerWidget {
  const QuitAltTile({
    super.key,
    required this.line,
    required this.date,
    this.showTime = true,
  });
  final QuitLine line;
  final Day date;
  final bool showTime;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final q = ref.watch(
      appDataProvider.select(
        (d) => d.quits.where((e) => e.id == line.planId).firstOrNull,
      ),
    );
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: q == null ? null : () => showUrgeSheet(context, ref, q, date),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Icon(iconFor(line.icon), size: 16, color: c.lineStrong),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                showTime
                    ? '${fmtTime(line.minute)} · ${line.title}'
                    : line.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: T.meta.copyWith(color: c.ink2),
              ),
            ),
            Text(
              'اختياري',
              style: T.micro.copyWith(
                color: c.muted,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// «جاتني رغبة»: خمس دقائق تهدئة
// ---------------------------------------------------------------------------

Future<void> showUrgeSheet(
  BuildContext context,
  WidgetRef ref,
  QuitPlan q,
  Day date,
) async {
  final slip = await showModalBottomSheet<bool>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (_) => _UrgeSheet(plan: q, date: date),
  );
  if (slip == true && context.mounted) {
    await showSlipSheet(context, ref, q, date);
  }
}

class _UrgeSheet extends ConsumerStatefulWidget {
  const _UrgeSheet({required this.plan, required this.date});
  final QuitPlan plan;
  final Day date;
  @override
  ConsumerState<_UrgeSheet> createState() => _UrgeSheetState();
}

class _UrgeSheetState extends ConsumerState<_UrgeSheet>
    with SingleTickerProviderStateMixin {
  static const _total = 300;
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  );
  Timer? _timer;
  int _left = _total;
  bool _running = false;
  int? _saved;

  @override
  void dispose() {
    _timer?.cancel();
    _breath.dispose();
    super.dispose();
  }

  void _start() {
    HapticFeedback.mediumImpact();
    setState(() {
      _running = true;
      _left = _total;
      _saved = null;
    });
    _breath.repeat(reverse: true);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => _left--);
      if (_left <= 0) {
        t.cancel();
        _breath.stop();
        HapticFeedback.heavyImpact();
      }
    });
  }

  Future<void> _passed() async {
    _timer?.cancel();
    _breath.stop();
    final n = await ref
        .read(appDataProvider.notifier)
        .addUrge(widget.plan, widget.date);
    if (!mounted) return;
    setState(() {
      _running = false;
      _left = _total;
      _saved = n;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final alts = <String>{
      for (final cr in widget.plan.cravings) cr.altText,
      'اشرب ماء',
      'امشِ شوي',
    }.take(3).toList();
    final mm = _left ~/ 60, ss = _left % 60;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHeader(
              'خذ 5 دقائق لنفسك',
              subtitle: 'الرغبة تشتد ثم تهدأ خلال دقائق. تنفّس معنا حتى تعدّي.',
            ),
            const SizedBox(height: 8),
            Center(
              child: AnimatedBuilder(
                animation: _breath,
                builder: (_, _) {
                  final t = Curves.easeInOut.transform(_breath.value);
                  final inhale =
                      _breath.status == AnimationStatus.forward ||
                      _breath.status == AnimationStatus.dismissed;
                  return SizedBox(
                    width: 190,
                    height: 190,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        SizedBox.expand(
                          child: CircularProgressIndicator(
                            value: _left / _total,
                            strokeWidth: 5,
                            color: c.accent,
                            backgroundColor: c.sunk,
                          ),
                        ),
                        Container(
                          width: 110 + 50 * (_running ? t : 0),
                          height: 110 + 50 * (_running ? t : 0),
                          decoration: BoxDecoration(
                            color: c.accentSoft,
                            shape: BoxShape.circle,
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              nums('$mm:${ss.toString().padLeft(2, '0')}'),
                              textDirection: TextDirection.ltr,
                              style: T.onboardTitle.copyWith(
                                fontSize: 26,
                                color: c.accent,
                              ),
                            ),
                            Text(
                              _saved != null
                                  ? 'أحسنت'
                                  : !_running
                                  ? 'جاهز؟'
                                  : _left <= 0
                                  ? 'عدّت؟'
                                  : inhale
                                  ? 'شهيق'
                                  : 'زفير',
                              style: T.label.copyWith(color: c.ink2),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final a in alts)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: c.sunk,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(a, style: T.meta.copyWith(color: c.ink2)),
                  ),
              ],
            ),
            if (_saved != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.check_circle, size: 18, color: c.good),
                    const SizedBox(width: 6),
                    Text(
                      nums('سجّلنا: قاومت رغبة. هذي $_saved اليوم.'),
                      style: T.meta.copyWith(color: c.ink2),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 16),
            PrimaryButton(
              label: _running
                  ? 'عدّت الرغبة'
                  : (_saved != null ? 'تم' : 'ابدأ'),
              onPressed: _running
                  ? _passed
                  : (_saved != null ? () => Navigator.pop(context) : _start),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('ما قدرت، سجّل زلّة'),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// «صارت زلّة؟ عادي، نكمل»
// ---------------------------------------------------------------------------

enum _After { same, alt, ease }

const _causes = [
  'بعد الدوام',
  'توتر',
  'مع الربع',
  'ملل',
  'قهوة',
  'بعد الغداء',
  'قبل النوم',
];

Future<void> showSlipSheet(
  BuildContext context,
  WidgetRef ref,
  QuitPlan q,
  Day date,
) async {
  final logs = ref.read(appDataProvider).logs;
  final old = logs[recordKey(date, q.checkKey)];
  final oldCount = old != null && old.status != ItemStatus.done
      ? (old.value ?? 0)
      : 0;
  var count = 1;
  String? cause = old?.title;
  var after = _After.same;
  final canEase = q.kind == QuitKind.smoking && q.method == QuitMethod.taper;
  final now = ref.read(nowMinuteProvider);
  final altAt = ((now + 10) ~/ 5) * 5;
  final ok = await showModalBottomSheet<bool>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final c = ctx.c;
        Widget option(_After v, String title, String sub) => RadioListTile(
          value: v,
          // ignore: deprecated_member_use
          groupValue: after,
          // ignore: deprecated_member_use
          onChanged: (x) => setState(() => after = x!),
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(title, style: T.label),
          subtitle: Text(sub, style: T.meta.copyWith(color: c.muted)),
        );
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SheetHeader(
                  'صارت زلّة؟ عادي، نكمل',
                  subtitle:
                      'سجّلها عشان نعرف وقتها ونجهّز لك بديلًا فيه المرة الجاية.',
                ),
                if (q.kind == QuitKind.smoking) ...[
                  const FieldLabel('كم سيجارة؟'),
                  Row(
                    children: [
                      IconButton.outlined(
                        tooltip: 'أقل',
                        onPressed: count > 1
                            ? () => setState(() => count--)
                            : null,
                        icon: const Icon(Icons.remove),
                      ),
                      SizedBox(
                        width: 48,
                        child: Text(
                          nums('$count'),
                          textAlign: TextAlign.center,
                          style: T.section.copyWith(fontSize: 17),
                        ),
                      ),
                      IconButton.outlined(
                        tooltip: 'أكثر',
                        onPressed: () => setState(() => count++),
                        icon: const Icon(Icons.add),
                      ),
                    ],
                  ),
                ],
                const FieldLabel('وش كان معها؟'),
                ChoiceChips<String>(
                  values: _causes,
                  label: (s) => s,
                  selected: (s) => s == cause,
                  onSelected: (s) =>
                      setState(() => cause = cause == s ? null : s),
                ),
                const SizedBox(height: 8),
                option(_After.same, 'أكمل نفس الخطة', 'بكرة يوم جديد'),
                option(
                  _After.alt,
                  'أضف بديلًا في هذا الوقت',
                  'مشي 5 دقائق الساعة ${fmtTime(altAt)}',
                ),
                if (canEase)
                  option(
                    _After.ease,
                    'خفّف الخطة هالأسبوع',
                    'نرجع خطوة في التخفيف التدريجي',
                  ),
                const SizedBox(height: 12),
                PrimaryButton(
                  label: 'سجّل',
                  onPressed: () => Navigator.pop(ctx, true),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  if (ok != true) return;
  final ctrl = ref.read(appDataProvider.notifier);
  await ctrl.checkInQuit(
    q,
    date,
    clean: false,
    count: q.kind == QuitKind.smoking ? oldCount + count : null,
    cause: cause,
  );
  switch (after) {
    case _After.same:
      break;
    case _After.alt:
      final when = switch (cause) {
        'بعد الدوام' => CravingTime.afterWork,
        'مع الربع' => CravingTime.friends,
        'قهوة' => CravingTime.coffee,
        'بعد الغداء' => CravingTime.lunch,
        'قبل النوم' => CravingTime.bed,
        _ => CravingTime.stress,
      };
      await ctrl.saveQuit(
        q.copyWith(
          cravings: [
            ...q.cravings.where((x) => x.when != when),
            Craving(when: when, alt: 'مشي 5 دقائق', minute: altAt),
          ],
        ),
      );
    case _After.ease:
      await ctrl.saveQuit(q.copyWith(ease: q.ease + 1));
  }
  if (!context.mounted) return;
  final p = quitProgress(
    ref.read(appDataProvider).quits.firstWhere((e) => e.id == q.id),
    ref.read(appDataProvider).logs,
    ref.read(todayProvider),
  );
  toast(
    context,
    nums(
      'سجّلنا. أنت على ${p.clean} من ${p.elapsed} يومًا، والعداد ما رجع للصفر.',
    ),
  );
}

// ---------------------------------------------------------------------------
// إعداد الخطة
// ---------------------------------------------------------------------------

enum _Step { kind, name, stage, details, cravings }

class QuitSetupPage extends ConsumerStatefulWidget {
  const QuitSetupPage({super.key, this.initial, this.kind});
  final QuitPlan? initial;
  final QuitKind? kind;
  @override
  ConsumerState<QuitSetupPage> createState() => _QuitSetupPageState();
}

class _QuitSetupPageState extends ConsumerState<QuitSetupPage> {
  late QuitKind? _kind = widget.initial?.kind ?? widget.kind;
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late QuitStage _stage = widget.initial?.stage ?? QuitStage.steady;
  late QuitMethod _method = widget.initial?.method ?? QuitMethod.taper;
  late int _perDay = widget.initial?.perDay ?? 20;
  late int _price = widget.initial?.packPrice ?? 25;
  late int _limit = widget.initial?.limit ?? 2;
  late int _quitIn = 1;
  late final Map<CravingTime, String> _alts = {
    for (final c in widget.initial?.cravings ?? const <Craving>[])
      c.when: c.altText,
  };
  late final Map<CravingTime, int?> _minutes = {
    for (final c in widget.initial?.cravings ?? const <Craving>[])
      c.when: c.minute,
  };
  int _i = 0;

  bool get _editing => widget.initial != null;

  List<_Step> get _steps => [
    if (!_editing && widget.kind == null) _Step.kind,
    if (_kind == QuitKind.private || _kind == QuitKind.custom) _Step.name,
    if (!_editing) _Step.stage,
    if (_kind == QuitKind.smoking || _kind == QuitKind.phone) _Step.details,
    _Step.cravings,
  ];

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final steps = _steps;
    final step = steps[_i.clamp(0, steps.length - 1)];
    final last = _i >= steps.length - 1;
    final title = _kind == null
        ? 'ترك عادة'
        : _kind == QuitKind.private
        ? 'عادة خاصة'
        : (_name.text.trim().isEmpty ? _kind!.label : _name.text.trim());
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        leading: IconButton(
          tooltip: 'رجوع',
          icon: const Icon(Icons.arrow_forward),
          onPressed: () =>
              _i == 0 ? Navigator.pop(context) : setState(() => _i--),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            LinearProgressIndicator(
              value: (_i + 1) / steps.length,
              minHeight: 3,
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                children: switch (step) {
                  _Step.kind => _kindStep(),
                  _Step.name => _nameStep(),
                  _Step.stage => _stageStep(),
                  _Step.details => _detailsStep(),
                  _Step.cravings => _cravingsStep(),
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: PrimaryButton(
                label: last ? (_editing ? 'احفظ' : 'أضفها إلى يومي') : 'التالي',
                onPressed: step == _Step.kind && _kind == null
                    ? null
                    : () => last ? _save() : setState(() => _i++),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _h(String t, [String? sub]) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(t, style: T.onboardTitle.copyWith(fontSize: 20)),
        if (sub != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(sub, style: T.meta.copyWith(color: context.c.ink2)),
          ),
      ],
    ),
  );

  List<Widget> _kindStep() {
    final c = context.c;
    final used = ref
        .read(appDataProvider)
        .quits
        .map((q) => q.kind)
        .where((k) => k != QuitKind.custom)
        .toSet();
    return [
      _h(
        'فيه عادة تبغى تخففها أو تتركها؟',
        'نحط لها خطة صغيرة داخل يومك، وتقدر تغيّرها أو توقفها متى ما تبغى.',
      ),
      GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 1.9,
        children: [
          for (final k in QuitKind.values)
            if (!used.contains(k))
              Material(
                color: _kind == k ? c.accentSoft : c.card,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(R.md),
                  side: BorderSide(color: _kind == k ? c.accent : c.line),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(R.md),
                  onTap: () => setState(() => _kind = k),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          k == QuitKind.custom ? Icons.add : quitIcon(k),
                          size: 20,
                          color: _kind == k ? c.accent : c.ink2,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          k == QuitKind.custom ? 'أضف عادة بنفسك' : k.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: T.label.copyWith(fontSize: 13),
                        ),
                        if (k.hint.isNotEmpty)
                          Text(
                            k.hint,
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
    ];
  }

  List<Widget> _nameStep() {
    final c = context.c;
    if (_kind == QuitKind.custom) {
      return [
        _h('وش العادة؟', 'اسم قصير يظهر لك في أهدافي.'),
        TextField(
          controller: _name,
          autofocus: true,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(hintText: 'مثل: القهوة بعد العصر'),
        ),
      ];
    }
    Widget info(IconData i, String t, String s) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(i, size: 20, color: c.ink2),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t, style: T.label),
                Text(s, style: T.meta.copyWith(color: c.muted)),
              ],
            ),
          ),
        ],
      ),
    );
    return [
      _h(
        'وش نسمّيها في التطبيق؟',
        'هذا الاسم الوحيد اللي يظهر. ما نسألك وش هي.',
      ),
      ChoiceChips<String>(
        values: const ['حماية البصر', 'عادة خاصة', 'وقت الهدوء'],
        label: (s) => s,
        selected: (s) => _name.text.trim() == s,
        onSelected: (s) => setState(() => _name.text = s),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _name,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(hintText: 'أو اكتب اسمًا من عندك'),
      ),
      const SizedBox(height: 6),
      info(
        Icons.fingerprint,
        'قفل بالبصمة',
        'تطلب البصمة أو رمز الجوال كل ما تفتحها',
      ),
      info(
        Icons.notifications_none,
        'إشعار عام',
        'يظهر «وقت الهدوء» فقط، بدون اسم ولا رقم يوم',
      ),
      info(
        Icons.visibility_off_outlined,
        'مخفية في يومي',
        'بدائلها تظهر باسم «وقت الهدوء»',
      ),
      info(
        Icons.phonelink_lock,
        'على الجوال فقط',
        'ما تدخل في النسخ الاحتياطي، ولو حذفت التطبيق تنحذف معه',
      ),
    ];
  }

  List<Widget> _stageStep() {
    final c = context.c;
    final diff = _stage.days - 66;
    return [
      _h(
        'كم مدة الخطة؟',
        'في دراسة مشهورة احتاجت العادة الجديدة في المتوسط 66 يومًا حتى تثبت، والمدى كان من 18 إلى 254 يومًا.',
      ),
      for (final s in QuitStage.values)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: _stage == s ? c.accentSoft : c.card,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(R.md),
              side: BorderSide(color: _stage == s ? c.accent : c.line),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(R.md),
              onTap: () => setState(() => _stage = s),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Icon(
                      _stage == s
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      color: _stage == s ? c.accent : c.lineStrong,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            nums('${s.days} يومًا · ${s.label}'),
                            style: T.label,
                          ),
                          Text(
                            s == QuitStage.steady
                                ? 'نقترحها. ${s.hint}'
                                : s.hint,
                            style: T.meta.copyWith(color: c.muted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      const SizedBox(height: 6),
      LayoutBuilder(
        builder: (_, cons) => Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              height: 8,
              decoration: BoxDecoration(
                color: c.sunk,
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            Container(
              height: 8,
              width: cons.maxWidth * _stage.days / 180,
              decoration: BoxDecoration(
                color: c.accent,
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            PositionedDirectional(
              start: cons.maxWidth * 66 / 180 - 1,
              top: -3,
              child: Container(width: 2, height: 14, color: c.ink2),
            ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Text(
        nums(
          diff < 0
              ? 'خطتك ${_stage.days} يومًا، أقل من المتوسط بـ ${-diff} يومًا. تقدر تمددها بعدين.'
              : 'خطتك ${_stage.days} يومًا، تتجاوز المتوسط بـ $diff يومًا.',
        ),
        style: T.meta.copyWith(color: c.ink2),
      ),
      Text(
        'المراحل: بداية، ثبات، تحرّر. لما تخلص مرحلة نسألك تكمل للجاية.',
        style: T.meta.copyWith(color: c.muted),
      ),
    ];
  }

  Widget _stepper(
    String label,
    int v,
    ValueChanged<int> on, {
    int min = 1,
    int max = 200,
    String unit = '',
    String? sub,
  }) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: T.label),
                if (sub != null)
                  Text(sub, style: T.meta.copyWith(color: c.muted)),
              ],
            ),
          ),
          IconButton.outlined(
            tooltip: 'أقل',
            onPressed: v > min ? () => on(v - 1) : null,
            icon: const Icon(Icons.remove, size: 18),
          ),
          SizedBox(
            width: 62,
            child: Text(
              nums(unit.isEmpty ? '$v' : '$v $unit'),
              textAlign: TextAlign.center,
              style: T.section.copyWith(fontSize: 15),
            ),
          ),
          IconButton.outlined(
            tooltip: 'أكثر',
            onPressed: v < max ? () => on(v + 1) : null,
            icon: const Icon(Icons.add, size: 18),
          ),
        ],
      ),
    );
  }

  List<Widget> _detailsStep() {
    final c = context.c;
    if (_kind == QuitKind.phone) {
      return [
        _h('كم حدّك اليومي؟', 'تسجّله بنفسك آخر الليل: كنت ضمن الحد أو لا.'),
        _stepper(
          'ساعات في اليوم',
          _limit,
          (v) => setState(() => _limit = v),
          max: 12,
          unit: 'س',
        ),
        Text(
          'ما نقرأ وقت الشاشة من الجوال، عشان ما نطلب صلاحيات إضافية.',
          style: T.meta.copyWith(color: c.muted),
        ),
      ];
    }
    final currency = ref.read(appDataProvider).profile?.currency ?? 'ريال';
    final monthly = (_perDay / 20 * _price * 30).round();
    final Day start = widget.initial?.startDay ?? ref.read(todayProvider);
    return [
      _h('كيف تبغى تبدأ؟'),
      Segmented<QuitMethod>(
        values: QuitMethod.values,
        labels: [for (final m in QuitMethod.values) m.label],
        selected: _method,
        onChanged: (m) => setState(() => _method = m),
      ),
      const SizedBox(height: 14),
      _stepper(
        'كم سيجارة في اليوم؟',
        _perDay,
        (v) => setState(() => _perDay = v),
        max: 80,
        sub: 'تقريبًا، تقدر تعدّلها بعدين',
      ),
      _stepper(
        'سعر العلبة',
        _price,
        (v) => setState(() => _price = v),
        max: 300,
        sub: '20 سيجارة في العلبة',
      ),
      if (_method == QuitMethod.taper) ...[
        const FieldLabel('خطة التخفيف'),
        for (var w = 0; w < 4; w++)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                SizedBox(
                  width: 80,
                  child: Text(
                    nums('الأسبوع ${w + 1}'),
                    style: T.meta.copyWith(color: c.muted),
                  ),
                ),
                Text(() {
                  final v = (_perDay * [75, 50, 25, 0][w] / 100).round();
                  return v == 0 ? 'يوم الإقلاع' : nums('$v في اليوم');
                }(), style: T.label.copyWith(fontSize: 13)),
              ],
            ),
          ),
      ] else ...[
        const FieldLabel('متى يوم الإقلاع؟'),
        ChoiceChips<int>(
          values: const [1, 3, 7, 14],
          label: (d) => switch (d) {
            1 => 'بكرة',
            7 => 'بعد أسبوع',
            14 => 'بعد أسبوعين',
            _ => nums('بعد $d أيام'),
          },
          selected: (d) => d == _quitIn,
          onSelected: (d) => setState(() => _quitIn = d),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            '${fmtDayLong(start.add(_quitIn))}. قبلها بيومين نذكّرك تجهّز.',
            style: T.meta.copyWith(color: c.ink2),
          ),
        ),
      ],
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: c.goodSoft,
          borderRadius: BorderRadius.circular(R.md),
        ),
        child: Row(
          children: [
            Icon(Icons.savings_outlined, color: c.good),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                nums(
                  'لما تتركها توفّر تقريبًا ${money(monthly)} $currency في الشهر',
                ),
                style: T.label.copyWith(color: c.good, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.medical_information_outlined, size: 18, color: c.muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'ما نقدّم نصائح طبية. لبدائل النيكوتين أو الأدوية، راجع طبيبك أو عيادة الإقلاع من التدخين.',
              style: T.meta.copyWith(color: c.muted),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _cravingsStep() {
    final c = context.c;
    final private = _kind == QuitKind.private;
    final selected = CravingTime.values.where(_alts.containsKey).toList();
    final timed = selected.where((t) => t != CravingTime.stress).length;
    return [
      _h(
        private ? 'أوقات الحذر' : 'متى تجيك الرغبة غالبًا؟',
        'نحط في هذه الأوقات بديلًا قصيرًا. الوقت يُحسب من يومك: «بعد الغداء» بعد الظهر، و«قبل النوم» من وقت نومك.',
      ),
      ChoiceChips<CravingTime>(
        values: CravingTime.values,
        label: (t) => t.label,
        selected: _alts.containsKey,
        onSelected: (t) => setState(() {
          if (_alts.containsKey(t)) {
            _alts.remove(t);
            _minutes.remove(t);
          } else {
            _alts[t] = private && t == CravingTime.bed
                ? 'خلّ الجوال برا الغرفة'
                : t.alt;
          }
        }),
      ),
      if (selected.isNotEmpty) ...[
        const FieldLabel('وش نحط مكانها؟'),
        for (final t in selected)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 86,
                  child: Text(t.label, style: T.meta.copyWith(color: c.ink2)),
                ),
                Expanded(
                  child: t == CravingTime.stress
                      ? Text(
                          'زر «جاتني رغبة» في يومي',
                          style: T.meta.copyWith(color: c.muted),
                        )
                      : TextFormField(
                          initialValue: _alts[t],
                          onChanged: (v) => _alts[t] = v,
                          decoration: const InputDecoration(isDense: true),
                        ),
                ),
              ],
            ),
          ),
      ],
      const SizedBox(height: 6),
      Text(
        selected.isEmpty
            ? 'اختر وقتًا واحدًا على الأقل، أو اكتفِ بزر «جاتني رغبة».'
            : timed == 0
            ? 'بدون أوقات ثابتة: زر «جاتني رغبة» يكفي.'
            : nums(
                'نضيف $timed ${timed == 1 ? 'بديلًا قصيرًا' : 'بدائل قصيرة'} ليومك. اختيارية، وما تدخل في نسبة الإنجاز.',
              ),
        style: T.meta.copyWith(color: c.muted),
      ),
    ];
  }

  Future<void> _save() async {
    final kind = _kind;
    if (kind == null) return;
    final ctrl = ref.read(appDataProvider.notifier);
    final today = ref.read(todayProvider);
    final name = _name.text.trim();
    if (kind == QuitKind.private && name.isEmpty) _name.text = 'عادة خاصة';
    final cravings = [
      for (final t in CravingTime.values)
        if (_alts.containsKey(t))
          Craving(
            when: t,
            alt: (_alts[t] ?? '').trim().isEmpty ? null : _alts[t]!.trim(),
            minute: _minutes[t],
          ),
    ];
    final base = widget.initial;
    final plan = base != null
        ? base.copyWith(
            name: _name.text.trim(),
            method: _method,
            perDay: _perDay,
            packPrice: _price,
            limit: _limit,
            cravings: cravings,
          )
        : QuitPlan(
            id: newId(),
            kind: kind,
            name: _name.text.trim().isEmpty ? null : _name.text.trim(),
            startDay: today,
            stage: _stage,
            method: _method,
            perDay: kind == QuitKind.smoking ? _perDay : 0,
            packPrice: kind == QuitKind.smoking ? _price : 0,
            quitDay: kind == QuitKind.smoking && _method == QuitMethod.quitDay
                ? today.add(_quitIn)
                : null,
            limit: kind == QuitKind.phone ? _limit : 0,
            cravings: cravings,
          );
    await ctrl.saveQuit(plan);
    if (!mounted) return;
    Navigator.pop(context);
    toast(
      context,
      base != null
          ? 'حفظنا التعديل'
          : (kind == QuitKind.private
                ? 'أضفناها. تلقاها مقفلة في أهدافي.'
                : 'أضفناها. بدائلها تظهر في يومي بوقتها.'),
    );
  }
}
