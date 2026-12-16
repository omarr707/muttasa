import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/backend.dart';
import '../../state/providers.dart';
import '../settings/feedback_sheet.dart' show appVersion;

/// رابط التحديث الافتراضي (TestFlight الحين، المتجر بعدين). يتغيّر من اللوحة: update_url.
const defaultUpdateUrl = 'https://testflight.apple.com/join/q49mt8jn';

/// بطاقات من لوحة التحكم أعلى «يومي»: «حدّث التطبيق» ورسالة للمستخدمين.
class AnnounceCards extends ConsumerWidget {
  const AnnounceCards({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = ref.watch(appConfigProvider).value ?? const {};
    final seen = ref.watch(
      appDataProvider.select((d) => d.meta[announceSeenKey] ?? ''),
    );
    final out = <Widget>[];

    final min = cfg['min_version'];
    if (min is String && versionLess(appVersion, min)) {
      final url = cfg['update_url'] is String
          ? cfg['update_url'] as String
          : defaultUpdateUrl;
      out.add(
        _card(
          context,
          icon: Icons.system_update_outlined,
          title: 'فيه نسخة أحدث',
          body: 'حدّث مُتَّسَع عشان توصلك آخر الإصلاحات والمزايا.',
          action: ('حدّث', () => _open(url)),
        ),
      );
    }

    final a = cfg['announcement'];
    if (a is Map && a['id'] != null && '${a['id']}' != seen) {
      final until = DateTime.tryParse('${a['until'] ?? ''}');
      if (until == null || until.isAfter(DateTime.now())) {
        final link = a['link'] is String ? a['link'] as String : null;
        out.add(
          _card(
            context,
            icon: Icons.campaign_outlined,
            title: '${a['title'] ?? ''}',
            body: '${a['body'] ?? ''}',
            action: link == null
                ? null
                : ('${a['link_label'] ?? 'افتح'}', () => _open(link)),
            onClose: () => ref
                .read(appDataProvider.notifier)
                .setMeta(announceSeenKey, '${a['id']}'),
          ),
        );
      }
    }
    if (out.isEmpty) return const SizedBox.shrink();
    return Column(children: out);
  }

  static Future<void> _open(String url) async {
    final u = Uri.tryParse(url);
    if (u != null) await launchUrl(u, mode: LaunchMode.externalApplication);
  }

  Widget _card(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String body,
    (String, VoidCallback)? action,
    VoidCallback? onClose,
  }) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
        decoration: BoxDecoration(
          color: c.accentSoft,
          borderRadius: BorderRadius.circular(R.lg),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: c.accent),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (title.isNotEmpty) Text(title, style: T.cardTitle),
                  if (body.isNotEmpty)
                    Text(body, style: T.meta.copyWith(color: c.ink2)),
                  if (action != null) ...[
                    const SizedBox(height: 8),
                    SmallButton(
                      label: action.$1,
                      primary: true,
                      onTap: action.$2,
                    ),
                  ],
                ],
              ),
            ),
            if (onClose != null)
              IconButton(
                tooltip: 'إخفاء',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close, size: 18, color: c.muted),
                onPressed: onClose,
              ),
          ],
        ),
      ),
    );
  }
}
