import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  const thu = Day(2026, 11, 26);

  test('الصلوات والوجبات تنبيه فقط افتراضيًا: خارج الإنجاز', () {
    final plan = ScheduleEngine(input()).day(thu);
    final prayers = plan.items.where((i) => i.kind == ItemKind.prayer);
    final meals = plan.items.where((i) => i.kind == ItemKind.meal);
    expect(prayers, isNotEmpty);
    expect(prayers.every((i) => !i.counted), isTrue);
    expect(meals.every((i) => !i.counted), isTrue);
    // الأذكار تبقى تُسأل وتنحسب.
    expect(plan.byKey('adhkar:morning')?.counted, isTrue);
  });

  test('تشغيل المتابعة للصلاة يرجّعها للإنجاز', () {
    final plan = ScheduleEngine(
      input(settings: const AppSettings(remindOnly: {'meal'})),
    ).day(thu);
    expect(
      plan.items
          .where((i) => i.kind == ItemKind.prayer)
          .every((i) => i.counted),
      isTrue,
    );
  });

  test('الحلقة المختارة: اللي برا الاختيار ما يدخل المقام', () {
    final all = ScheduleEngine(input()).day(thu);
    final keep = all.items.where((i) => i.counted).first;
    final focus = {keep.ruleKey ?? keep.category};
    final plan = ScheduleEngine(
      input(settings: AppSettings(focus: focus)),
    ).day(thu);
    final counted = plan.items.where((i) => i.counted).toList();
    expect(counted, isNotEmpty);
    expect(
      counted.every(
        (i) =>
            focus.contains(i.ruleKey) ||
            focus.contains(i.category) ||
            focus.contains(i.kind.name),
      ),
      isTrue,
    );
  });

  test('الإعدادات تحفظ التنبيه والحلقة', () {
    const s = AppSettings(remindOnly: {'prayer'}, focus: {'walk', 'quran'});
    final back = AppSettings.fromJson(s.toJson());
    expect(back.remindOnly, {'prayer'});
    expect(back.focus, {'walk', 'quran'});
    expect(AppSettings.fromJson(const {}).remindOnly, {'prayer', 'meal'});
  });

  test('تنبيه الصلاة بدون «تمّ» إذا هي تنبيه فقط', () {
    final plan = ScheduleEngine(input()).day(thu);
    final n = planNotifications(plan, const AppSettings(), today: thu, now: 0);
    final prayer = n.send.where((x) => x.itemKey.startsWith('prayer:'));
    expect(prayer, isNotEmpty);
    expect(prayer.every((x) => !x.actionable), isTrue);
  });
}
