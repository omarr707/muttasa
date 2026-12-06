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
import 'account_page.dart';
import 'settings_screen.dart';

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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final prof = ref.watch(appDataProvider.select((d) => d.profile));
    if (prof == null) return const SizedBox.shrink();
    final ctrl = ref.read(appDataProvider.notifier);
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
        const SizedBox(height: 12),
        SettingsGroup(
          title: 'الأساسيات',
          children: [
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
            if (prof.photo != null)
              SettingsRow(
                icon: Icons.hide_image_outlined,
                title: 'شيل الصورة',
                onTap: () =>
                    ctrl.updateProfile(prof.copyWith(photo: () => null)),
              ),
            SettingsRow(
              icon: Icons.cloud_sync_outlined,
              title: 'حسابك والمزامنة',
              value: ref.watch(cloudProvider).signedIn ? 'متصل' : 'سجّل دخولك',
              onTap: () => pushPage(context, const AccountPage()),
            ),
            SettingsRow(
              icon: Icons.bedtime_outlined,
              title: 'النوم والدوام',
              value: prof.wakeFajr != null
                  ? 'مع الفجر'
                  : fmtRange(prof.wake, prof.sleep),
              onTap: () => pushPage(context, const SleepWorkPage()),
            ),
            SettingsRow(
              icon: Icons.mosque_outlined,
              title: 'أوقات الصلاة والإقامة',
              value: prof.city,
              onTap: () => pushPage(context, const PrayerTimesPage()),
            ),
            SettingsRow(
              icon: Icons.notifications_none,
              title: 'التنبيهات',
              onTap: () => pushPage(context, const NotificationsPage()),
            ),
            SettingsRow(
              icon: Icons.palette_outlined,
              title: 'المظهر',
              onTap: () => pushPage(context, const AppearancePage()),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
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
                    const Text('الاشتراك', style: T.cardTitle),
                    Text(
                      'مزايا إضافية للمشتركين',
                      style: T.meta.copyWith(color: c.ink2),
                    ),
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
                child: Text('قريبًا', style: T.label.copyWith(color: c.accent)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
