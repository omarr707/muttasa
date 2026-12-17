import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:schedule_core/schedule_core.dart';
import 'package:share_plus/share_plus.dart';

import 'logs.dart';

/// تقرير PDF لسلسلة أو أكثر: الإحصائيات ثم جدول الأيام بأعمدة أوقاتك.
/// بدون تقييم طبي ولا ألوان «طبيعي/مرتفع»: أرقامك كما سجّلتها.
Future<void> shareLogReport(
  List<LogSeries> series, {
  required Day from,
  required Day to,
  required String name,
}) async {
  final bytes = await buildLogReport(series, from: from, to: to, name: name);
  final dir = await getTemporaryDirectory();
  final file = File(p.join(dir.path, 'muttasa-report-${to.key}.pdf'));
  await file.writeAsBytes(bytes);
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: 'application/pdf')],
      subject: 'تقرير مُتَّسَع',
    ),
  );
}

/// مكتبة pdf تأكل المسافة بعد الحروف اللي ما تتصل باللي بعدها (ر، د، و، ا…).
/// نحط قبلها مسافة رفيعة عشان تبقى الكلمات مفصولة.
final _nonJoining = RegExp('([اأإآدذرزوؤةىء])( )');
String _ar(String s) =>
    s.replaceAllMapped(_nonJoining, (m) => '${m[1]}\u2009 ');

Future<List<int>> buildLogReport(
  List<LogSeries> series, {
  required Day from,
  required Day to,
  required String name,
}) async {
  final regular = pw.Font.ttf(
    await rootBundle.load('assets/fonts/IBMPlexSansArabic-Regular.ttf'),
  );
  final bold = pw.Font.ttf(
    await rootBundle.load('assets/fonts/IBMPlexSansArabic-SemiBold.ttf'),
  );
  final doc = pw.Document(
    theme: pw.ThemeData.withFont(base: regular, bold: bold),
    title: 'تقرير مُتَّسَع',
  );
  const ink = PdfColor.fromInt(0xFF2B2230);
  const muted = PdfColor.fromInt(0xFF7A6F7E);
  const line = PdfColor.fromInt(0xFFE6DFD6);
  const head = PdfColor.fromInt(0xFFF4EFE8);
  final range = '${fmtDayShort(from)} – ${fmtDayShort(to)} ${nums(to.year)}';
  final days = to.difference(from) + 1;

  pw.Widget statBox(String label, String value) => pw.Expanded(
    child: pw.Container(
      margin: const pw.EdgeInsets.only(left: 6),
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: line),
        borderRadius: pw.BorderRadius.circular(6),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            _ar(label),
            style: const pw.TextStyle(fontSize: 9, color: muted),
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            _ar(value),
            style: const pw.TextStyle(
              fontSize: 13,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ],
      ),
    ),
  );

  final body = <pw.Widget>[];
  for (final s in series) {
    final pts = s.between(from, to);
    final st = statsOf(s, pts, days);
    body.add(
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
        child: pw.Text(
          _ar('${s.title}${s.unit == null ? '' : ' (${s.unit})'}'),
          style: const pw.TextStyle(
            fontSize: 14,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
      ),
    );
    final stats = <(String, String)>[
      if (s.kind == LogKind.done || s.kind == LogKind.entries)
        ('الأيام', nums('${st.days} من $days'))
      else ...[
        ('المتوسط', fmtLogValue(s, st.avg, st.avg2)),
        ('الأعلى', fmtLogValue(s, st.max, st.max2)),
        ('الأقل', fmtLogValue(s, st.min, st.min2)),
      ],
      ('عدد التسجيلات', nums('${st.count}')),
      if (st.missed > 0) ('فاتت', nums('${st.missed}')),
    ];
    body.add(pw.Row(children: [for (final x in stats) statBox(x.$1, x.$2)]));
    body.add(pw.SizedBox(height: 8));
    final byDay = <Day, Map<String, List<LogPoint>>>{};
    for (final pt in pts) {
      ((byDay[pt.date] ??= {})[pt.col] ??= []).add(pt);
    }
    final dayList = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
    if (dayList.isEmpty) {
      body.add(
        pw.Text(
          _ar('ما فيه تسجيلات في هذي الفترة.'),
          style: const pw.TextStyle(color: muted),
        ),
      );
      continue;
    }
    body.add(
      pw.TableHelper.fromTextArray(
        // الجدول في pdf يرتّب الأعمدة من اليسار، فنقلبها عشان «اليوم» يمين.
        headers: [
          for (final h in ['اليوم', for (final c in s.cols) c.label].reversed)
            _ar(h),
        ],
        data: [
          for (final d in dayList)
            [
              for (final t in [
                fmtDayLong(d),
                for (final c in s.cols)
                  (byDay[d]![c.id] ?? const [])
                      .map((pt) => cellText(s, pt))
                      .join('، '),
              ].reversed)
                _ar(t.isEmpty ? '—' : t),
            ],
        ],
        headerStyle: const pw.TextStyle(
          fontSize: 9,
          fontWeight: pw.FontWeight.bold,
        ),
        cellStyle: const pw.TextStyle(fontSize: 9),
        headerDecoration: const pw.BoxDecoration(color: head),
        border: pw.TableBorder.all(color: line, width: 0.5),
        cellAlignment: pw.Alignment.centerRight,
        headerAlignment: pw.Alignment.centerRight,
        cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 3),
      ),
    );
  }

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      textDirection: pw.TextDirection.rtl,
      margin: const pw.EdgeInsets.all(28),
      header: (ctx) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                _ar(name),
                style: const pw.TextStyle(
                  fontSize: 18,
                  fontWeight: pw.FontWeight.bold,
                  color: ink,
                ),
              ),
              pw.Text('مُتَّسَع', style: const pw.TextStyle(color: muted)),
            ],
          ),
          pw.Text(
            _ar(range),
            style: const pw.TextStyle(color: muted, fontSize: 10),
          ),
          pw.Divider(color: line),
        ],
      ),
      footer: (ctx) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            _ar('أرقامك كما سجّلتها في التطبيق، بدون أي تقييم طبي.'),
            style: const pw.TextStyle(fontSize: 8, color: muted),
          ),
          pw.Text(
            nums('${ctx.pageNumber} / ${ctx.pagesCount}'),
            style: const pw.TextStyle(fontSize: 8, color: muted),
          ),
        ],
      ),
      build: (ctx) => body,
    ),
  );
  return doc.save();
}
