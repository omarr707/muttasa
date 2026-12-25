import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import 'light_day_sheet.dart' show showLightDaySheet;
import '../../core/app_sheet.dart';

const _lastOpenKey = 'last.open';

/// كم يوم غاب؟ (0 = فتح أمس أو اليوم). ويسجّل فتح اليوم.
Future<int> markOpened(WidgetRef ref) async {
  final today = ref.read(todayProvider);
  final meta = ref.read(appDataProvider).meta;
  final raw = meta[_lastOpenKey];
  final last = raw == null || raw.isEmpty ? null : Day.parse(raw);
  if (last != today) {
    await ref.read(appDataProvider.notifier).setMeta(_lastOpenKey, today.key);
  }
  if (last == null) return 0;
  return today.difference(last) - 1;
}

/// «هلا فيك من جديد»: بعد غياب 3 أيام أو أكثر، بدون لوم.
Future<bool> maybeWelcomeBack(BuildContext context, WidgetRef ref) async {
  final away = await markOpened(ref);
  if (away < 3 || !context.mounted) return false;
  final name = ref.read(appDataProvider).profile?.name ?? '';
  final today = ref.read(todayProvider);
  final light = await showAppSheet<bool>(
    context: context,
    useRootNavigator: true,
    builder: (ctx) {
      final c = ctx.c;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.waving_hand_outlined, size: 36, color: c.accent),
              const SizedBox(height: 10),
              Text(
                name.isEmpty ? 'هلا فيك من جديد' : 'هلا فيك من جديد يا $name',
                textAlign: TextAlign.center,
                style: T.onboardTitle,
              ),
              const SizedBox(height: 6),
              Text(
                nums(
                  g(
                    'غبت عنّا $away أيام، وما نحاسبك على اللي فات. نبدأ من اليوم.',
                    'غبتي عنّا $away أيام، وما نحاسبك على اللي فات. نبدأ من اليوم.',
                  ),
                ),
                textAlign: TextAlign.center,
                style: T.body.copyWith(color: c.ink2),
              ),
              const SizedBox(height: 18),
              PrimaryButton(
                label: 'ابدأ بيوم خفيف',
                onPressed: () => Navigator.pop(ctx, true),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('كمّل يومي عادي'),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (light == true && context.mounted) {
    await showLightDaySheet(context, ref, today);
  }
  return true;
}
