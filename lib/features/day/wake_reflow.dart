import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../data/repository.dart';
import '../../state/providers.dart';

// ---------------------------------------------------------------------------
// الغفوة اللي تدخل على الدوام: قبل النوم نحذّر، وبعد «صحيت» نأخّر الدوام
// لوقت صحيانك + الطريق، والثابت اللي فات وأنت نايم ما ينحسب ضدك.
// ---------------------------------------------------------------------------

/// سبب وصول «متوقع» (بعد الصحيان)، يختلف عن «وصلت» الفعلي.
const expectedArriveReason = 'متوقع بعد الصحيان';

/// الوصول الفعلي فقط (مو المتوقع).
bool hasRealArrive(AppData data, Day d) {
  final o = data.overrides[recordKey(d, workArriveKey)];
  return o?.start != null && o!.reason != expectedArriveReason;
}

/// الدوام الثابت لليوم: (البداية، الطريق) أو null.
(int, int)? fixedWorkToday(WidgetRef ref, Day d) {
  final plan = ref.read(dayPlanProvider(d));
  if (plan.workOff) return null;
  final cfgs = ref
      .read(engineProvider)
      .rulesOn(d)
      .map((r) => r.config)
      .whereType<WorkConfig>()
      .toList();
  if (cfgs.isEmpty || cfgs.any((w) => w.flexible)) return null;
  final works = plan.items.where((i) => i.kind == ItemKind.work).toList();
  if (works.isEmpty) return null;
  final start = works.map((i) => i.start).reduce((a, b) => a < b ? a : b);
  final commute = cfgs.map((w) => w.commuteTo).reduce((a, b) => a > b ? a : b);
  return (start, commute);
}

/// تحذير قبل الغفوة: «دوامك 7:30، بتتأخر» لو الصحيان + الطريق بعد بدايته.
String? napWorkWarning(WidgetRef ref, int now, int wakeAt) {
  final today = ref.read(todayProvider);
  if (hasRealArrive(ref.read(appDataProvider), today)) return null;
  final w = fixedWorkToday(ref, today);
  if (w == null) return null;
  final (start, commute) = w;
  if (now >= start || wakeAt + commute <= start) return null;
  return 'دوامك ${fmtTime(start)}، ولو صحيت ${fmtTime(wakeAt % minutesPerDay)} '
      'بتوصل ${fmtTime((wakeAt + commute) % minutesPerDay)} تقريبًا';
}

/// بعد «صحيت»: لو تأخرت على الدوام نأخّره لصحيانك + الطريق، والثابت اللي
/// فات وأنت نايم نتخطّاه (ما ينحسب ضدك). يرجّع نص الإشعار، أو null.
Future<String?> reflowAfterWake(WidgetRef ref, DateTime slept) async {
  final today = ref.read(todayProvider);
  final now = ref.read(nowMinuteProvider);
  final data = ref.read(appDataProvider);
  final ctrl = ref.read(appDataProvider.notifier);
  final from = Day.fromDateTime(slept) == today
      ? slept.hour * 60 + slept.minute
      : 0;
  final notes = <String>[];
  // 1) الثابت اللي انتهى وأنت نايم.
  final plan = ref.read(dayPlanProvider(today));
  var skipped = 0;
  for (final i in plan.items) {
    if (!i.fixed ||
        !i.counted ||
        i.kind == ItemKind.work ||
        i.status != ItemStatus.pending ||
        i.start < from ||
        i.end > now) {
      continue;
    }
    await ctrl.setStatus(today, i, ItemStatus.skipped);
    skipped++;
  }
  if (skipped > 0) {
    notes.add(
      g(
        'فاتك $skipped وأنت نايم وما تنحسب',
        'فاتك $skipped وأنتِ نايمة وما تنحسب',
      ),
    );
  }
  // 2) الدوام: نأخّره لوقت صحيانك + الطريق.
  if (!hasRealArrive(data, today)) {
    final w = fixedWorkToday(ref, today);
    if (w != null) {
      final (start, commute) = w;
      final eta = now + commute;
      if (eta > start && now < start + 6 * 60) {
        await ctrl.setOverride(
          DayOverride(
            date: today,
            itemKey: workArriveKey,
            start: eta,
            reason: expectedArriveReason,
          ),
        );
        notes.add('الدوام صار ${fmtTime(eta)} بدل ${fmtTime(start)}');
      }
    }
  }
  return notes.isEmpty ? null : nums(notes.join(' · '));
}
