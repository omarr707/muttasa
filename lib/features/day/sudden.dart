import 'dart:convert';

import 'package:flutter/material.dart';
import '../../core/usage.dart';
import '../../core/undo.dart';
import '../../core/reveal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../core/pickers.dart';
import '../routine/sport_log.dart' show loggableExercises, showSportLogSheet;
import '../routine/sport_plan.dart' show sportDayFor;
import '../routine/study.dart' show isStudyItem, showStudyDetails;
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/fx.dart';
import '../../services/plus.dart' show plusUnlockedProvider;
import '../../state/providers.dart';
import '../car/car_page.dart' show logCarFromSudden;
import '../meds/meds.dart' show medsOf, takeMed, takePrn;
import 'breathe_sheet.dart' show showBreatheDialog;
import 'day_screen.dart' show waterLabel;
import 'move_sheet.dart' show showMoveDialog;
import 'meals.dart' show showSnackSheet;
import 'alert_mode.dart' show AlertMode, AlertModeChips, setAlertMode;
import 'health_sheet.dart' show healthKindOf, logReading;
import 'item_card.dart' show logSavingFromCard;
import '../goals/quit_screens.dart' show urgeFor;
import 'reorder_sheet.dart' show showReorderSheet;
import 'wake_reflow.dart' show hasRealArrive;
import 'sleep_now.dart' show showSleepNowSheet;
import 'water_sheet.dart' show showWaterSheet;
import '../car/car_model.dart' show carOf;
import '../lists/task_lists.dart'
    show TaskList, ListEntry, saveList, taskListsProvider;
import 'commute_sheet.dart' show errandCandidates;
import 'occasion.dart' show occTypes;
import '../shop/shop_model.dart' show shopListsOf;
import '../search/search_page.dart' show matchesQuery;
import '../shop/shop_page.dart' show showShopTripPicker, showShopQuickAdd;
import '../../core/app_sheet.dart';

// ---------------------------------------------------------------------------
// «صار شي»: شي ما كان في جدولك ويبدأ الحين (ضيوف، مشوار مستعجل، طارئ…).
// ينحفظ حدثًا لمرة وحدة بأيقونة «bolt»، ويطلع ببطاقة مرجانية «مستمر» مع
// «خلص». البنود اللي تأثرت تطلع تحته مع «أعد ترتيب يومي» و«أجّلها» و«خلّها»،
// واللي فات بسببه ما ينحسب ضدك.
// ---------------------------------------------------------------------------

const suddenIcon = 'bolt';

bool isSudden(PlanItem i) => i.icon == suddenIcon && i.oneOffId != null;

/// دواء أو أكل من «صار شي»: لحظة، ما يحجز وقت ولا ياخذ «الحين».
bool isInstantSudden(PlanItem i) =>
    isSudden(i) &&
    _instant.contains((i.subtitle ?? '').replaceFirst('sudden:', ''));

/// الأكثر استعمالًا: مربعات أكبر فوق.
const _common = {'med', 'food', 'nap'};

const _types = [
  ('med', 'أخذت دواء', Icons.medication_outlined),
  ('food', 'أكلت شي', Icons.cookie_outlined),
  ('nap', 'قيلولة', Icons.bedtime_outlined),
  ('guests', 'ضيوف', Icons.groups_outlined),
  ('outing', 'طلعة', Icons.local_cafe_outlined),
  ('errand', 'مشوار', Icons.route_outlined),
  ('occasion', 'مناسبة', Icons.celebration_outlined),
  ('sport', 'رياضة', Icons.sports_soccer_outlined),
  ('call', 'اتصال مهم', Icons.call_outlined),
  ('shop', 'تسوّقت', Icons.shopping_cart_outlined),
  ('car', 'السيارة', Icons.directions_car_outlined),
  ('visit', 'زيارة', Icons.home_outlined),
  ('appointment', 'موعد', Icons.event_outlined),
  ('help', 'ساعدت أحد', Icons.handshake_outlined),
  ('learn', 'درس أو محاضرة', Icons.school_outlined),
  ('volunteer', 'عمل تطوعي', Icons.volunteer_activism_outlined),
  ('work', 'شغل زيادة', Icons.work_outline),
  ('fun', 'ترفيه', Icons.sports_esports_outlined),
  ('tired', 'تعبان', Icons.sick_outlined),
  ('emergency', 'طارئ', Icons.emergency_outlined),
  ('other', 'غيره', Icons.more_horiz),
];

/// «المزيد»: كل الأنواع مقسّمة، عشان اللي ما لقى نوعه في المربعات يلقاه هنا.
const _groups = [
  ('ناسك', ['guests', 'outing', 'visit', 'occasion', 'call', 'help']),
  ('جسمك وصحتك', ['med', 'food', 'nap', 'sport', 'tired']),
  ('مشاويرك', ['errand', 'appointment', 'shop', 'car']),
  ('وقتك', ['learn', 'volunteer', 'work', 'fun']),
  ('ثاني', ['emergency', 'other']),
];

/// كلمات ثانية يلقى فيها البحث النوع (طلعة = عشاء، كوفي، استراحة…).
const _aliases = {
  'outing': 'عشاء غداء كوفي قهوة استراحة الشباب الربع الاصحاب برا مطعم',
  'visit': 'زرت اهل جدة جدتي ابوي امي عمي خالي مريض',
  'sport': 'نادي جيم تمرين تمارين كورة مشي جري سباحة بادل لعب',
  'appointment': 'مستشفى طبيب دكتور بنك حكومي معاملة مقابلة',
  'help': 'ساعدت فزعة نقلت وصلت',
  'learn': 'حلقة دورة محاضرة درس ذاكرت دراسة',
  'volunteer': 'تطوع خيري جمعية',
  'work': 'دوام اضافي اجتماع شغل مشروع',
  'fun': 'سينما العاب بلايستيشن فيلم مسلسل',
  'tired': 'مريض صداع حرارة',
  'emergency': 'حادث مستعجل',
  'errand': 'مشوار وديت جبت توصيل',
  'occasion': 'زواج عرس ملكة عزاء عيد تخرج مولود',
  'guests': 'زوار ضيف جونا',
  'food': 'اكل سناك وجبة',
  'nap': 'نوم غفوة',
  'med': 'دواء حبة جرعة',
};

/// فعل النهاية لكل نوع (معجم المنهجية): «انتهيت» ما تناسب كل شي.
const _endVerbs = {
  'nap': 'صحيت',
  'guests': 'راحوا الضيوف',
  'errand': 'رجعت',
  'outing': 'رجعت',
  'visit': 'رجعت',
  'appointment': 'خلص الموعد',
  'sport': 'خلصت',
  'occasion': 'رجعت',
  'car': 'انحلّت',
  'call': 'خلصت المكالمة',
  'tired': 'تحسّنت',
};

/// الأنواع اللحظية: ما لها نهاية، نصحح وقتها بس.
const _instant = {'med', 'food', 'shop'};

/// فعل النهاية لنوع المفاجئ.
String suddenEndVerb(String type) => _endVerbs[type] ?? 'خلص';

/// «السيارة»: وش صار فيها، ومدته المتوقعة (null = ما أدري).
const _carKinds = [
  ('بنزين', Icons.local_gas_station_outlined, 15),
  ('بنشر', Icons.tire_repair_outlined, 30),
  ('عطل أو ورشة', Icons.build_outlined, null),
];

/// 0 = «ما أدري»: نحجز ساعة، وتنتهي لما تضغط «خلص».
const _durations = [15, 30, 60];

/// «الجرعة الجاية»: بعد كم ساعة نذكّرك (null = لا).
const _nextDose = [null, 4, 6, 8, 12];

String _endKey(String id) => 'sudden.end.$id';

/// «مرة وحدة»: ما تنحفظ في «سجّلته قبل».
String _onceKey(String id) => 'sudden.once.$id';

/// أسماء شلتها من «سجّلته قبل» لكل نوع.
String _hideKey(String type) => 'sudden.hide.$type';

Set<String> _hiddenPast(Map<String, String> meta, String type) {
  final raw = meta[_hideKey(type)];
  if (raw == null || raw.isEmpty) return const {};
  try {
    return {for (final x in jsonDecode(raw) as List) '$x'};
  } catch (_) {
    return const {};
  }
}

/// الأنواع اللي فيها «مرة وحدة / تتكرر» (الدواء والسيارة لها صفحاتها).
const _onceTypes = {
  'guests',
  'errand',
  'outing',
  'visit',
  'sport',
  'appointment',
  'help',
  'learn',
  'volunteer',
  'work',
  'fun',
  'occasion',
  'call',
  'tired',
  'emergency',
  'other',
};
String _keepKey(String id) => 'sudden.keep.$id';

/// نوع المفاجئ من ملاحظته.
(String, String, IconData) suddenTypeOf(PlanItem i) {
  final t = (i.subtitle ?? '').replaceFirst('sudden:', '');
  return _types.firstWhere((x) => x.$1 == t, orElse: () => _types.last);
}

/// الورقة السريعة: وش صار؟ (مربعات كبيرة) ثم سطر واحد حسب النوع.
Future<void> showSuddenSheet(BuildContext context, WidgetRef ref) async {
  final next = await showAppSheet<String>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (_) => const _SuddenSheet(),
  );
  if (next != null) await noteUse(ref, 'sudden', next);
  // كل نوع له صفحته: الدواء بقائمة أدويتك، والضيوف والمشوار بتفاصيلها.
  if (next != null &&
      !{'nap', 'food', 'shop'}.contains(next) &&
      context.mounted) {
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => _SuddenSheet(type: next),
      ),
    );
    return;
  }
  // «غفوة»: نفس «بنام الحين»، والتطبيق كله يدخل وضع النوم.
  if (next == 'nap' && context.mounted) await showSleepNowSheet(context, ref);
  // «أكلت شي»: سناك بالنوع والكمية، بدون بطاقة ولا إعادة ترتيب.
  if (next == 'food' && context.mounted) {
    await showSnackSheet(context, ref, ref.read(todayProvider));
  }
  // «تسوّقت»: تشطب من القوائم و«كم صرفت؟»، وتطلع في يومي بوقتها.
  if (next == 'shop' && context.mounted) await showShopTripPicker(context, ref);
}

class _SuddenSheet extends ConsumerStatefulWidget {
  const _SuddenSheet({this.type});

  /// null = قائمة «وش صار؟»، وإلا صفحة النوع نفسه.
  final String? type;
  @override
  ConsumerState<_SuddenSheet> createState() => _SuddenSheetState();
}

class _SuddenSheetState extends ConsumerState<_SuddenSheet> {
  late final (String, String, IconData)? _type = widget.type == null
      ? null
      : _types.firstWhere((x) => x.$1 == widget.type);
  late int _dur = switch (widget.type) {
    'occasion' || 'outing' || 'volunteer' || 'fun' => 120,
    'visit' || 'sport' || 'appointment' || 'learn' || 'work' || 'help' => 60,
    _ => 30,
  };

  /// «مرة وحدة»: ما نحفظها في «سجّلته قبل» (المناسبة مرة وحدة افتراضيًا).
  late bool _once = {'occasion', 'emergency'}.contains(widget.type);

  /// متى بدأ؟ null = الحين، وإلا الدقيقة اللي اخترتها («قبل شوي…»).
  int? _startAt;
  final _title = TextEditingController();
  final _titleFocus = FocusNode();
  final _typeKey = GlobalKey();
  final _titleKey = GlobalKey();
  final _medKey = GlobalKey();

  /// الدواء: من أدويتك، أو اسم جديد تكتبه.
  Med? _med;
  int? _next;

  /// وقت مخصص للتذكير (دقيقة من اليوم)، بدل «بعد X ساعات».
  int? _nextAt;

  /// التذكير بإشعار أو منبّه.
  AlertMode _alert = AlertMode.notify;

  /// «المزيد»: كل الأنواع مقسّمة مع بحث.
  bool _more = false;
  String _q = '';

  /// «السيارة»: بنزين، بنشر، عطل.
  String? _car;
  final _carKey = GlobalKey();

  @override
  void dispose() {
    _title.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  bool get _isMed => _type?.$1 == 'med';
  bool get _isCar => _type?.$1 == 'car';

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final now = ref.watch(nowMinuteProvider);
    final meds = medsOf(ref).where((m) => !m.paused).toList();
    final past = _pastMeds(meds);
    final t = _type;
    final needs = <Need>[
      if (t?.$1 == 'other' && _title.text.trim().isEmpty)
        Need(_titleKey, 'وش هو', focus: _titleFocus),
      if (_isCar && _car == null) Need(_carKey, 'وش صار في السيارة'),
      if (_isMed && _med == null && _title.text.trim().isEmpty)
        Need(
          _medKey,
          'الدواء',
          focus: meds.isEmpty && past.isEmpty ? _titleFocus : null,
          action: 'اختر الدواء',
        ),
    ];

    Widget tile((String, String, IconData) x) {
      final on = t == x;
      return InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => x.$1 == '_more'
            ? setState(() => _more = true)
            : Navigator.pop(context, x.$1),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: on ? c.nowSoft : c.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: on ? c.now : c.line, width: on ? 1.6 : 1),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(x.$3, size: 24, color: on ? c.now : c.ink2),
              const SizedBox(height: 4),
              Text(
                x.$2,
                maxLines: 1,
                style: T.label.copyWith(
                  color: on ? c.ink : c.ink2,
                  fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      );
    }

    Widget chip(String label, bool on, VoidCallback tap) => ChoiceChip(
      label: Text(label),
      selected: on,
      showCheckmark: false,
      onSelected: (_) => tap(),
    );

    if (t == null) {
      // الثلاثة الكبار = أكثر شي تستعمله (أول مرة: دواء، أكل، غفوة).
      final meta = ref.watch(appDataProvider).meta;
      final shown = [
        for (final x in _types)
          if (_enabled(x.$1)) x,
      ];
      final common = topUsed(
        meta,
        'sudden',
        shown.map((x) => x.$1),
        3,
        _common,
      );
      final rest = byUsage(meta, 'sudden', shown, (x) => x.$1);
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetHeader('وش صار؟', subtitle: 'ينحط في يومك بوقته'),
              ?_workTile(context),
              const _FromRoutine(),
              const _QuickLog(),
              Text(
                'صار شي ما كان في جدولك',
                style: T.label.copyWith(color: c.muted),
              ),
              const SizedBox(height: 6),
              KeyedSubtree(
                key: _typeKey,
                child: _more
                    ? _allTypes(shown, tile)
                    : Column(
                        // الأكثر استعمالًا (حسب اختياراتك) كبار فوق، وبعدها
                        // سبعة بنفس الترتيب، و«المزيد» يفتح كل الأنواع.
                        children: [
                          GridView.count(
                            crossAxisCount: 3,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            mainAxisSpacing: 8,
                            crossAxisSpacing: 8,
                            childAspectRatio: 1.5,
                            children: [
                              for (final x in _types)
                                if (common.contains(x.$1)) tile(x),
                            ],
                          ),
                          const SizedBox(height: 8),
                          GridView.count(
                            crossAxisCount: 4,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            mainAxisSpacing: 8,
                            crossAxisSpacing: 8,
                            childAspectRatio: 1.15,
                            children: [
                              // يعرض بس اللي فعّلته: السيارة لو أضفت سيارة،
                              // والتسوّق لو عندك قوائم.
                              for (final x
                                  in rest
                                      .where((x) => !common.contains(x.$1))
                                      .take(7))
                                tile(x),
                              tile((
                                '_more',
                                'المزيد',
                                Icons.grid_view_rounded,
                              )),
                            ],
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      );
    }
    return FormPage(
      title: t.$2,
      saveLabel: _isMed ? 'سجّل الجرعة' : 'سجّل',
      needs: needs,
      onSave: _save,
      children: [
        if (_isMed) ...[
          KeyedSubtree(
            key: _medKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // دواء جديد من فوق: حقل كبير بزر «+».
                _MedRow(
                  icon: Icons.add,
                  selected: _med == null && _title.text.trim().isNotEmpty,
                  child: TextField(
                    controller: _title,
                    focusNode: _titleFocus,
                    autofocus: meds.isEmpty && past.isEmpty,
                    onChanged: (_) => setState(() => _med = null),
                    decoration: const InputDecoration(
                      hintText: 'دواء جديد؟ اكتب اسمه',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      contentPadding: EdgeInsets.zero,
                      isDense: true,
                    ),
                  ),
                ),
                if (meds.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text('أدويتي', style: T.label.copyWith(color: c.muted)),
                  const SizedBox(height: 6),
                  for (final m in meds)
                    _MedRow(
                      icon: Icons.medication_outlined,
                      selected: _med?.id == m.id,
                      title: m.name,
                      subtitle: _medLine(m),
                      onTap: () => setState(() {
                        _med = _med?.id == m.id ? null : m;
                        _title.clear();
                        FocusScope.of(context).unfocus();
                      }),
                    ),
                ],
                if (past.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text('أخذته قبل', style: T.label.copyWith(color: c.muted)),
                  const SizedBox(height: 6),
                  for (final n in past)
                    _MedRow(
                      icon: Icons.history,
                      selected: _med == null && _title.text.trim() == n,
                      title: n,
                      onTap: () => setState(() {
                        _med = null;
                        _title.text = _title.text.trim() == n ? '' : n;
                        FocusScope.of(context).unfocus();
                      }),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'أذكّرك بالجرعة الجاية؟',
            style: T.label.copyWith(color: c.ink2),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final h in _nextDose)
                chip(
                  h == null ? 'لا' : 'بعد ${nums(h)} س',
                  _next == h && _nextAt == null,
                  () => setState(() {
                    _next = h;
                    _nextAt = null;
                  }),
                ),
              // وقت مخصص بالساعة والدقيقة (اليوم، أو بكرة لو عدّى).
              ActionChip(
                avatar: Icon(
                  Icons.schedule,
                  size: 18,
                  color: _nextAt != null ? c.now : c.ink2,
                ),
                label: Text(
                  _nextAt == null ? 'وقت ثاني…' : 'الساعة ${fmtTime(_nextAt!)}',
                ),
                side: _nextAt != null
                    ? BorderSide(color: c.now, width: 1.6)
                    : null,
                backgroundColor: _nextAt != null ? c.nowSoft : null,
                onPressed: () async {
                  final at = await pickTime(
                    context,
                    initial: _nextAt ?? (now + 6 * 60) % minutesPerDay,
                    title: 'متى أذكّرك بالجرعة الجاية؟',
                  );
                  if (at != null) {
                    setState(() {
                      _nextAt = at;
                      _next = null;
                    });
                  }
                },
              ),
            ],
          ),
          if (_next != null || _nextAt != null) ...[
            const SizedBox(height: 12),
            Text('كيف أذكّرك؟', style: T.label.copyWith(color: c.ink2)),
            const SizedBox(height: 6),
            AlertModeChips(
              value: _alert,
              onChanged: (m) => setState(() => _alert = m),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'تسجيل وتذكير بس. الجرعة والوقت من طبيبك أو النشرة.',
            style: T.micro.copyWith(
              color: c.muted,
              fontWeight: FontWeight.w400,
            ),
          ),
        ] else ...[
          // نفس ترتيب صفحة الدواء: الجديد فوق، وبعده اللي عندك واللي سويته قبل.
          if (_isCar) ...[
            KeyedSubtree(
              key: _carKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (label, icon, mins) in _carKinds)
                    _MedRow(
                      icon: icon,
                      selected: _car == label,
                      title: label,
                      subtitle: mins == null
                          ? 'ما ندري كم ياخذ'
                          : 'تقريبًا ${nums('$mins')} د',
                      onTap: () => setState(() {
                        _car = label;
                        _dur = mins ?? 0;
                      }),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          KeyedSubtree(
            key: _titleKey,
            child: _MedRow(
              icon: t.$1 == 'other' ? Icons.edit_outlined : Icons.add,
              selected:
                  _title.text.trim().isNotEmpty &&
                  !_picks(t.$1).contains(_title.text.trim()),
              child: TextField(
                controller: _title,
                focusNode: _titleFocus,
                autofocus: t.$1 == 'other',
                onChanged: (_) => setState(() => _errand = null),
                decoration: InputDecoration(
                  hintText: switch (t.$1) {
                    'guests' => 'مين جاك؟ اكتب اسم',
                    'call' => 'مع مين؟ اكتب اسم',
                    'errand' => 'وين رايح؟ اكتب المشوار',
                    'outing' => 'مع مين أو وين؟ مثل: عشاء مع الشباب',
                    'visit' => 'زرت مين؟',
                    'sport' => 'وش لعبت؟ مثل: كورة، نادي، مشي',
                    'appointment' => 'موعد وين؟ مثل: المستشفى، البنك',
                    'help' => 'مين ساعدت؟',
                    'learn' => 'وش الدرس؟',
                    'volunteer' => 'وش سويت؟ ومع مين؟',
                    'work' => 'وش الشغل؟',
                    'fun' => 'وش سويت؟ مثل: سينما، ألعاب',
                    'occasion' => 'وش المناسبة؟ مثل: زواج محمد',
                    'car' => 'المحطة أو الورشة (اختياري)',
                    'tired' => 'وش فيك؟ (اختياري)',
                    'emergency' => 'وش صار؟ (اختياري)',
                    _ => 'وش صار؟',
                  },
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  contentPadding: EdgeInsets.zero,
                  isDense: true,
                ),
              ),
            ),
          ),
          if (t.$1 == 'occasion') ...[
            const SizedBox(height: 10),
            OptionGrid(
              columns: 4,
              children: [
                for (final o in byUsage(
                  ref.watch(appDataProvider).meta,
                  'occ',
                  occTypes,
                  (o) => o.key,
                ))
                  if (o.key != 'other')
                    OptionTile(
                      label: o.label,
                      selected: _title.text.trim() == o.label,
                      onTap: () => setState(() {
                        _title.text = _title.text.trim() == o.label
                            ? ''
                            : o.label;
                      }),
                    ),
              ],
            ),
          ],
          ..._pickSections(t.$1),
          const SizedBox(height: 14),
          Text('متى بدأ؟', style: T.label.copyWith(color: c.ink2)),
          const SizedBox(height: 6),
          OptionGrid(
            columns: 2,
            children: [
              OptionTile(
                label: 'الحين ${fmtTime(now)}',
                selected: _startAt == null,
                onTap: () => setState(() => _startAt = null),
              ),
              OptionTile(
                label: _startAt == null
                    ? 'قبل شوي…'
                    : 'من ${fmtTime(_startAt!)}',
                icon: _startAt == null ? Icons.history : null,
                selected: _startAt != null,
                onTap: () async {
                  final at = await pickTime(
                    context,
                    initial: _startAt ?? (now - 15).clamp(0, now),
                    title: 'متى بدأ؟',
                  );
                  if (at != null) {
                    setState(() => _startAt = at > now ? null : at);
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            _startAt == null ? 'كم تتوقع ياخذ؟' : 'كم أخذ أو بياخذ؟',
            style: T.label.copyWith(color: c.ink2),
          ),
          const SizedBox(height: 6),
          DurationPicker(
            value: _dur,
            options: _dur >= 120
                ? const [60, 120, 180]
                : _dur == 60
                ? const [30, 60, 120]
                : _durations,
            unknown: true,
            onChanged: (d) => setState(() => _dur = d),
          ),
          if (_onceTypes.contains(t.$1)) ...[
            const SizedBox(height: 12),
            Text('تتكرر؟', style: T.label.copyWith(color: c.ink2)),
            const SizedBox(height: 6),
            OptionGrid(
              columns: 2,
              children: [
                OptionTile(
                  label: 'مرة وحدة',
                  selected: _once,
                  onTap: () => setState(() => _once = true),
                ),
                OptionTile(
                  label: 'تتكرر',
                  selected: !_once,
                  onTap: () => setState(() => _once = false),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              _once
                  ? 'تنسجّل في يومك، وما تطلع لك في القائمة المرة الجاية.'
                  : t.$1 == 'occasion'
                  ? 'تطلع لك في «رحتها قبل». ولو لها موعد ثابت أضفها من «+ › مناسبة» وتتكرر بجدولها.'
                  : 'تطلع لك في القائمة المرة الجاية عشان تسجّلها بضغطة.',
              style: T.micro.copyWith(
                color: c.muted,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ],
      ],
    );
  }

  /// المشوار المختار من «مهامي»: ينشطب لما تسجّل.
  (TaskList, ListEntry)? _errand;

  /// كل الأسماء اللي تطلع كبطاقات تحت الحقل (عشان نعرف الحقل «جديد» ولا لا).
  Set<String> _picks(String type) => {
    for (final s in _sections(type)) ...s.$3.map((x) => x.$1),
  };

  /// أقسام البطاقات لكل نوع: (العنوان، الأيقونة، [(الاسم، سطر تحت، مهمة)]).
  List<(String, IconData, List<(String, String?, (TaskList, ListEntry)?)>)>
  _sections(String type) {
    final data = ref.read(appDataProvider);
    final out =
        <(String, IconData, List<(String, String?, (TaskList, ListEntry)?)>)>[];
    final shown = <String>{};
    if ({'guests', 'call', 'outing', 'visit', 'help'}.contains(type)) {
      final people = [
        for (final p in data.people.take(12))
          if (shown.add(p.name)) (p.name, null, null),
      ];
      if (people.isNotEmpty) out.add(('ناسك', Icons.person_outline, people));
    }
    if (type == 'errand') {
      final tasks = [
        for (final e in errandCandidates(ref.read(taskListsProvider)).take(8))
          if (shown.add(e.$2.title)) (e.$2.title, e.$1.title, e),
      ];
      if (tasks.isNotEmpty) {
        out.add(('من مهامك', Icons.checklist_outlined, tasks));
      }
    }
    if (type == 'occasion') {
      final today = ref.read(todayProvider);
      final planned = [
        for (final o in data.oneOffs)
          if ((o.icon ?? '').startsWith('occ.') &&
              o.kind == OneOffKind.event &&
              o.date == today &&
              shown.add(o.title))
            (o.title, o.start == null ? null : fmtTime(o.start!), null),
      ];
      if (planned.isNotEmpty) {
        out.add(('مناسباتك اليوم', Icons.event_available_outlined, planned));
      }
    }
    final past = [
      for (final n in _pastTitles(type))
        if (shown.add(n)) (n, null, null),
    ];
    if (past.isNotEmpty) {
      out.add((
        switch (type) {
          'guests' => 'جوك قبل',
          'call' => 'كلمتهم قبل',
          'errand' => 'رحته قبل',
          'occasion' => 'رحتها قبل',
          'outing' || 'visit' => 'رحتها قبل',
          _ => 'سجّلته قبل',
        },
        Icons.history,
        past,
      ));
    }
    return out;
  }

  List<Widget> _pickSections(String type) {
    final c = context.c;
    return [
      for (final (label, icon, rows) in _sections(type)) ...[
        const SizedBox(height: 14),
        Text(label, style: T.label.copyWith(color: c.muted)),
        const SizedBox(height: 6),
        for (final (name, sub, task) in rows)
          _MedRow(
            icon: icon,
            selected: _title.text.trim() == name,
            title: name,
            subtitle: sub,
            onRemove: icon == Icons.history
                ? () => _hidePast(type, name)
                : null,
            onTap: () => setState(() {
              final on = _title.text.trim() == name;
              _title.text = on ? '' : name;
              _errand = on ? null : task;
              // من «سجّلته قبل»: تتكرر.
              if (!on && icon == Icons.history) _once = false;
              FocusScope.of(context).unfocus();
            }),
          ),
      ],
    ];
  }

  /// تفاصيل سجّلتها قبل في «صار شي» لنفس النوع: الأكثر أول.
  List<String> _pastTitles(String type) {
    final t = _types.firstWhere((x) => x.$1 == type);
    final count = <String, int>{};
    final meta = ref.read(appDataProvider).meta;
    final hidden = _hiddenPast(meta, type);
    for (final o in ref.read(appDataProvider).oneOffs) {
      if (o.note != 'sudden:$type') continue;
      if (meta[_onceKey(o.id)] != null) continue;
      var n = o.title;
      if (type != 'other') {
        if (!n.startsWith('${t.$2} · ')) continue;
        n = n.substring('${t.$2} · '.length);
        if (type == 'car') {
          final parts = n.split(' · ');
          if (parts.length < 2) continue;
          n = parts.sublist(1).join(' · ');
        }
      }
      n = n.trim();
      if (n.isNotEmpty && !hidden.contains(n)) count[n] = (count[n] ?? 0) + 1;
    }
    final list = count.keys.toList()
      ..sort((a, b) => count[b]!.compareTo(count[a]!));
    return list.take(6).toList();
  }

  Future<void> _hidePast(String type, String name) async {
    final meta = ref.read(appDataProvider).meta;
    final list = {..._hiddenPast(meta, type), name}.toList();
    await ref
        .read(appDataProvider.notifier)
        .setMeta(_hideKey(type), jsonEncode(list));
    if (!mounted) return;
    setState(() {
      if (_title.text.trim() == name) _title.clear();
    });
    toast(context, 'شلنا «$name» من القائمة');
  }

  /// «داومت / طلعت من الدوام»: أول خيار في «صار شي» لما يكون الدوام قريب.
  /// يسجّل الوقت الفعلي على طول ويعيد ترتيب اليوم حوله.
  Widget? _workTile(BuildContext context) {
    final today = ref.watch(todayProvider);
    final now = ref.watch(nowMinuteProvider);
    final plan = ref.watch(dayPlanProvider(today));
    if (plan.workOff) return null;
    final engine = ref.watch(engineProvider);
    final cfgs = engine
        .rulesOn(today)
        .map((r) => r.config)
        .whereType<WorkConfig>();
    if (cfgs.isEmpty || cfgs.any((w) => w.flexible)) return null;
    final works = plan.items.where((i) => i.kind == ItemKind.work).toList();
    if (works.isEmpty) return null;
    final start = works.map((i) => i.start).reduce((a, b) => a < b ? a : b);
    final end = works.map((i) => i.end).reduce((a, b) => a > b ? a : b);
    final ov = ref.watch(appDataProvider).overrides;
    final arrived = hasRealArrive(ref.read(appDataProvider), today)
        ? ov[recordKey(today, workArriveKey)]?.start
        : null;
    final left = ov[recordKey(today, workLeaveKey)]?.start;
    final follow = cfgs.any((w) => w.leaveFollowsArrive);
    final c = context.c;
    String? label;
    String? sub;
    IconData icon;
    String key;
    if (arrived == null && left == null && now >= start - 180 && now < end) {
      label = 'داومت الحين';
      sub = follow
          ? 'تطلع ${fmtTime((now + end - start) % minutesPerDay)}'
          : 'دوامك ${fmtTime(start)}';
      icon = Icons.login;
      key = workArriveKey;
    } else if (left == null && now > start && now < end + 240) {
      label = 'طلعت من الدوام';
      sub = 'الحين ${fmtTime(now)}';
      icon = Icons.logout;
      key = workLeaveKey;
    } else {
      return null;
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          Fx.tap();
          final ctrl = ref.read(appDataProvider.notifier);
          final nav = Navigator.of(context);
          final snap = UndoSnap.take(context);
          await ctrl.setOverride(
            DayOverride(
              date: today,
              itemKey: key,
              start: now,
              reason: key == workArriveKey
                  ? 'وصلت'
                  : (now < end ? 'طلعت بدري' : 'طلعت متأخر'),
            ),
          );
          if (!context.mounted) return;
          undoToast(context, snap, '$label ${fmtTime(now)} · رتّبنا يومك');
          nav.pop();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.line),
          ),
          child: Row(
            children: [
              Icon(icon, color: c.ink2),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: T.body.copyWith(color: c.ink)),
                    Text(sub, style: T.label.copyWith(color: c.muted)),
                  ],
                ),
              ),
              EnterChevron(color: c.muted),
            ],
          ),
        ),
      ),
    );
  }

  /// «المزيد»: بحث + كل الأنواع في مجموعات (ناسك، صحتك، مشاويرك، وقتك).
  Widget _allTypes(
    List<(String, String, IconData)> shown,
    Widget Function((String, String, IconData)) tile,
  ) {
    final c = context.c;
    final byId = {for (final x in shown) x.$1: x};
    final q = _q.trim();
    bool hit((String, String, IconData) x) =>
        q.isEmpty ||
        matchesQuery(x.$2, q) ||
        matchesQuery(_aliases[x.$1] ?? '', q);
    Widget grid(List<(String, String, IconData)> xs) => GridView.count(
      crossAxisCount: 4,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 1.15,
      children: [for (final x in xs) tile(x)],
    );
    final groups = [
      for (final (name, ids) in _groups)
        (name, [for (final id in ids) ?byId[id]].where(hit).toList()),
    ].where((g) => g.$2.isNotEmpty).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          autofocus: false,
          onChanged: (v) => setState(() => _q = v),
          decoration: InputDecoration(
            hintText: 'دوّر: طلعة، رياضة، تطوع…',
            prefixIcon: const Icon(Icons.search),
            isDense: true,
            suffixIcon: IconButton(
              tooltip: 'رجوع',
              icon: const Icon(Icons.close_rounded),
              onPressed: () => setState(() {
                _more = false;
                _q = '';
              }),
            ),
          ),
        ),
        for (final (name, xs) in groups) ...[
          const SizedBox(height: 12),
          Text(name, style: T.label.copyWith(color: c.muted)),
          const SizedBox(height: 6),
          grid(xs),
        ],
        if (groups.isEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'ما لقينا «$q». سجّله في «غيره» باسمه.',
            style: T.meta.copyWith(color: c.muted),
          ),
          const SizedBox(height: 8),
          grid([?byId['other']]),
        ],
      ],
    );
  }

  bool _enabled(String type) {
    final meta = ref.read(appDataProvider).meta;
    return switch (type) {
      'car' => carOf(meta) != null,
      'shop' => shopListsOf(meta).isNotEmpty,
      _ => true,
    };
  }

  Future<void> _save() async {
    final t = _type;
    if (t == null) return;
    final today = ref.read(todayProvider);
    final now = ref.read(nowMinuteProvider);
    final ctrl = ref.read(appDataProvider.notifier);
    final extra = _title.text.trim();
    Fx.tap();
    final snap = UndoSnap.take(context);
    if (_isMed) {
      final m = _med;
      final name = m?.name ?? extra;
      if (m != null) await _logMed(m, today, now);
      final o = OneOff(
        id: newId(),
        kind: OneOffKind.event,
        title: 'دواء · $name',
        date: today,
        start: now,
        duration: 5,
        icon: suddenIcon,
        note: 'sudden:med',
      );
      await ctrl.addOneOff(o);
      // الدواء لحظة: ينتهي على طول.
      await ctrl.setMeta(_endKey(o.id), '${now + 5}');
      final h = _next;
      final custom = _nextAt;
      if (h != null || custom != null) {
        late Day day;
        late int minute;
        if (custom != null) {
          // وقت مخصص: اليوم لو باقي، وإلا بكرة.
          day = custom > now ? today : today.next;
          minute = custom;
        } else {
          final at = ref.read(clockProvider).add(Duration(hours: h!));
          day = Day.fromDateTime(at);
          minute = at.hour * 60 + at.minute;
        }
        final r = OneOff(
          id: newId(),
          kind: OneOffKind.reminder,
          title: 'الجرعة الجاية: $name',
          date: day,
          start: minute,
          duration: 5,
          icon: 'pill',
        );
        await ctrl.addOneOff(r);
        if (_alert != AlertMode.notify) {
          await setAlertMode(ref, r.itemKey, _alert);
        }
      }
      if (!mounted) return;
      _reveal(o);
      Navigator.pop(context);
      undoToast(
        context,
        snap,
        custom != null
            ? 'انسجّل «$name»، ونذكّرك الساعة ${fmtTime(custom)}'
            : h == null
            ? 'انسجّل «$name» ${fmtTime(now)}'
            : 'انسجّل «$name»، ونذكّرك بعد ${nums(h)} ساعات',
      );
      return;
    }
    final from = _startAt ?? now;
    // مناسبة مخططة لليوم: نسجّلها هي بدل بطاقة ثانية.
    if (t.$1 == 'occasion') {
      final planned = ref
          .read(appDataProvider)
          .oneOffs
          .where(
            (o) =>
                (o.icon ?? '').startsWith('occ.') &&
                o.kind == OneOffKind.event &&
                o.date == today &&
                o.title == extra,
          )
          .firstOrNull;
      final item = planned == null
          ? null
          : ref.read(dayPlanProvider(today)).byKey(planned.itemKey);
      if (item != null) {
        await ctrl.markDone(today, item, at: from);
        if (!mounted) return;
        _reveal(planned!);
        Navigator.pop(context);
        undoToast(context, snap, 'سجّلنا إنك رحت «$extra»');
        return;
      }
    }
    // طلعة/زيارة مخططة وقتها الحين (مثل طلعة 8:00–10:00): نسأل لو هي نفسها
    // بدل ما تطلع بطاقتين ويتلخبط اليوم.
    if ({'outing', 'visit', 'fun', 'guests'}.contains(t.$1)) {
      final plan = ref.read(dayPlanProvider(today));
      final same = plan.items
          .where(
            (i) =>
                i.kind == ItemKind.event &&
                i.oneOffId != null &&
                !i.isDoneLike &&
                i.start <= from + 30 &&
                i.end >= from - 15,
          )
          .where((i) {
            final o = ref
                .read(appDataProvider)
                .oneOffs
                .where((x) => x.id == i.oneOffId)
                .firstOrNull;
            return o != null && !(o.note ?? '').startsWith('sudden');
          })
          .firstOrNull;
      if (same != null) {
        final link = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            content: Text(
              nums(
                'عندك «${same.title}» ${fmtRange(same.start, same.end % minutesPerDay)}. هذي هي نفسها؟',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('لا، شي ثاني'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('إي، هي نفسها'),
              ),
            ],
          ),
        );
        if (!mounted || link == null) return;
        if (link) {
          await ctrl.markDone(today, same, at: from);
          if (!mounted) return;
          Navigator.pop(context);
          undoToast(
            context,
            snap,
            'سجّلنا «${same.title}» من ${fmtTime(from)}',
          );
          return;
        }
      }
    }
    final o = OneOff(
      id: newId(),
      kind: OneOffKind.event,
      title: t.$1 == 'other'
          ? extra
          : _isCar
          ? [t.$2, ?_car, if (extra.isNotEmpty) extra].join(' · ')
          : (extra.isEmpty ? t.$2 : '${t.$2} · $extra'),
      date: today,
      start: from,
      duration: (_dur == 0 ? 60 : _dur).clamp(5, minutesPerDay - from),
      icon: suddenIcon,
      note: 'sudden:${t.$1}',
    );
    await ctrl.addOneOff(o);
    if (_once && _onceTypes.contains(t.$1)) {
      await ctrl.setMeta(_onceKey(o.id), '1');
    }
    // مشوار من «مهامي»: ينشطب من قائمته.
    final er = _errand;
    if (er != null && extra == er.$2.title) {
      final (l, e) = er;
      await saveList(
        ref,
        l.copyWith(
          entries: [
            for (final x in l.entries)
              x.id == e.id ? x.copyWith(done: true) : x,
          ],
        ),
      );
    }
    // «السيارة»: يدخل سجل السيارة في «سجلّاتي» بعد.
    if (_isCar && _car != null) {
      await logCarFromSudden(
        ref,
        [_car!, if (extra.isNotEmpty) extra].join(' · '),
        today,
        from,
      );
    }
    // بدأ قبل وخلص وقته: ينقفل على وقته.
    if (from + o.duration <= now) {
      await ctrl.setMeta(_endKey(o.id), '${from + o.duration}');
    }
    if (!mounted) return;
    _reveal(o);
    Navigator.pop(context);
    undoToast(context, snap, 'انسجّل «${o.title}» من ${fmtTime(from)}');
  }

  /// سطر تحت اسم الدواء: الجرعة وموعدها الجاي اليوم.
  String _medLine(Med m) {
    final today = ref.read(todayProvider);
    final now = ref.read(nowMinuteProvider);
    final lines = ref
        .read(dayPlanProvider(today))
        .lines
        .where((l) => l.kind == LineKind.med && medIdOf(l.key) == m.id)
        .toList();
    final next = lines
        .where((l) => !l.done && !l.skipped && l.minute >= now - 120)
        .map((l) => l.minute)
        .fold<int?>(null, (a, b) => a == null || b < a ? b : a);
    final done = lines.where((l) => l.done).length;
    return [
      if (m.dose.isNotEmpty) m.dose,
      if (next != null)
        'جرعتها ${fmtTime(next)}'
      else if (lines.isNotEmpty)
        nums('أخذت $done من ${lines.length} اليوم')
      else
        'عند الحاجة',
    ].join(' · ');
  }

  /// ننقلك لمكانه في يومي ونبرزه.
  void _reveal(OneOff o) {
    ref.read(selectedDayProvider.notifier).set(o.date);
    ref.read(revealProvider.notifier).show(o.itemKey);
  }

  /// أدوية سجّلتها قبل في «صار شي»، ودواء صحتي: الأكثر استعمالًا أول.
  List<String> _pastMeds(List<Med> mine) {
    final data = ref.read(appDataProvider);
    final count = <String, int>{};
    for (final o in data.oneOffs) {
      if (o.note != 'sudden:med' || !o.title.startsWith('دواء · ')) continue;
      final n = o.title.substring('دواء · '.length).trim();
      if (n.isNotEmpty) count[n] = (count[n] ?? 0) + 1;
    }
    final today = ref.read(todayProvider);
    for (final r in ref.read(engineProvider).rulesOn(today)) {
      final cfg = r.config;
      if (cfg is! HealthConfig) continue;
      for (final ch in cfg.checks) {
        if (ch.kind == HealthCheckKind.medicine) {
          count.putIfAbsent(ch.title, () => 0);
        }
      }
    }
    final names = {for (final m in mine) m.name};
    final list = count.keys.where((n) => !names.contains(n)).toList()
      ..sort((a, b) => count[b]!.compareTo(count[a]!));
    return list.take(10).toList();
  }

  /// دواء من أدويتك: إذا له موعد اليوم قريب ما سجّلته نسجّله، وإلا «عند الحاجة».
  Future<void> _logMed(Med m, Day today, int now) async {
    final line = ref
        .read(dayPlanProvider(today))
        .lines
        .where(
          (l) =>
              l.kind == LineKind.med &&
              medIdOf(l.key) == m.id &&
              !l.done &&
              !l.skipped &&
              (l.minute - now).abs() <= 120,
        )
        .fold<ReminderLine?>(
          null,
          (best, l) =>
              best == null || (l.minute - now).abs() < (best.minute - now).abs()
              ? l
              : best,
        );
    if (line != null) {
      await takeMed(ref, today, line.key);
    } else {
      await takePrn(ref, m);
    }
  }
}

/// صف دواء في صفحة «أخذت دواء»: بطاقة كاملة تختارها بلمسة.
class _MedRow extends StatelessWidget {
  const _MedRow({
    required this.icon,
    required this.selected,
    this.title,
    this.subtitle,
    this.child,
    this.onTap,
    this.onRemove,
  });
  final IconData icon;
  final bool selected;

  /// «شيلها»: تختفي من «سجّلته قبل».
  final VoidCallback? onRemove;
  final String? title;
  final String? subtitle;
  final Widget? child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? c.nowSoft : c.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? c.now : c.line,
            width: selected ? 1.6 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                IconSquare(icon),
                const SizedBox(width: 12),
                Expanded(
                  child:
                      child ??
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title ?? '', style: T.cardTitle),
                          if (subtitle != null && subtitle!.isNotEmpty)
                            Text(
                              nums(subtitle!),
                              style: T.meta.copyWith(color: c.muted),
                            ),
                        ],
                      ),
                ),
                if (onRemove != null)
                  IconButton(
                    tooltip: 'شيلها من القائمة',
                    visualDensity: VisualDensity.compact,
                    onPressed: onRemove,
                    icon: Icon(Icons.close, size: 18, color: c.muted),
                  ),
                if (child == null)
                  Icon(
                    selected ? Icons.check_circle : Icons.circle_outlined,
                    color: selected ? c.now : c.line,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// البطاقة المرجانية في «يومي».
class SuddenCard extends ConsumerWidget {
  const SuddenCard({super.key, required this.item, required this.date});
  final PlanItem item;
  final Day date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final i = item;
    final id = i.oneOffId!;
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    final today = ref.watch(todayProvider);
    final now = ref.watch(nowMinuteProvider);
    final plan = ref.watch(dayPlanProvider(date));
    final ended = meta[_endKey(id)] != null || date != today || now >= i.end;
    final type = suddenTypeOf(i);
    final verb = suddenEndVerb(type.$1);
    final instant = _instant.contains(type.$1);

    // البنود اللي تأثرت: تتداخل مع وقته وللحين ما ردّيت عليها.
    final affected = ended || meta[_keepKey(id)] != null
        ? const <PlanItem>[]
        : reflowAfter(
            plan,
            i,
            i.start,
          ).overlapped.where((x) => !isSudden(x)).toList();

    final ctrl = ref.read(appDataProvider.notifier);
    OneOff? one() =>
        ref.read(appDataProvider).oneOffs.where((x) => x.id == id).firstOrNull;

    /// «طوّل 15 د»: يمد الوقت المتوقع، واللي بعده يتأثر كالعادة.
    Future<void> extend() async {
      final o = one();
      if (o == null) return;
      await ctrl.updateOneOff(
        OneOff(
          id: o.id,
          kind: o.kind,
          title: o.title,
          date: o.date,
          start: o.start,
          duration: o.duration + 15,
          icon: o.icon,
          note: o.note,
        ),
      );
    }

    /// يقفله على وقت نهاية فعلي (الحين أو وقت تختاره).
    Future<void> finish([int? at]) async {
      Fx.success();
      final o = one();
      final realEnd = (at ?? now).clamp(i.start + 5, minutesPerDay);
      // اللي فات بسببه: ما ينحسب ضدك.
      for (final x in plan.items) {
        if (x.key == i.key || !x.counted) continue;
        if (x.status != ItemStatus.pending) continue;
        if (x.start >= i.start && x.end <= realEnd) {
          await ctrl.setStatus(date, x, ItemStatus.skipped);
        }
      }
      if (o != null) {
        await ctrl.updateOneOff(
          OneOff(
            id: o.id,
            kind: o.kind,
            title: o.title,
            date: o.date,
            start: o.start,
            duration: realEnd - i.start,
            icon: o.icon,
            note: o.note,
          ),
        );
      }
      await ctrl.setMeta(_endKey(id), '$realEnd');
    }

    // شكل خاص: خلفية مرجانية فاتحة، شريط جانبي، وشارة «صار فجأة»، عشان ما
    // يختلط بعناصر جدولك العادية.
    final edge = ended ? c.now.withValues(alpha: .45) : c.now;

    /// انقفل على وقته (أو بـ«انتهيت»)، والضغط يسمح بتحديث النهاية.
    Future<void> endedSheet() => showAppSheet<void>(
      useRootNavigator: true,
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SheetHeader(i.title),
              Text(
                instant
                    ? (type.$1 == 'med'
                          ? 'أخذت الجرعة ${fmtTime(i.start % minutesPerDay)}'
                          : '${type.$2} · ${fmtTime(i.start % minutesPerDay)}')
                    : '${type.$2} · ${fmtRange(i.start, i.end)}'
                          '${meta[_endKey(id)] == null ? ' · انقفل على وقته' : ''}',
                style: T.meta.copyWith(color: c.muted),
              ),
              const SizedBox(height: 6),
              if (instant)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  leading: Icon(type.$3),
                  title: Text(
                    type.$1 == 'med' ? 'غيّر وقت الجرعة' : 'غيّر الوقت',
                  ),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final at = await pickTime(
                      context,
                      initial: i.start % minutesPerDay,
                      title: type.$1 == 'med' ? 'متى أخذتها؟' : 'متى؟',
                    );
                    final o = one();
                    if (at == null || o == null) return;
                    await ctrl.updateOneOff(
                      OneOff(
                        id: o.id,
                        kind: o.kind,
                        title: o.title,
                        date: o.date,
                        start: at,
                        duration: o.duration,
                        icon: o.icon,
                        note: o.note,
                      ),
                    );
                  },
                )
              else ...[
                if (date == today && now > i.start)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    leading: Icon(type.$3),
                    title: Text('$verb الحين (${fmtTime(now)})'),
                    onTap: () {
                      Navigator.pop(ctx);
                      finish(now);
                    },
                  ),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  leading: const Icon(Icons.schedule),
                  title: Text('$verb في وقت ثاني'),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final at = await pickTime(
                      context,
                      initial: i.end % minutesPerDay,
                      title: 'متى؟',
                    );
                    if (at != null) {
                      await finish(at < i.start ? at + minutesPerDay : at);
                    }
                  },
                ),
              ],
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: Icon(Icons.delete_outline, color: Colors.red.shade400),
                title: Text(
                  'احذفه',
                  style: TextStyle(color: Colors.red.shade400),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  ctrl.deleteOneOff(id);
                },
              ),
            ],
          ),
        ),
      ),
    );

    return GestureDetector(
      onTap: ended || instant ? endedSheet : null,
      child: Container(
        decoration: BoxDecoration(
          color: ended ? c.nowSoft.withValues(alpha: .55) : c.nowSoft,
          borderRadius: BorderRadius.circular(R.md),
          border: Border.all(color: edge, width: ended ? 1 : 1.8),
        ),
        clipBehavior: Clip.antiAlias,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 6, decoration: BoxDecoration(color: edge)),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: ended ? c.card : c.now,
                              borderRadius: BorderRadius.circular(999),
                              border: ended ? Border.all(color: edge) : null,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.bolt,
                                  size: 13,
                                  color: ended ? c.now : Colors.white,
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  ended ? 'صار فجأة' : 'صار الحين',
                                  style: T.micro.copyWith(
                                    color: ended ? c.now : Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          Text(
                            ended
                                ? fmtRange(i.start, i.end)
                                : 'من ${fmtTime(i.start)}',
                            style: T.micro.copyWith(
                              color: c.muted,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          IconSquare(
                            type.$3,
                            bg: ended ? c.card : c.now,
                            fg: ended ? c.now : Colors.white,
                            size: 34,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  i.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: T.cardTitle.copyWith(
                                    color: ended ? c.ink2 : c.ink,
                                  ),
                                ),
                                Text(
                                  ended
                                      ? fmtDurShort(i.duration)
                                      : 'مستمر · متوقع ${fmtDurShort(i.duration)}',
                                  maxLines: 1,
                                  style: T.meta.copyWith(color: c.muted),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (!ended && !instant) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: SmallButton(
                                label: verb,
                                primary: true,
                                onTap: finish,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: SmallButton(
                                label: 'طوّل ${nums(15)} د',
                                onTap: extend,
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (affected.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Divider(height: 1, color: c.now.withValues(alpha: .35)),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(Icons.schedule, size: 15, color: c.amber),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'تأثرت: ${affected.take(3).map((x) => '${x.title} ${fmtTime(x.start)}').join(' · ')}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: T.micro.copyWith(
                                  color: c.ink2,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            SmallButton(
                              label: 'أعد ترتيب يومي',
                              primary: true,
                              onTap: () => showReorderSheet(
                                context,
                                ref,
                                date,
                                around: i,
                              ),
                            ),
                            SmallButton(
                              label: 'أجّلها',
                              onTap: () async {
                                final r = reflowAfter(plan, i, i.start);
                                if (r.moves.isEmpty) {
                                  toast(
                                    context,
                                    'ما فيه مكان قبل النوم، تبقى كما هي',
                                  );
                                  return;
                                }
                                await ctrl.applyRearrange(date, r.moves);
                                if (context.mounted) {
                                  toast(context, 'تأجلت لأقرب وقت فاضي');
                                }
                              },
                            ),
                            SmallButton(
                              label: 'خلّها',
                              onTap: () => ctrl.setMeta(_keepKey(id), '1'),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// زر «صار شي» تحت على اليمين (و«+» على اليسار).
class SuddenFab extends StatelessWidget {
  const SuddenFab({super.key, required this.onTap, this.compact = false});
  final VoidCallback onTap;

  /// وقت التمرير: أيقونة بس، عشان ما يغطي البطاقات.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: 'صار شي الحين',
      excludeSemantics: true,
      child: Container(
        decoration: const BoxDecoration(
          borderRadius: BorderRadius.all(Radius.circular(16)),
          boxShadow: shadowFloat,
        ),
        child: Material(
          color: c.now,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: AnimatedSize(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 12 : 14,
                  vertical: 12,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.bolt, size: 20, color: Colors.white),
                    if (!compact) ...[
                      const SizedBox(width: 4),
                      const Text(
                        'صار شي',
                        style: TextStyle(
                          fontFamily: fontDisplay,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// «سجّل سريع»: الماء والتنفّس والحركة بعدّادها. تسجّل على طول وتغطي أقرب
/// تذكير جاي، بدون بطاقة «صار شي» ولا إعادة ترتيب اليوم.
/// «من روتينك اليوم»: اللي باقي من عاداتك اليوم (رياضة، عناية، هواية،
/// قراءة…) تسجّله بلمسة. «+» يضيف ويخطط، وهنا تسجّل اللي سوّيته.
class _FromRoutine extends ConsumerWidget {
  const _FromRoutine();

  static bool _fits(PlanItem i) =>
      i.ruleKey != null &&
      i.oneOffId == null &&
      !i.isDoneLike &&
      (i.kind == ItemKind.habit ||
          i.kind == ItemKind.quran ||
          i.kind == ItemKind.savings ||
          _isReading(i)) &&
      i.icon != 'nap' &&
      (i.category != 'health' || _isReading(i)) &&
      !(i.ruleKey ?? '').startsWith('med');

  /// قراءة من «صحتي» (سكر، ضغط، وزن…): تفتح صفحة القراءة بدل «تمّ».
  static bool _isReading(PlanItem i) => healthKindOf(i)?.hasReading ?? false;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final seen = <String>{};
    final items = [
      for (final i in ref.watch(dayPlanProvider(today)).items)
        if (_fits(i) && seen.add(i.ruleKey!)) i,
    ];
    // «ترك عادة» المفعّلة: «جاتني رغبة» من هنا بعد (الخاصة تبقى في مكانها).
    final quits = ref
        .watch(appDataProvider)
        .quits
        .where((q) => q.active && !q.isPrivate)
        .toList();
    if (items.isEmpty && quits.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('من روتينك اليوم', style: T.label.copyWith(color: c.muted)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final i in items)
                ActionChip(
                  avatar: Icon(iconFor(i.icon), size: 18, color: c.ink2),
                  label: Text(i.title),
                  onPressed: () async {
                    final snap = UndoSnap.take(context);
                    final nav = Navigator.of(context);
                    final rootCtx = nav.context;
                    // المذاكرة: «وش ذاكرت؟» (المادة والدقائق) وتنحسب تمّ.
                    if (isStudyItem(i)) {
                      nav.pop();
                      if (rootCtx.mounted) {
                        await showStudyDetails(rootCtx, ref, i, today);
                      }
                      return;
                    }
                    // القراءة والادخار لهم صفحتهم: رقم القراءة أو المبلغ.
                    if (_isReading(i) || i.kind == ItemKind.savings) {
                      nav.pop();
                      if (!rootCtx.mounted) return;
                      if (_isReading(i)) {
                        await logReading(rootCtx, ref, i, today);
                      } else {
                        await logSavingFromCard(rootCtx, ref, i, today);
                      }
                      return;
                    }
                    await ref
                        .read(appDataProvider.notifier)
                        .markDone(today, i, at: ref.read(nowMinuteProvider));
                    nav.pop();
                    if (!rootCtx.mounted) return;
                    undoToast(rootCtx, snap, 'سجّلنا ${i.title} ✓');
                    final day = ref.read(plusUnlockedProvider)
                        ? sportDayFor(
                            ref.read(engineProvider),
                            i,
                            today,
                            age: ref.read(appDataProvider).profile?.ageGroup,
                          )
                        : null;
                    if (day != null && loggableExercises(day).isNotEmpty) {
                      await showSportLogSheet(rootCtx, ref, day, today);
                    }
                  },
                ),
              if (quits.isNotEmpty)
                ActionChip(
                  avatar: Icon(Icons.waves_outlined, size: 18, color: c.ink2),
                  label: const Text('جاتني رغبة'),
                  onPressed: () async {
                    final nav = Navigator.of(context);
                    final rootCtx = nav.context;
                    nav.pop();
                    if (rootCtx.mounted) await urgeFor(rootCtx, ref, today);
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuickLog extends ConsumerWidget {
  const _QuickLog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final plan = ref.watch(dayPlanProvider(today));
    final water = plan.lines.where((l) => l.kind == LineKind.water).toList();
    final breaths = plan.lines
        .where((l) => l.kind == LineKind.breathe)
        .toList();
    final stands = plan.lines.where((l) => l.kind == LineKind.stand).toList();
    final shopOpen = ref.watch(
      appDataProvider.select(
        (d) => shopListsOf(d.meta).fold<int>(0, (a, l) => a + l.openCount),
      ),
    );
    final standDone = ref.watch(
      appDataProvider.select(
        (d) => d.logs[recordKey(today, 'stand')]?.value ?? 0,
      ),
    );

    Widget tile({
      required IconData icon,
      required String label,
      required String count,
      required VoidCallback onTap,
      VoidCallback? onLong,
      Color? fg,
    }) => Expanded(
      child: Material(
        color: c.sunk,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          onLongPress: onLong,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: Column(
              children: [
                Icon(icon, size: 22, color: fg ?? c.ink2),
                const SizedBox(height: 2),
                Text(label, style: T.label.copyWith(color: c.ink)),
                Text(count, style: T.micro.copyWith(color: c.muted)),
              ],
            ),
          ),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('سجّل سريع', style: T.label.copyWith(color: c.muted)),
          const SizedBox(height: 6),
          Row(
            spacing: 8,
            children: [
              tile(
                icon: Icons.water_drop,
                fg: c.water,
                label: 'مشروب',
                count: water.isEmpty
                    ? 'ماء، قهوة…'
                    : waterLabel(ref, today, water),
                // ضغطة تفتح النوع والكمية، والتسجيل يطلع في يومي بوقته.
                onTap: () => showWaterSheet(context, ref, today),
              ),
              tile(
                icon: Icons.air,
                label: 'تنفّس',
                count: breaths.isEmpty
                    ? 'دقيقة'
                    : fmtCount(
                        breaths.where((l) => l.done).length,
                        breaths.length,
                      ),
                onTap: () {
                  final next = breaths.where((l) => !l.done).firstOrNull;
                  showBreatheDialog(context, ref, today, lineKey: next?.key);
                },
              ),
              tile(
                icon: Icons.accessibility_new,
                label: 'حركة',
                count: stands.isEmpty
                    ? (standDone > 0 ? nums('$standDone') : 'دقيقتين')
                    : fmtCount(
                        stands.where((l) => l.done).length,
                        stands.length,
                      ),
                onTap: () {
                  final next = stands.where((l) => !l.done).firstOrNull;
                  showMoveDialog(
                    context,
                    ref,
                    today,
                    lineKey: next?.key,
                    seed: standDone,
                  );
                },
              ),
              tile(
                icon: Icons.add_shopping_cart,
                label: 'ناقص شي',
                count: shopOpen == 0 ? 'للمقاضي' : nums('$shopOpen بالقائمة'),
                onTap: () => showShopQuickAdd(context, ref),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
