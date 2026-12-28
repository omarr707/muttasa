import 'package:flutter/material.dart';
import 'package:schedule_core/schedule_core.dart';

import 'app_sheet.dart';
import 'pickers.dart';
import 'theme.dart';
import 'widgets.dart';

// ---------------------------------------------------------------------------
// نماذج الإعداد المختصرة (umar 2026-12-28): بدل ما تنفتح كل مجموعات الخيارات
// مرة وحدة، كل إعداد صف يعرض قيمته الحالية («التكرار · كل يوم»)، واللمسة
// تفتح ورقة اختيار سفلية. التسجيل السريع («كم نمت؟») يبقى خيارات ظاهرة.
//
// الاستخدام:
//   SettingGroup(children: [
//     SettingRow(label: 'التكرار', value: 'كل يوم', onTap: ...),
//     SettingRow(label: 'المدة', value: '45 دقيقة', onTap: ...),
//   ])
// والأوراق الجاهزة: pickOne (خيار واحد)، pickDuration (في pickers.dart)،
// pickWhen (فترة مفضلة أو وقت محدد)، editInSheet (أي أداة + زر تأكيد).
// ---------------------------------------------------------------------------

/// صف إعداد: العنوان، القيمة الحالية، وسهم «ادخل».
class SettingRow extends StatelessWidget {
  const SettingRow({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.icon,
    this.hint,
  });
  final String label;
  final String value;
  final VoidCallback? onTap;
  final IconData? icon;

  /// سطر صغير تحت القيمة (مثل «التطبيق يختار وقت مناسب داخلها»).
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: onTap != null,
      label: '$label، $value',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 19, color: c.ink2),
                const SizedBox(width: 10),
              ],
              Text(label, style: T.body.copyWith(fontSize: 14, color: c.ink2)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      nums(value),
                      textAlign: TextAlign.end,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: T.body.copyWith(
                        fontSize: 14,
                        color: c.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (hint != null)
                      Text(
                        hint!,
                        textAlign: TextAlign.end,
                        style: T.micro.copyWith(
                          color: c.muted,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                  ],
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 4),
                const EnterChevron(size: 18),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// مجموعة صفوف في بطاقة وحدة بينها فواصل.
class SettingGroup extends StatelessWidget {
  const SettingGroup({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(R.md),
        border: Border.all(color: c.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, color: c.line),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// ورقة بأداة تعدّل قيمة، وزر تأكيد تحت. ترجع القيمة أو null لو سكّرها.
Future<V?> editInSheet<V>(
  BuildContext context, {
  required String title,
  required V initial,
  required Widget Function(BuildContext ctx, V value, void Function(V) set)
  builder,
  String? subtitle,
  String Function(V value)? button,
  bool Function(V value)? canSave,
}) {
  var v = initial;
  return showAppSheet<V>(
    useRootNavigator: true,
    isScrollControlled: true,
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => SafeArea(
        child: SingleChildScrollView(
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
              builder(ctx, v, (x) => setState(() => v = x)),
              const SizedBox(height: 14),
              PrimaryButton(
                label: button?.call(v) ?? 'تمّ',
                onPressed: canSave == null || canSave(v)
                    ? () => Navigator.pop(ctx, v)
                    : null,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// ورقة خيار واحد: الخانة تختار وتسكّر على طول.
Future<V?> pickOne<V>(
  BuildContext context, {
  required String title,
  required List<V> values,
  required String Function(V) label,
  required V? selected,
  String? subtitle,
}) {
  return showAppSheet<V>(
    useRootNavigator: true,
    isScrollControlled: true,
    context: context,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetHeader(title, subtitle: subtitle),
            ChoiceChips<V>(
              values: values,
              label: label,
              selected: (v) => v == selected,
              onSelected: (v) => Navigator.pop(ctx, v),
            ),
          ],
        ),
      ),
    ),
  );
}

/// متى؟ إما فترة مفضلة (التطبيق يختار وقت مناسب داخلها)، أو وقت محدد
/// تختاره أنت.
class WhenChoice {
  const WhenChoice({this.window = Window.any, this.exact});
  final Window window;

  /// وقت محدد بالدقيقة، أو null لو فترة مفضلة.
  final int? exact;

  bool get isExact => exact != null;

  String get label => exact != null ? fmtTime(exact!) : window.label;

  String get hint => exact != null
      ? 'وقت محدد تختاره أنت'
      : (window == Window.any
            ? 'التطبيق يختار وقت فاضي مناسب'
            : 'فترة مفضلة، والتطبيق يختار وقت مناسب داخلها');
}

/// ورقة «الوقت»: «فترة مفضلة» أو «وقت محدد»، والفرق مكتوب تحت كل واحد.
Future<WhenChoice?> pickWhen(
  BuildContext context, {
  required WhenChoice initial,
  String title = 'الوقت',
  List<Window> windows = Window.values,
  int exactDefault = 17 * 60,
}) {
  return editInSheet<WhenChoice>(
    context,
    title: title,
    initial: initial,
    builder: (ctx, v, set) {
      final c = ctx.c;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Segmented<bool>(
            values: const [false, true],
            labels: const ['فترة مفضلة', 'وقت محدد'],
            selected: v.isExact,
            onChanged: (exact) => set(
              exact
                  ? WhenChoice(window: v.window, exact: exactDefault)
                  : WhenChoice(window: v.window),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            v.isExact
                ? 'أنت تختار الساعة، ونحطها فيها. لو كان الوقت مشغول نبيّن لك التعارض.'
                : 'تختار الفترة، والتطبيق يختار وقت فاضي مناسب داخلها حسب يومك.',
            style: T.micro.copyWith(
              color: c.muted,
              fontWeight: FontWeight.w400,
            ),
          ),
          const SizedBox(height: 10),
          if (v.isExact)
            TimeField(
              label: 'الساعة',
              value: v.exact!,
              onChanged: (m) => set(WhenChoice(window: v.window, exact: m)),
            )
          else
            ChoiceChips<Window>(
              values: windows,
              label: (w) => w.label,
              selected: (w) => w == v.window,
              onSelected: (w) => set(WhenChoice(window: w)),
            ),
        ],
      );
    },
  );
}

/// ورقة المدة: الاختصارات و«مدة أخرى» (مخصصة).
Future<int?> pickDurationRow(
  BuildContext context, {
  required int initial,
  String title = 'المدة',
  List<int> options = const [15, 30, 45, 60, 90],
}) => pickDuration(
  context,
  title: title,
  initial: initial,
  options: options,
  button: (m) => nums('تمّ · ${fmtDuration(m)}'),
);

/// «كل يوم» أو أسماء الأيام بالترتيب: «الأحد، الاثنين، …».
String weekdaysLabel(Set<int> days) {
  if (days.length == 7) return 'كل يوم';
  if (days.isEmpty) return 'ولا يوم';
  return [
    for (final d in weekOrder)
      if (days.contains(d)) arabicWeekdays[d]!,
  ].join('، ');
}

/// ورقة الأيام: أيام الأسبوع، ولازم يوم واحد على الأقل.
Future<Set<int>?> pickWeekdays(
  BuildContext context, {
  required Set<int> initial,
  String title = 'الأيام',
}) => editInSheet<Set<int>>(
  context,
  title: title,
  initial: {...initial},
  canSave: (v) => v.isNotEmpty,
  builder: (ctx, v, set) => WeekdayPicker(selected: v, onChanged: set),
);

/// وقت اختياري (مثل التوصيل أو الاستلام): مفتاح «فيه» ووقته. ترجع
/// `(t: null)` لو طفّاه، أو null لو سكّر الورقة بدون تأكيد.
Future<({int? t})?> pickOptionalTime(
  BuildContext context, {
  required String title,
  required int? initial,
  required int fallback,
  String onLabel = 'فيه',
}) => editInSheet<({int? t})>(
  context,
  title: title,
  initial: (t: initial),
  builder: (ctx, v, set) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(onLabel),
        value: v.t != null,
        onChanged: (on) => set((t: on ? fallback : null)),
      ),
      if (v.t != null)
        TimeField(label: 'الوقت', value: v.t!, onChanged: (x) => set((t: x))),
    ],
  ),
);
