# EntitleHub — Flutter SDK

In-app purchases and entitlements for Flutter. Purchases run through
[`in_app_purchase`](https://pub.dev/packages/in_app_purchase); EntitleHub verifies the receipt/token
server-side and turns it into durable entitlements you check with one call — `isActive('pro')`.

- iOS + Android · Dart 3, `Future`/`Stream` API
- Publishable key only — no secret ever ships in your app
- Auto-reports renewals and restores via the purchase stream

## Install

Until it's on pub.dev, add it as a git dependency in `pubspec.yaml`:

```yaml
dependencies:
  entitlehub:
    git:
      url: https://github.com/DanCue44/entitlehub-flutter
      ref: "0.1.0"
  in_app_purchase: ^3.2.0
```

## Quick start

```dart
import 'package:entitlehub/entitlehub.dart';

// At startup, once you know your user's id:
EntitleHub.instance.configure(apiKey: 'pk_live_…', appUserId: user.id);

// Gate a feature:
if (await EntitleHub.instance.isEntitled('pro')) unlockPro();

// Buy something (native sheet → verified → updated entitlements):
try {
  final info = await EntitleHub.instance.purchase('pro_monthly', isSubscription: true);
  if (info.isActive('pro')) unlockPro();
} on EntitleHubException catch (e) {
  switch (e.code) {
    case EntitleHubErrorCode.purchaseCancelled: break; // user backed out
    case EntitleHubErrorCode.purchasePending: break;   // deferred — not a failure; lands later
    default: showError(e.message);
  }
}

// Restore (new device / reinstall):
final info = await EntitleHub.instance.restorePurchases();
```

## React to changes

```dart
final sub = EntitleHub.instance.customerInfoStream.listen((info) {
  setState(() => isPro = info.isActive('pro'));
});
// later: sub.cancel();
```

## Errors

`EntitleHubException` — switch on `.code`, never the message: `notConfigured`, `productNotFound`,
`purchaseCancelled`, `purchasePending` (not a failure), `purchaseFailed`, `network`, `api`.

## iOS note

EntitleHub verifies Apple purchases as **StoreKit 2** signed transactions (JWS). Enable StoreKit 2
in `in_app_purchase` so `serverVerificationData` is a JWS. Android sends the Play purchase token,
validated against your project's Play service-account credential (set in EntitleHub → Settings).

## What it reports

Only your publishable key and `flutter/<version>` (so the dashboard can flag an out-of-date SDK). No
device identifiers, no PII. Receipts/tokens are verified on EntitleHub's servers — a forged one can't
grant anything.
