import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../core/setting_row.dart';
import '../../state/providers.dart';
import '../../core/app_sheet.dart';

/// الترفيه: أفلام، مسلسلات، ألعاب. وقت لك تحدده أنت، ما يدخل في الإنجاز.
bool isFun(PlanItem i) => i.category == 'fun';

/// لون الترفيه (بنفسجي هادي) في الوضعين.
Color funColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFFB9A5EC)
    : const Color(0xFF6B4FB0);
Color funSoft(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFF251F38)
    : const Color(0xFFEFEAF9);

class _FunType {
  const _FunType(this.label, this.icon);
  final String label;
  final String icon;
}

const _types = [
  _FunType('مسلسل', 'series'),
  _FunType('فيلم', 'movie'),
  _FunType('ألعاب', 'games'),
  _FunType('يوتيوب', 'youtube'),
  _FunType('ترفيه', 'fun'),
];

Future<void> showFunSheet(BuildContext context, WidgetRef ref) =>
    showAppSheet<void>(
      useRootNavigator: true,
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: const _FunSheet(),
      ),
    );

class _FunSheet extends ConsumerStatefulWidget {
  const _FunSheet();
  @override
  ConsumerState<_FunSheet> createState() => _FunSheetState();
}

class _FunSheetState extends ConsumerState<_FunSheet> {
  var _type = _types.first;
  final _name = TextEditingController();
  var _duration = 60;
  var _window = Window.night;
  var _days = 1; // 0 كل يوم، 1 أيام محددة، 2 الويكند
  late Set<int> _picked = {
    ...?ref.read(appDataProvider).profile?.weekend,
    DateTime.thursday,
  };

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final p = ref.read(appDataProvider).profile;
    final weekend = p?.weekend ?? const {5, 6};
    final name = _name.text.trim();
    final rec = switch (_days) {
      0 => const Daily(),
      2 => Weekdays(weekend),
      _ => Weekdays(_picked.isEmpty ? weekend : _picked),
    };
    final cfg = FlexConfig(
      kind: RuleKind.habit,
      title: name.isEmpty ? _type.label : name,
      subtitle: _type.label == 'ترفيه' ? 'وقت لك' : _type.label,
      icon: _type.icon,
      recurrence: rec,
      duration: _duration,
      windows: [_window],
      track: TrackMode.confirm,
      counted: false,
      category: 'fun',
    );
    await ref
        .read(appDataProvider.notifier)
        .saveRule(
          null,
          cfg,
          from: ref.read(todayProvider),
          key: 'fun:${DateTime.now().millisecondsSinceEpoch}',
        );
    if (mounted) {
      Navigator.pop(context);
      toast(context, 'انضاف «${cfg.title}» لجدولك');
    }
  }

  static String _windowLabel(Window w) => switch (w) {
    Window.night => 'بالليل',
    Window.afternoon => 'العصر',
    _ => 'أي وقت فاضي',
  };

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final weekend =
        ref.watch(appDataProvider.select((d) => d.profile?.weekend)) ??
        const {5, 6};
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHeader('ترفيه', subtitle: 'وقت لك، تحدده أنت'),
            ChoiceChips<_FunType>(
              values: _types,
              label: (t) => t.label == 'ترفيه' ? 'شي ثاني' : t.label,
              selected: (t) => t == _type,
              onSelected: (t) => setState(() => _type = t),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              decoration: InputDecoration(
                hintText: 'وش تتابع؟ (اختياري)',
                prefixIcon: Icon(iconFor(_type.icon), color: c.muted),
                filled: true,
                fillColor: c.card,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(R.md),
                  borderSide: BorderSide(color: c.line),
                ),
              ),
            ),
            // صفوف تعرض القيمة، واللمسة تفتح الاختيار (umar 2026-12-28).
            SettingGroup(
              children: [
                SettingRow(
                  label: 'المدة',
                  value: fmtDuration(_duration),
                  onTap: () async {
                    final v = await pickDurationRow(
                      context,
                      initial: _duration,
                      options: const [30, 60, 90, 120, 180],
                    );
                    if (v != null) setState(() => _duration = v);
                  },
                ),
                SettingRow(
                  label: 'متى؟',
                  value: _windowLabel(_window),
                  hint: 'التطبيق يختار وقت فاضي مناسب داخلها',
                  onTap: () async {
                    final v = await pickOne<Window>(
                      context,
                      title: 'متى؟',
                      subtitle: 'التطبيق يختار وقت فاضي مناسب داخلها',
                      values: const [
                        Window.night,
                        Window.afternoon,
                        Window.any,
                      ],
                      label: _windowLabel,
                      selected: _window,
                    );
                    if (v != null) setState(() => _window = v);
                  },
                ),
                SettingRow(
                  label: 'الأيام',
                  value: switch (_days) {
                    0 => 'كل يوم',
                    1 => weekdaysLabel(_picked),
                    _ => 'الويكند · ${fmtWeekdays(weekend)}',
                  },
                  onTap: () async {
                    final v = await editInSheet<(int, Set<int>)>(
                      context,
                      title: 'الأيام',
                      initial: (_days, _picked),
                      canSave: (v) => v.$1 != 1 || v.$2.isNotEmpty,
                      builder: (ctx, v, set) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ChoiceChips<int>(
                            values: const [0, 1, 2],
                            label: (k) =>
                                const ['كل يوم', 'أيام محددة', 'الويكند'][k],
                            selected: (k) => k == v.$1,
                            onSelected: (k) => set((k, v.$2)),
                          ),
                          if (v.$1 == 1) ...[
                            const SizedBox(height: 10),
                            WeekdayPicker(
                              selected: v.$2,
                              onChanged: (d) => set((v.$1, d)),
                            ),
                          ],
                        ],
                      ),
                    );
                    if (v != null) {
                      setState(() {
                        _days = v.$1;
                        _picked = v.$2;
                      });
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: c.sunk,
                borderRadius: BorderRadius.circular(R.md),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.notifications_none, size: 18, color: c.muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'ننبهك بهدوء لما يخلص الوقت. وما يدخل في نسبة الإنجاز.',
                      style: T.micro.copyWith(
                        color: c.ink2,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            FilledButton(onPressed: _save, child: const Text('أضف')),
          ],
        ),
      ),
    );
  }
}

/// مجموع الترفيه هالأسبوع من البطاقات اللي في جدولك (ما نراقب الجوال).
class FunWeekCard extends ConsumerWidget {
  const FunWeekCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final engine = ref.watch(engineProvider);
    final start = today.weekStart;
    var planned = 0;
    var done = 0;
    final perDay = <int>[];
    for (var k = 0; k < 7; k++) {
      final d = start.add(k);
      final items = engine.day(d).items.where(isFun);
      var m = 0;
      for (final i in items) {
        planned += i.duration;
        if (i.isDoneLike && !d.isAfter(today)) {
          done += i.duration;
          m += i.duration;
        }
      }
      perDay.add(m);
    }
    if (planned == 0) return const SizedBox.shrink();
    final top = perDay.fold(60, (a, b) => a > b ? a : b);
    const letters = ['س', 'ح', 'ن', 'ث', 'ر', 'خ', 'ج'];
    final fun = funColor(context);
    final soft = funSoft(context);
    return MCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.sports_esports_outlined, size: 18, color: fun),
              const SizedBox(width: 8),
              const Expanded(child: Text('ترفيه هالأسبوع', style: T.cardTitle)),
              Text(
                fmtDurShort(done),
                style: T.cardTitle.copyWith(fontFamily: fontDisplay),
              ),
            ],
          ),
          Text(
            'اللي حددته ${fmtDurShort(planned)}',
            style: T.micro.copyWith(
              color: c.muted,
              fontWeight: FontWeight.w400,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 56,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var k = 0; k < 7; k++) ...[
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Container(
                          height: 4 + 36 * perDay[k] / top,
                          decoration: BoxDecoration(
                            color: soft,
                            border: Border.all(color: fun),
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(4),
                              bottom: Radius.circular(2),
                            ),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          letters[(start.add(k).weekday + 1) % 7],
                          style: T.micro.copyWith(color: c.muted, fontSize: 10),
                        ),
                      ],
                    ),
                  ),
                  if (k < 6) const SizedBox(width: 4),
                ],
              ],
            ),
          ),
          if (done > planned) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: c.sunk,
                borderRadius: BorderRadius.circular(R.md),
              ),
              child: Text(
                'زاد شوي عن اللي حددته. لو تبغى تخففه، سوّ له خطة من «أهدافي» › «ترك عادة».',
                style: T.micro.copyWith(
                  color: c.ink2,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
