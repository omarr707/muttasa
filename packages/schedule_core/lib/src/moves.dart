import 'day.dart';

/// موضوع جلسة الحركة. كل جلسة في اليوم موضوع مختلف، وداخل الدوام
/// مواضيع مكتبية هادئة بس (جالس أو جنب المكتب).
enum MoveTheme {
  neck('رقبة وكتف', desk: true),
  wrists('رسغ وأصابع', desk: true),
  back('ظهر', desk: true),
  legs('أرجل وكاحل', desk: true),
  eyes('راحة عيون', desk: true),
  stand('وقوف وحركة', desk: false);

  const MoveTheme(this.label, {required this.desk});
  final String label;

  /// يناسب المكتب: بدون أرض ولا قفز ولا مشي.
  final bool desk;

  /// الموضوع من عنوان السطر الفرعي («مكتبية · رقبة وكتف»).
  static MoveTheme? fromLine(String? subtitle) {
    if (subtitle == null) return null;
    for (final t in values) {
      if (subtitle.endsWith(t.label)) return t;
    }
    return null;
  }
}

/// عنوان السطر الفرعي: «مكتبية · رقبة وكتف» داخل الدوام، وإلا اسم الموضوع.
String moveSubtitle(MoveTheme t, {required bool atWork}) =>
    atWork ? 'مكتبية · ${t.label}' : t.label;

/// يوزّع المواضيع على جلسات اليوم بالترتيب، بدون تكرار في نفس اليوم
/// (لين تخلص المواضيع)، ويبدأ من موضوع مختلف كل يوم.
List<MoveTheme> moveThemesFor(Day d, List<bool> atWork) {
  const all = MoveTheme.values;
  final start = (d.year * 372 + d.month * 31 + d.day) % all.length;
  final used = <MoveTheme>{};
  final out = <MoveTheme>[];
  var cursor = start;
  for (final work in atWork) {
    MoveTheme? pick;
    for (var tries = 0; tries < all.length * 2 && pick == null; tries++) {
      final t = all[cursor % all.length];
      cursor++;
      if (work && !t.desk) continue;
      if (used.contains(t)) continue;
      pick = t;
    }
    if (pick == null) {
      used.clear();
      pick = all.firstWhere(
        (t) => !work || t.desk,
        orElse: () => MoveTheme.neck,
      );
    }
    used.add(pick);
    out.add(pick);
  }
  return out;
}
