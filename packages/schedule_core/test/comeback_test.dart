import 'package:schedule_core/schedule_core.dart';
import 'package:test/test.dart';

void main() {
  const open = Day(2026, 12, 15);
  const m = MotivationSettings();

  test('رسائل الغياب: بعد يومين و5 و10 من آخر فتح بس', () {
    expect(m.freq, PhraseFreq.away);
    final days = [
      for (var k = 0; k <= 12; k++)
        if (comebackNotification(m, open.add(k), lastOpen: open) != null) k,
    ];
    expect(days, [2, 5, 10]);
    // الطريقة القديمة (كل يوم) ما تطلع في وضع الغياب.
    expect(phraseDue(open, PhraseFreq.away), isFalse);
  });

  test('رسالة الغياب مربوطة بالعادة ثم الهدف', () {
    final first = comebackNotification(
      m,
      open.add(2),
      lastOpen: open,
      habit: 'تعلّم لغة',
      goal: 'أقرأ 12 كتاب',
    )!;
    expect(first.body, contains('تعلّم لغة'));
    expect(first.minute, 20 * 60);
    final second = comebackNotification(
      m,
      open.add(5),
      lastOpen: open,
      habit: 'تعلّم لغة',
      goal: 'أقرأ 12 كتاب',
    )!;
    expect(second.body, contains('أقرأ 12 كتاب'));
  });

  test('الإعدادات القديمة تنتقل مرة وحدة لـ«لما أغيب بس»', () {
    final old = MotivationSettings.fromJson({'freq': 'daily', 'minute': 510});
    expect(old.freq, PhraseFreq.away);
    final kept = MotivationSettings.fromJson(
      const MotivationSettings(freq: PhraseFreq.daily).toJson(),
    );
    expect(kept.freq, PhraseFreq.daily);
    expect(
      comebackNotification(
        const MotivationSettings(enabled: false),
        open.add(2),
        lastOpen: open,
      ),
      isNull,
    );
  });
}
