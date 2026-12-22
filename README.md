# Branta Dart SDK

Dart and Flutter SDK for [Branta](https://developer.branta.pro).

Status handling and parent platforms are in the [developer docs](https://developer.branta.pro).

## Install

```bash
dart pub add branta
```

## Send

```dart
import 'package:branta/branta.dart';

final service = BrantaService(
  environment: BrantaEnvironment.production,
);

final result = await service.verify(input); // scanned QR or pasted text

switch (result.status) {
  case VerifyStatus.match:
    // verified: result.payments, result.matchedDestinations, result.verifyUrl
    break;
  case VerifyStatus.unknown:
    break;
  case VerifyStatus.tampered:
    break;
  case VerifyStatus.incomplete:
    break;
}
```

What to show for each status: [Send](https://developer.branta.pro/setup/send). What produces each status: [Status rules](https://developer.branta.pro/setup/send/status-rules).

## Receive

```dart
import 'package:branta/branta.dart';

final service = BrantaService(
  environment: BrantaEnvironment.production,
  apiKey: '<api-key>',
);

final payment = PaymentBuilder()
    .setDescription('Invoice #12345')
    .addDestination('bc1q…', type: DestinationType.bitcoinAddress)
    .setTtl(600) // seconds. Omit to use the server default. 0 posts as 30 seconds.
    .build();

final result = await service.addPayment(payment);
// Store result.secret with the invoice. Put branta_id and branta_secret on the QR.
// Link the sender to result.verifyUrl.
```

`addPayment` accepts the types on [Destination types](https://developer.branta.pro/destination-types).

### Brand

A platform that posts with a shared key can tag a payment with the payee (the brand): a name plus optional logo URLs.

```dart
final payment = PaymentBuilder()
    .addDestination('bc1q…', type: DestinationType.bitcoinAddress)
    .setBrand(
      'Acme',
      logoUrl: 'https://…/logo.png',
      logoLightUrl: 'https://…/logo-light.png',
    )
    .build();
```

### HMAC signing

Create a Secret in Guardrail and pass it as `hmacSecret`. The service signs each `addPayment`. Keep it server-side. See [HMAC signing](https://developer.branta.pro/setup/receive/hmac-signing).

```dart
final service = BrantaService(
  environment: BrantaEnvironment.production,
  apiKey: '<api-key>',
  hmacSecret: '<secret>',
);
```

### API key and environment

New keys start with `branta_live_` (production) or `branta_staging_` (staging). If the key's prefix does not match the `environment` you set, `addPayment` throws `BrantaPaymentException` with `reason == BrantaPaymentExceptionReason.apiKeyWrongEnvironment` (`'api_key_wrong_environment'`) before sending anything, and `isApiKeyValid` returns `false`. Keys issued before prefixes existed have none and are not checked.

### Timeout

Each HTTP call stops waiting after 30 seconds. Pass `timeout` to `BrantaService` to change that. It must be a positive `Duration`, or the constructor throws `ArgumentError`. A lookup that times out is `incomplete`. A post that times out throws.

```dart
final service = BrantaService(
  environment: BrantaEnvironment.production,
  apiKey: '<api-key>',
  timeout: const Duration(seconds: 10),
);
```

## Upgrading from 4.x

5.0 has three breaking changes. Nothing else in the public API changed, and the wire format is the same.

1. **`childPlatform` is gone.** Replace `setChildPlatform(...)` with `setBrand(...)`, and read `Payment.brand` instead of `Payment.childPlatform`. The SDK no longer reads `child_platform` from a response.
2. **New API hosts.** `BrantaEnvironment.production` and `staging` now use `https://api.branta.pro` and `https://api.staging.branta.pro`. If you allow-list outbound hosts, add them. If you sign requests yourself, sign the host you send to. `verifyUrl` and hosted logo URLs carry the new host. The old hosts keep serving the API.
3. **API keys are checked against the environment.** A key that starts with `branta_live_`, `branta_staging_` or `branta_dev_` must match the `environment` you set. A mismatch throws `api_key_wrong_environment` and `isApiKeyValid` returns `false`, with no request sent. Keys without a prefix are not checked. Use a production key with `production` and a staging key with `staging`.

New and optional: `timeout` on `BrantaService`.

[Changelog](CHANGELOG.md)
