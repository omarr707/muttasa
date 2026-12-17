import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/sync_store.dart';
import '../../state/providers.dart';
import 'sync_codec.dart';
import 'sync_engine.dart';
import 'supabase_remote.dart';

/// مشروع Supabase «Muttasa». المفتاح عام بطبيعته وتحميه صلاحيات القاعدة.
const cloudUrl = 'https://ozlbggwvicktxxmpzkgr.supabase.co';
const cloudKey = 'sb_publishable_CJwDfpRCq-U8eq0b7aa5oQ_6yon1Tq9';

/// مفاتيح Google (مشروع Google Cloud «Muttasa»). عامة ومسجّلة في Supabase.
const googleWebClientId =
    '712726334857-trgkks9h1kd6nb47d9sg7mvdso6c832r.apps.googleusercontent.com';
const googleIosClientId =
    '712726334857-itvimij8ncmrobqqq3n0j46hlp0e54oq.apps.googleusercontent.com';

/// يُشغّل مرة وحدة في main. لو فشل (بدون نت مثلًا) التطبيق يكمل عادي.
Future<void> initCloud() async {
  try {
    await Supabase.initialize(url: cloudUrl, anonKey: cloudKey);
    CloudController.available = true;
  } catch (_) {
    CloudController.available = false;
  }
}

enum CloudPhase { off, signedIn, syncing, error }

/// بعد أول دخول: وش نسوي لو في السحابة بيانات وهذا الجهاز فيه بيانات بعد.
enum FirstLink { restore, merge }

class CloudState {
  const CloudState({
    this.phase = CloudPhase.off,
    this.email,
    this.provider,
    this.lastSyncAt,
    this.error,
  });

  final CloudPhase phase;
  final String? email;

  /// طريقة الدخول: apple أو email.
  final String? provider;
  final DateTime? lastSyncAt;
  final String? error;

  bool get signedIn => phase != CloudPhase.off;

  CloudState copyWith({
    CloudPhase? phase,
    String? email,
    DateTime? lastSyncAt,
    String? error,
    bool clearError = false,
  }) => CloudState(
    phase: phase ?? this.phase,
    email: email ?? this.email,
    provider: provider,
    lastSyncAt: lastSyncAt ?? this.lastSyncAt,
    error: clearError ? null : (error ?? this.error),
  );
}

final cloudProvider = NotifierProvider<CloudController, CloudState>(
  CloudController.new,
);

/// الحساب والمزامنة. كل شي اختياري: بدون دخول التطبيق مثل ما هو.
class CloudController extends Notifier<CloudState> {
  static bool available = false;
  static const _secure = FlutterSecureStorage();

  SyncEngine? _engine;
  Timer? _debounce;
  Timer? _periodic;
  AppLifecycleListener? _life;
  bool _running = false;
  bool _listening = false;
  bool _again = false;

  SupabaseClient get _client => Supabase.instance.client;

  @override
  CloudState build() {
    ref.onDispose(() {
      _debounce?.cancel();
      _periodic?.cancel();
      _life?.dispose();
    });
    if (!available) return const CloudState();
    final user = _client.auth.currentUser;
    if (user == null) return const CloudState();
    _start();
    return CloudState(
      phase: CloudPhase.signedIn,
      email: user.email,
      provider: _provider(user),
      lastSyncAt: _lastSync(),
    );
  }

  static String? _provider(User user) =>
      user.appMetadata['provider'] as String?;

  DateTime? _lastSync() {
    final v = ref.read(appDataProvider).meta['sync.lastAt'];
    final ms = int.tryParse(v ?? '');
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// يشغّل المزامنة: الحين، وعند الرجوع للتطبيق، وبعد كل تعديل بثواني، وكل 5 دقايق.
  void _start() {
    _life ??= AppLifecycleListener(onResume: () => unawaited(syncNow()));
    _periodic ??= Timer.periodic(
      const Duration(minutes: 5),
      (_) => unawaited(syncNow()),
    );
    if (!_listening) {
      _listening = true;
      ref.listen(appDataProvider, (_, _) {
        if (!state.signedIn) return;
        _debounce?.cancel();
        _debounce = Timer(
          const Duration(seconds: 6),
          () => unawaited(syncNow()),
        );
      });
    }
    Future<void>.microtask(syncNow);
  }

  Future<SyncEngine> _engineFor(String userId) async {
    if (_engine != null && _engine!.remote.userId == userId) return _engine!;
    final repo = ref.read(repositoryProvider);
    final remote = SupabaseRemote(_client);
    final cacheName = 'muttasa.cloud.key.$userId';
    var key = await _secure.read(key: cacheName);
    if (key == null) {
      key = await remote.dataKey(SyncCodec.newKey());
      await _secure.write(key: cacheName, value: key);
    }
    return _engine = SyncEngine(
      SyncStore(repo.db, repo.deviceId),
      remote,
      SyncCodec.fromBase64(key),
    );
  }

  /// رفع ثم سحب. ما يرمي أخطاء: يحفظ الخطأ في الحالة ويحاول المرة الجاية.
  Future<void> syncNow() async {
    if (!available || _client.auth.currentUser == null) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    state = state.copyWith(phase: CloudPhase.syncing, clearError: true);
    try {
      final engine = await _engineFor(_client.auth.currentUser!.id);
      final r = await engine.sync();
      if (r.pulled > 0) {
        await ref.read(appDataProvider.notifier).reloadFromDb();
      }
      final now = DateTime.now();
      await engine.store.setLocal(
        'meta.sync.lastAt',
        '${now.millisecondsSinceEpoch}',
      );
      state = state.copyWith(phase: CloudPhase.signedIn, lastSyncAt: now);
    } catch (e) {
      state = state.copyWith(phase: CloudPhase.error, error: _friendly(e));
    } finally {
      _running = false;
      if (_again) {
        _again = false;
        unawaited(syncNow());
      }
    }
  }

  static String _friendly(Object e) {
    final s = '$e';
    if (s.contains('SocketException') || s.contains('Failed host lookup')) {
      return 'ما فيه اتصال. نكمل لما يرجع النت.';
    }
    return 'ما قدرنا نزامن الحين. نحاول بعد شوي.';
  }

  // --------------------------------------------------------------------------
  // الدخول
  // --------------------------------------------------------------------------

  /// يرسل رمز (6 إلى 8 أرقام حسب إعداد Supabase) على الإيميل.
  Future<void> sendEmailCode(String email) =>
      _client.auth.signInWithOtp(email: email.trim(), shouldCreateUser: true);

  Future<void> verifyEmailCode(String email, String code) async {
    await _client.auth.verifyOTP(
      email: email.trim(),
      token: code.trim(),
      type: OtpType.email,
    );
  }

  /// دخول Apple من الجوال نفسه (بدون متصفح).
  Future<void> signInWithApple() async {
    final raw = _nonce();
    final hashed = sha256.convert(utf8.encode(raw)).toString();
    final cred = await SignInWithApple.getAppleIDCredential(
      scopes: const [AppleIDAuthorizationScopes.email],
      nonce: hashed,
    );
    final token = cred.identityToken;
    if (token == null) throw const AuthException('ما وصلنا رد من Apple');
    await _client.auth.signInWithIdToken(
      provider: OAuthProvider.apple,
      idToken: token,
      nonce: raw,
    );
  }

  static bool _googleReady = false;

  /// دخول Google من الجوال نفسه: نأخذ idToken ونعطيه Supabase.
  Future<void> signInWithGoogle() async {
    final g = GoogleSignIn.instance;
    if (!_googleReady) {
      await g.initialize(
        clientId: defaultTargetPlatform == TargetPlatform.iOS
            ? googleIosClientId
            : null,
        serverClientId: googleWebClientId,
      );
      _googleReady = true;
    }
    final account = await g.authenticate();
    final token = account.authentication.idToken;
    if (token == null) throw const AuthException('ما وصلنا رد من Google');
    await _client.auth.signInWithIdToken(
      provider: OAuthProvider.google,
      idToken: token,
    );
  }

  static String _nonce() {
    const chars =
        '0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._';
    final r = Random.secure();
    return List.generate(32, (_) => chars[r.nextInt(chars.length)]).join();
  }

  /// بعد الدخول: هل السحابة فيها بيانات وهذا الجهاز فيه بيانات بعد؟
  /// لو نعم، الشاشة تسأل المستخدم ثم تنادي [link]. غير كذا نربط مباشرة.
  Future<bool> needsFirstLinkChoice() async {
    final user = _client.auth.currentUser!;
    final engine = await _engineFor(user.id);
    final linked = await engine.store.kv(SyncEngine.userKey);
    if (linked == user.id) return false;
    final hasLocal = ref.read(appDataProvider).profile != null;
    if (!hasLocal) return false;
    return engine.remote.hasAnyRecord();
  }

  /// يربط الجهاز بالحساب ويبدأ المزامنة.
  /// [FirstLink.restore]: يمسح بيانات الجهاز ويرجّع اللي في السحابة.
  Future<void> link({FirstLink mode = FirstLink.merge}) async {
    final user = _client.auth.currentUser!;
    final engine = await _engineFor(user.id);
    final linked = await engine.store.kv(SyncEngine.userKey);
    if (linked != user.id) {
      if (mode == FirstLink.restore) {
        await ref.read(repositoryProvider).wipe();
      }
      await engine.resetCursors();
      await engine.store.setLocal(SyncEngine.userKey, user.id);
    }
    state = CloudState(
      phase: CloudPhase.signedIn,
      email: user.email,
      provider: _provider(user),
    );
    _start();
    await syncNow();
    if (mode == FirstLink.restore) {
      await ref.read(appDataProvider.notifier).reloadFromDb();
    }
  }

  /// يطلع من الحساب. بيانات الجهاز تبقى زي ما هي.
  Future<void> signOut() async {
    await syncNow();
    _stop();
    await _client.auth.signOut();
    state = const CloudState();
  }

  /// يحذف الحساب وكل اللي في السحابة. بيانات الجهاز تبقى.
  Future<void> deleteAccount() async {
    final uid = _client.auth.currentUser?.id;
    await _client.rpc<void>('delete_my_account');
    _stop();
    if (uid != null) await _secure.delete(key: 'muttasa.cloud.key.$uid');
    await SyncStore(
      ref.read(repositoryProvider).db,
      ref.read(repositoryProvider).deviceId,
    ).setLocal(SyncEngine.userKey, '');
    try {
      await _client.auth.signOut();
    } catch (_) {}
    state = const CloudState();
  }

  void _stop() {
    _debounce?.cancel();
    _periodic?.cancel();
    _periodic = null;
    _life?.dispose();
    _life = null;
    _engine = null;
  }
}
