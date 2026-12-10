import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/crash_log.dart';

/// بريد الدعم. فاضي = نرسل عن طريق المشاركة (واتساب، بريد…).
const supportEmail = 'info@muttasa.app';

/// لازم يطابق version في pubspec.yaml (اختبار app_version_test يتأكد).
const appVersion = '0.33.0';

/// رابط البريد بمسافات سليمة (%20 مو +).
String mailtoUrl(String subject, String body) =>
    'mailto:$supportEmail?subject=${Uri.encodeComponent(subject)}'
    '&body=${Uri.encodeComponent(body)}';

/// «أرسل ملاحظة»: نوعها، نصها، ومعها آخر الأعطال إذا وافق.
Future<void> showFeedbackSheet(BuildContext context, WidgetRef ref) async {
  final ctrl = TextEditingController();
  var kind = 'فكرة';
  var withCrashes = CrashLog.count > 0;
  final send = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          16 + MediaQuery.viewInsetsOf(ctx).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHeader('أرسل ملاحظة'),
            ChoiceChips<String>(
              values: const ['فكرة', 'مشكلة', 'شي ما فهمته', 'شكر'],
              label: (v) => v,
              selected: (v) => v == kind,
              onSelected: (v) => set(() => kind = v),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              autofocus: true,
              minLines: 3,
              maxLines: 6,
              decoration: const InputDecoration(
                hintText: 'وش ودّك نعرف؟ وين صار؟',
              ),
            ),
            if (CrashLog.count > 0)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: withCrashes,
                onChanged: (v) => set(() => withCrashes = v ?? false),
                title: Text(
                  'أرفق آخر الأعطال (${nums('${CrashLog.count}')})',
                  style: T.body,
                ),
                subtitle: Text(
                  'رسائل الخطأ التقنية فقط، بدون جدولك ولا أسماء.',
                  style: T.micro.copyWith(color: ctx.c.muted),
                ),
              ),
            const SizedBox(height: 10),
            PrimaryButton(
              label: 'أرسل',
              onPressed: () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      ),
    ),
  );
  final text = ctrl.text.trim();
  ctrl.dispose();
  if (send != true || text.isEmpty) return;
  final body = StringBuffer()
    ..writeln('[$kind] مُتَّسَع $appVersion · ${defaultTargetPlatform.name}')
    ..writeln()
    ..writeln(text);
  if (withCrashes) {
    body
      ..writeln()
      ..writeln('— الأعطال —')
      ..writeln(CrashLog.recent());
  }
  if (supportEmail.isNotEmpty) {
    // ترميز يدوي: queryParameters تحوّل المسافات إلى «+» وتطلع كذا في
    // تطبيق البريد.
    final uri = Uri.parse(mailtoUrl('ملاحظة مُتَّسَع: $kind', '$body'));
    if (await launchUrl(uri)) return;
  }
  await SharePlus.instance.share(
    ShareParams(text: '$body', subject: 'ملاحظة مُتَّسَع: $kind'),
  );
}
