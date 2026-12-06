import 'package:schedule_core/schedule_core.dart';

String recurrenceLabel(Recurrence r) => nums(_recurrenceLabel(r));

String _recurrenceLabel(Recurrence r) => switch (r) {
  Daily() => 'كل يوم',
  Weekdays(:final days) => fmtWeekdays(days),
  TimesPerWeek(:final n) =>
    n == 1 ? 'مرة بالأسبوع' : (n == 2 ? 'مرتين بالأسبوع' : '$n مرات بالأسبوع'),
  Once(:final date) => 'مرة ${date.day}/${date.month}',
  EveryWeeks(:final n, :final weekday) =>
    n == 4
        ? 'مرة بالشهر · ${arabicWeekdays[weekday]}'
        : 'كل $n أسبوع · ${arabicWeekdays[weekday]}',
};

String trackLabel(TrackMode t) => switch (t) {
  TrackMode.confirm => 'تأكيد سريع',
  TrackMode.start => 'تبدأ بزر «ابدأ»',
  TrackMode.autocount => 'تُحسب ما لم أستثنها',
  TrackMode.auto => 'بدون تسجيل',
  TrackMode.quick => 'نقرة واحدة',
};

String ruleTitle(RuleConfig c) => switch (c) {
  PrayersConfig() => 'الصلوات',
  AdhkarConfig() => 'أذكار الصباح والمساء',
  FlexConfig(:final title) => title,
  WorkConfig(:final title) => title,
  KidConfig(:final child) => 'توصيل واستلام $child',
  ClassConfig(:final title) => title,
  RemindersConfig() => 'الماء والحركة والتنفّس',
  SavingsConfig() => 'الادخار',
  HealthConfig() => 'صحتي',
  MotherConfig() => 'الحمل والطفل',
  FastingConfig() => 'الصيام المتقطع',
  MedsConfig() => 'أدويتي',
};

String ruleIcon(RuleConfig c) => switch (c) {
  PrayersConfig() => 'prayer',
  AdhkarConfig() => 'sun',
  FlexConfig(:final icon) => icon,
  WorkConfig() => 'work',
  KidConfig() => 'kid',
  ClassConfig(:final type) => type.icon,
  RemindersConfig() => 'water',
  SavingsConfig() => 'coin',
  HealthConfig() => 'health',
  MotherConfig(:final stage) =>
    stage == MotherStage.pregnant ? 'pregnant' : 'baby',
  FastingConfig() => 'fast',
  MedsConfig() => 'pill',
};

String ruleSummary(RuleConfig c, {String city = ''}) =>
    nums(_ruleSummary(c, city: city));

String _ruleSummary(RuleConfig c, {String city = ''}) {
  switch (c) {
    case PrayersConfig(:final sunnah):
      return [
        'حسب مواقيت $city',
        if (sunnah.isNotEmpty) 'مع السنن الرواتب' else 'الجمعة في وقتها',
      ].join(' · ');
    case AdhkarConfig(:final morning, :final evening, :final minutes):
      final parts = [if (morning) 'الصباح', if (evening) 'المساء'];
      return '${parts.join(' و')} · $minutes دقائق';
    case FlexConfig():
      final parts = <String>[recurrenceLabel(c.recurrence)];
      if (c.perDay > 1) parts.add('${c.perDay} جلسات باليوم');
      parts.add(fmtDuration(c.duration));
      parts.add(c.windows.map((w) => w.label).toSet().join(' ثم '));
      if (c.preferred != null) parts.add('يفضّل ${fmtTime(c.preferred!)}');
      if (c.pages != null) parts.add('${c.pages} صفحات');
      return parts.join(' · ');
    case FastingConfig(:final pattern, :final firstMeal, :final lastMeal):
      return 'صيام ${pattern.label} · الأكل ${fmtRange(firstMeal, lastMeal % minutesPerDay)}';
    case WorkConfig(:final days, :final flexible) when flexible:
      if (days.isEmpty) return 'بدون أيام';
      return 'مرن ${fmtWeekdays(days.keys.toSet())} · ${fmtDuration(c.flexMinutes)} باليوم · توصل ${fmtRange(c.arriveFrom, c.arriveTo)}';
    case WorkConfig(:final days, :final pattern):
      if (days.isEmpty) return 'بدون أيام';
      final periods = days.values.expand((p) => p).toList();
      final same = periods.every(
        (p) => p.start == periods.first.start && p.end == periods.first.end,
      );
      final p = periods.first;
      final brk =
          (p.hasBreak
              ? ' · استراحة ${fmtRange(p.breakStart!, p.breakEnd!)}'
              : '') +
          (c.hasCommute
              ? ' · الطريق ${fmtDuration(c.commuteTo)} ${c.commute.label}'
              : '');
      if (same) {
        return '${pattern.label} ${fmtWeekdays(days.keys.toSet())}، ${fmtRange(p.start, p.end)}$brk';
      }
      return '${pattern.label} · ${days.length} أيام بأوقات مختلفة';
    case KidConfig(:final days):
      if (days.isEmpty) return 'بدون أيام';
      final d = days.values.first;
      return [
        if (d.drop != null) 'توصيل ${fmtTime(d.drop!)}',
        if (d.pick != null) 'استلام ${fmtTime(d.pick!)}',
        fmtWeekdays(days.keys.toSet()),
      ].join(' · ');
    case ClassConfig(
      :final weekdays,
      :final start,
      :final end,
      :final place,
      :final who,
      :final slots,
    ):
      return [
        if (slots.isEmpty) ...[
          fmtWeekdays(weekdays),
          fmtRange(start, end),
        ] else ...[
          fmtWeekdays(slots.keys.toSet()),
          'لكل يوم وقته',
        ],
        if (who != 'أنا') who,
        if (place != null && place.isNotEmpty) place,
      ].join(' · ');
    case RemindersConfig(
      :final water,
      :final cups,
      :final stand,
      :final breathe,
    ):
      return [
        if (water) 'الماء $cups أكواب',
        if (stand) 'الحركة',
        if (breathe) 'التنفّس',
      ].join(' · ');
    case MedsConfig(:final meds):
      return meds.isEmpty
          ? 'ما أضفت دواء بعد'
          : meds.map((m) => m.name).take(3).join('، ');
    case HealthConfig(:final checks):
      return checks.isEmpty
          ? 'ما أضفت متابعة بعد'
          : checks.map((h) => '${h.title} ${h.times.length}×').join(' · ');
    case MotherConfig(
      :final stage,
      :final walk,
      :final feeds,
      :final feedEvery,
    ):
      return [
        stage.label,
        if (stage == MotherStage.pregnant && walk) 'مشي خفيف',
        if (stage == MotherStage.infant && feeds)
          'رضعة كل ${fmtDuration(feedEvery)}',
      ].join(' · ');
    case SavingsConfig(:final payDay, :final monthly, :final target):
      return [
        'يوم $payDay من كل شهر',
        '${fmtThousands(monthly)} ريال',
        if (target != null) 'الهدف ${fmtThousands(target)}',
      ].join(' · ');
  }
}
