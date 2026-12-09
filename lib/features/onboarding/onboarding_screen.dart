import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/icons.dart';
import '../../core/art/logo.dart';
import '../../core/art/scene.dart';
import '../../core/theme.dart';
import 'welcome.dart';
import '../../core/widgets.dart';
import '../../data/defaults.dart';
import '../../data/library.dart';
import '../../services/cloud/cloud.dart';
import '../../services/location.dart';
import '../../state/providers.dart';
import '../routine/labels.dart';
import '../routine/rule_editors.dart';
import '../day/first_run.dart' show notifAskedKey;
import '../settings/account_page.dart';
import '../settings/person_sheet.dart' show showPersonSheet;

/// اهتمام في شاشة «وش تبغى يكون في يومك؟» وما يفعّله من القواعد.
class _Interest {
  const _Interest(
    this.id,
    this.label,
    this.icon,
    this.rules,
    this.desc, {
    this.islam = false,
    this.tags = const {},
    this.notFor = const {},
  });
  final String id;
  final String desc;
  final String label;
  final IconData icon;
  final List<String> rules;
  final bool islam;

  /// الأوضاع اللي يناسبها (يظهر أولًا كـ«مقترح لك»). فاضي = يناسب الكل.
  final Set<String> tags;

  /// قيم الجنس اللي ما يظهر لها.
  final Set<String> notFor;
}

/// «وش يتكرر في أسبوعك؟»: اختيار متعدد.
const _roleOptions = <(String, String, IconData)>[
  ('work', 'دوام', Icons.work_outline),
  ('university', 'دراسة جامعية', Icons.account_balance_outlined),
  ('school', 'مدرسة', Icons.backpack_outlined),
  ('kids', 'أطفال', Icons.child_care_outlined),
  ('freelance', 'عمل حر', Icons.laptop_mac),
  ('retired', 'متقاعد', Icons.weekend_outlined),
  ('home', 'شؤون البيت', Icons.home_work_outlined),
  ('field', 'عمل ميداني أو ورديات', Icons.engineering_outlined),
  ('business', 'صاحب عمل', Icons.business_center_outlined),
  ('jobseeker', 'أبحث عن عمل', Icons.person_search_outlined),
];

/// تحت «خيارات أكثر» مع العمر والجنس.
const _moreRoles = <(String, String, IconData)>[
  ('pregnant', 'حمل', Icons.pregnant_woman),
  ('infant', 'طفل رضيع', Icons.crib_outlined),
];

const _ages = ['أقل من 18', '18–24', '25–34', '35–44', '45–59', '60+'];

const _faithItems = [
  ('prayer', 'الصلاة', Icons.mosque_outlined),
  ('quran', 'القرآن', Icons.auto_stories_outlined),
  ('adhkar', 'الأذكار', Icons.wb_twilight),
  ('ramadan', 'رمضان', Icons.nightlight_outlined),
  ('friday', 'الجمعة', Icons.event_available_outlined),
];

const _interests = [
  _Interest(
    'prayer',
    'الصلاة في وقتها',
    Icons.mosque_outlined,
    ['prayers'],
    'المواقيت والأذكار',
    islam: true,
  ),
  _Interest(
    'quran',
    'القرآن',
    Icons.auto_stories_outlined,
    ['quran:wird'],
    'ورد يومي أو ختمة',
    islam: true,
  ),
  _Interest(
    'study',
    'المذاكرة',
    Icons.school_outlined,
    ['habit:study'],
    'جلسات بين المحاضرات',
    tags: {'university', 'school'},
  ),
  _Interest(
    'kids',
    'وقت مع الأطفال',
    Icons.child_care_outlined,
    ['habit:kids'],
    'نصف ساعة كل يوم',
    tags: {'kids'},
  ),
  _Interest(
    'mother',
    'الحمل والطفل',
    Icons.pregnant_woman,
    [],
    'مشي خفيف وتذكير الرضعات',
    tags: {'pregnant', 'infant'},
    notFor: {'male'},
  ),
  _Interest(
    'health',
    'صحتي',
    Icons.monitor_heart_outlined,
    [],
    'قياس السكر والضغط والدواء',
  ),
  _Interest('sport', 'الرياضة', Icons.directions_walk, [
    'habit:walk',
  ], 'مشي أو تمرين'),
  _Interest('read', 'القراءة', Icons.menu_book_outlined, [
    'habit:read',
  ], 'صفحات كل يوم'),
  _Interest('lang', 'تعلّم لغة', Icons.translate, [
    'habit:language',
  ], 'جلسات قصيرة'),
  _Interest('water', 'الماء والحركة', Icons.water_drop_outlined, [
    'reminders',
  ], 'ماء، حركة قصيرة، تنفّس'),
  _Interest(
    'family',
    'وقت مع الأهل',
    Icons.family_restroom,
    [],
    'طلعات وزيارات',
    tags: {'kids', 'retired'},
  ),
  _Interest(
    'people',
    'التواصل مع الناس',
    Icons.forum_outlined,
    [],
    'اتصال ورسالة',
  ),
  _Interest('sleep', 'نوم مبكر', Icons.bedtime_outlined, [
    'habit:winddown',
  ], 'تجهيز قبل النوم'),
  _Interest(
    'homecare',
    'مهام البيت',
    Icons.home_work_outlined,
    ['habit:laundry', 'habit:cleaning', 'habit:groceries', 'habit:mealprep'],
    'غسيل، تنظيف، مقاضي، تحضير الغداء',
    tags: {'home'},
  ),
  _Interest(
    'metime',
    'وقت لنفسك',
    Icons.local_cafe_outlined,
    ['habit:metime'],
    'نص ساعة لك كل يوم',
    tags: {'home', 'infant'},
  ),
  _Interest(
    'rest',
    'راحة بعد الدوام',
    Icons.airline_seat_recline_normal_outlined,
    ['habit:rest'],
    'نص ساعة بعد الوردية',
    tags: {'field'},
  ),
  _Interest(
    'plan',
    'تخطيط يومك',
    Icons.checklist,
    ['habit:plan'],
    'ربع ساعة كل صباح',
    tags: {'business', 'freelance'},
  ),
  _Interest(
    'jobs',
    'البحث عن عمل',
    Icons.person_search_outlined,
    ['habit:apply', 'habit:skill'],
    'تقديم يومي وتعلّم مهارة',
    tags: {'jobseeker'},
  ),
  _Interest(
    'gig',
    'عمل جانبي',
    Icons.directions_car_outlined,
    ['habit:gig'],
    'أوبر، توصيل، عمل حر بساعات تحددها',
    tags: {'retired'},
  ),
  _Interest(
    'grandkids',
    'وقت مع الأحفاد',
    Icons.family_restroom,
    ['habit:grandkids'],
    'مرتين بالأسبوع',
    tags: {'retired'},
  ),
  _Interest(
    'giving',
    'العطاء',
    Icons.volunteer_activism_outlined,
    ['giving:blood', 'giving:volunteer', 'giving:teach', 'giving:sadaqa'],
    'تبرع بالدم، تطوع، علّم شخص، صدقة',
    tags: {'retired'},
  ),
  _Interest(
    'save',
    'الادخار',
    Icons.savings_outlined,
    ['savings'],
    'يوم الراتب',
    tags: {'work', 'freelance', 'field', 'business'},
  ),
];

enum _Work { none, fixed, flexible, shifts }

/// التهيئة: ترحيب (ابدأ أو رجّع حسابك)، ثم 4 أسئلة: المدينة، نومك ودوامك
/// وطريقك، وش يتكرر في أسبوعك، وش تبغى في يومك. وآخرها «جدولك جاهز» بشكل
/// يوم بكرة وبطاقة حفظ الحساب. الوجبات افتراضية، والناس تنضاف من «يومي».
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});
  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _pages = PageController();
  int _step = 0;

  final _search = TextEditingController();
  Country? _country;
  City? _city;
  int _wake = 4 * 60 + 45;

  /// «مع الفجر» (الافتراضي): دقائق قبل/بعد الفجر. null = وقت ثابت.
  int? _wakeFajr = -20;
  int _sleep = 22 * 60 + 30;
  _Work _work = _Work.fixed;
  int _workFrom = 7 * 60 + 30;
  int _workTo = 15 * 60 + 30;
  Set<int>? _workDays;
  WorkConfig? _shifts;
  WorkConfig? _flexWork;

  /// الطريق للدوام (من الجولة 20): الطريقة والمدة بالدقائق لكل اتجاه.
  CommuteMode _commute = CommuteMode.drive;
  int _commuteMins = 20;

  /// الوجبات افتراضية هنا، وتتعدّل من «روتيني».
  final Set<String> _meals = {'meal:breakfast', 'meal:lunch', 'meal:dinner'};
  final Set<String> _picked = {'prayer', 'quran', 'water', 'people'};

  // «عنك»: كلها اختيارية.
  final Set<String> _roles = {};
  String? _age;
  String? _gender;
  bool _showAll = false;
  bool _more = false;
  bool _workTouched = false;
  bool _sleepTouched = false;
  SleepPattern _pattern = SleepPattern.night;

  /// التزامات الجامعة والمدرسة وغيرها، تدخل الجدول أولًا.
  final List<ClassConfig> _commitments = [];
  HealthConfig? _health;

  /// إعدادات الاهتمامات من شاشة كل بطاقة (مثل صحتي): مفتاح القاعدة ← إعدادها.
  final Map<String, RuleConfig> _cfg = {};
  MotherConfig? _mother;
  bool _remind = true;
  bool _generating = false;

  bool get _wantsPeople => _picked.contains('people');

  // «وش يظهر لك من المحتوى الديني؟»: إسلامي (والأقسام كلها مفعّلة) أو بدون.
  bool _islamOn = true;
  final Set<String> _faith = {..._faithItems.map((f) => f.$1)};

  bool get _islam => _islamOn;

  void _toggleFaith(String id) => setState(() {
    final on = !_faith.contains(id);
    on ? _faith.add(id) : _faith.remove(id);
    // الصلاة والقرآن لهم بطاقة في «وش تبغى يكون في يومك؟» كمان.
    if (id == 'prayer' || id == 'quran') {
      on ? _picked.add(id) : _picked.remove(id);
    }
  });

  Set<int> get _weekend => _country?.weekend ?? const {5, 6};
  Set<int> get _days => _workDays ?? workdays(_weekend);

  @override
  void initState() {
    super.initState();
    final defaults = ref.read(defaultsProvider);
    if (defaults.countries.isNotEmpty) {
      _country = defaults.countries.first;
      _city = _country!.cities.first;
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    _search.dispose();
    super.dispose();
  }

  /// صفحة «جدولك جاهز».
  static const _last = 6;

  /// «ناسك»: الأشخاص اللي أضافهم في البداية (يتحفظون مع الجدول).
  final List<Person> _people = [];

  /// «تخطَّ»: الأدوار تنطبق حتى لو تخطّى، والدوام يبقى يتبع الأدوار.
  void _skip() {
    if (_step == 3) _applyRoles();
    _go(_step + 1);
  }

  void _go(int step) {
    FocusScope.of(context).unfocus();
    setState(() => _step = step);
    _pages.animateToPage(
      step,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Scaffold(
      body: SafeArea(
        child: _generating
            ? _Generating(
                city: _city?.name ?? '',
                country: _country?.name ?? '',
                islam: _islam,
              )
            : Column(
                children: [
                  if (_step > 0)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: 'رجوع',
                            onPressed: () => _go(_step - 1),
                            icon: const Icon(Icons.arrow_back, size: 20),
                          ),
                          for (var i = 1; i <= 4; i++)
                            Expanded(
                              child: Container(
                                height: 3,
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: i <= _step ? c.accent : c.line,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                            ),
                          const SizedBox(width: 8),
                          if (_step < _last)
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: c.muted,
                                textStyle: T.label,
                              ),
                              onPressed: () => _skip(),
                              child: const Text('تخطَّ'),
                            )
                          else
                            const SizedBox(width: 48),
                        ],
                      ),
                    ),
                  Expanded(
                    child: PageView(
                      controller: _pages,
                      physics: const NeverScrollableScrollPhysics(),
                      children: [
                        _welcome(),
                        _cityStep(),
                        _dayStep(),
                        _aboutStep(),
                        _interestsStep(),
                        _peopleStep(),
                        _summaryStep(),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _page({
    required String title,
    String? subtitle,
    required List<Widget> children,
    Widget? footer,
    required String next,
    VoidCallback? onNext,
  }) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: T.onboardTitle),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(subtitle, style: T.body.copyWith(color: c.muted)),
            ),
          const SizedBox(height: 20),
          Expanded(child: ListView(children: children)),
          if (footer != null) ...[footer, const SizedBox(height: 10)],
          PrimaryButton(label: next, onPressed: onNext),
        ],
      ),
    );
  }

  Widget _welcome() {
    final c = context.c;
    // الجوالات الصغيرة: نخفي الرسمة وننزل بالتمرير بدل ما يقص.
    final tall = MediaQuery.sizeOf(context).height > 760;
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: IntrinsicHeight(child: _welcomeBody(c, tall)),
        ),
      ),
    );
  }

  Widget _welcomeBody(MColors c, bool tall) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      child: Column(
        children: [
          const Spacer(),
          if (tall)
            ClipRRect(
              borderRadius: BorderRadius.circular(R.lg),
              child: const SceneArt(
                'nook',
                height: 150,
                background: true,
                fit: BoxFit.cover,
                alignment: Alignment.bottomCenter,
              ),
            ),
          const SizedBox(height: 20),
          LogoMark(size: 56, center: c.coral),
          const SizedBox(height: 8),
          const Wordmark(height: 56),
          const SizedBox(height: 10),
          Text(
            'تختار كيف تبغى تعيش يومك، والتطبيق يحوّل اختياراتك إلى جدول قابل للتنفيذ، ويبيّن لك مدى التزامك مع الوقت.',
            textAlign: TextAlign.center,
            style: T.body.copyWith(color: c.ink2),
          ),
          const SizedBox(height: 12),
          Text(
            'رتّب يومك، وخلّ فيه وقت للناس اللي يهمّونك.',
            textAlign: TextAlign.center,
            style: T.meta.copyWith(color: c.accent, fontSize: 13),
          ),
          const Spacer(flex: 2),
          PrimaryButton(label: 'ابدأ من جديد', onPressed: () => _go(1)),
          if (CloudController.available) ...[
            const SizedBox(height: 12),
            const _AccountCard(restore: true),
          ],
          const SizedBox(height: 10),
          Text(
            '${nums(4)} أسئلة قصيرة، وكل شي يتعدّل بعدين.',
            style: T.meta.copyWith(color: c.muted),
          ),
        ],
      ),
    );
  }

  bool _locating = false;

  Future<void> _useLocation() async {
    setState(() => _locating = true);
    try {
      final found = await locateMe(ref.read(defaultsProvider));
      if (!mounted) return;
      setState(() {
        _country = found.country;
        _city = found.city;
        _search.clear();
      });
    } catch (e) {
      if (mounted) {
        toast(
          context,
          e is LocationException ? e.message : 'ما قدرنا نحدد موقعك الحين',
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Widget _cityStep() {
    final c = context.c;
    final defaults = ref.watch(defaultsProvider);
    final q = _search.text.trim();
    final all = [
      for (final co in defaults.countries)
        for (final ci in co.cities) (co, ci),
    ];
    final list = q.isEmpty
        ? all
        : all
              .where((e) => e.$2.name.contains(q) || e.$1.name.contains(q))
              .toList();
    return _page(
      title: 'في أي مدينة تعيش؟',
      subtitle: 'نحسب مواقيت الصلاة والإجازات والمناسبات الوطنية.',
      children: [
        PillButton(
          label: _locating ? 'نحدد موقعك…' : 'استخدم موقعي',
          icon: Icons.my_location,
          soft: true,
          expand: true,
          onPressed: _locating ? null : _useLocation,
        ),
        const SizedBox(height: 4),
        Text(
          'مرة واحدة لاختيار المدينة، ولا نتتبّع موقعك.',
          textAlign: TextAlign.center,
          style: T.meta.copyWith(color: c.muted),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: 'ابحث عن مدينتك',
            prefixIcon: Icon(Icons.search, size: 20),
          ),
        ),
        const SizedBox(height: 12),
        SettingsGroup(
          children: [
            if (_city != null && !all.any((e) => e.$2 == _city))
              SettingsRow(
                icon: Icons.my_location,
                title: _city!.name,
                subtitle: '${_country?.name ?? ''} · من موقعك',
                trailing: Icon(Icons.check, size: 20, color: c.accent),
              ),
            for (final (co, ci) in list.take(30))
              SettingsRow(
                title: ci.name,
                subtitle: co.name,
                trailing: ci == _city
                    ? Icon(Icons.check, size: 20, color: c.accent)
                    : null,
                onTap: () => setState(() {
                  _country = co;
                  _city = ci;
                }),
              ),
          ],
        ),
      ],
      next: 'التالي',
      onNext: _city == null ? null : () => _go(2),
    );
  }

  /// «عنك»: وش يتكرر في أسبوعك، والعمر والجنس اختياريًا. يرتّب ما بعدها.
  Widget _aboutStep() {
    return _page(
      title: 'وش يتكرر في أسبوعك؟',
      subtitle: 'اختر كل اللي ينطبق عليك، ونرتّب الاقتراحات على وضعك.',
      children: [
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 2.6,
          children: [
            for (final r in _roleOptions)
              _RoleTile(
                label: r.$2,
                icon: r.$3,
                on: _roles.contains(r.$1),
                onTap: () => _toggleRole(r.$1),
              ),
          ],
        ),
        if (_commitments.isNotEmpty) _commitmentsGroup(),
        const SizedBox(height: 12),
        Center(
          child: TextButton.icon(
            onPressed: () => setState(() => _more = !_more),
            icon: Icon(_more ? Icons.expand_less : Icons.expand_more, size: 20),
            label: Text(
              _more
                  ? 'أخفِ الخيارات'
                  : 'خيارات أكثر: العمر، الجنس، الحمل، الدين',
            ),
          ),
        ),
        if (_more) ..._moreOptions(),
      ],
      next: 'التالي',
      onNext: () {
        _applyRoles();
        _go(4);
      },
    );
  }

  void _toggleRole(String id) => setState(() {
    _roles.contains(id) ? _roles.remove(id) : _roles.add(id);
    _syncCommitments();
  });

  /// العمر والجنس والحمل والدين: اختيارية ومطوية.
  List<Widget> _moreOptions() {
    final c = context.c;
    return [
      const SizedBox(height: 8),
      Text('عمرك (اختياري)', style: T.label.copyWith(color: c.muted)),
      const SizedBox(height: 8),
      // صفّين من ثلاثة حتى ما تتزاحم. الأرقام بين علامتي اتجاه حتى
      // تنقرأ «18–24» لا «24–18».
      for (final row in [_ages.sublist(0, 3), _ages.sublist(3)]) ...[
        Segmented<String>(
          values: row,
          labels: [
            for (final a in row)
              a == _ages.first ? 'تحت 18' : '\u2066${nums(a)}\u2069',
          ],
          selected: _age ?? '',
          onChanged: (v) => setState(() => _age = _age == v ? null : v),
        ),
        if (row.first == _ages.first) const SizedBox(height: 8),
      ],
      const SizedBox(height: 16),
      Text('الجنس (اختياري)', style: T.label.copyWith(color: c.muted)),
      const SizedBox(height: 8),
      Segmented<String>(
        values: const ['male', 'female'],
        labels: const ['ذكر', 'أنثى'],
        selected: _gender ?? '',
        onChanged: (v) => setState(() {
          _gender = _gender == v ? null : v;
          if (_gender == 'male') _roles.removeAll({'pregnant', 'infant'});
        }),
      ),
      if (_gender != 'male') ...[
        const SizedBox(height: 12),
        Row(
          children: [
            for (final r in _moreRoles) ...[
              Expanded(
                child: SizedBox(
                  height: 52,
                  child: _RoleTile(
                    label: r.$2,
                    icon: r.$3,
                    on: _roles.contains(r.$1),
                    onTap: () => _toggleRole(r.$1),
                  ),
                ),
              ),
              if (r != _moreRoles.last) const SizedBox(width: 10),
            ],
          ],
        ),
      ],
      const SizedBox(height: 16),
      Text(
        'وش يظهر لك من المحتوى الديني؟',
        style: T.label.copyWith(color: c.muted),
      ),
      const SizedBox(height: 8),
      Segmented<bool>(
        values: const [true, false],
        labels: const ['إسلامي', 'بدون'],
        selected: _islamOn,
        onChanged: (v) => setState(() {
          _islamOn = v;
          if (!v) _picked.removeAll({'prayer', 'quran'});
          if (v) {
            for (final id in ['prayer', 'quran']) {
              if (_faith.contains(id)) _picked.add(id);
            }
          }
        }),
      ),
      if (_islamOn) ...[
        const SizedBox(height: 10),
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.7,
          children: [
            for (final f in _faithItems)
              _FaithTile(
                label: f.$2,
                icon: f.$3,
                on: _faith.contains(f.$1),
                onTap: () => _toggleFaith(f.$1),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            'تقدر تغيّرها بعدين من الإعدادات.',
            style: T.micro.copyWith(
              color: c.muted,
              fontWeight: FontWeight.w400,
            ),
          ),
        ),
      ] else
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            'ما نعرض مواقيت الصلاة ولا المواسم الدينية.',
            style: T.micro.copyWith(
              color: c.muted,
              fontWeight: FontWeight.w400,
            ),
          ),
        ),
    ];
  }

  /// نعبّي الاختيارات الأولية حسب الوضع (والمستخدم يقدر يغيّرها).
  void _applyRoles() {
    setState(() {
      if (!_workTouched) {
        _work = _roles.contains('work') ? _Work.fixed : _Work.none;
      }
      for (final i in _interests) {
        if (i.tags.isNotEmpty &&
            i.tags.any(_roles.contains) &&
            !i.notFor.contains(_gender)) {
          _picked.add(i.id);
        }
      }
      // العمر يضبط الافتراضي: تحت 18 بدون ادخار ونوم أبكر، و60+ صحة ومشي.
      if (_age == _ages.first) {
        _picked.remove('save');
        if (!_sleepTouched) _sleep = 22 * 60;
      }
      if (_age == _ages.last || _roles.contains('retired')) {
        _picked.addAll({'health', 'sport'});
      }
      if (!_workTouched && _work == _Work.none) {
        if (_roles.contains('field')) {
          _work = _Work.fixed;
        } else if (_roles.contains('business')) {
          _work = _Work.flexible;
        }
      }
      if (_picked.contains('mother')) {
        _mother ??= MotherConfig(
          stage: _roles.contains('infant') && !_roles.contains('pregnant')
              ? MotherStage.infant
              : MotherStage.pregnant,
        );
      }
      _syncCommitments();
    });
  }

  /// الجامعة والمدرسة: التزام جاهز يظهر تحت المربعات ويتعدّل.
  void _syncCommitments() {
    for (final (role, type) in const [
      ('university', CommitmentType.university),
      ('school', CommitmentType.school),
    ]) {
      final has = _commitments.any((c) => c.type == type);
      if (_roles.contains(role) && !has) {
        _commitments.add(_presetCommitment(type));
      } else if (!_roles.contains(role) && has) {
        _commitments.removeWhere((c) => c.type == type);
      }
    }
  }

  ClassConfig _presetCommitment(CommitmentType t) => ClassConfig(
    title: t.defaultTitle,
    type: t,
    weekdays: workdays(_weekend),
    start: t == CommitmentType.school ? 7 * 60 : 8 * 60,
    end: t == CommitmentType.school ? 13 * 60 + 30 : 12 * 60,
  );

  Widget _commitmentsGroup() {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        Text('التزاماتك', style: T.label.copyWith(color: c.muted)),
        const SizedBox(height: 8),
        SettingsGroup(
          children: [
            for (var k = 0; k < _commitments.length; k++)
              SettingsRow(
                icon: iconFor(_commitments[k].type.icon),
                title: _commitments[k].title,
                subtitle: ruleSummary(_commitments[k]),
                onTap: () async {
                  final cfg = await editRuleConfig(
                    context,
                    _commitments[k],
                    weekend: _weekend,
                  );
                  if (cfg is ClassConfig) {
                    setState(() => _commitments[k] = cfg);
                  }
                },
              ),
            SettingsRow(
              icon: Icons.add,
              title: 'أضف التزامًا',
              subtitle: 'محاضرات، مدرسة، نادي، دورة',
              onTap: () async {
                final cfg = await editRuleConfig(
                  context,
                  _presetCommitment(CommitmentType.other),
                  weekend: _weekend,
                );
                if (cfg is ClassConfig) setState(() => _commitments.add(cfg));
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _dayStep() {
    final c = context.c;
    Widget timeRow(String label, IconData icon, int v, ValueChanged<int> set) =>
        SettingsRow(
          icon: icon,
          title: label,
          trailing: Text(
            fmtTime(v),
            style: T.section.copyWith(color: c.accent, fontSize: 15),
          ),
          onTap: () async {
            final t = await pickTime(context, initial: v, title: label);
            if (t != null) setState(() => set(t));
          },
        );
    return _page(
      title: 'نومك ودوامك',
      subtitle: 'نبني الجدول حولهم. تقدر تتخطى وتغيّره بعدين من ملفك.',
      children: [
        Text('متى تنام وتصحى عادة؟', style: T.label.copyWith(color: c.muted)),
        const SizedBox(height: 8),
        Segmented<SleepPattern>(
          values: SleepPattern.values,
          labels: [for (final v in SleepPattern.values) v.label],
          selected: _pattern,
          onChanged: (v) => setState(() => _pattern = v),
        ),
        if (_pattern == SleepPattern.shift) ...[
          const SizedBox(height: 6),
          Text(
            'اختر «ورديات» تحت وحط ورديتك الليلية، وبعدها نحجز لك 7 ساعات نوم بالنهار.',
            style: T.meta.copyWith(color: c.muted),
          ),
        ],
        if (_pattern == SleepPattern.split) ...[
          const SizedBox(height: 6),
          Text(
            'نخلي فترتين: تصحى 3:00 ص ساعة وترجع تنام. تعدّلها من ملفك.',
            style: T.meta.copyWith(color: c.muted),
          ),
        ],
        const SizedBox(height: 12),
        Text('متى تصحى؟', style: T.label.copyWith(color: c.muted)),
        const SizedBox(height: 8),
        Segmented<bool>(
          values: const [true, false],
          labels: const ['مع الفجر', 'وقت ثابت'],
          selected: _wakeFajr != null,
          onChanged: (v) => setState(() => _wakeFajr = v ? -20 : null),
        ),
        const SizedBox(height: 8),
        SettingsGroup(
          children: [
            if (_wakeFajr case final off?)
              WakeFajrRow(
                offset: off,
                onChanged: (v) => setState(() => _wakeFajr = v),
              )
            else
              timeRow('أصحى', Icons.alarm, _wake, (t) => _wake = t),
            timeRow('أنام', Icons.bedtime_outlined, _sleep, (t) {
              _sleepTouched = true;
              _sleep = t;
            }),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          _wakeFajr != null
              ? 'وقت صحيانك يتحرك مع الفجر في مدينتك كل يوم. في الصيف يبكّر الفجر، فنقترح عليك وقت نوم يكمل لك 7 ساعات.'
              : 'نقترح تنام ${fmtTime((_wake - 7 * 60 - 15) % minutesPerDay)} عشان تكمل 7 ساعات نوم.',
          style: T.meta.copyWith(color: c.muted),
        ),
        const SizedBox(height: 16),
        Text('عندك دوام؟', style: T.label.copyWith(color: c.muted)),
        const SizedBox(height: 8),
        Segmented<_Work>(
          values: _Work.values,
          labels: const ['لا', 'ثابت', 'مرن', 'ورديات'],
          selected: _work,
          onChanged: (w) async {
            setState(() {
              _work = w;
              _workTouched = true;
            });
            if (w == _Work.flexible) {
              final cfg = await editRuleConfig(
                context,
                _flexWork ?? _fixedWork().copyWith(flexible: true),
                weekend: _weekend,
              );
              if (cfg is WorkConfig) setState(() => _flexWork = cfg);
            }
            if (w == _Work.shifts && mounted) {
              final cfg = await editRuleConfig(
                context,
                _shifts ?? _fixedWork(),
                weekend: _weekend,
              );
              if (cfg is WorkConfig) setState(() => _shifts = cfg);
            }
          },
        ),
        const SizedBox(height: 12),
        if (_work == _Work.fixed)
          SettingsGroup(
            children: [
              timeRow(
                'من',
                Icons.work_outline,
                _workFrom,
                (t) => _workFrom = t,
              ),
              timeRow('إلى', Icons.logout, _workTo, (t) => _workTo = t),
              SettingsRow(
                icon: Icons.calendar_today_outlined,
                title: 'الأيام',
                value: fmtWeekdays(_days),
                onTap: () async {
                  var sel = {..._days};
                  final ok = await showModalBottomSheet<bool>(
                    useRootNavigator: true,
                    context: context,
                    builder: (ctx) => StatefulBuilder(
                      builder: (ctx, set) => SafeArea(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SheetHeader('أيام الدوام'),
                              WeekdayPicker(
                                selected: sel,
                                onChanged: (v) => set(() => sel = v),
                              ),
                              const SizedBox(height: 16),
                              PrimaryButton(
                                label: 'تمّ',
                                onPressed: () => Navigator.pop(ctx, true),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                  if (ok == true) setState(() => _workDays = sel);
                },
              ),
            ],
          ),
        if (_work == _Work.flexible && _flexWork != null)
          SettingsGroup(
            children: [
              SettingsRow(
                icon: Icons.work_outline,
                title: 'الدوام المرن',
                subtitle: ruleSummary(_flexWork!),
                onTap: () async {
                  final cfg = await editRuleConfig(
                    context,
                    _flexWork!,
                    weekend: _weekend,
                  );
                  if (cfg is WorkConfig) setState(() => _flexWork = cfg);
                },
              ),
            ],
          ),
        if (_work == _Work.shifts && _shifts != null)
          SettingsGroup(
            children: [
              SettingsRow(
                icon: Icons.work_outline,
                title: 'الورديات',
                subtitle: ruleSummary(_shifts!),
                onTap: () async {
                  final cfg = await editRuleConfig(
                    context,
                    _shifts!,
                    weekend: _weekend,
                  );
                  if (cfg is WorkConfig) setState(() => _shifts = cfg);
                },
              ),
            ],
          ),
        if (_work != _Work.none) ..._commuteGroup(),
      ],
      next: 'التالي',
      onNext: () {
        _workTouched = true;
        _go(3);
      },
    );
  }

  /// «كيف تروح؟» وكم ياخذ الطريق. يدخل الجدول كسطر «الطريق» قبل الدوام وبعده.
  List<Widget> _commuteGroup() {
    final c = context.c;
    return [
      const SizedBox(height: 16),
      Text('كيف تروح؟', style: T.label.copyWith(color: c.muted)),
      const SizedBox(height: 8),
      Segmented<CommuteMode>(
        values: const [
          CommuteMode.drive,
          CommuteMode.ride,
          CommuteMode.walk,
          CommuteMode.none,
        ],
        labels: const ['أسوق', 'راكب', 'مشي', 'من البيت'],
        selected: _commute,
        onChanged: (v) => setState(() => _commute = v),
      ),
      if (_commute != CommuteMode.none) ...[
        const SizedBox(height: 12),
        Text('كم ياخذ الطريق؟', style: T.label.copyWith(color: c.muted)),
        const SizedBox(height: 8),
        Segmented<int>(
          values: const [15, 20, 30, 45],
          labels: [
            for (final m in const [15, 20, 30, 45]) '${nums(m)} د',
          ],
          selected: _commuteMins,
          onChanged: (v) => setState(() => _commuteMins = v),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            _commute == CommuteMode.drive
                ? 'نحط «الطريق» قبل الدوام وبعده، ونقترح شي تسمعه وأنت تسوق.'
                : 'نحط «الطريق» قبل الدوام وبعده، ونقترح شي يناسب وقتك فيه.',
            style: T.meta.copyWith(color: c.muted),
          ),
        ),
      ],
    ];
  }

  WorkConfig _fixedWork() => WorkConfig(
    days: {
      for (final d in _days)
        d: [
          WorkPeriod(
            _workFrom,
            _workTo,
            breakStart: _workTo - _workFrom >= 6 * 60 ? 12 * 60 : null,
            breakEnd: _workTo - _workFrom >= 6 * 60 ? 12 * 60 + 30 : null,
          ),
        ],
    },
  );

  WorkConfig? get _workCfg {
    final w = switch (_work) {
      _Work.none => null,
      _Work.fixed => _fixedWork(),
      _Work.flexible => _flexWork ?? _fixedWork().copyWith(flexible: true),
      _Work.shifts => _shifts,
    };
    if (w == null || _commute == CommuteMode.none) return w;
    return w.copyWith(
      commute: _commute,
      commuteTo: _commuteMins,
      commuteBack: _commuteMins,
    );
  }

  Widget _interestsStep() {
    final c = context.c;
    final all = _interests
        .where((i) => !i.islam || _islam)
        .where((i) => !i.notFor.contains(_gender))
        .toList();
    bool suits(_Interest i) => i.tags.any(_roles.contains);
    // المناسب للوضع أولًا، والباقي تحت «عرض الكل» (لو اختار وضعًا).
    final mine = [...all.where(suits), ...all.where((i) => i.tags.isEmpty)];
    final rest = all.where((i) => i.tags.isNotEmpty && !suits(i)).toList();
    final list = _showAll || _roles.isEmpty ? [...mine, ...rest] : mine;
    return _page(
      title: 'وش تبغى يكون في يومك؟',
      subtitle: _roles.isEmpty
          ? 'اختر ما يهمّك، ونقترح له وقتًا في فراغك.'
          : 'رتّبناها على وضعك. أول 3 تختارها تصير «اللي يهمني» في حلقة إنجازك.',
      children: [
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 1.2,
          children: [
            for (final i in list)
              _InterestTile(
                interest: i,
                on: _picked.contains(i.id),
                onTap: () => _toggleInterest(i),
              ),
          ],
        ),
        if (rest.isNotEmpty && _roles.isNotEmpty)
          Center(
            child: TextButton(
              onPressed: () => setState(() => _showAll = !_showAll),
              child: Text(_showAll ? 'اعرض المقترح فقط' : 'عرض الكل'),
            ),
          ),
      ],
      footer: Center(
        child: Text(
          'اخترت ${nums(_picked.length)} · تقدر تضيف أهدافك الخاصة بعدين',
          style: T.meta.copyWith(color: c.muted),
        ),
      ),
      next: 'التالي',
      onNext: () => _go(5),
    );
  }

  /// «مين تبغى تتواصل معه؟»: خطوة من المسار، وتقدر تتخطاها.
  Widget _peopleStep() {
    final c = context.c;
    final today = Day.fromDateTime(DateTime.now());
    Future<void> add({bool pick = false}) async {
      final p = await showPersonSheet(context, today: today, pickFirst: pick);
      if (p != null && mounted) setState(() => _people.add(p));
    }

    return _page(
      title: 'مين تبغى تتواصل معه؟',
      subtitle:
          'أهلك وأصحابك. نقترح لك اتصال أو رسالة في وقت فاضي، والقرار لك. ما نرسل شي من نفسنا.',
      children: [
        if (_people.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'ابدأ بشخص أو اثنين، مثل أمك وأبوك. تقدر تضيف الباقي من روتيني › التواصل مع الناس.',
              style: T.meta.copyWith(color: c.muted),
            ),
          )
        else
          SettingsGroup(
            children: [
              for (final p in _people)
                ListTile(
                  leading: CircleAvatar(
                    radius: 18,
                    backgroundColor: c.accentSoft,
                    child: Text(
                      p.initial,
                      style: T.section.copyWith(color: c.accent),
                    ),
                  ),
                  title: Text(p.name, style: T.cardTitle),
                  subtitle: Text(
                    nums('${p.relation.label} · ${p.freqLabel}'),
                    style: T.meta.copyWith(color: c.muted),
                  ),
                  trailing: IconButton(
                    tooltip: 'احذف',
                    icon: Icon(Icons.close, size: 18, color: c.muted),
                    onPressed: () => setState(() => _people.remove(p)),
                  ),
                  onTap: () async {
                    final e = await showPersonSheet(
                      context,
                      initial: p,
                      today: today,
                    );
                    if (e == null || !mounted) return;
                    setState(() => _people[_people.indexOf(p)] = e);
                  },
                ),
            ],
          ),
        const SizedBox(height: 12),
        SettingsGroup(
          children: [
            ListTile(
              leading: Icon(Icons.contacts_outlined, color: c.accent),
              title: const Text('اختر من جهات الاتصال'),
              trailing: const EnterChevron(),
              onTap: () => add(pick: true),
            ),
            ListTile(
              leading: Icon(Icons.person_add_alt, color: c.accent),
              title: const Text('اكتب الاسم'),
              trailing: const EnterChevron(),
              onTap: () => add(),
            ),
          ],
        ),
      ],
      footer: _people.isEmpty
          ? null
          : Center(
              child: Text(
                nums('أضفت ${_people.length} · نوزّعهم على الأسبوع بدون زحمة'),
                style: T.meta.copyWith(color: c.muted),
              ),
            ),
      next: 'جهّز جدولي',
      onNext: () => _go(_last),
    );
  }

  Future<void> _toggleInterest(_Interest i) async {
    final on = _picked.contains(i.id);
    // كل بطاقة لها قاعدة وحدة تفتح إعدادها أول ما تتفعّل، مثل صحتي.
    final entry = i.rules.length == 1
        ? libraryEntries.where((e) => e.key == i.rules.first).firstOrNull
        : null;
    if (!on && entry != null) {
      final cfg = await editRuleConfig(
        context,
        _cfg[entry.key] ?? entry.build(),
        weekend: _weekend,
      );
      if (cfg == null || !mounted) return;
      _cfg[entry.key] = cfg;
    }
    if (i.islam) return _toggleFaith(i.id);
    if (on) {
      setState(() => _picked.remove(i.id));
      return;
    }
    // صحتي والحمل والطفل: نفتح إعدادها مباشرة.
    if (i.id == 'health') {
      final cfg = await editRuleConfig(
        context,
        _health ??
            HealthConfig(
              checks: [
                HealthCheck(
                  id: newId().substring(0, 8),
                  kind: HealthCheckKind.glucose,
                  title: HealthCheckKind.glucose.label,
                  times: const [7 * 60, 21 * 60],
                ),
              ],
            ),
      );
      if (cfg is HealthConfig && cfg.checks.isNotEmpty) {
        setState(() {
          _health = cfg;
          _picked.add(i.id);
        });
      }
      return;
    }
    if (i.id == 'mother') {
      final cfg = await editRuleConfig(
        context,
        _mother ??
            MotherConfig(
              stage: _roles.contains('infant') && !_roles.contains('pregnant')
                  ? MotherStage.infant
                  : MotherStage.pregnant,
            ),
      );
      if (cfg is MotherConfig) {
        setState(() {
          _mother = cfg;
          _picked.add(i.id);
        });
      }
      return;
    }
    setState(() => _picked.add(i.id));
  }

  /// «اللي يهمني»: أول 3 إلى 5 عادات اختارها بالترتيب.
  Set<String> _focusKeys(List<Rule> rules) {
    final order = [
      for (final i in _interests)
        if (_picked.contains(i.id)) ...i.rules,
    ];
    final have = {for (final r in rules) r.key};
    return order
        .where(have.contains)
        .where((k) => k != 'prayers' && k != 'reminders' && k != 'savings')
        .where((k) => !k.startsWith('meal:') && !k.startsWith('giving:sadaqa'))
        .take(5)
        .toSet();
  }

  Set<String> get _ruleKeys => {
    ..._meals.where((k) => k.startsWith('meal:')),
    for (final i in _interests)
      if (_picked.contains(i.id) && (!i.islam || _islam)) ...i.rules,
    if (_islam && _faith.contains('adhkar')) 'adhkar',
  };

  /// شكل يوم بكرة من اختياراته (مسودة بدون حفظ). لو تعذّر نرجع null.
  List<PlanItem>? _tomorrow() {
    final co = _country;
    final ci = _city;
    if (co == null || ci == null) return null;
    try {
      final today = Day.fromDateTime(DateTime.now());
      final profile = _profile(co, ci, DateTime.now());
      final calc = TravelAwarePrayers(profile, const []);
      final engine = ScheduleEngine(
        EngineInput(
          profile: profile,
          rules: _rules(today),
          prayers: calc.forDay,
          today: today,
          nowMinute: 0,
        ),
      );
      final plan = engine.day(today.add(1));
      final list =
          plan.items
              .where((i) => !i.companion && i.kind != ItemKind.meal)
              .toList()
            ..sort((a, b) => a.start.compareTo(b.start));
      return list.take(8).toList();
    } catch (_) {
      return null;
    }
  }

  Widget _summaryStep() {
    final c = context.c;
    // نبنيها لما يوصل للصفحة بس، مو مع كل صفحة.
    final items = _step == _last ? _tomorrow() : null;
    return _page(
      title: 'جدولك جاهز',
      subtitle: 'هذا شكل يومك بكرة، وكل شي يتعدّل.',
      children: [
        if (items != null && items.isNotEmpty)
          SettingsGroup(
            children: [
              for (final i in items)
                SettingsRow(
                  icon: iconFor(i.icon),
                  title: i.title,
                  subtitle: i.kind == ItemKind.work || i.end - i.start >= 60
                      ? '${fmtTime(i.start)} – ${fmtTime(i.end % minutesPerDay)}'
                      : fmtTime(i.start),
                ),
            ],
          )
        else
          Text(
            'نجهّز يومك من اختياراتك لما تفتحه.',
            style: T.body.copyWith(color: c.muted),
          ),
        if (CloudController.available) ...[
          const SizedBox(height: 16),
          const _AccountCard(),
        ],
        const SizedBox(height: 12),
        SettingsGroup(
          children: [
            SettingsRow(
              icon: Icons.notifications_outlined,
              title: 'ذكّرني بالمهام',
              subtitle: 'نطلب الإذن بعد ما تشوف جدولك',
              toggle: _remind,
              onToggle: (v) => setState(() => _remind = v),
            ),
          ],
        ),
      ],
      next: 'افتح يومي',
      onNext: _city == null ? null : _finish,
    );
  }

  bool _faithOn(String id) => _islam && _faith.contains(id);

  UserProfile _profile(Country co, City ci, DateTime now) => UserProfile(
    name: '',
    country: co.code,
    city: ci.name,
    lat: ci.lat,
    lng: ci.lng,
    timezone: ci.tz,
    religion: _islam ? Religion.islam : Religion.none,
    calcMethod: co.method,
    wake: _wake,
    sleep: _sleep,
    wakeFajr: _wakeFajr,
    sleepPattern: _pattern,
    joinedAt: now,
    weekend: co.weekend,
    currency: co.currency,
    ageGroup: _age,
    gender: _gender,
    roles: {..._roles},
  );

  List<Rule> _rules(Day today) {
    final keys = _ruleKeys;
    final work = _workCfg;
    return <Rule>[
      for (final e in libraryEntries)
        if (keys.contains(e.key) && (!e.islamOnly || _islam))
          Rule(
            id: newId(),
            key: e.key,
            validFrom: today,
            config: _cfg[e.key] ?? e.build(),
          ),
      if (work != null)
        Rule(id: newId(), key: 'work', validFrom: today, config: work),
      for (final cm in _commitments)
        Rule(
          id: newId(),
          key: 'class:${newId().substring(0, 8)}',
          validFrom: today,
          config: cm,
        ),
      if (_picked.contains('health') && _health != null)
        Rule(id: newId(), key: 'health', validFrom: today, config: _health!),
      if (_picked.contains('mother') && _mother != null)
        Rule(id: newId(), key: 'mother', validFrom: today, config: _mother!),
    ];
  }

  Future<void> _finish() async {
    setState(() => _generating = true);
    final now = DateTime.now();
    final today = Day.fromDateTime(now);
    final co = _country!;
    final ci = _city!;
    final profile = _profile(co, ci, now);
    final rules = _rules(today);
    final people = _wantsPeople || _people.isNotEmpty;
    final family = _picked.contains('family');
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    if (!mounted) return;
    // إذن التنبيهات نطلبه في يومي بعد ما يشوف جدوله، مع جملة توضح ليش.
    // «لا» هنا = ما نعرض بطاقة الطلب.
    if (!_remind) {
      await ref.read(appDataProvider.notifier).setMeta(notifAskedKey, 'off');
    }
    await ref
        .read(appDataProvider.notifier)
        .completeOnboarding(
          profile,
          rules,
          contacts: ContactsConfig(enabled: people).withOuting(
            defaultOutings
                .firstWhere((o) => o.kind == OutingKind.family)
                .copyWith(enabled: family),
          ),
          settings: ref
              .read(appDataProvider)
              .settings
              .copyWith(
                eveningReview: true,
                fridaySheet: _faithOn('friday'),
                // أول اختياراته (غير الصلاة والوجبات) هي حلقة الإنجاز.
                focus: _focusKeys(rules),
                fontSize: _age == _ages.last ? FontSize.large : null,
              ),
        );
    if (_islam && !_faith.contains('ramadan')) {
      // «بدون رمضان»: جدولك يبقى كما هو في رمضان هالسنة واللي بعدها.
      final y = HijriDay.of(today).year;
      await ref.read(appDataProvider.notifier).answerRamadan(y, false);
      await ref.read(appDataProvider.notifier).answerRamadan(y + 1, false);
    }
    final ctrl = ref.read(appDataProvider.notifier);
    for (final p in _people) {
      await ctrl.savePerson(p);
    }
    // «فيه عادة تبغى تتركها؟» تطلع كبطاقة في «يومي» بعد أول يوم.
    await ctrl.setMeta('quit.invite', 'from:${today.add(1).key}');
    await ctrl.setMeta('snack.enabled', _meals.contains('snack') ? '1' : '0');
    // ترحيب مرة وحدة أول ما يفتح يومي.
    await ctrl.setMeta(welcomePendingKey, '1');
    if (mounted) context.go('/day');
  }
}

class _Generating extends StatefulWidget {
  const _Generating({
    required this.city,
    required this.country,
    required this.islam,
  });
  final String city;
  final String country;
  final bool islam;
  @override
  State<_Generating> createState() => _GeneratingState();
}

class _GeneratingState extends State<_Generating> {
  int _shown = 0;
  Timer? _t;
  late final _lines = [
    if (widget.islam) 'أوقات الصلاة في ${widget.city}',
    'الإجازات الأسبوعية في ${widget.country}',
    'الدوام والاستراحة والمواعيد الثابتة',
    'توزيع العادات على أوقاتك الفاضية',
    'التنبيهات من جدولك نفسه',
  ];

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(milliseconds: 320), (_) {
      if (_shown < _lines.length) setState(() => _shown++);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Stack(
      children: [
        const Positioned.fill(child: AmbientBackground()),
        Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Center(child: LogoLoader(size: 72)),
              const SizedBox(height: 24),
              const Text('نحوّل روتينك إلى جدول', style: T.onboardTitle),
              const SizedBox(height: 6),
              Text(
                'نجهز الأيام الجاية بالتفصيل، والأبعد يتولد تلقائيًا من روتينك.',
                style: T.body.copyWith(color: c.muted),
              ),
              const SizedBox(height: 24),
              for (var i = 0; i < _lines.length; i++)
                AnimatedOpacity(
                  opacity: i < _shown ? 1 : .25,
                  duration: const Duration(milliseconds: 250),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Icon(
                          i < _shown
                              ? Icons.check_circle
                              : Icons.circle_outlined,
                          size: 20,
                          color: i < _shown ? c.good : c.line,
                        ),
                        const SizedBox(width: 10),
                        Text(_lines[i], style: T.body),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 20),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 2100),
                  builder: (_, v, _) => LinearProgressIndicator(
                    value: v,
                    minHeight: 6,
                    color: c.accent,
                    backgroundColor: c.sunk,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// مربع كبير مثل الإضافات: أيقونة، اسم، وصف قصير، وعلامة التفعيل في الزاوية.
class _InterestTile extends StatelessWidget {
  const _InterestTile({
    required this.interest,
    required this.on,
    required this.onTap,
  });
  final _Interest interest;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      selected: on,
      label: interest.label,
      excludeSemantics: true,
      child: Material(
        color: on ? c.accentSoft : c.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(R.lg),
          side: BorderSide(color: on ? c.accent : c.line, width: on ? 1.5 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: on ? c.accent : c.sunk,
                        borderRadius: BorderRadius.circular(R.md),
                      ),
                      child: Icon(
                        interest.icon,
                        size: 26,
                        color: on ? c.onAccent : c.ink2,
                      ),
                    ),
                    const Spacer(),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: on ? c.accent : Colors.transparent,
                        border: Border.all(
                          color: on ? c.accent : c.lineStrong,
                          width: 1.5,
                        ),
                      ),
                      child: on
                          ? Icon(Icons.check, size: 15, color: c.onAccent)
                          : null,
                    ),
                  ],
                ),
                const Spacer(),
                Text(
                  interest.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.cardTitle.copyWith(fontSize: 15),
                ),
                const SizedBox(height: 2),
                Text(
                  interest.desc,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.meta.copyWith(color: c.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// أيقونة فوق واسم تحت: يكفي الاسم كاملًا حتى في ثلاث أعمدة على جوال صغير.
class _FaithTile extends StatelessWidget {
  const _FaithTile({
    required this.label,
    required this.icon,
    required this.on,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      selected: on,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: on ? c.accentSoft : c.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(R.md),
          side: BorderSide(color: on ? c.accent : c.line, width: on ? 1.5 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 22, color: on ? c.accent : c.muted),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: T.label.copyWith(
                      fontSize: 13.5,
                      color: on ? c.ink : c.muted,
                    ),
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

class _RoleTile extends StatelessWidget {
  const _RoleTile({
    required this.label,
    required this.icon,
    required this.on,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      selected: on,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: on ? c.accentSoft : c.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(R.md),
          side: BorderSide(color: on ? c.accent : c.line, width: on ? 1.5 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Icon(icon, size: 22, color: on ? c.accent : c.ink2),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.label.copyWith(fontSize: 14),
                  ),
                ),
                if (on) Icon(Icons.check_circle, size: 18, color: c.accent),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// «عندي حساب» في الترحيب، و«احفظ جدولك» في آخر صفحة: أزرار ظاهرة مو رابط.
class _AccountCard extends ConsumerStatefulWidget {
  const _AccountCard({this.restore = false});

  /// الترحيب: نرجّع البيانات، ولو لقيناها يفتح «يومي» على طول.
  final bool restore;

  @override
  ConsumerState<_AccountCard> createState() => _AccountCardState();
}

class _AccountCardState extends ConsumerState<_AccountCard> {
  bool _later = false;
  bool _busy = false;

  Future<void> _go(
    Future<void> Function(BuildContext, WidgetRef, {bool restore, bool pop})
    signIn,
  ) async {
    setState(() => _busy = true);
    try {
      await signIn(context, ref, restore: widget.restore, pop: false);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final cloud = ref.watch(cloudProvider);
    if (cloud.signedIn) {
      return SettingsGroup(
        children: [
          SettingsRow(
            icon: Icons.cloud_done_outlined,
            title: widget.restore
                ? 'دخلت بحسابك، كمّل الأسئلة'
                : 'جدولك ينحفظ في حسابك',
            subtitle: accountBadge(cloud),
          ),
        ],
      );
    }
    if (_later) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(R.lg),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                widget.restore
                    ? Icons.cloud_sync_outlined
                    : Icons.cloud_upload_outlined,
                size: 22,
                color: c.accent,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.restore
                          ? 'عندي حساب، رجّع جدولي'
                          : 'احفظ جدولك في حسابك',
                      style: T.cardTitle.copyWith(fontSize: 15),
                    ),
                    if (!widget.restore)
                      Text(
                        'يرجع لك لو غيّرت جوالك. اختياري.',
                        style: T.meta.copyWith(color: c.muted),
                      ),
                  ],
                ),
              ),
              if (_busy) const LogoLoader(size: 20),
            ],
          ),
          const SizedBox(height: 12),
          if (Platform.isIOS) ...[
            PillButton(
              label: 'تابع مع Apple',
              icon: Icons.apple,
              soft: true,
              expand: true,
              onPressed: _busy ? null : () => _go(AccountPage.signInApple),
            ),
            const SizedBox(height: 8),
          ],
          PillButton(
            label: 'تابع مع Google',
            icon: Icons.g_mobiledata,
            soft: true,
            expand: true,
            onPressed: _busy ? null : () => _go(AccountPage.signInGoogle),
          ),
          const SizedBox(height: 8),
          PillButton(
            label: 'تابع بالإيميل',
            icon: Icons.mail_outline,
            soft: true,
            expand: true,
            onPressed: _busy ? null : () => _go(AccountPage.signInEmail),
          ),
          if (!widget.restore)
            TextButton(
              onPressed: () => setState(() => _later = true),
              child: Text('لاحقًا', style: T.label.copyWith(color: c.muted)),
            ),
        ],
      ),
    );
  }
}
