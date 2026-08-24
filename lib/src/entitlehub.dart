import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:in_app_purchase/in_app_purchase.dart';

import 'http.dart';
import 'models.dart';

/// The EntitleHub SDK for Flutter.
///
/// Configure once with your **publishable** key, then buy products and ask what the user is entitled
/// to. Purchases go through `in_app_purchase`; EntitleHub verifies the receipt/token server-side and
/// resolves it to durable entitlements.
///
/// ```dart
/// EntitleHub.instance.configure(apiKey: 'pk_live_…', appUserId: user.id);
///
/// final info = await EntitleHub.instance.purchase('pro_monthly', isSubscription: true);
/// if (info.isActive('pro')) unlockPro();
/// ```
class EntitleHub {
  EntitleHub._();
  static final EntitleHub instance = EntitleHub._();

  static const _defaultBaseUrl = 'https://entitlehub.com/v1';

  EntitleHubHttp? _http;
  String _appUserId = '';
  Duration _cacheTtl = const Duration(minutes: 5);

  CustomerInfo? _cached;
  DateTime? _cachedAt;

  final InAppPurchase _iap = InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _purchaseSub;
  final Map<String, Completer<CustomerInfo>> _pending = {};

  final StreamController<CustomerInfo> _infoController = StreamController<CustomerInfo>.broadcast();

  /// Emits whenever [CustomerInfo] refreshes (purchase, restore, renewal).
  Stream<CustomerInfo> get customerInfoStream => _infoController.stream;

  // MARK: - Configuration

  /// Configure the SDK. Call once, at app startup, after you know your user's id.
  /// Never pass a secret (`sk_`) key to a client app — use your publishable (`pk_`) key.
  void configure({required String apiKey, required String appUserId, String? baseUrl}) {
    assert(!apiKey.startsWith('sk_'), 'Never use a secret (sk_) key in a client app — use your publishable (pk_) key.');
    _http = EntitleHubHttp((baseUrl ?? _defaultBaseUrl).replaceAll(RegExp(r'/$'), ''), apiKey);
    _appUserId = appUserId;
    _listenToPurchases();
  }

  set cacheTtl(Duration d) => _cacheTtl = d;

  // MARK: - Identity

  /// Switch the acting user (e.g. after your own login). Clears the cache and fetches fresh.
  Future<CustomerInfo> logIn(String appUserId) async {
    _requireConfig();
    _appUserId = appUserId;
    _cached = null;
    return _fetchCustomerInfo();
  }

  /// Forget the cached user's info. Pair with your own logout.
  void logOut() => _cached = null;

  // MARK: - Entitlements

  /// The subscriber's active entitlements. Cached for the TTL; pass [forceRefresh] to hit the server.
  Future<CustomerInfo> customerInfo({bool forceRefresh = false}) async {
    _requireConfig();
    final c = _cached;
    if (!forceRefresh && c != null && _cachedAt != null && DateTime.now().difference(_cachedAt!) < _cacheTtl) {
      return c;
    }
    return _fetchCustomerInfo();
  }

  /// Convenience: is the user entitled right now? Uses cached [CustomerInfo].
  Future<bool> isEntitled(String entitlementId) async => (await customerInfo()).isActive(entitlementId);

  /// Authoritative single-entitlement check — always hits the server, includes the reason if inactive.
  Future<CheckResult> check(String entitlementId, {bool sandbox = false}) async {
    final http = _requireConfig();
    final raw = await http.post('/check', {
      'app_user_id': _appUserId,
      'entitlement': entitlementId,
      'sandbox': sandbox,
    });
    return CheckResult.fromJson(raw);
  }

  /// The project's entitlements + products — for building a paywall.
  Future<Offerings> offerings() async {
    final http = _requireConfig();
    return Offerings.fromJson(await http.get('/offerings'));
  }

  // MARK: - Purchases (in_app_purchase)

  /// Fetch store product details for a set of ids (prices, localized titles).
  Future<List<ProductDetails>> products(Set<String> productIds) async {
    final resp = await _iap.queryProductDetails(productIds);
    return resp.productDetails;
  }

  /// Buy a product: launches the native purchase sheet, reports the receipt to EntitleHub, and
  /// returns the updated entitlements. Throws [EntitleHubException] on cancel/pending/failure.
  Future<CustomerInfo> purchase(String productId, {bool isSubscription = false, bool isConsumable = false}) async {
    _requireConfig();
    final resp = await _iap.queryProductDetails({productId});
    if (resp.productDetails.isEmpty) {
      throw EntitleHubException(EntitleHubErrorCode.productNotFound, 'No store product found for id "$productId".');
    }
    final param = PurchaseParam(productDetails: resp.productDetails.first);
    final completer = Completer<CustomerInfo>();
    _pending[productId] = completer;
    try {
      if (isConsumable && !isSubscription) {
        await _iap.buyConsumable(purchaseParam: param);
      } else {
        await _iap.buyNonConsumable(purchaseParam: param);
      }
      return await completer.future;
    } finally {
      _pending.remove(productId);
    }
  }

  /// Re-report owned purchases to EntitleHub, then return fresh [CustomerInfo]. Survives reinstalls.
  Future<CustomerInfo> restorePurchases() async {
    _requireConfig();
    await _iap.restorePurchases();
    // Restored purchases arrive on the stream and are reported by the listener; give them a moment,
    // then read through.
    await Future<void>.delayed(const Duration(seconds: 2));
    return customerInfo(forceRefresh: true);
  }

  // MARK: - Internals

  EntitleHubHttp _requireConfig() {
    final http = _http;
    if (http == null) {
      throw EntitleHubException(EntitleHubErrorCode.notConfigured, 'EntitleHub.instance.configure() has not been called.');
    }
    return http;
  }

  void _listenToPurchases() {
    _purchaseSub ??= _iap.purchaseStream.listen((purchases) {
      for (final p in purchases) {
        _handlePurchase(p);
      }
    });
  }

  Future<void> _handlePurchase(PurchaseDetails p) async {
    final completer = _pending[p.productID];
    switch (p.status) {
      case PurchaseStatus.pending:
        completer?.completeError(
          EntitleHubException(EntitleHubErrorCode.purchasePending, 'The purchase is pending store confirmation.'),
        );
        return;
      case PurchaseStatus.canceled:
        completer?.completeError(
          EntitleHubException(EntitleHubErrorCode.purchaseCancelled, 'The user cancelled the purchase.'),
        );
        return;
      case PurchaseStatus.error:
        completer?.completeError(
          EntitleHubException(EntitleHubErrorCode.purchaseFailed, p.error?.message ?? 'The purchase failed.'),
        );
        return;
      case PurchaseStatus.purchased:
      case PurchaseStatus.restored:
        try {
          final info = await _report(p);
          completer?.complete(info);
        } catch (e) {
          completer?.completeError(e);
        } finally {
          if (p.pendingCompletePurchase) {
            await _iap.completePurchase(p);
          }
        }
        return;
    }
  }

  Future<CustomerInfo> _report(PurchaseDetails p) async {
    final http = _requireConfig();
    final token = p.verificationData.serverVerificationData;
    // iOS StoreKit 2 gives a signed transaction (JWS); Android gives the Play purchase token.
    final body = defaultTargetPlatform == TargetPlatform.iOS
        ? {'signed_transaction': token}
        : {'store': 'play', 'store_product_id': p.productID, 'purchase_token': token, 'is_subscription': true};
    final raw = await http.post('/subscribers/${Uri.encodeComponent(_appUserId)}/purchases', body);
    return _store(CustomerInfo.fromJson(raw));
  }

  Future<CustomerInfo> _fetchCustomerInfo() async {
    final http = _requireConfig();
    final raw = await http.get('/subscribers/${Uri.encodeComponent(_appUserId)}');
    return _store(CustomerInfo.fromJson(raw));
  }

  CustomerInfo _store(CustomerInfo info) {
    _cached = info;
    _cachedAt = DateTime.now();
    if (!_infoController.isClosed) _infoController.add(info);
    return info;
  }
}
