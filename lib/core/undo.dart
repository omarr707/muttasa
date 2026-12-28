import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

import '../features/challenges/challenges.dart'
    show challengesKey, challengeNewsOf;
import '../state/providers.dart';
import 'widgets.dart';

/// لقطة من البيانات قبل أي تسجيل. «تراجع» يرجّع اللي تغيّر بعدها بالضبط:
/// المفاتيح، التسجيلات، والعناصر اللي انضافت (المنهجية: القاعدة 7).
class UndoSnap {
  UndoSnap._(this._c, this._meta, this._logs, this._oneOffs);

  /// تُؤخذ قبل التسجيل. نمسك الحاوية نفسها عشان «تراجع» يشتغل حتى بعد ما
  /// تنقفل الورقة اللي سجّلت.
  factory UndoSnap.take(BuildContext context) {
    final c = ProviderScope.containerOf(context, listen: false);
    final d = c.read(appDataProvider);
    return UndoSnap._(c, Map.of(d.meta), Map.of(d.logs), {
      for (final o in d.oneOffs) o.id: o,
    });
  }

  final ProviderContainer _c;
  final Map<String, String> _meta;
  final Map<String, ItemLog> _logs;
  final Map<String, OneOff> _oneOffs;

  /// التحديات اللي تمّ يومها بعد هاللقطة.
  List<String> challengeNews() {
    try {
      final now = _c.read(appDataProvider);
      if (!now.meta.containsKey(challengesKey)) return const [];
      final engine = _c.read(engineProvider);
      return challengeNewsOf(
        now.copyWith(meta: _meta, logs: _logs),
        now,
        _c.read(todayProvider),
        fasting: (d) => engine.fastingOn(d) != null,
      );
    } catch (_) {
      return const [];
    }
  }

  Future<void> restore() async {
    final ctrl = _c.read(appDataProvider.notifier);
    final now = _c.read(appDataProvider);
    for (final e in now.meta.entries) {
      final old = _meta[e.key];
      if (old == e.value) continue;
      if (old == null) {
        await ctrl.deleteMeta(e.key);
      } else {
        await ctrl.setMeta(e.key, old);
      }
    }
    for (final e in _meta.entries) {
      if (!now.meta.containsKey(e.key)) await ctrl.setMeta(e.key, e.value);
    }
    for (final e in now.logs.entries) {
      final old = _logs[e.key];
      if (identical(old, e.value)) continue;
      if (old == null) {
        await ctrl.undo(e.value.date, e.value.itemKey);
      } else {
        await ctrl.restoreLog(old);
      }
    }
    for (final e in _logs.entries) {
      if (!now.logs.containsKey(e.key)) await ctrl.restoreLog(e.value);
    }
    for (final o in now.oneOffs) {
      if (!_oneOffs.containsKey(o.id)) await ctrl.deleteOneOff(o.id);
    }
    // جلسة انشالت مع تسجيلها ترجع معه.
    final left = {for (final o in now.oneOffs) o.id};
    for (final o in _oneOffs.values) {
      if (!left.contains(o.id)) await ctrl.addOneOff(o);
    }
  }
}

/// رسالة بعد التسجيل فيها «تراجع».
/// لو التسجيل كمّل يوم تحدي شغّال، نضيف سطره («تحدي المشي: 3 من 7 ✓»):
/// سجّل مرة وحدة، والتحدي ينحسب لحاله.
void undoToast(BuildContext context, UndoSnap snap, String msg) {
  final news = snap.challengeNews();
  toast(
    context,
    news.isEmpty ? msg : '$msg\n${news.join('\n')}',
    actionLabel: 'تراجع',
    onAction: snap.restore,
  );
}
