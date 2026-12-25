import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/library.dart';
import '../../state/providers.dart';
import '../day/remind_before.dart' show setBeforeDays, beforeKeyForRule;
import 'preview.dart';
import 'rule_editors.dart';
import '../../core/app_sheet.dart';

/// يضيف بند من المكتبة لروتينك، أو يفتح إعداده لو موجود.
Future<void> addOrEditLibraryEntry(
  BuildContext context,
  WidgetRef ref,
  String key,
) async {
  final e = libraryEntries.where((x) => x.key == key).firstOrNull;
  if (e == null) return;
  final today = ref.read(todayProvider);
  final rule = ref
      .read(engineProvider)
      .rulesOn(today, includePaused: true)
      .where((r) => r.key == key)
      .firstOrNull;
  final cfg = await editRuleConfig(
    context,
    rule?.config ?? e.build(),
    weekend: ref.read(appDataProvider).profile!.weekend,
  );
  if (cfg == null || !context.mounted) return;
  final ok = await saveWithPreview(context, ref, rule, cfg, key: key);
  if (ok && rule == null && e.before > 0) {
    await setBeforeDays(ref, beforeKeyForRule(key), e.before);
  }
}

/// يختار بند من مجموعة في المكتبة (العناية، الهوايات…) ويضيفه.
Future<void> pickFromLibraryGroup(
  BuildContext context,
  WidgetRef ref,
  String group,
  String title,
) async {
  final p = ref.read(appDataProvider).profile!;
  final active = ref
      .read(engineProvider)
      .rulesOn(ref.read(todayProvider), includePaused: true)
      .map((r) => r.key)
      .toSet();
  final entries = libraryEntries
      .where(
        (e) =>
            e.group == group &&
            (e.gender == null || p.gender == null || e.gender == p.gender),
      )
      .toList();
  final key = await showAppSheet<String>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final c = ctx.c;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(title),
              for (final e in entries)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  leading: Icon(iconFor(e.icon), color: c.ink2),
                  title: Text(e.title),
                  subtitle: Text(
                    active.contains(e.key) ? 'مضافة · عدّلها' : e.description,
                    style: T.meta.copyWith(
                      color: active.contains(e.key) ? c.good : c.muted,
                    ),
                  ),
                  trailing: EnterChevron(size: 20, color: c.muted),
                  onTap: () => Navigator.pop(ctx, e.key),
                ),
            ],
          ),
        ),
      );
    },
  );
  if (key != null && context.mounted) {
    await addOrEditLibraryEntry(context, ref, key);
  }
}
