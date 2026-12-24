import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../search/search_page.dart' show SearchButton;

/// أيقونة ⚙︎ فوق في كل تبويب: تفتح «الإعدادات» (ما صارت تبويب).
class SettingsGear extends StatelessWidget {
  const SettingsGear({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'الإعدادات',
    visualDensity: VisualDensity.compact,
    onPressed: () {
      ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
      context.push('/settings');
    },
    icon: Icon(Icons.settings_outlined, color: context.c.ink2),
  );
}

/// عنوان التبويب مع الوصف وأيقونة الإعدادات (روتيني، حقيبتي، تقدّمي).
class TabTitle extends StatelessWidget {
  const TabTitle(this.title, {super.key, this.subtitle});
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontFamily: fontDisplay,
                fontWeight: FontWeight.w600,
                fontSize: 19,
              ),
            ),
            if (subtitle != null)
              Text(subtitle!, style: TextStyle(color: context.c.ink2)),
          ],
        ),
      ),
      const SearchButton(),
      const SettingsGear(),
    ],
  );
}
