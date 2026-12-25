import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/cloud/cloud.dart';
import '../../state/providers.dart';
import '../../services/plus.dart';
import 'account_page.dart';
import 'plus_page.dart';
import 'feedback_sheet.dart' show appVersion;
import 'settings_screen.dart';
import '../../core/app_sheet.dart';

/// صورة المستخدم (أو أيقونة شخص محايدة) قبل التاريخ في «يومي».
class ProfileAvatar extends ConsumerWidget {
  const ProfileAvatar({super.key, this.size = 40, this.onTap});
  final double size;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final profile = ref.watch(appDataProvider.select((d) => d.profile));
    final photo = profile?.photo;
    // بدون صورة: أيقونة شخص محايدة.
    final Widget inner = photo != null && File(photo).existsSync()
        ? Image.file(File(photo), width: size, height: size, fit: BoxFit.cover)
        : Center(
            child: Icon(Icons.person, size: size * .58, color: c.accent),
          );
    return Semantics(
      button: true,
      label: 'الملف الشخصي',
      child: GestureDetector(
        onTap: onTap ?? () => context.push('/profile'),
        child: Container(
          width: size,
          height: size,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: c.accentSoft,
            shape: BoxShape.circle,
            border: Border.all(color: c.line),
          ),
          child: inner,
        ),
      ),
    );
  }
}

/// الملف الشخصي: الصورة والاسم، وإعدادات أساسية، والاشتراك «قريبًا».
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  Future<void> _pickPhoto(WidgetRef ref, UserProfile prof) async {
    final res = await FilePicker.pickFiles(type: FileType.image);
    if (res.isEmpty) return;
    final src = res.first.path;
    if (src == null) return;
    final dir = await getApplicationDocumentsDirectory();
    final dest = p.join(
      dir.path,
      'avatar_${DateTime.now().millisecondsSinceEpoch}${p.extension(src)}',
    );
    await File(src).copy(dest);
    final old = prof.photo;
    await ref
        .read(appDataProvider.notifier)
        .updateProfile(prof.copyWith(photo: () => dest));
    if (old != null && old != dest) {
      try {
        await File(old).delete();
      } catch (_) {}
    }
  }

  Future<void> _photoMenu(
    BuildContext context,
    WidgetRef ref,
    UserProfile prof,
  ) async {
    if (prof.photo == null) return _pickPhoto(ref, prof);
    final pick = await showAppSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('غيّر الصورة'),
              onTap: () => Navigator.pop(ctx, 'change'),
            ),
            ListTile(
              leading: const Icon(Icons.hide_image_outlined),
              title: const Text('احذف الصورة'),
              onTap: () => Navigator.pop(ctx, 'remove'),
            ),
          ],
        ),
      ),
    );
    if (pick == 'change') await _pickPhoto(ref, prof);
    if (pick == 'remove') {
      await ref
          .read(appDataProvider.notifier)
          .updateProfile(prof.copyWith(photo: () => null));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final subscribed = ref.watch(
      appDataProvider.select((d) => (d.meta[plusProductKey] ?? '').isNotEmpty),
    );
    final plus = subscribed
        ? ('مشترك', 'شكرًا لدعمك')
        : testersFree
        ? ('مفتوح لك', 'أنت من المختبرين: كل المزايا مجانًا')
        : (nums('7 أيام مجانًا'), '«المحلّل»، تقرير PDF، وأكثر من جهاز');
    final prof = ref.watch(appDataProvider.select((d) => d.profile));
    if (prof == null) return const SizedBox.shrink();
    final ctrl = ref.read(appDataProvider.notifier);
    final cloud = ref.watch(cloudProvider);
    return SettingsPage(
      title: 'ملفي',
      children: [
        const SizedBox(height: 8),
        Center(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              ProfileAvatar(size: 88, onTap: () => _pickPhoto(ref, prof)),
              PositionedDirectional(
                end: -2,
                bottom: -2,
                child: Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: c.accent,
                    shape: BoxShape.circle,
                    border: Border.all(color: c.page, width: 2),
                  ),
                  child: Icon(
                    Icons.photo_camera_outlined,
                    size: 15,
                    color: c.onAccent,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Center(
          child: Text(
            prof.name.isEmpty ? 'أهلًا بك' : prof.name,
            style: T.screenTitle,
          ),
        ),
        Center(
          child: Text(
            '${prof.city} · معنا من ${fmtDayShort(prof.joinDay)}',
            style: T.meta.copyWith(color: c.muted),
          ),
        ),
        const SizedBox(height: 8),
        Center(child: _AccountBadge(cloud: cloud)),
        const SizedBox(height: 12),
        if (prof.name.isEmpty || prof.photo == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: MCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('أكمل ملفك', style: T.cardTitle),
                  const SizedBox(height: 2),
                  Text(
                    'اسمك يطلع في الترحيب، وصورتك في أعلى «يومي». اختياري.',
                    style: T.meta.copyWith(color: c.muted),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (prof.name.isEmpty)
                        Expanded(
                          child: PillButton(
                            label: 'إضافة الاسم',
                            icon: Icons.person_outline,
                            soft: true,
                            expand: true,
                            onPressed: () async {
                              final name = await askText(context, 'الاسم', '');
                              if (name != null && name.trim().isNotEmpty) {
                                await ctrl.updateProfile(
                                  prof.copyWith(name: name.trim()),
                                );
                              }
                            },
                          ),
                        ),
                      if (prof.name.isEmpty && prof.photo == null)
                        const SizedBox(width: 8),
                      if (prof.photo == null)
                        Expanded(
                          child: PillButton(
                            label: 'إضافة صورة',
                            icon: Icons.photo_camera_outlined,
                            soft: true,
                            expand: true,
                            onPressed: () => _pickPhoto(ref, prof),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        SettingsGroup(
          title: 'حسابك',
          children: [
            SettingsRow(
              icon: Icons.cloud_sync_outlined,
              title: 'حسابك والمزامنة',
              subtitle: !cloud.signedIn
                  ? 'اختياري: احفظ بياناتك وانقلها لجوال ثاني'
                  : cloud.lastSyncAt == null
                  ? 'ما تزامن للحين'
                  : 'آخر مزامنة ${agoLabel(cloud.lastSyncAt!)}',
              onTap: () => pushPage(context, const AccountPage()),
            ),
            SettingsRow(
              icon: Icons.person_outline,
              title: 'الاسم',
              value: prof.name.isEmpty ? 'بدون اسم' : prof.name,
              onTap: () async {
                final name = await askText(context, 'الاسم', prof.name);
                if (name != null) {
                  await ctrl.updateProfile(prof.copyWith(name: name));
                }
              },
            ),
            SettingsRow(
              icon: Icons.photo_camera_outlined,
              title: 'الصورة',
              value: prof.photo == null ? 'أضف صورة' : 'غيّر أو احذف',
              onTap: () => _photoMenu(context, ref, prof),
            ),
            // الخروج قريب من الحساب، مو بس داخل «حسابك والمزامنة».
            if (cloud.signedIn)
              SettingsRow(
                icon: Icons.logout,
                title: 'تسجيل الخروج',
                subtitle: 'بياناتك تبقى على هذا الجهاز',
                onTap: () => confirmSignOut(context, ref),
              ),
          ],
        ),
        // النوم والصلاة والتنبيهات والمظهر مكانها الإعدادات فقط.
        const SizedBox(height: 4),
        InkWell(
          borderRadius: BorderRadius.circular(R.lg),
          onTap: () => pushPage(context, const PlusPage()),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: c.accentSoft,
              borderRadius: BorderRadius.circular(R.lg),
            ),
            child: Row(
              children: [
                Icon(Icons.workspace_premium_outlined, color: c.accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('مُتَّسَع بلس', style: T.cardTitle),
                      Text(plus.$2, style: T.meta.copyWith(color: c.ink2)),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: c.card,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    plus.$1,
                    style: T.label.copyWith(color: c.accent),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: Text(
            'مُتَّسَع ${nums(appVersion)}',
            style: T.micro.copyWith(color: c.muted),
          ),
        ),
      ],
    );
  }
}

/// شارة صغيرة تحت الاسم: حالة الحساب.
class _AccountBadge extends StatelessWidget {
  const _AccountBadge({required this.cloud});
  final CloudState cloud;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final on = cloud.signedIn;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: on ? c.accentSoft : c.card,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: on ? c.accent : c.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            on ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
            size: 14,
            color: on ? c.accent : c.muted,
          ),
          const SizedBox(width: 6),
          Text(
            accountBadge(cloud),
            style: T.label.copyWith(color: on ? c.accent : c.muted),
          ),
        ],
      ),
    );
  }
}

/// تأكيد الخروج من الحساب (ملفي + آخر الإعدادات).
Future<void> confirmSignOut(BuildContext context, WidgetRef ref) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('تطلع من حسابك؟'),
      content: const Text(
        'بياناتك تبقى على هذا الجهاز، وتقدر تدخل مرة ثانية متى ما بغيت.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('لا'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('اطلع'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  await ref.read(cloudProvider.notifier).signOut();
  if (context.mounted) toast(context, 'طلعت من حسابك');
}
