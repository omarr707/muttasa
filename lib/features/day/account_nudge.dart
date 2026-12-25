import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/cloud/cloud.dart';
import '../../state/providers.dart';
import '../settings/account_page.dart';
import '../settings/settings_screen.dart' show pushPage;
import '../../core/app_sheet.dart';

const _nudgedKey = 'account.nudged';

/// مرة وحدة بعد أسبوع من البداية، لمن ما عنده حساب: «تبغى تحفظ اللي سويته؟».
Future<bool> maybeAccountNudge(BuildContext context, WidgetRef ref) async {
  if (!CloudController.available || ref.read(cloudProvider).signedIn) {
    return false;
  }
  final data = ref.read(appDataProvider);
  final prof = data.profile;
  if (prof == null || (data.meta[_nudgedKey] ?? '').isNotEmpty) return false;
  if (DateTime.now().difference(prof.joinedAt).inDays < 7) return false;
  await ref.read(appDataProvider.notifier).setMeta(_nudgedKey, '1');
  if (!context.mounted) return false;
  final save = await showAppSheet<bool>(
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
              Icon(Icons.cloud_upload_outlined, size: 36, color: c.accent),
              const SizedBox(height: 10),
              const Text(
                'عندك أسبوع معنا، تبغى تحفظه؟',
                textAlign: TextAlign.center,
                style: T.onboardTitle,
              ),
              const SizedBox(height: 6),
              Text(
                'لو دخلت بحسابك، روتينك وسجلاتك ترجع لك لو غيّرت جوالك. اختياري، والتطبيق يشتغل مثل ما هو بدونه.',
                textAlign: TextAlign.center,
                style: T.body.copyWith(color: c.ink2),
              ),
              const SizedBox(height: 18),
              PrimaryButton(
                label: 'احفظ في حسابي',
                onPressed: () => Navigator.pop(ctx, true),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('لا، شكرًا'),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (save == true && context.mounted) pushPage(context, const AccountPage());
  return true;
}
