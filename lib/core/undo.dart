import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';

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
      for (final o in d.oneOffs) o.id,
    });
  }

  final ProviderContainer _c;
  final Map<String, String> _meta;
  final Map<String, ItemLog> _logs;
  final Set<String> _oneOffs;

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
      if (!_oneOffs.contains(o.id)) await ctrl.deleteOneOff(o.id);
    }
  }
}

/// رسالة بعد التسجيل فيها «تراجع».
void undoToast(BuildContext context, UndoSnap snap, String msg) =>
    toast(context, msg, actionLabel: 'تراجع', onAction: snap.restore);
