# Changelog

## 0.1.0 — 2026-08-23

Initial release — Flutter SDK over `in_app_purchase`.

- `EntitleHub.instance.configure(apiKey, appUserId)`, `logIn`, `logOut`.
- `customerInfo(forceRefresh)` with a TTL cache, `isEntitled`, `check` (authoritative), `offerings`.
- `purchase(productId, isSubscription, isConsumable)` and `restorePurchases()` — report the receipt
  (iOS StoreKit 2 JWS) or Play purchase token to EntitleHub for server-side verification.
- `customerInfoStream` for reactive UI; a persistent purchase-stream listener reports renewals/restores.
- Pending-purchase handling (`purchasePending`), typed `EntitleHubException`.
- Reports `flutter/<version>` so the dashboard can flag an out-of-date SDK.
