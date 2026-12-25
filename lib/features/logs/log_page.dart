import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/repository.dart';
import '../../state/providers.dart';
import '../health/limits_sheet.dart';
import '../health/ranges.dart';
import 'log_edit.dart';
import 'logs.dart';
import '../settings/plus_page.dart' show requirePlus;
import 'report_pdf.dart';
import '../../core/app_sheet.dart';

/// أوقات المتابعة الصحية المعتمدة من قواعدك.
HealthLookup healthLookupOf(AppData d) {
  final checks = {
    for (final r in d.rules)
      if (r.config case final HealthConfig h)
        for (final c in h.checks) c.id: c,
  };
  return (id) => checks[id];
}

enum LogRange {
  week(7, 'أسبوع'),
  month(30, 'شهر'),
  all(0, 'الكل');

  const LogRange(this.days, this.label);
  final int days;
  final String label;
}

/// يفتح صفحة سجل نشاط.
Future<void> openLogPage(
  BuildContext context, {
  required String id,
  required String title,
  String icon = 'check',
}) => Navigator.of(context, rootNavigator: true).push(
  MaterialPageRoute<void>(
    builder: (_) => LogPage(id: id, title: title, icon: icon),
  ),
);

/// صفحة السجل: الفترة، المتوسط والأعلى والأقل، رسم، وجدول بأوقاتك المعتمدة.
class LogPage extends ConsumerStatefulWidget {
  const LogPage({
    super.key,
    required this.id,
    required this.title,
    this.icon = 'check',
  });
  final String id;
  final String title;
  final String icon;
  @override
  ConsumerState<LogPage> createState() => _LogPageState();
}

class _LogPageState extends ConsumerState<LogPage> {
  var _range = LogRange.week;
  var _busy = false;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final data = ref.watch(appDataProvider);
    final today = ref.watch(todayProvider);
    final s = seriesFor(
      data,
      widget.id,
      title: widget.title,
      icon: widget.icon,
      health: healthLookupOf(data),
    );
    final first = s.points.isEmpty
        ? today
        : s.points.map((p) => p.date).reduce((a, b) => a.isBefore(b) ? a : b);
    final span = _range == LogRange.all
        ? (today.difference(first) + 1).clamp(7, 3650)
        : _range.days;
    final from = today.add(-(span - 1));
    final pts = s.between(from, today);
    final st = statsOf(s, pts, span);
    final head = headlineOf(s, pts, span);
    return Scaffold(
      appBar: AppBar(title: Text(s.title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
        children: [
          Segmented<LogRange>(
            values: LogRange.values,
            labels: [for (final r in LogRange.values) r.label],
            selected: _range,
            // آخر 30 يوم مجانًا، «الكل» من بلس.
            onChanged: (r) {
              if (r == LogRange.all && !requirePlus(context, ref)) return;
              setState(() => _range = r);
            },
          ),
          const SizedBox(height: 14),
          Center(
            child: Column(
              children: [
                Text(
                  head.$1,
                  style: const TextStyle(
                    fontFamily: fontDisplay,
                    fontSize: 38,
                    fontWeight: FontWeight.w700,
                    height: 1.1,
                  ),
                ),
                Text(head.$2, style: T.meta.copyWith(color: c.muted)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _StatsRow(series: s, stats: st, days: span, points: pts),
          if (s.health == HealthCheckKind.glucose ||
              s.health == HealthCheckKind.pressure) ...[
            const SizedBox(height: 8),
            _LimitsRow(kind: s.health!),
          ],
          const SizedBox(height: 12),
          if (s.kind != LogKind.entries)
            MCard(
              padding: const EdgeInsets.fromLTRB(10, 14, 10, 8),
              child: SizedBox(
                height: 130,
                child: _Bars(series: s, points: pts, from: from, to: today),
              ),
            ),
          const SizedBox(height: 12),
          Text('حسب أوقات جدولك', style: T.label.copyWith(color: c.muted)),
          const SizedBox(height: 6),
          _Table(series: s, points: pts),
          const SizedBox(height: 16),
          PrimaryButton(
            label: _busy ? 'نجهّز التقرير…' : 'طلّع تقرير PDF',
            onPressed: _busy || pts.isEmpty
                ? null
                : () async {
                    if (!requirePlus(context, ref)) return;
                    setState(() => _busy = true);
                    try {
                      await shareLogReport(
                        [s],
                        from: from,
                        to: today,
                        name: 'تقرير ${s.title}',
                      );
                    } catch (e) {
                      if (context.mounted) {
                        toast(context, 'ما قدرنا نطلّع التقرير');
                      }
                    } finally {
                      if (mounted) setState(() => _busy = false);
                    }
                  },
          ),
          const SizedBox(height: 8),
          Text(
            s.group == 'health' || s.group == 'meds'
                ? 'أرقامك كما سجّلتها بدون أي تقييم طبي. تقدر ترسل التقرير لطبيبك.'
                : 'التقرير يطلع بالفترة اللي اخترتها فوق.',
            textAlign: TextAlign.center,
            style: T.meta.copyWith(color: c.muted),
          ),
        ],
      ),
    );
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow({
    required this.series,
    required this.stats,
    required this.days,
    required this.points,
  });
  final LogSeries series;
  final LogStats stats;
  final int days;
  final List<LogPoint> points;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final s = series;
    final st = stats;
    final levels = [for (final p in points) ?p.level];
    final dayCount = st.days;
    final items = <(String, String)>[
      if (levels.isNotEmpty) ...[
        (
          'طبيعي',
          nums(
            '${(100 * levels.where((l) => l == ReadingLevel.normal).length / levels.length).round()}٪',
          ),
        ),
        (
          'مرتفع',
          nums(
            '${levels.where((l) => l == ReadingLevel.high || l == ReadingLevel.veryHigh || l == ReadingLevel.borderline).length}',
          ),
        ),
        ('منخفض', nums('${levels.where((l) => l == ReadingLevel.low).length}')),
      ] else if (s.group != 'health' && s.kind != LogKind.entries) ...[
        ('الأيام', nums('$dayCount من $days')),
        if (s.kind == LogKind.done)
          ('التسجيلات', nums('${st.count}'))
        else
          (
            'متوسط اليوم',
            s.kind == LogKind.minutes
                ? fmtLogValue(s, st.avg)
                : nums(
                    dayCount == 0
                        ? '—'
                        : (points.fold<num>(
                                    0,
                                    (a, p) => a + (amountOf(s, p) ?? 0),
                                  ) /
                                  dayCount)
                              .toStringAsFixed(1)
                              .replaceAll('.0', ''),
                  ),
          ),
        ('أطول سلسلة', nums('${longestStreak(points)} يوم')),
      ] else if (s.kind == LogKind.done || s.kind == LogKind.entries) ...[
        ('الأيام', nums('${st.days} من $days')),
        ('التسجيلات', nums('${st.count}')),
        if (st.missed > 0) ('فاتت', nums('${st.missed}')),
      ] else ...[
        (
          s.kind == LogKind.minutes || s.kind == LogKind.count
              ? 'متوسط اليوم'
              : 'المتوسط',
          fmtLogValue(s, st.avg, st.avg2),
        ),
        ('الأعلى', fmtLogValue(s, st.max, st.max2)),
        ('الأقل', fmtLogValue(s, st.min, st.min2)),
      ],
    ];
    return Row(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: MCard(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(items[i].$1, style: T.micro.copyWith(color: c.muted)),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      items[i].$2,
                      style: T.cardTitle.copyWith(color: c.ink),
                    ),
                  ),
                  if (s.unit != null &&
                      i == 0 &&
                      s.kind != LogKind.done &&
                      levels.isEmpty &&
                      s.group == 'health')
                    Text(s.unit!, style: T.micro.copyWith(color: c.muted)),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// أعمدة بسيطة لكل يوم: قيمة اليوم (متوسط أو مجموع)، بلون واحد هادي.
class _Bars extends StatelessWidget {
  const _Bars({
    required this.series,
    required this.points,
    required this.from,
    required this.to,
  });
  final LogSeries series;
  final List<LogPoint> points;
  final Day from;
  final Day to;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final n = to.difference(from) + 1;
    final vals = List<double?>.filled(n, null);
    final vals2 = List<double?>.filled(n, null);
    final cnt = List<int>.filled(n, 0);
    for (final p in points) {
      if (p.missed) continue;
      final i = p.date.difference(from);
      if (i < 0 || i >= n) continue;
      final pages = series.unit == 'صفحة';
      final v = switch (series.kind) {
        LogKind.done || LogKind.count => 1.0,
        _ when pages => (amountOf(series, p) ?? 1).toDouble(),
        _ => p.v?.toDouble(),
      };
      if (v == null) continue;
      vals[i] = (vals[i] ?? 0) + v;
      if (p.v2 != null && !pages) {
        vals2[i] = (vals2[i] ?? 0) + p.v2!.toDouble();
      }
      cnt[i]++;
    }
    if ((series.kind == LogKind.number || series.kind == LogKind.pair) &&
        series.health != null) {
      for (var i = 0; i < n; i++) {
        if (cnt[i] > 0) {
          vals[i] = vals[i]! / cnt[i];
          if (vals2[i] != null) vals2[i] = vals2[i]! / cnt[i];
        }
      }
    }
    if (vals.every((v) => v == null)) {
      return Center(
        child: Text(
          'لسا ما سجّلت شي في هذي الفترة',
          style: T.meta.copyWith(color: c.muted),
        ),
      );
    }
    return CustomPaint(
      painter: _BarsPainter(
        vals,
        vals2,
        color: c.accent,
        soft: c.accentSoft,
        base: c.line,
      ),
      size: Size.infinite,
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter(
    this.vals,
    this.vals2, {
    required this.color,
    required this.soft,
    required this.base,
  });
  final List<double?> vals;
  final List<double?> vals2;
  final Color color;
  final Color soft;
  final Color base;

  @override
  void paint(Canvas canvas, Size size) {
    final n = vals.length;
    final top = [
      ...vals.whereType<double>(),
      ...vals2.whereType<double>(),
    ].fold<double>(0, (a, b) => b > a ? b : a);
    if (top <= 0) return;
    final slot = size.width / n;
    final w = (slot * 0.6).clamp(2.0, 18.0);
    final h = size.height - 4;
    canvas.drawLine(
      Offset(0, size.height - 1),
      Offset(size.width, size.height - 1),
      Paint()..color = base,
    );
    for (var i = 0; i < n; i++) {
      // من اليمين لليسار مع العربي: أقدم يوم يمين.
      final x = size.width - (i + 0.5) * slot;
      final v2 = vals2[i];
      if (v2 != null) {
        final bh = h * v2 / top;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x - w / 2, size.height - 1 - bh, w, bh),
            const Radius.circular(3),
          ),
          Paint()..color = soft,
        );
      }
      final v = vals[i];
      if (v == null) continue;
      final bh = (h * v / top).clamp(2.0, h);
      final ww = v2 != null ? w * 0.55 : w;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x - ww / 2, size.height - 1 - bh, ww, bh),
          const Radius.circular(3),
        ),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter o) => o.vals != vals || o.vals2 != vals2;
}

/// الجدول: الأيام صفوف، وأوقات جدولك المعتمدة أعمدة.
class _Table extends ConsumerWidget {
  const _Table({required this.series, required this.points});
  final LogSeries series;
  final List<LogPoint> points;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final s = series;
    final byDay = <Day, Map<String, List<LogPoint>>>{};
    for (final p in points) {
      ((byDay[p.date] ??= {})[p.col] ??= []).add(p);
    }
    final days = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
    if (days.isEmpty) {
      return MCard(
        child: Row(
          children: [
            Icon(iconFor(s.icon), color: c.muted),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'لما تسجّل من بطاقته في يومي، يطلع هنا يوم بيوم.',
                style: T.meta.copyWith(color: c.muted),
              ),
            ),
          ],
        ),
      );
    }
    TableRow row(
      List<String> cells, {
      bool head = false,
      VoidCallback? onTap,
    }) => TableRow(
      decoration: BoxDecoration(color: head ? c.sunk : null),
      children: [
        for (final t in cells)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Text(
                t,
                style: (head ? T.micro : T.meta).copyWith(
                  color: head ? c.muted : c.ink,
                  fontWeight: head ? FontWeight.w600 : null,
                ),
              ),
            ),
          ),
      ],
    );
    // الصف اللي فيه تسجيلات من بطاقات يومي: الضغط يفتح التصحيح (القاعدة 5).
    VoidCallback? editOf(Day d) {
      final keys = {
        for (final l in byDay[d]!.values)
          for (final p in l)
            if (p.itemKey != null) p.itemKey!,
      };
      if (keys.isEmpty) return metaEditOf(context, ref, series, d);
      return () => showLogEditSheet(context, series, d, keys.toList());
    }

    final table = Table(
      defaultColumnWidth: const IntrinsicColumnWidth(),
      border: TableBorder.symmetric(inside: BorderSide(color: c.line)),
      children: [
        row(['اليوم', for (final col in s.cols) col.label], head: true),
        for (final d in days)
          row([
            fmtDayShort(d),
            for (final col in s.cols)
              (byDay[d]![col.id] ?? const [])
                  .map((p) => cellText(s, p))
                  .join('، ')
                  .ifEmpty('—'),
          ], onTap: editOf(d)),
      ],
    );
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(R.md),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: MediaQuery.sizeOf(context).width - 34,
          ),
          child: table,
        ),
      ),
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// «المرجع: منظمة الصحة · غيّر» تحت إحصائيات السكر والضغط.
class _LimitsRow extends ConsumerWidget {
  const _LimitsRow({required this.kind});
  final HealthCheckKind kind;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final range = rangeContextOf(ref.watch(appDataProvider));
    return InkWell(
      borderRadius: BorderRadius.circular(R.sm),
      onTap: () => showLimitsSheet(context, ref),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(Icons.rule, size: 16, color: c.muted),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'الوسم حسب ${range.source(kind)}',
                style: T.meta.copyWith(color: c.muted),
              ),
            ),
            Text('حدود طبيبي', style: T.meta.copyWith(color: c.accent)),
          ],
        ),
      ),
    );
  }
}

/// تصحيح تسجيلات يوم من صفحة السجل: الوقت، الرقم، أو الحذف (مع «تراجع»).
Future<void> showLogEditSheet(
  BuildContext context,
  LogSeries s,
  Day d,
  List<String> keys,
) => showAppSheet<void>(
  useRootNavigator: true,
  context: context,
  builder: (ctx) => Consumer(
    builder: (ctx, ref, _) {
      final c = ctx.c;
      final data = ref.watch(appDataProvider);
      final ctrl = ref.read(appDataProvider.notifier);
      final logs = [for (final k in keys) ?data.logs[recordKey(d, k)]]
        ..sort((a, b) => (a.doneAt ?? 0).compareTo(b.doneAt ?? 0));
      final scale = s.health?.scale ?? 1;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader('${s.title} · ${fmtDayShort(d)}'),
              if (logs.isEmpty)
                Text('ما فيه شي هنا', style: T.meta.copyWith(color: c.muted)),
              for (final l in logs) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 2),
                  child: Text(
                    [
                      if (l.doneAt != null) fmtTime(l.doneAt! % minutesPerDay),
                      if (l.value != null)
                        nums(
                          scale == 1
                              ? '${l.value}'
                              : (l.value! / scale).toStringAsFixed(1),
                        ),
                      if (l.status == ItemStatus.skipped) 'فاتت',
                    ].join(' · '),
                    style: T.cardTitle,
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    SmallButton(
                      icon: Icons.schedule,
                      label: 'غيّر الوقت',
                      onTap: () async {
                        final at = await pickTime(
                          ctx,
                          initial:
                              (l.doneAt ?? l.plannedStart ?? 12 * 60) %
                              minutesPerDay,
                          title: 'متى؟',
                        );
                        if (at != null) {
                          await ctrl.restoreLog(l.copyWith(doneAt: at));
                        }
                      },
                    ),
                    if (l.value != null)
                      SmallButton(
                        icon: Icons.edit_outlined,
                        label: 'غيّر الرقم',
                        onTap: () async {
                          final v = await _askNumber(
                            ctx,
                            scale == 1
                                ? '${l.value}'
                                : (l.value! / scale).toStringAsFixed(1),
                          );
                          if (v != null) {
                            await ctrl.restoreLog(
                              l.copyWith(value: (v * scale).round()),
                            );
                          }
                        },
                      ),
                    SmallButton(
                      icon: Icons.delete_outline,
                      label: 'احذفه',
                      onTap: () async {
                        await ctrl.undo(d, l.itemKey);
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (context.mounted) {
                          toast(
                            context,
                            'انحذف التسجيل',
                            actionLabel: 'تراجع',
                            onAction: () => ctrl.restoreLog(l),
                          );
                        }
                      },
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      );
    },
  ),
);

Future<num?> _askNumber(BuildContext context, String initial) async {
  final t = TextEditingController(text: initial);
  final v = await showDialog<num>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('الرقم الصحيح'),
      content: TextField(
        controller: t,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            ctx,
            num.tryParse(
              t.text
                  .trim()
                  .replaceAll('٫', '.')
                  .replaceAllMapped(
                    RegExp('[٠-٩]'),
                    (m) => '${m[0]!.codeUnitAt(0) - 0x0660}',
                  ),
            ),
          ),
          child: const Text('احفظ'),
        ),
      ],
    ),
  );
  t.dispose();
  return v;
}
