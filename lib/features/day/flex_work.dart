import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';

/// الدوام المرن في يومي: «وصلت؟» قبل الوصول، وبعده وقت الطلعة مع
/// «طلعت بدري» و«عدّل الوصول».
class WorkArriveCard extends ConsumerWidget {
  const WorkArriveCard({super.key, required this.date, required this.plan});
  final Day date;
  final DayPlan plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    if (date != today) return const SizedBox.shrink();
    final engine = ref.watch(engineProvider);
    final work = engine
        .rulesOn(date)
        .map((r) => r.config)
        .whereType<WorkConfig>()
        .firstOrNull;
    if (work == null || !work.flexible) return const SizedBox.shrink();
    final item = plan.items
        .where((i) => i.kind == ItemKind.work && i.ruleKey == 'work')
        .firstOrNull;
    if (item == null) return const SizedBox.shrink();
    final now = ref.watch(nowMinuteProvider);
    final arrived = engine.arrivedAt(date);
    final left = ref.watch(
      appDataProvider.select(
        (d) => d.overrides.containsKey(recordKey(date, workLeaveKey)),
      ),
    );
    if (left || (arrived != null && now >= item.end)) {
      return const SizedBox.shrink();
    }
    final n = ref.read(appDataProvider.notifier);

    Future<void> setArrive(int m) => n.setOverride(
      DayOverride(date: date, itemKey: workArriveKey, start: m, reason: 'وصلت'),
    );

    Future<void> editArrive() async {
      final m = await pickTime(
        context,
        initial: arrived ?? (now ~/ 5) * 5,
        title: 'متى وصلت؟',
      );
      if (m != null) await setArrive(m);
    }

    Future<void> leaveEarly() async {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('طلعت بدري؟'),
          content: Text(
            nums('نقفل الدوام الحين (${fmtTime(now)}) ونسجل ساعاتك الفعلية.'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('لا'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('إيه، طلعت'),
            ),
          ],
        ),
      );
      if (ok == true) {
        await n.setOverride(
          DayOverride(
            date: date,
            itemKey: workLeaveKey,
            start: now,
            reason: 'طلعت بدري',
          ),
        );
      }
    }

    if (arrived == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: c.accentSoft,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Icon(Icons.work_outline, color: c.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('وصلت الدوام؟', style: T.cardTitle),
                    Text(
                      nums(
                        'نحسب وقت طلعتك من الحين · ${fmtDuration(work.flexMinutes)}',
                      ),
                      style: T.meta.copyWith(color: c.ink2),
                    ),
                  ],
                ),
              ),
              TextButton(onPressed: editArrive, child: const Text('وقت ثاني')),
              SmallButton(
                label: 'وصلت',
                primary: true,
                onTap: () => setArrive(now),
              ),
            ],
          ),
        ),
      );
    }
    final rem = item.end - now;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: MCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.logout, size: 18, color: c.accent),
                const SizedBox(width: 8),
                Text(
                  nums('تطلع ${fmtTime(item.end)}'),
                  style: T.cardTitle.copyWith(color: c.accent),
                ),
                const Spacer(),
                if (rem > 0)
                  Text(
                    'باقي ${fmtDurShort(rem)}',
                    style: T.meta.copyWith(color: c.muted),
                  ),
              ],
            ),
            Text(
              nums(
                'وصلت ${fmtTime(arrived)} · ${fmtDuration(work.flexMinutes)}'
                '${work.breakMinutes > 0 ? ' + استراحة ${fmtDuration(work.breakMinutes)}' : ''}',
              ),
              style: T.meta.copyWith(color: c.ink2),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                SmallButton(
                  label: 'طلعت بدري',
                  icon: Icons.logout,
                  onTap: leaveEarly,
                ),
                const SizedBox(width: 8),
                SmallButton(
                  label: 'عدّل الوصول',
                  icon: Icons.edit_outlined,
                  onTap: editArrive,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
