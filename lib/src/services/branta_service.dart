import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import '../classes/branta_api_options.dart';
import '../enums/branta_environment.dart';
import '../enums/destination_type.dart';
import '../exceptions/branta_payment_exception.dart';
import '../exceptions/incomplete_error.dart';
import '../helpers/branta_extensions.dart';
import '../classes/uuid_secret_generator.dart';
import '../classes/qr_parser.dart';
import '../classes/aes_encryption_service.dart';
import '../interfaces/aes_encryption.dart';
import '../interfaces/branta_client.dart';
import '../interfaces/secret_generator.dart';
import '../models/add_payment_result.dart';
import '../models/destination.dart';
import '../models/payment.dart';
import '../models/platform.dart';
import '../models/verify_result.dart';
import 'http_branta_client.dart';

class _TamperedError implements Exception {}

List<Destination> _matchedDestinationsFrom(List<Payment> payments) => [
  for (final payment in payments)
    for (final destination in payment.destinations)
      if (!destination.isEncrypted) destination,
];

VerifyResult _toVerifyResult(List<Payment> payments, String verifyUrl) =>
    payments.isEmpty
    ? VerifyResult(status: VerifyStatus.unknown, verifyUrl: verifyUrl)
    : VerifyResult(
        status: VerifyStatus.match,
        payments: payments,
        matchedDestinations: _matchedDestinationsFrom(payments),
        verifyUrl: verifyUrl,
      );

/// Encrypt and post this copy. A failed post must leave the caller's Payment reusable.
Payment _copyPayment(Payment payment) {
  Platform? copyPlatform(Platform? platform) => platform == null
      ? null
      : Platform(
          name: platform.name,
          logoUrl: platform.logoUrl,
          logoLightUrl: platform.logoLightUrl,
        );

  return Payment(
    description: payment.description,
    destinations: payment.destinations
        .map(
          (destination) => Destination(
            value: destination.value,
            isPrimary: destination.isPrimary,
            isEncrypted: destination.isEncrypted,
            type: destination.type,
            id: destination.id,
            encryptedDek: destination.encryptedDek,
          ),
        )
        .toList(),
    createdAt: payment.createdAt,
    ttl: payment.ttl,
    metadata: payment.metadata,
    platform: payment.platform,
    platformLogoUrl: payment.platformLogoUrl,
    platformLogoLightUrl: payment.platformLogoLightUrl,
    parentPlatform: copyPlatform(payment.parentPlatform),
    brand: copyPlatform(payment.brand),
  );
}

bool _addressesMatch(String a, String b, {bool caseSensitive = false}) {
  // Solana and Tron addresses are base58 and TON addresses are base64url, so compare them exactly. Skip the bech32 and 0x
  // folds: a base58 address can begin with "bc1".
  if (caseSensitive) return a == b;
  bool isBech32(String v) =>
      RegExp(r'^(bc|tb|bcrt)1', caseSensitive: false).hasMatch(v);
  if (isBech32(a) && isBech32(b)) return a.toLowerCase() == b.toLowerCase();
  if (a.toLowerCase().startsWith('0x') && b.toLowerCase().startsWith('0x')) {
    return a.toLowerCase() == b.toLowerCase();
  }
  return a == b;
}

Iterable<QrDestination> _secretKeyDestinations(QRParser parser) =>
    parser.destinations.where((d) => d.secretKey && d.value.trim().isNotEmpty);

/// The single secret-key address every such instruction agrees on, or null if there is none.
String? _uniformOnChainAddress(QRParser parser) {
  final addresses = _secretKeyDestinations(parser).map((d) => d.value).toList();
  if (addresses.isEmpty) return null;
  final first = addresses.first;
  for (final address in addresses.skip(1)) {
    if (!_addressesMatch(first, address)) throw _TamperedError();
  }
  return first;
}

/// The types this scan may decrypt: one native ETH, ERC-681, Solana Pay, `tron:`, or `ton://transfer` rail, or bitcoin.
Set<DestinationType>? _expectedSecretKeyTypes(QRParser parser) {
  final types = parser.expectedSecretKeyTypes;
  if (types == null || types.isEmpty) return null;
  return types.toSet();
}

class BrantaService {
  final BrantaClient _client;
  final AesEncryption _aesEncryption;
  final BrantaApiOptions _defaultOptions;
  final SecretGenerator _secretGenerator;
  final bool _ownsHttpClient;

  /// [timeout] is the wall-clock limit for each HTTP call (verify, addPayment, health check). Default 30 seconds.
  /// A lookup that times out is `incomplete`. A post that times out throws. Ignored when you pass your own `client`.
  BrantaService({
    required BrantaEnvironment environment,
    String? apiKey,
    String? hmacSecret,
    http.Client? httpClient,
    BrantaClient? client,
    AesEncryption? aesEncryption,
    SecretGenerator? secretGenerator,
    Duration? timeout,
  }) : _defaultOptions = BrantaApiOptions(
         environment: environment,
         apiKey: apiKey,
         hmacSecret: hmacSecret,
       ),
       _aesEncryption = aesEncryption ?? AesEncryptionService(),
       _secretGenerator = secretGenerator ?? UuidSecretGenerator(),
       _ownsHttpClient = client == null && httpClient == null,
       _client =
           client ??
           HttpBrantaClient(
             httpClient: httpClient ?? http.Client(),
             defaultOptions: BrantaApiOptions(
               environment: environment,
               apiKey: apiKey,
               hmacSecret: hmacSecret,
             ),
             timeout: timeout,
           ) {
    // Checked even when you pass your own `client`, which then ignores it.
    validateHttpTimeout(timeout);
  }

  /// Closes the HTTP client this service created. A client passed in is left open.
  void close() {
    if (_ownsHttpClient && _client is HttpBrantaClient) {
      _client.dispose();
    }
  }

  Future<VerifyResult> verify(String input, {BrantaApiOptions? options}) async {
    final parser = QRParser(input);

    try {
      final expectedOnChainAddress = _uniformOnChainAddress(parser);

      if (parser.hasUnverifiableInstruction) {
        return VerifyResult(
          status: VerifyStatus.unknown,
          verifyUrl: await _unresolvedVerifyUrl(parser, options),
        );
      }

      if (parser.hasBrantaParams()) {
        final additionalValues = parser.destinations
            .where((d) => d.value.getDerivedKeyType() != null)
            .map((d) => d.value)
            .toList();
        if (expectedOnChainAddress == null && additionalValues.isEmpty) {
          return VerifyResult(
            status: VerifyStatus.unknown,
            verifyUrl: await _unresolvedVerifyUrl(parser, options),
          );
        }
        final lookedUp = await _lookupByBrantaId(
          parser.onChainEncryptionText!,
          parser.onChainEncryptionSecret,
          additionalValues,
          expectedOnChainAddress,
          _expectedSecretKeyTypes(parser),
          options: options,
        );
        return _toVerifyResult(lookedUp.payments, lookedUp.verifyUrl);
      }

      final destination = parser.destination!;
      if (destination.getDerivedKeyType() == null) {
        return VerifyResult(
          status: VerifyStatus.unknown,
          verifyUrl: await _unresolvedVerifyUrl(parser, options),
        );
      }

      final lookedUp = await _lookupByDerivedKey(destination, options: options);
      return _toVerifyResult(lookedUp.payments, lookedUp.verifyUrl);
    } on _TamperedError {
      return VerifyResult(
        status: VerifyStatus.tampered,
        verifyUrl: await _unresolvedVerifyUrl(parser, options),
      );
    } on IncompleteError {
      return VerifyResult(
        status: VerifyStatus.incomplete,
        verifyUrl: await _unresolvedVerifyUrl(parser, options),
      );
    }
  }

  Future<({List<Payment> payments, String verifyUrl})> _lookupByBrantaId(
    String lookupValue,
    String? encryptionKey,
    List<String> additionalHashValues,
    String? expectedOnChainAddress,
    Set<DestinationType>? expectedOnChainTypes, {
    BrantaApiOptions? options,
  }) async {
    final payments = await _client.getPayments(lookupValue, options: options);

    final keys = <String, String>{};
    final bound = <Payment>[];
    for (final payment in payments) {
      final onChainBound = await _decryptDestinations(
        payment,
        encryptionKey,
        keys,
        expectedOnChainAddress: expectedOnChainAddress,
        expectedOnChainTypes: expectedOnChainTypes,
      );
      var hashesBound = true;
      for (final value in additionalHashValues) {
        if (!await _decryptDerivedKeyDestinations(payment, value, keys)) {
          hashesBound = false;
        }
      }
      final hasPayableInstruction =
          expectedOnChainAddress != null || additionalHashValues.isNotEmpty;
      if (hasPayableInstruction && onChainBound && hashesBound) {
        bound.add(payment);
      }
    }

    return (
      payments: bound,
      verifyUrl: _buildVerifyUrl(options, lookupValue, keys),
    );
  }

  /// True when at least one destination of the matching derived-key type decrypted with [plainValue].
  Future<bool> _decryptDerivedKeyDestinations(
    Payment payment,
    String plainValue,
    Map<String, String> keys,
  ) async {
    final derivedType = plainValue.getDerivedKeyType();
    if (derivedType == null) return false;

    final key = plainValue.toNormalizedHash();
    var bound = false;
    for (final destination in payment.destinations) {
      if (!destination.isEncrypted || destination.type != derivedType) continue;
      String decrypted;
      try {
        decrypted = await _aesEncryption.decrypt(destination.value, key);
      } on StateError {
        rethrow;
      } catch (_) {
        // Key didn't match this destination — leave it encrypted.
        continue;
      }
      if (decrypted.toLowerCase() != plainValue.toLowerCase()) {
        throw _TamperedError();
      }
      destination.value = decrypted;
      destination.isEncrypted = false;
      final id = destination.id;
      if (id != null) keys.putIfAbsent(id, () => key);
      await _tryDecryptMetadata(payment, destination, key);
      bound = true;
    }
    return bound;
  }

  Future<({List<Payment> payments, String verifyUrl})> _lookupByDerivedKey(
    String destinationValue, {
    BrantaApiOptions? options,
  }) async {
    final normalizedDestination = destinationValue.toLowerCase();
    final lookupValue = await _derivedLookupValue(normalizedDestination);

    final payments = await _client.getPayments(lookupValue, options: options);

    final keys = <String, String>{};
    final bound = <Payment>[];
    for (final payment in payments) {
      if (await _decryptDerivedKeyDestinations(
        payment,
        normalizedDestination,
        keys,
      )) {
        bound.add(payment);
      }
    }

    return (
      payments: bound,
      verifyUrl: _buildVerifyUrl(options, lookupValue, keys),
    );
  }

  Future<String> _derivedLookupValue(String normalizedDestination) =>
      _aesEncryption.encrypt(
        normalizedDestination,
        normalizedDestination.toNormalizedHash(),
        deterministicNonce: true,
      );

  /// The link for a result that did not come back from a lookup. It carries `branta_id` or an encrypted value, never a
  /// readable destination, because opening the link sends its path to Branta. Empty when there is neither.
  Future<String> _unresolvedVerifyUrl(
    QRParser parser,
    BrantaApiOptions? options,
  ) async {
    final brantaId = parser.onChainEncryptionText;
    if (brantaId != null && brantaId.isNotEmpty) {
      return _buildVerifyUrl(options, brantaId);
    }

    final destination = parser.destination;
    if (destination == null || destination.getDerivedKeyType() == null) {
      return '';
    }
    try {
      return _buildVerifyUrl(
        options,
        await _derivedLookupValue(destination.toLowerCase()),
      );
    } catch (_) {
      // Encryption is unavailable. A missing link is better than a readable one, and the status still stands.
      return '';
    }
  }

  /// True when the on-chain side is bound: either no on-chain address was expected,
  /// or one was decrypted and matched [expectedOnChainAddress].
  Future<bool> _decryptDestinations(
    Payment payment,
    String? encryptionKey,
    Map<String, String> keys, {
    String? expectedOnChainAddress,
    Set<DestinationType>? expectedOnChainTypes,
  }) async {
    var onChainBound = expectedOnChainAddress == null;
    var decryptedExpectedRail = false;
    for (final destination in payment.destinations) {
      if (!destination.isEncrypted) continue;
      final type = destination.type;
      if (type == null || !isSecretKeyAddressType(type)) continue;
      // Not the type this scan names (for example bitcoin on an ERC-681 scan) — leave encrypted.
      if (expectedOnChainTypes != null &&
          !expectedOnChainTypes.contains(type)) {
        continue;
      }
      if (encryptionKey == null) continue;
      String decrypted;
      try {
        decrypted = await _aesEncryption.decrypt(
          destination.value,
          encryptionKey,
        );
      } on StateError {
        rethrow;
      } catch (_) {
        // Key didn't match this destination — leave it encrypted.
        continue;
      }
      decryptedExpectedRail = true;
      // A decrypted value that is not the scanned address stays encrypted.
      if (expectedOnChainAddress != null &&
          !_addressesMatch(
            decrypted,
            expectedOnChainAddress,
            caseSensitive:
                isSolanaType(type) || isTronType(type) || isTonType(type),
          )) {
        continue;
      }
      if (expectedOnChainAddress != null) onChainBound = true;
      destination.value = decrypted;
      destination.isEncrypted = false;
      final id = destination.id;
      if (id != null) keys.putIfAbsent(id, () => encryptionKey);
      await _tryDecryptMetadata(payment, destination, encryptionKey);
    }
    // Tampered only when a destination of the scanned type decrypted and none matched the address.
    if (expectedOnChainAddress != null &&
        !onChainBound &&
        decryptedExpectedRail) {
      throw _TamperedError();
    }
    return onChainBound;
  }

  Future<void> _tryDecryptMetadata(
    Payment payment,
    Destination destination,
    String keyUsed,
  ) async {
    final encryptedDek = destination.encryptedDek;
    if (encryptedDek == null ||
        payment.metadata == null ||
        payment.isMetadataDecrypted) {
      return;
    }
    try {
      final dek = await _aesEncryption.decrypt(encryptedDek, keyUsed);
      payment.metadata = await _aesEncryption.decrypt(payment.metadata!, dek);
      payment.isMetadataDecrypted = true;
      liftDescriptionFromMetadata(payment);
    } on StateError {
      rethrow;
    } catch (_) {
      // DEK decryption failed — leave metadata as-is.
    }
  }

  Future<AddPaymentResult> addPayment(
    Payment payment, {
    BrantaApiOptions? options,
  }) async {
    final submitted = _copyPayment(payment);
    foldDescriptionIntoMetadata(submitted);

    String? dek;
    if (submitted.metadata != null && submitted.destinations.isNotEmpty) {
      dek = _secretGenerator.generate();
      submitted.metadata = await _aesEncryption.encrypt(
        submitted.metadata!,
        dek,
        deterministicNonce: false,
      );
    }

    final secret = _secretGenerator.generate();
    final encryptedToKey = <String, String>{};

    for (final destination in submitted.destinations) {
      destination.id ??= const Uuid().v4();

      final detected =
          destination.type ?? detectDestinationType(destination.value);
      if (destination.type == null && detected != null) {
        destination.type = detected;
      }

      if (detected != null && isSecretKeyAddressType(detected)) {
        destination.value = await _aesEncryption.encrypt(
          destination.value,
          secret,
          deterministicNonce: _secretGenerator.deterministicNonce,
        );
        encryptedToKey[destination.value] = secret;
        if (dek != null) {
          destination.encryptedDek = await _aesEncryption.encrypt(
            dek,
            secret,
            deterministicNonce: false,
          );
        }
      } else {
        final derivedType = destination.value.getDerivedKeyType();
        if (derivedType == null) {
          throw BrantaPaymentException(
            "destination type '${destination.type}' cannot be encrypted",
          );
        }
        final normalizedValue = destination.value.toLowerCase();
        final key = normalizedValue.toNormalizedHash();
        destination.value = await _aesEncryption.encrypt(
          normalizedValue,
          key,
          deterministicNonce: true,
        );
        encryptedToKey[destination.value] = key;
        if (dek != null) {
          destination.encryptedDek = await _aesEncryption.encrypt(
            dek,
            key,
            deterministicNonce: false,
          );
        }
      }
    }

    final responsePayment = await _client.postPayment(
      submitted,
      options: options,
    );
    if (responsePayment == null) {
      throw const BrantaPaymentException('No payment returned from server.');
    }

    final keys = <String, String>{};
    for (final d in responsePayment.destinations) {
      final id = d.id;
      if (id != null && encryptedToKey.containsKey(d.value)) {
        keys[id] = encryptedToKey[d.value]!;
      }
    }

    final primaryValue = submitted.destinations.isNotEmpty
        ? submitted.destinations.first.value
        : '';
    return AddPaymentResult(
      payment: responsePayment,
      secret: secret,
      verifyUrl: _buildVerifyUrl(options, primaryValue, keys),
    );
  }

  Future<bool> isApiKeyValid({BrantaApiOptions? options}) {
    return _client.isApiKeyValid(options: options);
  }

  String _resolveBaseUrl(BrantaApiOptions? options) {
    final environment = options?.environment ?? _defaultOptions.environment;
    if (environment == null) {
      throw StateError('Branta: environment is a required option.');
    }
    return environment.url;
  }

  String _buildVerifyUrl(
    BrantaApiOptions? options,
    String paymentLookup, [
    Map<String, String>? keys,
  ]) {
    final baseUrl = _resolveBaseUrl(options);
    var url = '$baseUrl/v2/verify/${encodeUriComponent(paymentLookup)}';
    if (keys != null && keys.isNotEmpty) url += keys.toUrlFragment();
    return url;
  }
}
