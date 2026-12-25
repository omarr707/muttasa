import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/home/groups.dart';
import '../state/providers.dart';

// ---------------------------------------------------------------------------
// إشعارات المجموعات وهي مقفولة (APNs). الرمز ينحفظ في push_tokens،
// والسيرفر (دالة group-notify) يقرر مين يوصله ويحترم الكتم والحجب.
// ضغطة الإشعار تفتح البطاقة نفسها.
// ---------------------------------------------------------------------------

/// «أخفِ التفاصيل على شاشة القفل» (لكل المجموعات).
const pushHideKey = 'push.hide';

class PushService {
  PushService._();
  static final instance = PushService._();
  static const _ch = MethodChannel('muttasa/push');

  String? token;

  /// ضغطة إشعار: {group, item}.
  final taps = StreamController<Map<String, String>>.broadcast();
  final _tokens = StreamController<String>.broadcast();
  Stream<String> get tokens => _tokens.stream;
  var _started = false;

  void start() {
    if (_started || !Platform.isIOS) return;
    _started = true;
    _ch.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'token':
          token = call.arguments as String?;
          if (token != null) _tokens.add(token!);
        case 'tap':
          final m = _payload(call.arguments);
          if (m != null) taps.add(m);
      }
      return null;
    });
  }

  /// يطلب الإذن (مرة) ويسجّل الجهاز.
  Future<void> register() async {
    if (!Platform.isIOS) return;
    start();
    try {
      await _ch.invokeMethod<void>('register');
    } catch (_) {}
  }

  /// الإشعار اللي فتح التطبيق وهو مقفول.
  Future<Map<String, String>?> launchTap() async {
    if (!Platform.isIOS) return null;
    try {
      return _payload(await _ch.invokeMethod<Object?>('launch'));
    } catch (_) {
      return null;
    }
  }

  Map<String, String>? _payload(Object? a) {
    if (a is! Map) return null;
    final g = a['group'];
    if (g is! String) return null;
    return {'group': g, if (a['item'] is String) 'item': a['item'] as String};
  }
}

/// يحفظ رمز الجهاز في السيرفر لما يكون فيه حساب.
Future<void> syncPushToken(Ref ref) async {
  final r = ref.read(groupsRemoteProvider);
  final t = PushService.instance.token;
  if (r == null || t == null) return;
  final hide = ref.read(appDataProvider).meta[pushHideKey] == '1';
  try {
    await r.registerPush(t, 'ios', hideDetails: hide);
  } catch (_) {}
}

final pushSyncProvider = Provider<void>((ref) {
  ref.watch(groupsRemoteProvider);
  ref.watch(appDataProvider.select((d) => d.meta[pushHideKey]));
  final sub = PushService.instance.tokens.listen((_) => syncPushToken(ref));
  ref.onDispose(sub.cancel);
  unawaited(syncPushToken(ref));
});

Future<void> setPushHidden(WidgetRef ref, bool v) async {
  final ctrl = ref.read(appDataProvider.notifier);
  if (v) {
    await ctrl.setMeta(pushHideKey, '1');
  } else {
    await ctrl.deleteMeta(pushHideKey);
  }
}
