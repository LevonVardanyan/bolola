import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get_storage/get_storage.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:politicsstatements/redesign/utils/utils.dart';

/// Monthly subscription that unlocks the "watch the original moment on YouTube" link.
///
/// No server: Android restore returns only active purchases and StoreKit 2 restore
/// reads Transaction.currentEntitlements, so a silent restore at launch tells us
/// whether the subscription is active right now.
class SubscriptionService {
  SubscriptionService._();
  static final SubscriptionService instance = SubscriptionService._();

  static const String productId = 'bolola_monthly';
  static const String _cacheKey = 'subscription_active';

  final ValueNotifier<bool> isSubscribed = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isBusy = ValueNotifier<bool>(false);
  ProductDetails? product;
  bool storeAvailable = false;

  StreamSubscription<List<PurchaseDetails>>? _sub;
  bool _sawActive = false;
  bool _initialized = false;
  String _source = '';

  Future<void> init() async {
    if (_initialized || kIsWeb) return;
    _initialized = true;
    isSubscribed.value = GetStorage().read(_cacheKey) ?? false;
    try {
      final iap = InAppPurchase.instance;
      _sub = iap.purchaseStream.listen(_onPurchases, onError: (e) {
        if (kDebugMode) print('Subscription stream error: $e');
      });
      storeAvailable = await iap.isAvailable();
      if (!storeAvailable) return;
      final resp = await iap.queryProductDetails({productId});
      if (resp.productDetails.isNotEmpty) product = resp.productDetails.first;
      await _checkActive();
    } catch (e) {
      if (kDebugMode) print('Subscription init failed: $e');
    }
  }

  /// Silent restore; an active subscription arrives on the purchase stream.
  Future<void> _checkActive() async {
    _sawActive = false;
    await InAppPurchase.instance.restorePurchases();
    await Future.delayed(const Duration(seconds: 4));
    _setActive(_sawActive);
  }

  void _setActive(bool active) {
    isSubscribed.value = active;
    GetStorage().write(_cacheKey, active);
  }

  Future<void> buy(String source) async {
    _source = source;
    sendEvent('subscription_buy_tap', {
      'source': source,
      'product_loaded': product != null ? 1 : 0,
      'store_available': storeAvailable ? 1 : 0,
      'price': product?.price ?? '',
    });
    final p = product;
    if (p == null) return;
    isBusy.value = true;
    try {
      await InAppPurchase.instance.buyNonConsumable(purchaseParam: PurchaseParam(productDetails: p));
    } catch (e) {
      isBusy.value = false;
      sendEvent('subscription_buy_error', {'source': source, 'error': e.toString().substring(0, e.toString().length.clamp(0, 99))});
    }
  }

  Future<void> restore(String source) async {
    sendEvent('subscription_restore_tap', {'source': source, 'was_active': isSubscribed.value ? 1 : 0});
    isBusy.value = true;
    try {
      await _checkActive();
    } finally {
      isBusy.value = false;
    }
    sendEvent('subscription_restore_result', {'source': source, 'active': isSubscribed.value ? 1 : 0});
  }

  Future<void> _onPurchases(List<PurchaseDetails> purchases) async {
    for (final p in purchases) {
      if (p.productID != productId) continue;
      switch (p.status) {
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          _sawActive = true;
          final wasActive = isSubscribed.value;
          _setActive(true);
          if (p.status == PurchaseStatus.purchased && !wasActive) {
            sendEvent('subscription_purchased', {'source': _source, 'price': product?.price ?? ''});
          }
          isBusy.value = false;
          break;
        case PurchaseStatus.error:
          sendEvent('subscription_buy_error', {'source': _source, 'error': p.error?.message ?? 'unknown'});
          isBusy.value = false;
          break;
        case PurchaseStatus.canceled:
          sendEvent('subscription_buy_cancel', {'source': _source});
          isBusy.value = false;
          break;
        case PurchaseStatus.pending:
          break;
      }
      if (p.pendingCompletePurchase) {
        await InAppPurchase.instance.completePurchase(p);
      }
    }
  }

  void dispose() => _sub?.cancel();
}
