import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:schedule_core/schedule_core.dart';

import 'theme.dart';
import 'widgets.dart';
import 'app_sheet.dart';

// ---------------------------------------------------------------------------
// الأدوات الموحّدة: نفس الشكل في كل التطبيق.
// 1) اليوم: «اليوم / بكرة» + تقويم شهري (pickDay، DayChooser).
// 2) المدة: شبكة متساوية + «مدة أخرى» بعدّاد ساعات ودقائق
//    (DurationPicker، pickDuration).
// 3) وقت البداية: pickTime (عجلة) + «أي وقت فاضي» في الشاشات اللي تسمح.
// 4) وقت الصحيان: نفس أداة المدة + سطر الساعة النهائية (wakeLine).
// ---------------------------------------------------------------------------

/// خانة في شبكة خيارات متساوية.
class OptionTile extends StatelessWidget {
  const OptionTile({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected ? c.accentSoft : c.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(R.md),
          side: BorderSide(color: selected ? c.accent : c.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(R.md),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 11),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 16, color: selected ? c.accent : c.ink2),
                  const SizedBox(width: 4),
                ],
                Flexible(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.body.copyWith(
                      fontSize: 14,
                      color: selected ? c.accent : c.ink,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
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

/// شبكة خانات بعرض متساوٍ (3 أعمدة افتراضيًا).
class OptionGrid extends StatelessWidget {
  const OptionGrid({super.key, required this.children, this.columns = 3});
  final List<Widget> children;
  final int columns;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 8.0;
      final w = (box.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [for (final ch in children) SizedBox(width: w, child: ch)],
      );
    },
  );
}

/// عدّاد بـ − و +، والرقم في النص.
class NumberStepper extends StatelessWidget {
  const NumberStepper({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 999,
    this.step = 1,
    this.unit,
    this.format,
  });
  final num value;
  final ValueChanged<num> onChanged;
  final num min;
  final num max;
  final num step;
  final String? unit;
  final String Function(num)? format;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget btn(IconData i, String tip, num next) => IconButton.filledTonal(
      tooltip: tip,
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(
        backgroundColor: c.accentSoft,
        foregroundColor: c.accent,
      ),
      onPressed: next < min || next > max
          ? null
          : () {
              HapticFeedback.selectionClick();
              onChanged(next);
            },
      icon: Icon(i, size: 18),
    );
    final text = format?.call(value) ?? nums('$value');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(R.md),
        border: Border.all(color: c.line),
      ),
      child: Row(
        children: [
          btn(Icons.add, 'زيادة', value + step),
          Expanded(
            child: Column(
              children: [
                Text(
                  text,
                  textAlign: TextAlign.center,
                  style: T.screenTitle.copyWith(fontSize: 20),
                ),
                if (unit != null)
                  Text(unit!, style: T.micro.copyWith(color: c.muted)),
              ],
            ),
          ),
          btn(Icons.remove, 'نقص', value - step),
        ],
      ),
    );
  }
}

/// المدة: شبكة متساوية من [options] (بالدقائق)، وآخر خانة «مدة أخرى»
/// تفتح عدّاد ساعات ودقائق. [unknown] يضيف خانة «ما أدري» (القيمة 0).
class DurationPicker extends StatefulWidget {
  const DurationPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.options = const [15, 30, 45, 60, 90],
    this.unknown = false,
    this.startAt,
    this.step = 5,
    this.maxMinutes = 12 * 60,
    this.label,
  });
  final int value;
  final ValueChanged<int> onChanged;
  final List<int> options;
  final bool unknown;

  /// لو معروف: يعرض «من X لين Y».
  final int? startAt;
  final int step;
  final int maxMinutes;
  final String Function(int)? label;

  @override
  State<DurationPicker> createState() => _DurationPickerState();
}

class _DurationPickerState extends State<DurationPicker> {
  late bool _custom =
      widget.value != 0 && !widget.options.contains(widget.value);

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final v = widget.value;
    final h = v ~/ 60, m = v % 60;
    String lab(int d) => widget.label?.call(d) ?? fmtDurShort(d);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OptionGrid(
          children: [
            for (final d in widget.options)
              OptionTile(
                label: lab(d),
                selected: !_custom && v == d,
                onTap: () {
                  setState(() => _custom = false);
                  widget.onChanged(d);
                },
              ),
            if (widget.unknown)
              OptionTile(
                label: 'ما أدري',
                selected: !_custom && v == 0,
                onTap: () {
                  setState(() => _custom = false);
                  widget.onChanged(0);
                },
              ),
            OptionTile(
              label: _custom ? fmtDurCompact(v) : 'مدة أخرى',
              icon: _custom ? null : Icons.tune,
              selected: _custom,
              onTap: () {
                setState(() => _custom = true);
                if (v == 0) widget.onChanged(widget.options.first);
              },
            ),
          ],
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.topCenter,
          child: !_custom
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: NumberStepper(
                          value: h,
                          unit: 'ساعة',
                          max: widget.maxMinutes ~/ 60,
                          onChanged: (x) => widget.onChanged(
                            (x.toInt() * 60 + m).clamp(
                              widget.step,
                              widget.maxMinutes,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: NumberStepper(
                          value: m,
                          unit: 'دقيقة',
                          step: widget.step,
                          max: 60 - widget.step,
                          onChanged: (x) => widget.onChanged(
                            (h * 60 + x.toInt()).clamp(
                              widget.step,
                              widget.maxMinutes,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
        if (widget.startAt != null && v > 0)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: SummaryLine(
              icon: Icons.schedule,
              text:
                  'من ${fmtTime(widget.startAt!)} لين ${fmtTime((widget.startAt! + v) % minutesPerDay)}',
            ),
          ),
        if (widget.startAt == null && _custom)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              fmtDuration(v),
              textAlign: TextAlign.center,
              style: T.micro.copyWith(color: c.muted),
            ),
          ),
      ],
    );
  }
}

/// سطر ملخّص هادئ تحت الأداة: «تصحى بكرة 5:20 ص».
class SummaryLine extends StatelessWidget {
  const SummaryLine({super.key, required this.icon, required this.text});
  final IconData icon;
  final String text;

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
        children: [
          Icon(icon, size: 18, color: c.ink2),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              nums(text),
              style: T.body.copyWith(fontSize: 14, color: c.ink),
            ),
          ),
        ],
      ),
    );
  }
}

/// ورقة مدة: عنوان + الأداة + زر يقول المدة نفسها («سجّل 45 دقيقة»).
Future<int?> pickDuration(
  BuildContext context, {
  required String title,
  required int initial,
  List<int> options = const [15, 30, 45, 60, 90],
  int? startAt,
  String Function(int minutes)? button,
  String? subtitle,
}) {
  var v = initial;
  return showAppSheet<int>(
    useRootNavigator: true,
    isScrollControlled: true,
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            16 + MediaQuery.viewInsetsOf(ctx).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(title, subtitle: subtitle),
              DurationPicker(
                value: v,
                options: options,
                startAt: startAt,
                onChanged: (x) => set(() => v = x),
              ),
              const SizedBox(height: 14),
              PrimaryButton(
                label: button?.call(v) ?? fmtDuration(v),
                onPressed: () => Navigator.pop(ctx, v),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// «اليوم / بكرة / [تقويم]» في سطر واحد، والتقويم يفتح pickDay.
class DayChooser extends StatelessWidget {
  const DayChooser({
    super.key,
    required this.value,
    required this.today,
    required this.onChanged,
    this.days = 60,
  });
  final Day value;
  final Day today;
  final ValueChanged<Day> onChanged;
  final int days;

  @override
  Widget build(BuildContext context) {
    final other = value != today && value != today.next;
    return OptionGrid(
      children: [
        OptionTile(
          label: 'اليوم',
          selected: value == today,
          onTap: () => onChanged(today),
        ),
        OptionTile(
          label: 'بكرة',
          selected: value == today.next,
          onTap: () => onChanged(today.next),
        ),
        OptionTile(
          label: other
              ? nums(
                  '${arabicWeekdays[value.weekday]} ${value.day}/${value.month}',
                )
              : 'يوم ثاني',
          icon: other ? null : Icons.calendar_month_outlined,
          selected: other,
          onTap: () async {
            final d = await pickDay(
              context,
              from: today,
              days: days,
              initial: value,
            );
            if (d != null) onChanged(d);
          },
        ),
      ],
    );
  }
}

/// اختيار يوم: اختصارات فوق وتقويم شهري (الأسبوع يبدأ السبت).
/// المدى الافتراضي من [from] (اليوم) لـ[days] يوم. [first]/[last] يغيّرونه
/// (مثل «آخر مرة» في الماضي، أو تاريخ انتهاء بعد سنوات).
Future<Day?> pickDay(
  BuildContext context, {
  required Day from,
  int days = 60,
  Day? initial,
  Day? first,
  Day? last,
  String title = 'أي يوم؟',
}) {
  final today = from;
  final lo = first ?? from;
  final hi = last ?? from.add(days - 1);
  final start =
      initial ?? (today.isAfter(hi) ? hi : (today.isBefore(lo) ? lo : today));
  var month = Day(start.year, start.month, 1);
  final longRange = hi.difference(lo) > 400;
  final pastOnly = !hi.isAfter(today);
  return showAppSheet<Day>(
    useRootNavigator: true,
    isScrollControlled: true,
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final c = ctx.c;
        final first = month.weekStart;
        final nextMonth = month.month == 12
            ? Day(month.year + 1, 1, 1)
            : Day(month.year, month.month + 1, 1);
        final cells = <Day>[
          for (var d = first; d.isBefore(nextMonth); d = d.next) d,
        ];
        final canPrev = month.isAfter(Day(lo.year, lo.month, 1));
        final canNext = !nextMonth.isAfter(hi);
        Day shift(int months) {
          final m = month.year * 12 + month.month - 1 + months;
          var d = Day(m ~/ 12, m % 12 + 1, 1);
          final loM = Day(lo.year, lo.month, 1);
          final hiM = Day(hi.year, hi.month, 1);
          if (d.isBefore(loM)) d = loM;
          if (d.isAfter(hiM)) d = hiM;
          return d;
        }

        bool inRange(Day d) => !d.isBefore(lo) && !d.isAfter(hi);
        final friday = today.add((DateTime.friday - today.weekday) % 7);
        final shortcuts = <(String, Day)>[
          if (pastOnly) ...[
            ('اليوم', today),
            ('أمس', today.prev),
            ('قبل أسبوع', today.add(-7)),
          ] else ...[
            ('اليوم', today),
            ('بكرة', today.next),
            (
              friday == today ? 'الجمعة الجاية' : 'الجمعة',
              friday == today ? today.add(7) : friday,
            ),
          ],
        ].where((x) => inRange(x.$2)).toList();
        Widget dayCell(Day d) {
          final inMonth = d.month == month.month;
          final ok = inRange(d);
          final sel = d == initial;
          final isToday = d == today;
          if (!inMonth) return const SizedBox(height: 38);
          return Semantics(
            button: ok,
            selected: sel,
            label: fmtDayLong(d),
            excludeSemantics: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: ok ? () => Navigator.pop(ctx, d) : null,
              child: Container(
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: sel ? c.accent : null,
                  borderRadius: BorderRadius.circular(10),
                  border: isToday && !sel ? Border.all(color: c.accent) : null,
                ),
                child: Text(
                  nums('${d.day}'),
                  style: T.body.copyWith(
                    fontSize: 14,
                    color: sel
                        ? c.onAccent
                        : (ok
                              ? (isToday ? c.accent : c.ink)
                              : c.muted.withValues(alpha: .45)),
                    fontWeight: sel || isToday
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
              ),
            ),
          );
        }

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SheetHeader(title),
                if (shortcuts.isNotEmpty)
                  OptionGrid(
                    children: [
                      for (final (label, d) in shortcuts)
                        OptionTile(
                          label: label,
                          selected: initial == d,
                          onTap: () => Navigator.pop(ctx, d),
                        ),
                    ],
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (longRange)
                      IconButton(
                        tooltip: 'السنة اللي قبل',
                        onPressed: canPrev
                            ? () => set(() => month = shift(-12))
                            : null,
                        icon: const Icon(Icons.keyboard_double_arrow_right),
                      ),
                    IconButton(
                      tooltip: 'الشهر اللي قبل',
                      onPressed: canPrev
                          ? () => set(() => month = shift(-1))
                          : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                    Expanded(
                      child: Text(
                        nums('${arabicMonths[month.month - 1]} ${month.year}'),
                        textAlign: TextAlign.center,
                        style: T.label.copyWith(fontSize: 15),
                      ),
                    ),
                    IconButton(
                      tooltip: 'الشهر الجاي',
                      onPressed: canNext
                          ? () => set(() => month = nextMonth)
                          : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    if (longRange)
                      IconButton(
                        tooltip: 'السنة الجاية',
                        onPressed: canNext
                            ? () => set(() => month = shift(12))
                            : null,
                        icon: const Icon(Icons.keyboard_double_arrow_left),
                      ),
                  ],
                ),
                Row(
                  children: [
                    for (var k = 0; k < 7; k++)
                      Expanded(
                        child: Text(
                          arabicWeekdayLetters[first.add(k).weekday]!,
                          textAlign: TextAlign.center,
                          style: T.micro.copyWith(color: c.muted),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                for (var r = 0; r < cells.length; r += 7)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      children: [
                        for (final d in cells.skip(r).take(7))
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                              ),
                              child: dayCell(d),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// «تصحى بكرة 5:20 ص · نومة 7 س» من وقت النوم ومدته.
String wakeLine(int now, int minutes) {
  final at = now + minutes;
  final tomorrow = at >= minutesPerDay;
  return 'تصحى ${tomorrow ? 'بكرة ' : ''}${fmtTime(at % minutesPerDay)} · نومة ${fmtDurCompact(minutes)}';
}

/// «١٢٣» ← «123» قبل ما نقرأ رقم كتبه المستخدم.
String toLatinDigits(String t) {
  const ar = '٠١٢٣٤٥٦٧٨٩', fa = '۰۱۲۳۴۵۶۷۸۹';
  final b = StringBuffer();
  for (final ch in t.split('')) {
    final i = ar.indexOf(ch), j = fa.indexOf(ch);
    b.write(i >= 0 ? '$i' : (j >= 0 ? '$j' : ch));
  }
  return b.toString();
}
