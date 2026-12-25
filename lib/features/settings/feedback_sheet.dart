import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/backend.dart';
import '../../services/crash_log.dart';
import '../../state/providers.dart';
import '../../core/app_sheet.dart';

/// بريد الدعم. فاضي = نرسل عن طريق المشاركة (واتساب، بريد…).
const supportEmail = 'info@muttasa.app';

/// لازم يطابق version في pubspec.yaml (اختبار app_version_test يتأكد).
const appVersion = '0.40.0';

/// رابط البريد بمسافات سليمة (%20 مو +).
String mailtoUrl(String subject, String body) =>
    'mailto:$supportEmail?subject=${Uri.encodeComponent(subject)}'
    '&body=${Uri.encodeComponent(body)}';

/// «أرسل ملاحظة»: نوعها، نصها، ومعها آخر الأعطال إذا وافق.
Future<void> showFeedbackSheet(BuildContext context, WidgetRef ref) async {
  final ctrl = TextEditingController();
  var kind = 'فكرة';
  var withCrashes = CrashLog.count > 0;
  final send = await showAppSheet<bool>(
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
  // أول شي: نرسلها لنا مباشرة (توصل للوحة التحكم ونرد عليها).
  final ok = await Backend.sendFeedback(
    category: feedbackCategories[kind] ?? 'other',
    body: text,
    crash: withCrashes ? CrashLog.recent() : null,
  );
  if (ok) {
    if (context.mounted) {
      toast(context, 'وصلتنا، شكرًا لك. بتلقى ردّنا في «ملاحظاتي».');
    }
    return;
  }
  // بدون نت: بالبريد أو المشاركة.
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

/// نوع الملاحظة كما ينحفظ في السيرفر.
const feedbackCategories = {
  'فكرة': 'idea',
  'مشكلة': 'bug',
  'شي ما فهمته': 'question',
  'شكر': 'praise',
};

String feedbackKindLabel(String c) =>
    feedbackCategories.entries.where((e) => e.value == c).firstOrNull?.key ??
    'ملاحظة';

/// «ملاحظاتي»: اللي أرسلتها وردودنا عليها.
class MyFeedbackPage extends ConsumerStatefulWidget {
  const MyFeedbackPage({super.key});
  @override
  ConsumerState<MyFeedbackPage> createState() => _MyFeedbackPageState();
}

class _MyFeedbackPageState extends ConsumerState<MyFeedbackPage> {
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final async = ref.watch(myFeedbackProvider);
    final items = async.value;
    // شاف الردود: نحدّث العدّاد عشان تختفي النقطة.
    final replies = items?.where((i) => i.reply != null).length ?? 0;
    final seen =
        int.tryParse(
          ref.watch(appDataProvider.select((d) => d.meta[repliesSeenKey])) ??
              '',
        ) ??
        0;
    if (replies != seen && items != null) {
      Future.microtask(
        () => ref
            .read(appDataProvider.notifier)
            .setMeta(repliesSeenKey, '$replies'),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('ملاحظاتي')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await showFeedbackSheet(context, ref);
          ref.invalidate(myFeedbackProvider);
        },
        icon: const Icon(Icons.edit_outlined),
        label: const Text('ملاحظة جديدة'),
      ),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(myFeedbackProvider),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
          children: [
            if (async.isLoading)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (items == null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'ما قدرنا نجيب ملاحظاتك الحين. تأكد من النت وجرّب مرة ثانية.',
                  textAlign: TextAlign.center,
                  style: T.body.copyWith(color: c.muted),
                ),
              )
            else if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'ما أرسلت ملاحظات للحين. أي فكرة أو مشكلة، اكتبها لنا ونرد عليك هنا.',
                  textAlign: TextAlign.center,
                  style: T.body.copyWith(color: c.muted),
                ),
              )
            else
              for (final i in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: MCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              feedbackKindLabel(i.category),
                              style: T.label.copyWith(color: c.accent),
                            ),
                            const Spacer(),
                            Text(
                              nums(
                                '${i.at.day}/${i.at.month} · ${switch (i.status) {
                                  'done' => 'تمّت',
                                  'read' => 'قريناها',
                                  _ => 'وصلتنا',
                                }}',
                              ),
                              style: T.micro.copyWith(color: c.muted),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(i.body, style: T.body),
                        if (i.reply != null) ...[
                          const SizedBox(height: 10),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: c.accentSoft,
                              borderRadius: BorderRadius.circular(R.md),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'ردّ فريق مُتَّسَع',
                                  style: T.micro.copyWith(
                                    color: c.accent,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(i.reply!, style: T.body),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

/// صف «ملاحظاتي» في الإعدادات، مع تنبيه لو وصل رد جديد.
class MyFeedbackRow extends ConsumerWidget {
  const MyFeedbackRow({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(myFeedbackProvider).value;
    final replies = items?.where((i) => i.reply != null).length ?? 0;
    final seen =
        int.tryParse(
          ref.watch(appDataProvider.select((d) => d.meta[repliesSeenKey])) ??
              '',
        ) ??
        0;
    final fresh = replies > seen;
    return SettingsRow(
      icon: Icons.forum_outlined,
      title: 'ملاحظاتي',
      subtitle: fresh
          ? 'وصلك رد جديد'
          : items == null || items.isEmpty
          ? 'ردودنا على ملاحظاتك تطلع هنا'
          : nums('${items.length} ملاحظة'),
      trailing: fresh
          ? Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: context.c.coral,
                shape: BoxShape.circle,
              ),
            )
          : null,
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const MyFeedbackPage())),
    );
  }
}
