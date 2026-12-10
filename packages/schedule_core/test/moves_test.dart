import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

void main() {
  test('مواضيع الحركة: ما تتكرر في اليوم، والدوام مكتبي بس', () {
    final d = Day(2026, 12, 9);
    final t = moveThemesFor(d, [true, true, false, true, false]);
    expect(t.toSet().length, t.length);
    expect(t[0].desk && t[1].desk && t[3].desk, isTrue);
    // كل يوم يبدأ بموضوع مختلف.
    expect(moveThemesFor(d.next, [false]).first, isNot(t.first));
  });

  test('الموضوع يرجع من عنوان السطر', () {
    final s = moveSubtitle(MoveTheme.wrists, atWork: true);
    expect(s, 'مكتبية · رسغ وأصابع');
    expect(MoveTheme.fromLine(s), MoveTheme.wrists);
    expect(MoveTheme.fromLine(null), isNull);
  });
}
