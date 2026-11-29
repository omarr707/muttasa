import 'contacts.dart';
import 'day.dart';
import 'engine.dart';
import 'goals.dart';
import 'progress.dart';
import 'quit.dart';
import 'records.dart';

/// وسام لإنجاز حقيقي. ما ينسحب، والمتكرر يزيد عدّه (×2، ×3).
class Medal {
  const Medal({
    required this.key,
    required this.title,
    required this.desc,
    required this.icon,
    required this.tone,
    required this.earned,
    this.note,
  });
  final String key;
  final String title;
  final String desc;

  /// اسم أيقونة: home، verified، shield، flag، people، calendar.
  final String icon;

  /// good / amber / accent.
  final String tone;

  /// تواريخ كل مرة أخذته، الأحدث أولًا.
  final List<Day> earned;
  final String? note;

  int get count => earned.length;
}

/// وسام قريب: كم باقي عليه.
class MedalNext {
  const MedalNext({
    required this.title,
    required this.label,
    required this.ratio,
    required this.icon,
  });
  final String title;
  final String label;
  final double ratio;
  final String icon;
}

class MedalReport {
  const MedalReport(this.earned, this.next);
  final List<Medal> earned;

  /// أقرب وسامين فقط، عشان ما تصير قائمة مهام ثانية.
  final List<MedalNext> next;
}

/// مراحل خطة ترك العادة.
const quitMilestones = [7, 30, 60, 90];

/// يحسب الأوسمة من السجلات حتى [today]. بدون نقاط ولا ترتيب، ولا أوسمة عبادة.
MedalReport badgesFor(
  ScheduleEngine e, {
  required List<Person> people,
  required List<Goal> goals,
  required List<QuitPlan> quits,
  required Day today,
}) {
  final earned = <Medal>[];
  final next = <MedalNext>[];
  final join = e.input.profile.joinDay;
  final logs = e.input.logs.values;
  // نبدأ من الانضمام، بحد أقصى سنة للخلف.
  final from = join.isBefore(today.add(-365)) ? today.add(-365) : join;

  // 1) بار بوالديه: زيارة للوالدين 4 أسابيع ورا بعض.
  final parents = {
    for (final p in people)
      if (p.relation == Relation.parent) p.itemKey,
  };
  if (parents.isNotEmpty) {
    final visitWeeks = <Day>{};
    for (final l in logs) {
      if (!parents.contains(l.itemKey) || l.status != ItemStatus.done) continue;
      if (l.date.isBefore(from) || l.date.isAfter(today)) continue;
      final it = e.day(l.date).byKey(l.itemKey);
      if (it?.icon == 'visit') visitWeeks.add(l.date.weekStart);
    }
    final got = <Day>[];
    var run = 0;
    for (var w = from.weekStart; !w.isAfter(today.weekStart); w = w.add(7)) {
      final current = w == today.weekStart;
      if (visitWeeks.contains(w)) {
        run++;
        if (run == 4) {
          got.add(w.add(6).isAfter(today) ? today : w.add(6));
          run = 0;
        }
      } else if (!current) {
        run = 0;
      }
    }
    if (got.isNotEmpty) {
      earned.add(
        Medal(
          key: 'parents',
          title: 'بار بوالديه',
          desc: 'زرت والديك 4 أسابيع ورا بعض',
          icon: 'home',
          tone: 'good',
          earned: got.reversed.toList(),
        ),
      );
    }
    next.add(
      MedalNext(
        title: 'بار بوالديه',
        label: '$run من 4 أسابيع',
        ratio: run / 4,
        icon: 'home',
      ),
    );
  }

  // 2) أسبوع مرتب: التزام فوق 70% في أسبوع كامل منتهي.
  final weeks = <Day>[];
  for (var w = from.weekStart; w.add(6).isBefore(today); w = w.add(7)) {
    final p = weekProgress(e, w);
    if (p.total > 0 && p.ratio >= .7) weeks.add(w.add(6));
  }
  if (weeks.isNotEmpty) {
    earned.add(
      Medal(
        key: 'week70',
        title: 'أسبوع مرتب',
        desc: 'التزامك فوق 70% في أسبوع كامل',
        icon: 'verified',
        tone: 'accent',
        earned: weeks.reversed.toList(),
      ),
    );
  }

  // 3) شهر فوق 80%.
  Progress monthProgress(int y, int m, Day until) {
    var p = Progress.zero;
    for (var d = Day(y, m, 1); d.month == m && !d.isAfter(until); d = d.next) {
      if (d.isBefore(join)) continue;
      p = p + dayProgress(e.day(d));
    }
    return p;
  }

  final months = <Day>[];
  for (
    var m = Day(from.year, from.month, 1);
    m.isBefore(Day(today.year, today.month, 1));
    m = Day(
      m.month == 12 ? m.year + 1 : m.year,
      m.month == 12 ? 1 : m.month + 1,
      1,
    )
  ) {
    final last = Day(
      m.month == 12 ? m.year + 1 : m.year,
      m.month == 12 ? 1 : m.month + 1,
      1,
    ).prev;
    final p = monthProgress(m.year, m.month, last);
    if (p.total > 0 && p.ratio >= .8) months.add(last);
  }
  if (months.isNotEmpty) {
    earned.add(
      Medal(
        key: 'month80',
        title: 'شهر ملتزم',
        desc: 'التزامك فوق 80% في شهر كامل',
        icon: 'calendar',
        tone: 'good',
        earned: months.reversed.toList(),
      ),
    );
  }
  final cur = monthProgress(today.year, today.month, today);
  final monthEnd = Day(
    today.month == 12 ? today.year + 1 : today.year,
    today.month == 12 ? 1 : today.month + 1,
    1,
  ).prev;
  final left = monthEnd.difference(today);
  if (cur.total > 0) {
    next.add(
      MedalNext(
        title: 'شهر فوق 80%',
        label: cur.ratio >= .8
            ? 'أنت فوقها · باقي $left يوم'
            : 'الحين ${cur.percent}%',
        ratio: cur.ratio >= .8
            ? (today.day / monthEnd.day).clamp(0, 1).toDouble()
            : (cur.ratio / .8).clamp(0, 1).toDouble(),
        icon: 'calendar',
      ),
    );
  }

  // 4) واصل: تواصلت مع 10 أشخاص مختلفين في شهر.
  final byMonth = <String, Set<String>>{};
  for (final l in logs) {
    if (!l.itemKey.startsWith('contact:') || l.status != ItemStatus.done) {
      continue;
    }
    if (l.date.isBefore(from) || l.date.isAfter(today)) continue;
    (byMonth['${l.date.year}-${l.date.month}'] ??= {}).add(l.itemKey);
  }
  final reached = <Day>[];
  for (final e2 in byMonth.entries) {
    if (e2.value.length < 10) continue;
    final parts = e2.key.split('-');
    final y = int.parse(parts[0]), m = int.parse(parts[1]);
    final end = Day(m == 12 ? y + 1 : y, m == 12 ? 1 : m + 1, 1).prev;
    reached.add(end.isAfter(today) ? today : end);
  }
  reached.sort((a, b) => b.compareTo(a));
  if (reached.isNotEmpty) {
    earned.add(
      Medal(
        key: 'people10',
        title: 'واصل',
        desc: 'تواصلت مع 10 أشخاص في شهر',
        icon: 'people',
        tone: 'good',
        earned: reached,
      ),
    );
  }
  final thisMonth = byMonth['${today.year}-${today.month}']?.length ?? 0;
  if (people.length >= 3 && thisMonth < 10) {
    next.add(
      MedalNext(
        title: 'واصل',
        label: '$thisMonth من 10 أشخاص هالشهر',
        ratio: thisMonth / 10,
        icon: 'people',
      ),
    );
  }

  // 5) أنهيت هدفًا: كل هدف تحقق وسام لحاله.
  for (final g in goals) {
    if (e.goalStatus(g).state != GoalState.achieved) continue;
    earned.add(
      Medal(
        key: 'goal:${g.id}',
        title: 'أنهيت هدفًا',
        desc: g.title,
        icon: 'flag',
        tone: 'accent',
        earned: [g.due != null && g.due!.isBefore(today) ? g.due! : today],
        note: 'هدف أنت حددته في أهدافي.',
      ),
    );
  }

  // 6) خطة ترك العادة: 7 و30 و60 و90 يوم. الخاصة باسم محايد «خطتي».
  for (final q in quits) {
    final pr = quitProgress(q, e.input.logs, today);
    final name = q.isPrivate ? 'خطتي' : q.title;
    final got = [
      for (final m in quitMilestones)
        if (pr.bestStreak >= m) m,
    ];
    if (got.isNotEmpty) {
      earned.add(
        Medal(
          key: 'quit:${q.id}',
          title: name,
          desc: '${got.last} يومًا على خطتك',
          icon: 'shield',
          tone: 'amber',
          earned: [for (var i = 0; i < got.length; i++) today],
          note: q.isPrivate
              ? 'الاسم محايد، والتفاصيل داخل أهدافي.'
              : 'وصلت ${got.join(' و')} يوم.',
        ),
      );
    }
    final goal = quitMilestones.where((m) => m > pr.currentStreak).firstOrNull;
    if (goal != null) {
      next.add(
        MedalNext(
          title: '$name $goal يوم',
          label: '${pr.currentStreak} من $goal',
          ratio: pr.currentStreak / goal,
          icon: 'shield',
        ),
      );
    }
  }

  next.sort((a, b) => b.ratio.compareTo(a.ratio));
  return MedalReport(earned, next.where((n) => n.ratio < 1).take(2).toList());
}
