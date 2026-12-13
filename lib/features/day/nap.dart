import 'sleep_now.dart' show adhocNapMinutes;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/undo.dart';
import '../../core/pickers.dart';
import '../../state/providers.dart';

// ---------------------------------------------------------------------------
// القيلولة: عادة بأيقونة «nap» ومؤقت. «نمت» تبدأ العدّاد و«صحيت» تنهيه.
// ما ضغط شي؟ بعد وقتها نسأل «نمت القيلولة؟» مع «إيه» و«كم نمت؟» و«لا».
// مدتها تنجمع مع نوم الليل في «نومك».
// ---------------------------------------------------------------------------

const napIcon = 'nap';

bool isNap(PlanItem i) => i.icon == napIcon;

String _napKey(Day d, String key) => 'nap.${d.key}.$key';

/// دقائق القيلولة المنجزة في يوم: «كم نمت؟» ثم المؤقت ثم المدة المخططة.
int napMinutesOf(DayPlan plan, Map<String, String> meta) {
  var total = 0;
  for (final i in plan.items.where(isNap)) {
    if (!i.isDoneLike) continue;
    final told = int.tryParse(meta[_napKey(plan.date, i.key)] ?? '');
    final timer = (i.log?.actualSeconds ?? 0) ~/ 60;
    total += told ?? (timer > 0 ? timer : i.duration);
  }
  // و«بنام الحين» اللي سجّلتها بنفسك.
  return total + adhocNapMinutes(meta, plan.date);
}

/// إعداد القيلولة الافتراضي (بعد العصر، 45 دقيقة، كل يوم).
const napDefaults = FlexConfig(
  kind: RuleKind.habit,
  title: 'قيلولة',
  icon: napIcon,
  duration: 45,
  windows: [Window.afternoon],
  track: TrackMode.start,
  counted: false,
  optional: true,
  category: 'sleep',
);

/// قيلولة من وضع النوم: مدتها الفعلية ومنجزة.
Future<void> recordNap(WidgetRef ref, Day date, PlanItem i, int minutes) async {
  final ctrl = ref.read(appDataProvider.notifier);
  await ctrl.setMeta(_napKey(date, i.key), '$minutes');
  if (!i.isDoneLike) await ctrl.markDone(date, i);
}

/// «كم دامت القيلولة؟»: مدد جاهزة + «مدة أخرى»، وتنحسب القيلولة منجزة بهالمدة.
Future<void> askNapAmount(
  BuildContext context,
  WidgetRef ref,
  PlanItem i,
  Day date,
) async {
  final m = await pickDuration(
    context,
    title: 'كم دامت القيلولة؟',
    initial: i.duration,
    options: const [20, 30, 45, 60, 90],
    startAt: i.start % minutesPerDay,
    button: (v) => 'سجّل ${fmtDuration(v)}',
  );
  if (m == null || !context.mounted) return;
  final snap = UndoSnap.take(context);
  final ctrl = ref.read(appDataProvider.notifier);
  await ctrl.setMeta(_napKey(date, i.key), '$m');
  await ctrl.markDone(date, i);
  if (context.mounted) {
    undoToast(context, snap, 'انحسبت القيلولة ${fmtDuration(m)}');
  }
}

/// سطر صغير في «صباح الخير»: نوم الليل + قيلولة أمس.
String napLine(int nap) => nap == 0 ? '' : ' + قيلولة ${fmtDurShort(nap)}';
