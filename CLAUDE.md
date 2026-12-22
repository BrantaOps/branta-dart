# Branta Dart SDK

Dart SDK published as `branta` on pub.dev. Consumers (wallets, platforms, parent platforms) call `BrantaService` to look up or post payments to Branta. `README.md` is the install, constructor, and samples guide.

## Behavior contract

What `verify` returns and how native ETH, ERC-681, Solana Pay, `tron:`, and `ton://transfer` URIs and Spark invoices are parsed: [Status rules](https://developer.branta.pro/setup/send/status-rules). Which rails encrypt with what key: [Encryption](https://developer.branta.pro/setup/receive/encryption). Send handling is on [Send](https://developer.branta.pro/setup/send), and the type list on [Destination types](https://developer.branta.pro/destination-types). Do not restate them here. Change the docs first, then the SDK.

Invariants that break silently. Check them before you change `verify` or `addPayment`:

- A raw on-chain address (including `tb1` / `bcrt1` / bare `0x`) is `unknown` and does not GET.
- A swapped address is `tampered`. `unknown`, `tampered`, and `incomplete` are returned, never thrown.
- The token is `matchedDestinations[].type`, never the URI scheme.
- A logo-domain mismatch throws. Every other lookup failure is a status.
- `addPayment` encrypts a copy and leaves the caller's `Payment` unchanged.
- The payment POST sends `X-Branta-SDK: <language>/<version>`. A GET never does. [SDK header](https://developer.branta.pro/tech/api/receive#sdk-header)
- `test/fixtures/native-eth-uris.json` is the native ETH URI vector list shared by every Branta SDK. Change a vector in all of them together.
- `test/fixtures/spark-invoices.json` is the Spark invoice list shared by every Branta SDK: parse vectors (what is and is not an invoice) and the derived-key vector (secret and ciphertext). Change a vector in all of them together.
- `test/fixtures/brand-lookups.json` is the shared-key brand lookup list shared by every Branta SDK: the raw GET body and what `verify` must expose. Change a case in all of them together.
- Keep parity with every 5.x Branta SDK. A public method added or changed here is mirrored in each of them.

## Dart specifics

- A logo-domain mismatch throws `BrantaPaymentException`.
- `setBrand` is the method and `brand` is the wire field. `setChildPlatform`, `Payment.childPlatform`, and the `child_platform` field were removed in 5.0. Do not read it from a response, and never send it.
- API keys are `branta_live_<hex>` (production), `branta_staging_<hex>` (staging) or `branta_dev_<hex>` (localhost). A key whose prefix names another environment than the one set makes `addPayment` throw `BrantaPaymentException` with `reason` `BrantaPaymentExceptionReason.apiKeyWrongEnvironment`, and `isApiKeyValid` return `false`, before any request. A key with no known prefix is not checked. `verify` uses no key and is not checked.
- `BrantaEnvironment` uses the API hosts (`api.branta.pro`, `api.staging.branta.pro`). `timeout` on `BrantaService` sets the per-call limit (default 30 seconds).
- `hmacSecret` signs `POST /v2/payments` for platforms with Require HMAC on. It is not deprecated.
- `DestinationType` is only what `addPayment` accepts. There is no `usdc_ton`. It waits on a named TON USDC jetton master.

## Commands

```bash
dart test
dart analyze
make coverage
```

Live example-QR lookups run only when `BRANTA_RUN_INTEGRATION=1`.

Release: bump `version` in `pubspec.yaml` and `brantaSdkVersion` in `lib/src/sdk_version.dart` (a test checks they match), add a `CHANGELOG.md` entry, `dart pub publish`, then tag the release commit `vX.Y.Z` and push the tag. Do not publish until asked.

## Layout

Public API is whatever `lib/branta.dart` exports: `BrantaService`, `PaymentBuilder`, `BrantaApiOptions`, `BrantaEnvironment`, `DestinationType`, `VerifyResult`, and the payment models. Export `DestinationType` only from the enum library — do not re-export `evmTokenRails`, `evmTokenType`, `solanaTokenRails`, `solanaTokenType`, `isSolanaType`, `tronTokenRails`, `tronTokenType`, `isTronType`, `tonTokenRails`, `tonTokenType`, `isTonType`, or `isSecretKeyAddressType`.

- `lib/src/services/branta_service.dart` orchestrates encrypt/decrypt around HTTP. `branta_client.dart` is the raw HTTP layer. Do not export it.
