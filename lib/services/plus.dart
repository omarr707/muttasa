import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../state/providers.dart';

// ---------------------------------------------------------------------------
// «مُتَّسَع بلس»: باقة وحدة. شهري 14.99 مع 7 أيام تجربة مجانية، أو سنوي
// 119.99 وأول سنة بـ 79.99 للمشتركين الجدد («عرض الأوائل» من Apple).
// الأساس (الجدول، الصلاة، الدوام، النوم، الماء، الأدوية) مجاني دائمًا،
// مع حدود بالعدد (umar 2026-12-15): عادات، هدف، قائمة تسوّق، أشخاص،
// وسجلّات آخر 30 يوم. بلس = بدون حدود + الإضافات المتخصصة.
// ---------------------------------------------------------------------------

const plusMonthly = 'app.muttasa.plus.monthly';
const plusYearly = 'app.muttasa.plus.yearly';
const plusIds = {plusMonthly, plusYearly};

/// المختبرين: كل شي مفتوح مجانًا. نسخة المتجر تُبنى بـ
/// `--dart-define=TESTERS_FREE=false`.
const testersFree = bool.fromEnvironment('TESTERS_FREE', defaultValue: true);

/// المفاتيح في meta.
const plusProductKey = 'plus.product';
const plusSinceKey = 'plus.since';

class PlusState {
  const PlusState({
    this.products = const [],
    this.loading = true,
    this.busy = false,
    this.error,
    this.storeOk = false,
  });

  final List<ProductDetails> products;
  final bool loading;
  final bool busy;
  final String? error;

  /// المتجر متاح ومنتجاتنا راجعة منه.
  final bool storeOk;

  ProductDetails? get monthly =>
      products.where((p) => p.id == plusMonthly).firstOrNull;
  ProductDetails? get yearly =>
      products.where((p) => p.id == plusYearly).firstOrNull;

  PlusState copyWith({
    List<ProductDetails>? products,
    bool? loading,
    bool? busy,
    String? error,
    bool clearError = false,
    bool? storeOk,
  }) => PlusState(
    products: products ?? this.products,
    loading: loading ?? this.loading,
    busy: busy ?? this.busy,
    error: clearError ? null : error ?? this.error,
    storeOk: storeOk ?? this.storeOk,
  );
}

class PlusController extends Notifier<PlusState> {
  StreamSubscription<List<PurchaseDetails>>? _sub;

  @override
  PlusState build() {
    ref.onDispose(() => _sub?.cancel());
    unawaited(_init());
    return const PlusState();
  }

  Future<void> _init() async {
    try {
      final iap = InAppPurchase.instance;
      _sub = iap.purchaseStream.listen(
        _onPurchases,
        onError: (_) => state = state.copyWith(busy: false),
      );
      // المتجر ما ردّ؟ ما نخلي الشاشة تدور للأبد.
      const wait = Duration(seconds: 8);
      if (!await iap.isAvailable().timeout(wait)) {
        state = state.copyWith(loading: false, storeOk: false);
        return;
      }
      final r = await iap.queryProductDetails(plusIds).timeout(wait);
      state = state.copyWith(
        loading: false,
        products: r.productDetails,
        storeOk: r.productDetails.isNotEmpty,
      );
    } catch (_) {
      // الاختبارات والمنصات بدون متجر.
      state = state.copyWith(loading: false, storeOk: false);
    }
  }

  Future<void> _onPurchases(List<PurchaseDetails> list) async {
    final ctrl = ref.read(appDataProvider.notifier);
    for (final p in list) {
      switch (p.status) {
        case PurchaseStatus.purchased || PurchaseStatus.restored:
          if (plusIds.contains(p.productID)) {
            await ctrl.setMeta(plusProductKey, p.productID);
            // بداية الاشتراك (والتجربة) مرة وحدة: الاسترجاع والتجديد ما يغيّرونها.
            final meta = ref.read(appDataProvider).meta;
            if (p.status == PurchaseStatus.purchased &&
                (meta[plusSinceKey] ?? '').isEmpty) {
              await ctrl.setMeta(
                plusSinceKey,
                DateTime.now().toIso8601String(),
              );
            }
          }
          state = state.copyWith(busy: false, clearError: true);
        case PurchaseStatus.error:
          state = state.copyWith(
            busy: false,
            error: 'ما تمّ الاشتراك. جرّب مرة ثانية.',
          );
        case PurchaseStatus.canceled:
          state = state.copyWith(busy: false, clearError: true);
        case PurchaseStatus.pending:
          state = state.copyWith(busy: true);
      }
      if (p.pendingCompletePurchase) {
        await InAppPurchase.instance.completePurchase(p);
      }
    }
  }

  Future<void> buy(ProductDetails p) async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      await InAppPurchase.instance.buyNonConsumable(
        purchaseParam: PurchaseParam(productDetails: p),
      );
    } catch (_) {
      state = state.copyWith(
        busy: false,
        error: 'ما قدرنا نفتح المتجر. جرّب بعد شوي.',
      );
    }
  }

  Future<void> restore() async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      await InAppPurchase.instance.restorePurchases();
    } catch (_) {
      state = state.copyWith(error: 'ما قدرنا نسترجع مشترياتك.');
    }
    // لو ما فيه شي يرجع، المتجر ما يرسل شي: نوقف الانتظار.
    await Future<void>.delayed(const Duration(seconds: 4));
    if (state.busy) state = state.copyWith(busy: false);
  }
}

final plusProvider = NotifierProvider<PlusController, PlusState>(
  PlusController.new,
);

/// مشترك (أو مختبر)؟
final plusUnlockedProvider = Provider<bool>((ref) {
  if (testersFree) return true;
  final product = ref.watch(
    appDataProvider.select((d) => d.meta[plusProductKey] ?? ''),
  );
  return product.isNotEmpty;
});

/// أيام التجربة المجانية.
const plusTrialDays = 7;

/// عرض بلس في «تقدّمي» انعرض (أو انقفل) مرة وحدة.
const plusOfferKey = 'plus.offer';

/// آخر مرة وصل فيها حد المجاني (ISO).
const plusLimitKey = 'plus.limitHit';

/// عرض «شهرك معنا» بعد 30 يوم انعرض.
const plusMonthKey = 'plus.offer.month';

/// آخر مرة انعرض فيها العرض الدوري (Day ISO).
const plusLastOfferKey = 'plus.offer.last';

/// متى بدأ الاشتراك، أو null.
DateTime? plusSince(Map<String, String> meta) =>
    DateTime.tryParse(meta[plusSinceKey] ?? '');

/// كم يوم باقي على نهاية التجربة (0..7)، أو null لو مو في تجربة.
int? plusTrialDaysLeft(Map<String, String> meta, DateTime now) {
  if (testersFree || (meta[plusProductKey] ?? '').isEmpty) return null;
  final since = plusSince(meta);
  if (since == null) return null;
  final left = plusTrialDays - now.difference(since).inDays;
  return left < 0 || left > plusTrialDays ? null : left;
}
