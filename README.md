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
