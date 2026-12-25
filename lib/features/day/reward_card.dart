import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/art/scene.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';

/// «كافئ نفسك»: لما يلتزم المستخدم، التطبيق يقترح مكافأة (هو ما يكتبها).
/// مرة بالأسبوع بالأكثر، وبدون أكل وشرب وقت الصيام.
class RewardCard extends ConsumerStatefulWidget {
  const RewardCard({super.key});
  @override
  ConsumerState<RewardCard> createState() => _RewardCardState();
}

class _RewardCardState extends ConsumerState<RewardCard> {
  int _pick = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final today = ref.watch(todayProvider);
    final now = ref.watch(nowMinuteProvider);
    final settings = ref.watch(
      appDataProvider.select((d) => d.settings.rewards),
    );
    final meta = ref.watch(appDataProvider.select((d) => d.meta));
    if (!settings.enabled || meta['reward.snooze'] == today.key) {
      return const SizedBox.shrink();
    }
    final last = meta['reward.last'];
    final engine = ref.watch(engineProvider);
    final data = ref.watch(appDataProvider);
    final trigger = rewardTrigger(
      engine,
      today: today,
      goals: data.goals,
      quits: data.quits,
      lastReward: last == null || last.isEmpty ? null : Day.parse(last),
    );
    final fasting =
        engine.contextFor(today).fasting || engine.fastingOn(today) != null;
    // اليوم الثقيل: «خذ لك نفَس» بدل «تستاهل».
    final lastB = meta['breather.last'];
    final breather = trigger != null
        ? null
        : breatherTrigger(
            engine,
            today: today,
            last: lastB == null || lastB.isEmpty ? null : Day.parse(lastB),
          );
    if (trigger == null && breather == null) return const SizedBox.shrink();
    final strong = trigger != null;
    final seed = today.difference(const Day(2026, 1, 1));
    final options = strong
        ? rewardOptions(settings.budget, fasting: fasting, seed: seed)
        : breatherOptions(fasting: fasting, seed: seed);
    if (options.isEmpty) return const SizedBox.shrink();
    final pick = options[_pick.clamp(0, options.length - 1)];
    final ctrl = ref.read(appDataProvider.notifier);

    Future<void> book() async {
      // أقرب وقت فاضي اليوم (بعد ساعة على الأقل)، وإلا بكرة العصر.
      var day = today;
      var at = firstFreeAfter(
        ref.read(dayPlanProvider(today)),
        pick.minutes,
        (now + 60).clamp(0, minutesPerDay),
      );
      if (at == null) {
        day = today.next;
        at = firstFreeAfter(
          ref.read(dayPlanProvider(day)),
          pick.minutes,
          16 * 60,
        );
      }
      await ctrl.addOneOff(
        OneOff(
          id: newId(),
          kind: OneOffKind.event,
          title: strong ? 'مكافأة: ${pick.title}' : pick.title,
          date: day,
          start: at,
          duration: pick.minutes,
          icon: 'gift',
          note: trigger?.text ?? breather,
        ),
      );
      await ctrl.setMeta(strong ? 'reward.last' : 'breather.last', today.key);
      if (context.mounted) {
        toast(
          context,
          at == null
              ? g('حطيناها بكرة، اختر وقتها', 'حطيناها بكرة، اختاري وقتها')
              : 'حطيناها ${day == today ? 'اليوم' : 'بكرة'} ${fmtTime(at)}.${strong ? ' تستاهل' : ''}',
        );
      }
    }

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(R.md),
          border: Border.all(color: c.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (strong)
              SizedBox(
                height: 92,
                child: Stack(
                  children: [
                    const Positioned.fill(
                      child: SceneArt(
                        'x-gift',
                        background: true,
                        fit: BoxFit.cover,
                        alignment: Alignment.bottomCenter,
                      ),
                    ),
                    PositionedDirectional(
                      start: 12,
                      top: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: c.coral,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.workspace_premium,
                              size: 13,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'وسام جديد',
                              style: T.micro.copyWith(color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    strong ? 'كافئ نفسك' : g('خذ لك نفَس', 'خذي لك نفَس'),
                    style: T.cardTitle,
                  ),
                  Text(
                    strong
                        ? '${nums(trigger.text)}. تستاهل شي حلو'
                        : '$breather. ${g('خذ', 'خذي')} لك شي خفيف يريحك اليوم.',
                    style: T.meta.copyWith(color: c.ink2),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (var k = 0; k < options.length; k++)
                        ChoiceChip(
                          label: Text(options[k].title),
                          selected: k == _pick,
                          onSelected: (_) => setState(() => _pick = k),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: SmallButton(
                          label: 'حطها في جدولي',
                          primary: true,
                          onTap: book,
                        ),
                      ),
                      const SizedBox(width: 6),
                      SmallButton(
                        label: 'مو الحين',
                        onTap: () => ctrl.setMeta(
                          strong ? 'reward.snooze' : 'breather.last',
                          today.key,
                        ),
                      ),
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
}
