import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/usage.dart';
import '../../core/pickers.dart';
import '../../core/setting_row.dart';
import '../../core/reveal.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/repository.dart' show AppData;
import '../../services/contact_actions.dart' show openContact;
import '../../state/providers.dart';
import '../routine/study.dart' show dayButton;
import '../shop/shop_page.dart' show addItemsToShop;
import 'alert_mode.dart';
import 'remind_before.dart';
import 'series.dart';

// ---------------------------------------------------------------------------
// «مناسبة»: زواج، ملكة، تخرّج، مولود، عزيمة، زيارة، عزاء، عيد، حفلة.
// المنهجية: ما فيه نوع بند جديد. المناسبة «حدث» بوقت ومكان، ومعها:
// تذكير قبلها بيوم، و«وقت التجهّز» قبلها بساعات (إشعار أو منبّه)، وتجهيز
// حسب النوع يروح لقائمة التسوّق، ورسالة تهنئة أو تعزية حسب النوع.
// اللي صار فجأة بابه «صار شي › مناسبة» وفعله «رجعت».
// ---------------------------------------------------------------------------

/// نوع المناسبة: اسمه، أيقونته، وقتها المعتاد، تجهيزها، ورسائلها.
class OccType {
  const OccType(
    this.key,
    this.label,
    this.icon, {
    this.prep = const [],
    this.msgs = const [],
    this.msgVerb = 'هنّئ',
    this.time = 21 * 60,
    this.duration = 120,
  });
  final String key;
  final String label;
  final IconData icon;

  /// (الشي، ينشرى؟) — اللي ينشرى يروح لقائمة التسوّق.
  final List<(String, bool)> prep;

  /// قوالب الرسالة، و{n} = اسم صاحب المناسبة.
  final List<String> msgs;
  final String msgVerb;
  final int time;
  final int duration;

  String get iconName => 'occ.$key';
}

const occTypes = [
  OccType(
    'wedding',
    'زواج',
    Icons.favorite_border,
    prep: [
      ('هدية أو نقوط', true),
      ('الثوب أو الفستان', false),
      ('كوي الملابس', false),
      ('طيب أو بخور', true),
      ('حلاق أو مشغل', false),
    ],
    msgs: [
      'ألف مبروك يا {n}، بارك الله لكما وبارك عليكما وجمع بينكما في خير',
      'مبروك {n}، الله يتمم لكم على خير ويجعله زواجًا مباركًا',
    ],
    time: 21 * 60,
    duration: 180,
  ),
  OccType(
    'milka',
    'ملكة',
    Icons.diamond_outlined,
    prep: [('هدية', true), ('الثوب أو الفستان', false), ('طيب', true)],
    msgs: [
      'مبروك الملكة يا {n}، الله يتمم لكم على خير',
      'ألف مبروك {n}، بارك الله لكما وعليكما',
    ],
    time: 20 * 60,
  ),
  OccType(
    'graduation',
    'تخرّج',
    Icons.workspace_premium_outlined,
    prep: [('هدية', true), ('ورد', true), ('بطاقة تهنئة', true)],
    msgs: [
      'مبروك التخرّج يا {n}، تستاهل كل خير وعقبال الأعلى',
      'ألف مبروك {n}، فخورين فيك والله يوفقك في اللي جاي',
    ],
    time: 19 * 60,
  ),
  OccType(
    'baby',
    'مولود',
    Icons.child_friendly_outlined,
    prep: [('هدية للمولود', true), ('ورد', true), ('حلا', true)],
    msgs: [
      'مبروك ما جاكم يا {n}، يتربى بعزكم ويجعله من مواليد السعادة',
      'الحمد لله على السلامة، مبروك يا {n} والله يقر عينكم فيه',
    ],
    time: 17 * 60,
    duration: 60,
  ),
  OccType(
    'dinner',
    'عزيمة',
    Icons.restaurant_outlined,
    prep: [('حلا أو هدية', true), ('طيب', true)],
    msgs: [
      'الله يعطيكم العافية يا {n}، ما قصرتوا والله',
      'يسلم عليك {n}، عزيمة ولا أحلى، الله يديم الجمعة',
    ],
    msgVerb: 'اشكر',
    time: 20 * 60,
  ),
  OccType(
    'visit',
    'زيارة',
    Icons.home_outlined,
    prep: [('فواكه أو حلا', true), ('تمر', true)],
    msgs: [
      'السلام عليكم يا {n}، إن شاء الله نمرّكم اليوم إذا يناسبكم',
      'مسا الخير {n}، ودّنا نزوركم اليوم، يناسبكم؟',
    ],
    msgVerb: 'بلّغ',
    time: 17 * 60 + 30,
    duration: 90,
  ),
  OccType(
    'condolence',
    'عزاء',
    Icons.volunteer_activism_outlined,
    prep: [('ثوب مناسب', false)],
    msgs: [
      'أحسن الله عزاءكم يا {n}، وجبر مصابكم، وغفر لميتكم',
      'إنا لله وإنا إليه راجعون، الله يرحمه ويغفر له ويربط على قلوبكم',
    ],
    msgVerb: 'عزِّ',
    time: 20 * 60,
    duration: 60,
  ),
  OccType(
    'eid',
    'عيد',
    Icons.nightlight_outlined,
    prep: [('ملابس العيد', true), ('عيديات', true), ('حلويات العيد', true)],
    msgs: [
      'كل عام وأنتم بخير يا {n}، عساكم من عواده',
      'عيدكم مبارك {n}، وينعاد عليكم بالصحة والسعادة',
    ],
    time: 10 * 60,
  ),
  OccType(
    'party',
    'حفلة',
    Icons.celebration_outlined,
    prep: [('هدية', true), ('ملابس', false)],
    msgs: ['مبروك يا {n}، الله يديم أفراحكم', 'ألف مبروك {n}، فرحتنا لكم'],
    time: 20 * 60,
  ),
  OccType(
    'other',
    'غيره',
    Icons.event_outlined,
    msgs: ['مبروك يا {n}، الله يتمم لكم على خير'],
    time: 20 * 60,
  ),
];

OccType occTypeOf(String? key) =>
    occTypes.firstWhere((t) => t.key == key, orElse: () => occTypes.last);

String occMetaKey(String id) => 'occ.$id';

/// المناسبة وقت الصيام المتقطع؟ (فيها أكل غالبًا) ننبّه بدل ما نسكت.
String? occFastNote(ScheduleEngine engine, Day d, int start) {
  final f = engine.fastingOn(d);
  if (f == null) return null;
  final m = start % minutesPerDay;
  if (m >= f.firstMeal && m < f.lastMeal) return null;
  // حفظ المناسبة ما يغيّر صيامك: ينكسر بس لو سجّلت أكل فيها.
  return 'المناسبة خارج نافذة الأكل (تاكل من ${fmtTime(f.firstMeal)} '
      'لين ${fmtTime(f.lastMeal % minutesPerDay)}). حفظها ما يكسر صيامك، '
      'ولو أكلت فيها وسجّلته ينحسب اليوم بدون صيام.';
}

/// سهرة: الشي يخلص بعد موعد نومك، فنقول وش بيصير للنوم والصحيان.
String? lateNote(ScheduleEngine engine, int start, int duration) {
  final end = start + duration;
  if (start < 12 * 60 || end <= engine.bedtime) return null;
  return 'تنتهي ${fmtTime(end % minutesPerDay)}، بعد وقت نومك المخطط '
      '(${fmtTime(engine.bedtime % minutesPerDay)}). نومك يبقى كما هو، '
      'ويطلع لك في يومي تنبيه تعارض فيه «أخّر نوم الليلة».';
}

/// بطاقة مناسبة في يومي (مو «تجهّز» ولا «هنّئ»).
bool isOccasionItem(PlanItem i) =>
    i.oneOffId != null && i.icon.startsWith('occ.') && i.kind == ItemKind.event;

/// رسائل النوع باسم صاحبها.
List<String> occMessages(OccType t, String name) => [
  for (final m in t.msgs)
    m.replaceAll('{n}', name.trim().isEmpty ? 'الغالي' : name.trim()),
];

/// مناسبة محفوظة: الحدث وتفاصيله.
class PlannedOcc {
  PlannedOcc(this.o, this.j);
  final OneOff o;
  final Map<String, dynamic> j;
  OccType get type => occTypeOf(j['t'] as String?);
  String get who => (j['w'] as String?) ?? '';
  String? get personId => j['p'] as String?;
  String get place => o.note ?? '';
  List<String> get prep => [for (final x in (j['prep'] as List?) ?? []) '$x'];
  Set<String> get done => {for (final x in (j['done'] as List?) ?? []) '$x'};
  int get prepBefore => (j['pb'] as num?)?.toInt() ?? 0;
  String? get prepId => j['r'] as String?;
  String? get msgId => j['m'] as String?;
}

PlannedOcc? occOf(AppData data, String oneOffId) {
  final raw = data.meta[occMetaKey(oneOffId)];
  final o = data.oneOffs.where((x) => x.id == oneOffId).firstOrNull;
  if (raw == null || o == null) return null;
  try {
    return PlannedOcc(o, (jsonDecode(raw) as Map).cast<String, dynamic>());
  } catch (_) {
    return null;
  }
}

/// المناسبات اللي جاية (من اليوم)، الأقرب أول.
List<PlannedOcc> upcomingOccasions(AppData data, Day today, {int days = 120}) {
  final out = <PlannedOcc>[];
  for (final o in data.oneOffs) {
    if (!(o.icon ?? '').startsWith('occ.') || o.kind != OneOffKind.event) {
      continue;
    }
    if (o.date.isBefore(today) || o.date.isAfter(today.add(days))) continue;
    final p = occOf(data, o.id);
    if (p != null) out.add(p);
  }
  out.sort((a, b) {
    final d = a.o.date.compareTo(b.o.date);
    return d != 0 ? d : (a.o.start ?? 0).compareTo(b.o.start ?? 0);
  });
  return out;
}

Future<void> deleteOccasion(WidgetRef ref, String id) async {
  final data = ref.read(appDataProvider);
  final p = occOf(data, id);
  final ctrl = ref.read(appDataProvider.notifier);
  for (final x in [p?.prepId, p?.msgId]) {
    if (x != null) await ctrl.deleteOneOff(x);
  }
  await ctrl.deleteOneOff(id);
  await ctrl.deleteMeta(occMetaKey(id));
  await ctrl.deleteMeta(beforeKeyForOneOff(id));
}

Future<void> openOccasionPage(
  BuildContext context, {
  PlannedOcc? edit,
  Day? date,
}) => Navigator.of(context, rootNavigator: true).push(
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => OccasionPage(edit: edit, date: date),
  ),
);

/// «وقت التجهّز»: قبلها بكم دقيقة (0 = لا).
const _prepOptions = [0, 60, 120, 180];

class OccasionPage extends ConsumerStatefulWidget {
  const OccasionPage({super.key, this.edit, this.date});
  final PlannedOcc? edit;
  final Day? date;
  @override
  ConsumerState<OccasionPage> createState() => _OccasionPageState();
}

class _OccasionPageState extends ConsumerState<OccasionPage> {
  late OccType? _type = widget.edit?.type;
  late final _who = TextEditingController(text: widget.edit?.who ?? '');
  late final _place = TextEditingController(text: widget.edit?.place ?? '');
  late String? _personId = widget.edit?.personId;
  late Day _date =
      widget.edit?.o.date ?? widget.date ?? ref.read(todayProvider);
  late int _time = widget.edit?.o.start ?? 21 * 60;
  late int _dur = widget.edit?.o.duration ?? 120;
  late int _before = widget.edit == null
      ? 1
      : beforeDaysOf(
          ref.read(appDataProvider).meta,
          beforeKeyForOneOff(widget.edit!.o.id),
        );
  late int _prepBefore = widget.edit?.prepBefore ?? 60;
  late AlertMode _alert = widget.edit == null
      ? AlertMode.notify
      : alertModeOf(ref.read(appDataProvider).meta, widget.edit!.o.itemKey);
  late Set<String> _prep = {...?widget.edit?.prep};
  late bool _msg = widget.edit == null || widget.edit!.msgId != null;
  bool _toShop = true;
  late bool _typesOpen = _type == null;
  late RepeatChoice _repeat = widget.edit == null
      ? RepeatChoice.once
      : (seriesOf(ref.read(appDataProvider).meta, widget.edit!.o.id)?.repeat ??
            RepeatChoice.once);
  final _typeKey = GlobalKey();

  @override
  void dispose() {
    _who.dispose();
    _place.dispose();
    super.dispose();
  }

  void _pickType(OccType t) => setState(() {
    final first = _type == null;
    _type = t;
    _typesOpen = false;
    if (widget.edit == null && first) {
      _time = t.time;
      _dur = t.duration;
    }
    // التجهيز المقترح: اللي ينشرى محدد من البداية.
    if (widget.edit == null) {
      _prep = {
        for (final (p, buy) in t.prep)
          if (buy) p,
      };
    }
  });

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final people = ref.watch(appDataProvider).people;
    final t = _type;
    final buyable = t == null
        ? const <String>[]
        : [
            for (final (p, buy) in t.prep)
              if (buy && _prep.contains(p)) p,
          ];
    return FormPage(
      title: widget.edit == null ? 'مناسبة جديدة' : 'المناسبة',
      saveLabel: 'احفظ',
      needs: [if (t == null) Need(_typeKey, 'نوع المناسبة')],
      onSave: t == null ? null : _save,
      actions: [
        if (widget.edit != null)
          IconButton(
            tooltip: 'احذف المناسبة',
            onPressed: _delete,
            icon: Icon(Icons.delete_outline, color: Colors.red.shade400),
          ),
      ],
      children: [
        // بعد الاختيار تنطوي الأنواع في صف، واللمسة ترجّعها.
        if (t != null && !_typesOpen)
          SettingGroup(
            children: [
              SettingRow(
                icon: t.icon,
                label: 'النوع',
                value: t.label,
                onTap: () => setState(() => _typesOpen = true),
              ),
            ],
          )
        else ...[
          FieldLabel('وش المناسبة؟', key: _typeKey),
          OptionGrid(
            columns: 4,
            children: [
              for (final x in byUsage(
                ref.watch(appDataProvider).meta,
                'occ',
                occTypes,
                (o) => o.key,
              ))
                _TypeTile(type: x, selected: t == x, onTap: () => _pickType(x)),
            ],
          ),
        ],
        FieldLabel(
          t?.key == 'condolence' ? 'عزاء مين؟' : 'مناسبة مين؟ (اختياري)',
        ),
        TextField(
          controller: _who,
          onChanged: (_) => setState(() => _personId = null),
          decoration: InputDecoration(
            hintText: 'مثل: محمد، بيت خالي',
            isDense: true,
            // من أشخاصك: ورقة بدل صف أزرار لكل واحد.
            suffixIcon: people.isEmpty
                ? null
                : IconButton(
                    tooltip: 'اختر من أشخاصك',
                    icon: const Icon(Icons.person_search_outlined),
                    onPressed: () async {
                      final p = await pickOne<Person>(
                        context,
                        title: 'مناسبة مين؟',
                        values: people,
                        label: (p) => p.name,
                        selected: people
                            .where((p) => p.id == _personId)
                            .firstOrNull,
                      );
                      if (p == null) return;
                      setState(() {
                        _personId = p.id;
                        _who.text = p.name;
                      });
                    },
                  ),
          ),
        ),
        const FieldLabel('متى؟'),
        dayButton(context, 'اليوم', _date, today, (d) {
          setState(() {
            _date = d;
            _repeat = _repeat.movedTo(d);
          });
        }),
        const SizedBox(height: 8),
        // البداية والنهاية، والنهاية ممكن بعد نص الليل (سهرة).
        TimeRangeField(
          compact: true,
          start: _time,
          end: (_time + _dur) % minutesPerDay,
          durations: const [60, 120, 180, 240, 300, 360],
          onChanged: (s, e) => setState(() {
            _time = s;
            final d = (e - s) % minutesPerDay;
            _dur = d == 0 ? 60 : d;
          }),
        ),
        if (lateNote(ref.watch(engineProvider), _time, _dur) case final n?) ...[
          const SizedBox(height: 8),
          NoteBox(n, icon: Icons.nights_stay_outlined),
        ],
        if (occFastNote(ref.watch(engineProvider), _date, _time)
            case final note?) ...[
          const SizedBox(height: 8),
          NoteBox(note),
        ],
        const FieldLabel('وين؟ (اختياري)'),
        TextField(
          controller: _place,
          decoration: const InputDecoration(
            hintText: 'القاعة أو البيت أو الحي',
            prefixIcon: Icon(Icons.place_outlined),
            isDense: true,
          ),
        ),
        // صفوف تعرض القيمة الحالية، واللمسة تفتح الاختيار (umar 2026-12-28).
        SettingGroup(
          children: [
            SettingRow(
              label: 'تتكرر؟',
              value: _repeat.labelFor(_date),
              onTap: () async {
                final r = await pickRepeat(
                  context,
                  title: 'تتكرر؟',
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
            if (_date.isAfter(today) || widget.edit != null)
              RemindBeforeRow(
                value: _before,
                onChanged: (v) => setState(() => _before = v),
              ),
            AlertModeRow(
              value: _alert,
              onChanged: (m) => setState(() => _alert = m),
            ),
            SettingRow(
              label: 'وقت التجهّز',
              value: _prepLabel(_prepBefore),
              onTap: () async {
                final m = await pickOne<int>(
                  context,
                  title: 'وقت التجهّز',
                  subtitle: 'نذكّرك تتجهّز قبل المناسبة',
                  values: _prepOptions,
                  label: _prepLabel,
                  selected: _prepBefore,
                );
                if (m != null) setState(() => _prepBefore = m);
              },
            ),
            if (t != null && t.prep.isNotEmpty)
              SettingRow(
                label: 'وش تجهّز؟',
                value: _prep.isEmpty ? 'ولا شي' : _prep.join('، '),
                onTap: () async {
                  final v = await editInSheet<Set<String>>(
                    context,
                    title: 'وش تجهّز؟',
                    subtitle: 'اختر واحد أو أكثر',
                    initial: {..._prep},
                    builder: (ctx, v, set) => OptionGrid(
                      columns: 2,
                      children: [
                        for (final (p, buy) in t.prep)
                          OptionTile(
                            label: p,
                            icon: buy ? Icons.shopping_cart_outlined : null,
                            selected: v.contains(p),
                            onTap: () => set(
                              v.contains(p) ? ({...v}..remove(p)) : {...v, p},
                            ),
                          ),
                      ],
                    ),
                  );
                  if (v != null) {
                    setState(
                      () => _prep
                        ..clear()
                        ..addAll(v),
                    );
                  }
                },
              ),
          ],
        ),
        if (t != null && t.prep.isNotEmpty) ...[
          if (buyable.isNotEmpty && widget.edit == null)
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('حطّ المشتريات في قائمة التسوّق'),
              subtitle: Text(
                buyable.join('، '),
                style: T.meta.copyWith(color: c.muted),
              ),
              value: _toShop,
              onChanged: (v) => setState(() => _toShop = v),
            ),
        ],
        if (t != null)
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(switch (t.key) {
              'condolence' => 'ذكّرني أرسل تعزية',
              'dinner' => 'ذكّرني أشكرهم بعدها',
              'visit' => 'ذكّرني أبلّغهم قبلها',
              _ => 'ذكّرني أرسل تهنئة',
            }),
            subtitle: Text(
              occMessages(t, _who.text).first,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: T.meta.copyWith(color: c.muted),
            ),
            value: _msg,
            onChanged: (v) => setState(() => _msg = v),
          ),
      ],
    );
  }

  static String _prepLabel(int m) => switch (m) {
    0 => 'لا',
    60 => 'قبل ساعة',
    120 => 'قبل ساعتين',
    _ => nums('قبل ${m ~/ 60} ساعات'),
  };

  Map<String, dynamic> _payload() => {
    't': _type!.key,
    'w': _who.text.trim(),
    'p': _personId,
    'pl': _place.text.trim(),
    'tm': _time,
    'du': _dur,
    'prep': _prep.toList(),
    'pb': _prepBefore,
    'alert': _alert.name,
    'before': _before,
    'msg': _msg,
  };

  Future<void> _save() async {
    final t = _type!;
    if (widget.edit == null) await noteUse(ref, 'occ', t.key);
    if (!mounted) return;
    final edit = widget.edit;
    final today = ref.read(todayProvider);
    final payload = _payload();
    // تعديل مرة من سلسلة: هذي بس، ولا هذي واللي بعدها؟
    final keepDone = edit?.done ?? const <String>{};
    if (edit != null) {
      final s = seriesOf(ref.read(appDataProvider).meta, edit.o.id);
      if (s != null) {
        final all = await askSeriesScope(context, 'تعديل المناسبة');
        if (all == null || !mounted) return;
        if (all) {
          await stopSeries(
            ref,
            s.sid,
            from: edit.o.date,
            remove: (id) => deleteOccasion(ref, id),
          );
        } else {
          await ref
              .read(appDataProvider.notifier)
              .deleteMeta(seriesOfKey(edit.o.id));
          await deleteOccasion(ref, edit.o.id);
          // هذي بس: ما تبدأ سلسلة جديدة.
          _repeat = RepeatChoice.once;
        }
      } else {
        await deleteOccasion(ref, edit.o.id);
      }
    }
    String id;
    if (_repeat.isOnce) {
      id = await makeOccasion(ref, payload, _date, done: keepDone);
    } else {
      final sid = await startSeries(
        ref,
        kind: 'occ',
        repeat: _repeat,
        from: _date.isBefore(today) ? today : _date,
        payload: payload,
      );
      final meta = ref.read(appDataProvider).meta;
      final first = ref
          .read(appDataProvider)
          .oneOffs
          .where((o) => meta[seriesOfKey(o.id)] == sid)
          .fold<OneOff?>(
            null,
            (a, o) => a == null || o.date.isBefore(a.date) ? o : a,
          );
      id = first?.id ?? '';
    }
    final buy = [
      for (final (p, b) in t.prep)
        if (b && _prep.contains(p)) '$p (${t.label})',
    ];
    String? list;
    if (edit == null && _toShop && buy.isNotEmpty) {
      list = await addItemsToShop(ref, buy);
    }
    if (!mounted) return;
    final o = ref
        .read(appDataProvider)
        .oneOffs
        .where((x) => x.id == id)
        .firstOrNull;
    if (o != null) {
      ref.read(selectedDayProvider.notifier).set(o.date);
      ref.read(revealProvider.notifier).show(o.itemKey);
    }
    final title = o?.title ?? t.label;
    Navigator.pop(context);
    toast(
      context,
      [
        edit == null ? 'انضافت «$title»' : 'تعدّلت «$title»',
        if (!_repeat.isOnce) 'تتكرر ${_repeat.labelFor(o?.date ?? _date)}',
        if (_prepBefore > 0 && _time - _prepBefore >= 0)
          'نذكّرك تتجهّز ${fmtTime(_time - _prepBefore)}',
        if (list != null) 'والمشتريات في «$list»',
      ].join('، '),
    );
  }

  Future<void> _delete() async {
    final edit = widget.edit!;
    final s = seriesOf(ref.read(appDataProvider).meta, edit.o.id);
    var all = false;
    if (s != null) {
      final a = await askSeriesScope(context, 'حذف المناسبة');
      if (a == null || !mounted) return;
      all = a;
    }
    if (all) {
      await stopSeries(
        ref,
        s!.sid,
        from: edit.o.date,
        remove: (id) => deleteOccasion(ref, id),
      );
    } else {
      await ref
          .read(appDataProvider.notifier)
          .deleteMeta(seriesOfKey(edit.o.id));
      await deleteOccasion(ref, edit.o.id);
    }
    if (!mounted) return;
    Navigator.pop(context);
    toast(
      context,
      all ? 'حذفنا المناسبة وكل اللي بعدها' : 'حذفنا المناسبة وتذكيراتها',
    );
  }
}

/// ينشئ مرة من مناسبة (الحدث، التجهّز، الرسالة، وتفاصيلها)، ويرجع id الحدث.
Future<String> makeOccasion(
  WidgetRef ref,
  Map<String, dynamic> j,
  Day date, {
  Set<String> done = const {},
}) async {
  final t = occTypeOf(j['t'] as String?);
  final ctrl = ref.read(appDataProvider.notifier);
  final who = (j['w'] as String?)?.trim() ?? '';
  final place = (j['pl'] as String?)?.trim() ?? '';
  final personId = j['p'] as String?;
  final time = (j['tm'] as num?)?.toInt() ?? t.time;
  final prep = [for (final x in (j['prep'] as List?) ?? const []) '$x'];
  final prepBefore = (j['pb'] as num?)?.toInt() ?? 0;
  final alert = AlertMode.values.asNameMap()[j['alert']] ?? AlertMode.notify;
  final before = (j['before'] as num?)?.toInt() ?? 0;
  final id = newId();
  final title = t.key == 'other'
      ? (who.isEmpty ? 'مناسبة' : 'مناسبة $who')
      : who.isEmpty
      ? t.label
      : '${t.label} $who';
  final o = OneOff(
    id: id,
    kind: OneOffKind.event,
    title: title,
    date: date,
    start: time,
    // ممكن تعدّي نص الليل: المحرك يأخّر النوم لبعدها.
    duration: ((j['du'] as num?)?.toInt() ?? t.duration).clamp(15, 14 * 60),
    icon: t.iconName,
    personId: personId,
    note: place.isEmpty ? null : place,
  );
  await ctrl.addOneOff(o);
  String? prepId;
  if (prepBefore > 0 && time - prepBefore >= 0) {
    final r = OneOff(
      id: newId(),
      kind: OneOffKind.reminder,
      title: 'تجهّز: $title',
      date: date,
      start: time - prepBefore,
      duration: 5,
      icon: t.iconName,
      note: prep.isEmpty ? null : prep.join('، '),
    );
    await ctrl.addOneOff(r);
    prepId = r.id;
    if (alert != AlertMode.notify) await setAlertMode(ref, r.itemKey, alert);
  }
  String? msgId;
  if (j['msg'] == true) {
    // التهنئة قبلها بساعة، والشكر بعدها، والتبليغ قبلها بساعتين.
    final at = switch (t.key) {
      'dinner' => (time + t.duration + 30).clamp(0, minutesPerDay - 5),
      'visit' => (time - 120).clamp(0, minutesPerDay - 5),
      _ => (time - 60).clamp(0, minutesPerDay - 5),
    };
    final person = ref
        .read(appDataProvider)
        .people
        .where((p) => p.id == personId)
        .firstOrNull;
    final m = OneOff(
      id: newId(),
      kind: person == null ? OneOffKind.reminder : OneOffKind.contact,
      title: person == null
          ? '${t.msgVerb}: $title'
          : '${t.msgVerb} ${person.name}',
      date: date,
      start: at,
      duration: 5,
      icon: person == null ? t.iconName : 'message',
      personId: person?.id,
      note: occMessages(t, who).first,
      parent: o.itemKey,
    );
    await ctrl.addOneOff(m);
    msgId = m.id;
  }
  await ctrl.setMeta(
    occMetaKey(id),
    jsonEncode({
      't': t.key,
      if (who.isNotEmpty) 'w': who,
      'p': ?personId,
      'prep': prep,
      'done': [
        for (final x in done)
          if (prep.contains(x)) x,
      ],
      'pb': prepBefore,
      'r': ?prepId,
      'm': ?msgId,
    }),
  );
  if (alert != AlertMode.notify) await setAlertMode(ref, o.itemKey, alert);
  if (before > 0) await setBeforeDays(ref, beforeKeyForOneOff(id), before);
  return id;
}

class NoteBox extends StatelessWidget {
  const NoteBox(this.text, {super.key, this.icon = Icons.hourglass_bottom});
  final String text;
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: c.amberSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: c.amber),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: T.meta)),
        ],
      ),
    );
  }
}

class _TypeTile extends StatelessWidget {
  const _TypeTile({
    required this.type,
    required this.selected,
    required this.onTap,
  });
  final OccType type;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Material(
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
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(type.icon, size: 22, color: selected ? c.accent : c.ink2),
              const SizedBox(height: 4),
              Text(
                type.label,
                maxLines: 1,
                style: T.label.copyWith(
                  color: selected ? c.accent : c.ink,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// بطاقة المناسبة في ورقة البند: المكان، التجهيز بصحّ، والرسالة.
class OccasionDetails extends ConsumerWidget {
  const OccasionDetails({super.key, required this.oneOffId});
  final String oneOffId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final data = ref.watch(appDataProvider);
    final p = occOf(data, oneOffId);
    if (p == null) return const SizedBox.shrink();
    final t = p.type;
    final done = p.done;
    final missing = [
      for (final (x, buy) in t.prep)
        if (buy && p.prep.contains(x) && !done.contains(x)) '$x (${t.label})',
    ];
    Future<void> toggle(String x) async {
      final d = {...done};
      d.contains(x) ? d.remove(x) : d.add(x);
      await ref
          .read(appDataProvider.notifier)
          .setMeta(
            occMetaKey(oneOffId),
            jsonEncode({
              ...p.j,
              'done': [...d],
            }),
          );
    }

    final person = data.people.where((x) => x.id == p.personId).firstOrNull;
    final text = occMessages(t, p.who).first;
    return MCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(t.icon, size: 18, color: c.ink2),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  [
                    t.label,
                    if (p.who.isNotEmpty) p.who,
                    if (p.place.isNotEmpty) p.place,
                  ].join(' · '),
                  style: T.cardTitle,
                ),
              ),
            ],
          ),
          if (p.o.start != null)
            if (occFastNote(ref.watch(engineProvider), p.o.date, p.o.start!)
                case final note?)
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 2),
                child: NoteBox(note),
              ),
          if (seriesOf(data.meta, oneOffId) case final sr?)
            Text(
              'تتكرر ${sr.repeat.labelFor(p.o.date)}',
              style: T.meta.copyWith(color: c.ink2),
            ),
          if (p.prepBefore > 0 && p.o.start != null)
            Text(
              'التجهّز ${fmtTime(p.o.start! - p.prepBefore)}',
              style: T.meta.copyWith(color: c.ink2),
            ),
          if (p.prep.isNotEmpty) ...[
            const SizedBox(height: 6),
            for (final x in p.prep)
              InkWell(
                onTap: () => toggle(x),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(
                        done.contains(x)
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                        size: 20,
                        color: done.contains(x) ? c.accent : c.muted,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          x,
                          style: T.body.copyWith(
                            color: done.contains(x) ? c.muted : c.ink,
                            decoration: done.contains(x)
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
          Wrap(
            spacing: 4,
            children: [
              if (missing.isNotEmpty)
                TextButton.icon(
                  onPressed: () async {
                    final l = await addItemsToShop(ref, missing);
                    if (context.mounted) {
                      toast(context, nums('انضاف ${missing.length} لـ«$l»'));
                    }
                  },
                  icon: const Icon(Icons.add_shopping_cart, size: 18),
                  label: const Text('للتسوّق'),
                ),
              TextButton.icon(
                onPressed: () async {
                  if (person != null) {
                    final ok = await openContact(
                      person,
                      call: false,
                      draft: text,
                      whatsapp: true,
                    );
                    if (ok) return;
                  }
                  await Clipboard.setData(ClipboardData(text: text));
                  if (context.mounted) toast(context, 'نسخنا الرسالة');
                },
                icon: const Icon(Icons.chat_bubble_outline, size: 18),
                label: Text(switch (t.key) {
                  'condolence' => 'رسالة تعزية',
                  'dinner' => 'رسالة شكر',
                  'visit' => 'بلّغهم',
                  _ => 'رسالة تهنئة',
                }),
              ),
              TextButton.icon(
                onPressed: () => openOccasionPage(context, edit: p),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('عدّل'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
