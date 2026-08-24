/// One active entitlement the subscriber currently holds.
class ActiveEntitlement {
  final String entitlement;
  final String status;
  final String store;
  final String product;
  final bool willRenew;
  final bool isSandbox;

  /// Raw RFC3339 strings from the API; parse with [expirationDate] / [purchaseDate].
  final String? expiresAtRaw;
  final String? sinceRaw;

  ActiveEntitlement({
    required this.entitlement,
    this.status = '',
    this.store = '',
    this.product = '',
    this.willRenew = false,
    this.isSandbox = false,
    this.expiresAtRaw,
    this.sinceRaw,
  });

  factory ActiveEntitlement.fromJson(Map<String, dynamic> j) => ActiveEntitlement(
        entitlement: j['entitlement'] as String,
        status: (j['status'] ?? '') as String,
        store: (j['store'] ?? '') as String,
        product: (j['product'] ?? '') as String,
        willRenew: (j['will_renew'] ?? false) as bool,
        isSandbox: (j['is_sandbox'] ?? false) as bool,
        expiresAtRaw: j['expires_at'] as String?,
        sinceRaw: j['since'] as String?,
      );

  /// True for a non-expiring (lifetime) entitlement.
  bool get isLifetime => expiresAtRaw == null || expiresAtRaw!.isEmpty;

  DateTime? get expirationDate => _parse(expiresAtRaw);
  DateTime? get purchaseDate => _parse(sinceRaw);

  static DateTime? _parse(String? s) => (s == null || s.isEmpty) ? null : DateTime.tryParse(s);
}

/// A subscriber's entitlement state — the object your UI reads.
///
/// ```dart
/// final info = await EntitleHub.instance.customerInfo();
/// if (info.isActive('pro')) unlockPro();
/// ```
class CustomerInfo {
  final String appUserId;

  /// All active entitlements, in the order the API returned them.
  final List<ActiveEntitlement> entitlements;

  /// Active entitlements keyed by identifier.
  final Map<String, ActiveEntitlement> active;

  CustomerInfo._(this.appUserId, this.entitlements, this.active);

  factory CustomerInfo.fromJson(Map<String, dynamic> j) {
    final list = ((j['active_entitlements'] as List?) ?? [])
        .map((e) => ActiveEntitlement.fromJson(e as Map<String, dynamic>))
        .toList();
    final map = <String, ActiveEntitlement>{};
    for (final e in list) {
      map.putIfAbsent(e.entitlement, () => e);
    }
    return CustomerInfo._(j['app_user_id'] as String, list, map);
  }

  /// True if the subscriber currently holds this entitlement.
  bool isActive(String entitlementId) => active.containsKey(entitlementId);

  /// All active entitlement identifiers.
  List<String> get activeEntitlementIds => active.keys.toList();
}

/// Authoritative single-entitlement check (`POST /v1/check`).
class CheckResult {
  final String appUserId;
  final String entitlement;
  final bool active;
  final String? status;
  final String? store;
  final String? product;
  final bool willRenew;

  /// When inactive: unknown_entitlement | unknown_subscriber | no_active_grant.
  final String? reason;

  CheckResult.fromJson(Map<String, dynamic> j)
      : appUserId = j['app_user_id'] as String,
        entitlement = j['entitlement'] as String,
        active = (j['active'] ?? false) as bool,
        status = j['status'] as String?,
        store = j['store'] as String?,
        product = j['product'] as String?,
        willRenew = (j['will_renew'] ?? false) as bool,
        reason = j['reason'] as String?;
}

/// The project's catalog for building a paywall (`GET /v1/offerings`).
class Offerings {
  final List<Map<String, dynamic>> entitlements;
  final List<Map<String, dynamic>> products;
  Offerings.fromJson(Map<String, dynamic> j)
      : entitlements = ((j['entitlements'] as List?) ?? []).cast<Map<String, dynamic>>(),
        products = ((j['products'] as List?) ?? []).cast<Map<String, dynamic>>();
}

/// Error surfaced by the SDK. Switch on [code] — never match on the message.
class EntitleHubException implements Exception {
  final EntitleHubErrorCode code;
  final String message;
  EntitleHubException(this.code, this.message);
  @override
  String toString() => 'EntitleHubException(${code.name}): $message';
}

enum EntitleHubErrorCode {
  notConfigured,
  productNotFound,
  purchaseCancelled,

  /// The store took payment but hasn't confirmed. Not a failure — the entitlement lands later and
  /// your customer-info listener fires when it does.
  purchasePending,
  purchaseFailed,
  network,
  api,
}
