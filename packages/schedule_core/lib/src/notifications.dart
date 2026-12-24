import 'day.dart';
import 'engine.dart';
import 'format.dart';
import 'goals.dart';
import 'motivation.dart';
import 'moves.dart';
import 'plan.dart';
import 'profile.dart';
import 'records.dart';
import 'rules.dart';

/// تنبيه واحد مخطط.
class PlannedNotification {
  const PlannedNotification({
    required this.id,
    required this.date,
    required this.minute,
    required this.kind,
    required this.itemKey,
    required this.title,
    required this.body,
    this.actionable = false,
    this.contact = false,
    this.suggestion = false,
    this.med = false,
    this.sound,
    this.important = false,
  });

  /// تنبيه دواء: أزرار «أخذته» و«بعد 10 د»، وما يسقط بالحد ولا الهدوء.
  final bool med;

  /// ملف صوت (بدون امتداد)، أو null للافتراضي.
  final String? sound;

  /// ما يسكت مع النوم المؤقت والقيلولة.
  final bool important;

  /// اقتراح أو عبارة: أول ما يسقط إذا تعدّى الحد اليومي.
  final bool suggestion;

  /// مشتق من (date, itemKey)، فالتحديث يستبدل ولا يكرّر.
  final int id;
  final Day date;

  /// دقيقة الإرسال من منتصف ليل [date] (قد تكون سالبة لليوم السابق).
  final int minute;
  final NotifyKind kind;
  final String itemKey;
  final String title;
  final String body;

  /// أزرار «تمت» و«أجّل ساعة» داخل التنبيه.
  final bool actionable;

  /// تواصل مع شخص: يضيف زر «اتصل».
  final bool contact;

  DateTime get when =>
      DateTime(date.year, date.month, date.day).add(Duration(minutes: minute));
}

class DroppedNotification {
  const DroppedNotification(this.title, this.minute, this.reason);
  final String title;
  final int minute;
  final String reason;
}

class NotificationPlan {
  const NotificationPlan(this.send, this.dropped);
  final List<PlannedNotification> send;
  final List<DroppedNotification> dropped;
}

/// معرّف ثابت 31 بت من (date, itemKey) بـ FNV-1a.
int notificationId(Day date, String itemKey) {
  var h = 0x811c9dc5;
  for (final c in '${date.key}|$itemKey'.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h & 0x7fffffff;
}

NotifyKind? _kindFor(PlanItem i) {
  if (i.partner) return null; // مشوار الشريك للعلم فقط.
  switch (i.kind) {
    case ItemKind.prayer:
      return NotifyKind.prayer;
    case ItemKind.kid:
    case ItemKind.klass:
    case ItemKind.event:
    case ItemKind.period:
      return NotifyKind.appointments;
    case ItemKind.task:
      return i.fixed ? NotifyKind.appointments : NotifyKind.routine;
    case ItemKind.adhkar:
    case ItemKind.quran:
    case ItemKind.habit:
    case ItemKind.meal:
    case ItemKind.contact:
    case ItemKind.savings:
      return NotifyKind.routine;
    case ItemKind.work:
      return null; // لا تنبيه للدوام والنوم.
  }
}

bool _inQuiet(int minute, AppSettings s) {
  final m = minute % minutesPerDay;
  if (s.quietStart == s.quietEnd) return false;
  if (s.quietStart < s.quietEnd) return m >= s.quietStart && m < s.quietEnd;
  return m >= s.quietStart || m < s.quietEnd;
}

/// NotificationPlanner: يأخذ خطة اليوم والإعدادات ويرجع ما يُرسل وما أُسقط مع السبب.
/// الأنواع بالأولوية: الصلاة، المواعيد، الروتين، الماء. الصلاة فوق القاعدتين.
NotificationPlan planNotifications(
  DayPlan plan,
  AppSettings s, {
  required Day today,
  required int now,
  List<PlannedNotification> extra = const [],
}) {
  final candidates = <PlannedNotification>[
    for (final x in extra)
      if (!(plan.date == today && x.minute <= now)) x,
  ];
  final dropped = <DroppedNotification>[];
  final d = plan.date;
  final isToday = d == today;
  for (final i in plan.items) {
    final kind = _kindFor(i);
    if (kind == null) continue;
    if (i.status != ItemStatus.pending) {
      continue; // لا تنبيه لمنجز أو مؤجل أو مستثنى.
    }
    if (!s.notifyEnabled.contains(kind)) continue;
    final at = kind == NotifyKind.prayer ? i.start : i.start - s.leadMinutes;
    if (isToday && at <= now) continue;
    final body = kind == NotifyKind.prayer
        ? 'حان وقت ${i.title.replaceFirst('صلاة ', '')} · ${fmtTime(i.start)}'
        : '${fmtRange(i.start, i.end)}${i.subtitle == null || i.subtitle!.isEmpty ? '' : ' · ${i.subtitle}'}';
    candidates.add(
      PlannedNotification(
        id: notificationId(d, i.key),
        date: d,
        minute: at,
        kind: kind,
        itemKey: i.key,
        title: kind == NotifyKind.prayer
            ? i.title
            : (s.leadMinutes > 0
                  ? 'بعد ${fmtDuration(s.leadMinutes)}: ${i.title}'
                  : i.title),
        body: body,
        // تنبيه فقط (الصلوات والوجبات افتراضيًا): بدون «تمّ».
        actionable:
            i.counted &&
            (i.track == TrackMode.confirm || i.track == TrackMode.autocount),
        contact: i.kind == ItemKind.contact && i.personId != null,
        suggestion: i.isExtra || i.key.startsWith('outing:'),
      ),
    );
  }
  // الترفيه: تنبيه هادي لما يخلص الوقت اللي حددته.
  if (s.notifyEnabled.contains(NotifyKind.routine)) {
    for (final i in plan.items.where(
      (i) => i.category == 'fun' && i.status == ItemStatus.pending,
    )) {
      if (isToday && i.end <= now) continue;
      candidates.add(
        PlannedNotification(
          id: notificationId(d, '${i.key}#end'),
          date: d,
          minute: i.end,
          kind: NotifyKind.routine,
          itemKey: i.key,
          title: 'خلص وقت ${i.title}',
          body: '${fmtDuration(i.duration)} كاملة. استمتعت؟',
          actionable: true,
        ),
      );
    }
  }
  if (s.notifyEnabled.contains(NotifyKind.water)) {
    for (final l in plan.lines.where(
      (l) => l.kind == LineKind.water && !l.done,
    )) {
      if (isToday && l.minute <= now) continue;
      candidates.add(
        PlannedNotification(
          id: notificationId(d, l.key),
          date: d,
          minute: l.minute,
          kind: NotifyKind.water,
          itemKey: l.key,
          title: g('اشرب ماء', 'اشربي ماء'),
          body: 'كوب ماء الحين؟',
        ),
      );
    }
  }
  // الحركة والتنفّس والرضعات: تنبيهات روتين خفيفة.
  if (s.notifyEnabled.contains(NotifyKind.routine)) {
    for (final l in plan.lines.where(
      (l) =>
          !l.done &&
          (l.kind == LineKind.stand ||
              l.kind == LineKind.breathe ||
              l.kind == LineKind.custom),
    )) {
      if (isToday && l.minute <= now) continue;
      candidates.add(
        PlannedNotification(
          id: notificationId(d, l.key),
          date: d,
          minute: l.minute,
          kind: NotifyKind.routine,
          itemKey: l.key,
          title: l.title,
          body: switch (l.kind) {
            _ when l.key == 'journal' => 'وش أبرز شي صار لك اليوم؟',
            _ when l.key == 'fast:open' => 'نافذة الأكل بدأت. بالعافية',
            _ when l.key == 'fast:start' =>
              'من الحين لين أول وجبة بكرة. الماء عادي',
            _ when l.key == 'fast:close' => 'آخر وجبة قبل ما يبدأ الصيام',
            _ when l.key == 'work:leave' => 'باقي ربع ساعة على نهاية دوامك',
            _ when isTomorrowLine(l.key) =>
              (l.subtitle ?? '').isEmpty
                  ? g('جهّز له من الليلة', 'جهّزي له من الليلة')
                  : l.subtitle!,
            LineKind.stand when l.subtitle?.startsWith('مكتبية') ?? false =>
              '${g('دقيقتين وأنت على مكتبك', 'دقيقتين وأنتِ على مكتبك')}: ${MoveTheme.fromLine(l.subtitle)?.label ?? 'حركة خفيفة'}',
            LineKind.stand =>
              'دقيقتين حركة: ${MoveTheme.fromLine(l.subtitle)?.label ?? 'خفيفة'}',
            LineKind.breathe => 'دقيقة شهيق وزفير تريّحك',
            _ => g('سجّلها بلمسة', 'سجّليها بلمسة'),
          },
        ),
      );
    }
  }
  // الطريق: «اطلع الحين عشان توصل» على وقت الطلعة للدوام.
  if (s.notifyEnabled.contains(NotifyKind.routine)) {
    for (final l in plan.lines.where(
      (l) =>
          l.kind == LineKind.commute &&
          !l.done &&
          l.key.startsWith('commute:to:'),
    )) {
      if (isToday && l.minute <= now) continue;
      final mins = int.tryParse(l.subtitle ?? '') ?? 0;
      candidates.add(
        PlannedNotification(
          id: notificationId(d, l.key),
          date: d,
          minute: l.minute,
          kind: NotifyKind.routine,
          itemKey: l.key,
          title: g('اطلع الحين عشان توصل', 'اطلعي الحين عشان توصلين'),
          body:
              'الدوام ${fmtTime(l.minute + mins)}، والطريق ${fmtDuration(mins)}',
        ),
      );
    }
  }
  if (s.eveningReview && plan.bedtime < minutesPerDay) {
    final at = plan.bedtime - 30;
    if (!isToday || at > now) {
      candidates.add(
        PlannedNotification(
          id: notificationId(d, 'review'),
          date: d,
          minute: at,
          kind: NotifyKind.routine,
          itemKey: 'review',
          title: g('راجع يومك', 'راجعي يومك'),
          body: g('سجّل اللي سويته قبل تنام', 'سجّلي اللي سويتيه قبل تنامين'),
        ),
      );
    }
  }

  // الأدوية: تذكير في وقته، وواحد ثاني بعد 10 د إذا طلبته وما سجّلت.
  final meds = <PlannedNotification>[];
  for (final l in plan.lines.where(
    (l) => l.kind == LineKind.med && !l.done && !l.skipped,
  )) {
    final again = l.renag;
    for (final (m, k, t) in [
      (l.minute, l.key, false),
      if (again) (l.minute + 10, '${l.key}#again', true),
    ]) {
      if (isToday && m <= now) continue;
      final hide = l.hideName;
      meds.add(
        PlannedNotification(
          id: notificationId(d, k),
          date: d,
          minute: m,
          kind: NotifyKind.appointments,
          itemKey: l.key,
          title: t
              ? g('ما سجّلت دواءك', 'ما سجّلتي دواءك')
              : (hide ? 'وقت دوائك' : 'وقت ${l.title}'),
          body: t
              ? (hide
                    ? 'نذكّرك مرة ثانية بس'
                    : '${l.title} · نذكّرك مرة ثانية بس')
              : (l.subtitle ?? g('سجّله بلمسة', 'سجّليه بلمسة')),
          actionable: true,
          med: true,
          sound: l.sound,
          important: l.important,
        ),
      );
    }
  }

  final prayers = candidates.where((c) => c.kind == NotifyKind.prayer).toList();
  final others = <PlannedNotification>[];
  for (final c in candidates.where((c) => c.kind != NotifyKind.prayer)) {
    // التدوين يجي قبل النوم، فما يمنعه وقت الهدوء.
    if (_inQuiet(c.minute, s) && c.itemKey != 'journal') {
      dropped.add(DroppedNotification(c.title, c.minute, 'في أوقات الهدوء'));
    } else {
      others.add(c);
    }
  }
  // الحد اليومي: الزائد يُسقط بحسب الأولوية ثم الوقت.
  // الترتيب: المواعيد، الروتين، الماء، ثم العبارات والاقتراحات (تسقط أولًا).
  int rank(PlannedNotification n) =>
      n.suggestion ? NotifyKind.suggestions.index : n.kind.index;
  others.sort(
    (a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : a.minute - b.minute,
  );
  final kept = others.take(s.dailyCap).toList();
  for (final c in others.skip(s.dailyCap)) {
    dropped.add(
      DroppedNotification(
        c.title,
        c.minute,
        'تجاوز الحد اليومي (${s.dailyCap})',
      ),
    );
  }
  final send = [...prayers, ...meds, ...kept]
    ..sort((a, b) => a.minute - b.minute);
  dropped.sort((a, b) => a.minute - b.minute);
  return NotificationPlan(send, dropped);
}

/// تنبيه العبارة التحفيزية ليوم [d] (null إذا مو يومها أو مقفلة).
PlannedNotification? phraseNotification(
  ScheduleEngine e,
  MotivationSettings m,
  Day d, {
  List<Goal> goals = const [],
}) {
  if (!m.enabled || !phraseDue(d, m.freq)) return null;
  final mood = d == e.input.today
      ? moodFor(e, d, goals: goals)
      : (d == d.weekStart ? PhraseMood.weekStart : PhraseMood.steady);
  return PlannedNotification(
    id: notificationId(d, 'phrase'),
    date: d,
    minute: m.minute,
    kind: NotifyKind.suggestions,
    itemKey: 'phrase',
    title: 'مُتَّسَع',
    body: phraseFor(mood, d),
    suggestion: true,
  );
}
