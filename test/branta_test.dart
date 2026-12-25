import 'dart:convert';
import 'dart:io';

import 'package:branta/branta.dart';
import 'package:branta/src/classes/aes_encryption_service.dart';
import 'package:branta/src/enums/destination_type.dart' hide DestinationType;
import 'package:branta/src/exceptions/incomplete_error.dart';
import 'package:branta/src/helpers/aes_gcm_cipher.dart';
import 'package:branta/src/helpers/branta_extensions.dart';
import 'package:branta/src/classes/qr_parser.dart';
import 'package:branta/src/interfaces/aes_encryption.dart';
import 'package:branta/src/interfaces/branta_client.dart';
import 'package:branta/src/interfaces/secret_generator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

class ClientCall {
  final String address;
  final BrantaApiOptions? options;
  ClientCall(this.address, this.options);
}

class MockBrantaClient implements BrantaClient {
  final Map<String, List<Payment>> _getPaymentsMap = {};
  Payment? _postPaymentResponse;
  bool _isApiKeyValid = true;
  Object? getError;
  Object? postError;

  final List<ClientCall> getPaymentsCalls = [];
  int postPaymentCallCount = 0;
  Payment? lastPosted;
  BrantaApiOptions? lastIsApiKeyValidOptions;

  void setupGetPayments(String address, List<Payment> payments) {
    _getPaymentsMap[address] = payments;
  }

  void setupPostPayment(Payment payment) {
    _postPaymentResponse = payment;
  }

  void setIsApiKeyValid(bool value) => _isApiKeyValid = value;

  @override
  Future<List<Payment>> getPayments(
    String destinationValue, {
    BrantaApiOptions? options,
  }) async {
    getPaymentsCalls.add(ClientCall(destinationValue, options));
    if (getError != null) throw getError!;
    return _getPaymentsMap[destinationValue] ?? [];
  }

  @override
  Future<Payment?> postPayment(
    Payment payment, {
    BrantaApiOptions? options,
  }) async {
    postPaymentCallCount++;
    lastPosted = payment;
    if (postError != null) throw postError!;
    return _postPaymentResponse;
  }

  @override
  Future<bool> isApiKeyValid({BrantaApiOptions? options}) async {
    lastIsApiKeyValidOptions = options;
    return _isApiKeyValid;
  }
}

class EncryptCall {
  final String value;
  final String secret;
  final bool deterministicNonce;
  EncryptCall(this.value, this.secret, this.deterministicNonce);
}

class DecryptCall {
  final String encrypted;
  final String secret;
  DecryptCall(this.encrypted, this.secret);
}

class _EncryptSetup {
  final String value;
  final String secret;
  final bool deterministicNonce;
  final String result;
  _EncryptSetup(this.value, this.secret, this.deterministicNonce, this.result);
}

class _DecryptSetup {
  final String encrypted;
  final String secret;
  final dynamic result;
  _DecryptSetup(this.encrypted, this.secret, this.result);
}

class MockAesEncryption implements AesEncryption {
  final List<_EncryptSetup> _encryptSetups = [];
  final List<_DecryptSetup> _decryptSetups = [];
  final List<EncryptCall> encryptCalls = [];
  final List<DecryptCall> decryptCalls = [];

  void setupEncrypt(
    String value,
    String secret,
    String result, {
    bool deterministicNonce = false,
  }) {
    _encryptSetups.add(
      _EncryptSetup(value, secret, deterministicNonce, result),
    );
  }

  void setupDecryptResult(String encrypted, String secret, String result) {
    _decryptSetups.add(_DecryptSetup(encrypted, secret, result));
  }

  void setupDecryptThrows(String encrypted, String secret, Exception error) {
    _decryptSetups.add(_DecryptSetup(encrypted, secret, error));
  }

  @override
  Future<String> encrypt(
    String value,
    String secret, {
    bool deterministicNonce = false,
  }) async {
    encryptCalls.add(EncryptCall(value, secret, deterministicNonce));
    for (final s in _encryptSetups) {
      if (s.value == value &&
          s.secret == secret &&
          s.deterministicNonce == deterministicNonce) {
        return s.result;
      }
    }
    throw StateError(
      'MockAesEncryption: no encrypt setup for ($value, $secret, deterministicNonce=$deterministicNonce)',
    );
  }

  @override
  Future<String> decrypt(String encryptedValue, String secret) async {
    decryptCalls.add(DecryptCall(encryptedValue, secret));
    for (final s in _decryptSetups) {
      if (s.encrypted == encryptedValue && s.secret == secret) {
        if (s.result is Exception) throw s.result as Exception;
        return s.result as String;
      }
    }
    throw StateError(
      'MockAesEncryption: no decrypt setup for ($encryptedValue, $secret)',
    );
  }
}

class _FailingAesEncryption implements AesEncryption {
  int succeedFirst;
  _FailingAesEncryption({this.succeedFirst = 0});

  @override
  Future<String> encrypt(
    String value,
    String secret, {
    bool deterministicNonce = false,
  }) async {
    if (succeedFirst-- > 0) return 'encrypted';
    throw StateError('encryption is not available');
  }

  @override
  Future<String> decrypt(String encryptedValue, String secret) async =>
      throw StateError('encryption is not available');
}

class MockSecretGenerator implements SecretGenerator {
  final String _secret;
  int generateCount = 0;
  MockSecretGenerator(this._secret);

  @override
  String generate() {
    generateCount++;
    return _secret;
  }

  @override
  bool get deterministicNonce => false;
}

class MockSequentialSecretGenerator implements SecretGenerator {
  final List<String> _values;
  int _index = 0;
  MockSequentialSecretGenerator(this._values);

  @override
  String generate() => _values[_index++];

  @override
  bool get deterministicNonce => false;
}

const String _bitcoinAddress = '1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNa';
const String _swappedAddress = '1BvBMSEYstWetqTFn5Au4m4GFg7xJaNVN2';
const String _encryptedBitcoinAddress = 'encrypted-bitcoin-address';
const String _secret = 'test-secret';
const String _usdtPolygonAddress = '0x278297528c32eCa01295B0d2135984d3442ec963';
const String _usdtPolygonAddressLower = '0x278297528c32eca01295b0d2135984d3442ec963';
const String _usdcPolygonAddress = '0xAb5801a7D398351b8bE11C439e05C5B3259aeC9B';
const String _swappedUsdtPolygonAddress =
    '0x1111111111111111111111111111111111111111';
const String _encryptedUsdtPolygonAddress = 'encrypted-usdt-polygon-address';
const String _encryptedUsdcPolygonAddress = 'encrypted-usdc-polygon-address';
final String _swappedEvmAddress = '0x${'f' * 40}';
const String _usdtEthereumAddress = '0xBF5550253939187432Ef4dccE8089765d3DCb47f';
const String _encryptedUsdtEthereumAddress = 'encrypted-usdt-ethereum-address';
const String _usdcEthereumAddress = '0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48';
const String _encryptedUsdcEthereumAddress = 'encrypted-usdc-ethereum-address';
const String _usdtBscAddress = '0x55d398326f99059fF775485246999027B3197955';
const String _encryptedUsdtBscAddress = 'encrypted-usdt-bsc-address';
const String _usdcBscAddress = '0x8AC76a51cc950d9822D68b83fE1Ad97B32Cd580d';
const String _encryptedUsdcBscAddress = 'encrypted-usdc-bsc-address';
const String _usdtTronAddress = 'T9yD14Nj9j7xAB4dbGeiX9h8unkKHxuWwb';
const String _encryptedUsdtTronAddress = 'encrypted-usdt-tron-address';
const String _tronUsdtContract = 'TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t';
const String _swappedTronAddress = 'TBXSw8fM4jpQkGc6zZjsVABFpVN7UvXPdV';
const String _usdtTonAddress =
    'EQDtFpEwcFAEcRe5mLVh2N6C0y-_tur3BYOM93pEZPw390by';
const String _encryptedUsdtTonAddress = 'encrypted-usdt-ton-address';
const String _tonUsdtMaster = 'EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs';
const String _swappedTonAddress =
    'UQDYzZmfsrGzhObKJUw4gzdeIxEai3jAFbiGKGwxvxHinf4K';
const String _ethAddress = '0x71C7656EC7ab88b098defB751B7401B5f6d8976F';
const String _encryptedEthAddress = 'encrypted-eth-address';
const String _swappedEthAddress = '0x2546BcD3c84621e976D8185a91A922aE77ECEc30';
const String _usdtSolanaAddress = 'Es9vMFrzaCERmJfrF4H2FYD4KCoNkY11McCe8BenwNYB';
const String _encryptedUsdtSolanaAddress = 'encrypted-usdt-solana-address';
const String _usdcSolanaAddress = '7EqQdEULxWcraVx3mXKFjc84LhCkMGZCkRuDofycyinf';
const String _encryptedUsdcSolanaAddress = 'encrypted-usdc-solana-address';
const String _solanaUsdtRecipient =
    'DcMXDhhFJnoutz8oisA9XKUZRAarDVDqtpGjAcjxcQYL';
const String _solanaUsdcRecipient =
    'H7yyW3Sf7DMRwpovc3DaAsJrkrZ7qxthwdxi45V1EgvA';
const String _usdcMint = 'EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v';
const String _usdtMint = 'Es9vMFrzaCERmJfrF4H2FYD4KCoNkY11McCe8BenwNYB';
const String _bech32LookingSolanaRecipient =
    'bc1Q7xqzJ8nVdh2YtqkRw3PfLmTs6BaUe9GcXz';
const String _encryptedSolanaUsdt = 'encrypted-solana-usdt-recipient';
const String _encryptedSolanaUsdc = 'encrypted-solana-usdc-recipient';

EvmTokenRail _railFor(DestinationType type) =>
    evmTokenRails.firstWhere((rail) => rail.type == type);

/// ERC-681 transfer URI for one EVM rail, with the Branta params.
String _transferUri(
  DestinationType type,
  String address,
  String encrypted, {
  String secret = _secret,
  String amount = '1000000',
}) {
  final rail = _railFor(type);
  return 'ethereum:${rail.contract}@${rail.chainId}/transfer?address=$address&uint256=$amount&branta_id=${Uri.encodeComponent(encrypted)}&branta_secret=${Uri.encodeComponent(secret)}';
}

SolanaTokenRail _solanaRailFor(DestinationType type) =>
    solanaTokenRails.firstWhere((rail) => rail.type == type);

/// Solana Pay transfer URI for one Solana rail, with the Branta params.
String _solanaUri(
  DestinationType type,
  String recipient,
  String encrypted, {
  String secret = _secret,
  String amount = '1',
}) {
  final rail = _solanaRailFor(type);
  return 'solana:$recipient?spl-token=${rail.mint}&amount=$amount&branta_id=${Uri.encodeComponent(encrypted)}&branta_secret=${Uri.encodeComponent(secret)}';
}

TronTokenRail _tronRailFor(DestinationType type) =>
    tronTokenRails.firstWhere((rail) => rail.type == type);

/// `tron:` transfer URI for one Tron rail, with the Branta params.
String _tronUri(
  DestinationType type,
  String recipient,
  String encrypted, {
  String secret = _secret,
  String extra = '',
}) {
  final rail = _tronRailFor(type);
  return 'tron:$recipient?token=${rail.contract}$extra&branta_id=${Uri.encodeComponent(encrypted)}&branta_secret=${Uri.encodeComponent(secret)}';
}

/// `ton://transfer` URI for the USDT jetton, with the Branta params. A null [master] omits `jetton`.
String _tonUri(
  String recipient,
  String encrypted, {
  String? master = _tonUsdtMaster,
  String secret = _secret,
  String extra = '',
}) {
  final jetton = master == null ? '' : 'jetton=$master&';
  return 'ton://transfer/$recipient?$jetton${extra.isEmpty ? '' : '$extra&'}branta_id=${Uri.encodeComponent(encrypted)}&branta_secret=${Uri.encodeComponent(secret)}';
}

/// Native ETH URI, `ethereum:<recipient>@1`, with the Branta params. [chain] and [extra] let a test break the shape.
String _ethUri(
  String recipient,
  String encrypted, {
  String secret = _secret,
  String extra = '',
  String chain = '@1',
}) =>
    'ethereum:$recipient$chain?${extra}branta_id=${Uri.encodeComponent(encrypted)}&branta_secret=${Uri.encodeComponent(secret)}';

String _brantaEthLookup([String recipient = _ethAddress]) => _ethUri(
  recipient,
  _encryptedEthAddress,
  extra: 'value=1000000000000000000&',
);

/// Native ETH URI vectors shared by every Branta SDK. Run from the package root, like `pubspec.yaml` in the header test.
final List<Map<String, dynamic>> _nativeEthVectors =
    ((jsonDecode(File('test/fixtures/native-eth-uris.json').readAsStringSync())
                as Map<String, dynamic>)['vectors']
            as List)
        .cast<Map<String, dynamic>>();

/// One mixed-case deposit per rail, so a payment holding two rails never shares an address
/// and a lowercase scan still differs from the stored text.
final Map<DestinationType, String> _railDeposits = {
  for (var i = 0; i < evmTokenRails.length; i++)
    evmTokenRails[i].type:
        '0xAb${(i + 1).toRadixString(16).padLeft(38, '1')}',
};

const String _baseUsdcContract = '0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913';
const String _deposit = '0x1111111111111111111111111111111111111111';

const String _bolt11Invoice = 'lnbc100n1ptest';
const String _encryptedBolt11 = 'encrypted-bolt11-value';
const String _arkAddress = 'ark100testaddress';
const String _encryptedArkAddress = 'encrypted-ark-address';
const String _registeredBech32 = 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq';
const String _encryptedBech32 = 'encrypted-bech32-address';

String _brantaUsdtPolygonLookup([
  String address = _usdtPolygonAddress,
  String secret = _secret,
]) =>
    _transferUri(
      DestinationType.usdtPolygon,
      address,
      _encryptedUsdtPolygonAddress,
      secret: secret,
    );

String _brantaUsdcPolygonLookup([
  String address = _usdcPolygonAddress,
  String secret = _secret,
]) =>
    _transferUri(
      DestinationType.usdcPolygon,
      address,
      _encryptedUsdcPolygonAddress,
      secret: secret,
    );

final String _bolt11Hash = _bolt11Invoice.toNormalizedHash();
final String _arkHash = _arkAddress.toNormalizedHash();

Payment _encryptedPayment(
  String value,
  DestinationType type, {
  String id = 'dest-id',
  String? encryptedDek,
  String? metadata,
}) {
  return Payment(
    metadata: metadata,
    destinations: [
      Destination(value: value, type: type, id: id, encryptedDek: encryptedDek),
    ],
  );
}

BrantaService _makeService(
  MockBrantaClient client,
  AesEncryption aes, {
  SecretGenerator? secretGenerator,
}) {
  return BrantaService(
    environment: BrantaEnvironment.localhost,
    apiKey: 'test-api-key',
    client: client,
    aesEncryption: aes,
    secretGenerator: secretGenerator ?? MockSecretGenerator(_secret),
  );
}

void _setupDefaultMocks(MockAesEncryption aes) {
  aes.setupDecryptResult(_encryptedBitcoinAddress, _secret, _bitcoinAddress);
  aes.setupDecryptResult(_encryptedBech32, _secret, _registeredBech32);
  aes.setupDecryptResult(
    _encryptedUsdtPolygonAddress,
    _secret,
    _usdtPolygonAddress,
  );
  aes.setupDecryptResult(
    _encryptedUsdcPolygonAddress,
    _secret,
    _usdcPolygonAddress,
  );
  aes.setupEncrypt(
    _bolt11Invoice,
    _bolt11Hash,
    _encryptedBolt11,
    deterministicNonce: true,
  );
  aes.setupDecryptResult(_encryptedBolt11, _bolt11Hash, _bolt11Invoice);
  aes.setupEncrypt(_bitcoinAddress, _secret, _encryptedBitcoinAddress);
  aes.setupEncrypt(
    _usdtPolygonAddress,
    _secret,
    _encryptedUsdtPolygonAddress,
  );
  aes.setupEncrypt(
    _usdcPolygonAddress,
    _secret,
    _encryptedUsdcPolygonAddress,
  );
  aes.setupDecryptResult(
    _encryptedUsdtEthereumAddress,
    _secret,
    _usdtEthereumAddress,
  );
  aes.setupDecryptResult(
    _encryptedUsdcEthereumAddress,
    _secret,
    _usdcEthereumAddress,
  );
  aes.setupDecryptResult(
    _encryptedUsdtBscAddress,
    _secret,
    _usdtBscAddress,
  );
  aes.setupDecryptResult(
    _encryptedUsdcBscAddress,
    _secret,
    _usdcBscAddress,
  );
  aes.setupDecryptResult(
    _encryptedUsdtTronAddress,
    _secret,
    _usdtTronAddress,
  );
  aes.setupDecryptResult(
    _encryptedUsdtTonAddress,
    _secret,
    _usdtTonAddress,
  );
  aes.setupDecryptResult(_encryptedEthAddress, _secret, _ethAddress);
  aes.setupDecryptResult(
    _encryptedUsdtSolanaAddress,
    _secret,
    _usdtSolanaAddress,
  );
  aes.setupDecryptResult(
    _encryptedUsdcSolanaAddress,
    _secret,
    _usdcSolanaAddress,
  );
  aes.setupEncrypt(_usdtTronAddress, _secret, _encryptedUsdtTronAddress);
  aes.setupEncrypt(_usdtEthereumAddress, _secret, _encryptedUsdtEthereumAddress);
  aes.setupEncrypt(_usdcEthereumAddress, _secret, _encryptedUsdcEthereumAddress);
  aes.setupEncrypt(_usdtBscAddress, _secret, _encryptedUsdtBscAddress);
  aes.setupEncrypt(_usdcBscAddress, _secret, _encryptedUsdcBscAddress);
  aes.setupEncrypt(_usdtTonAddress, _secret, _encryptedUsdtTonAddress);
  aes.setupEncrypt(_ethAddress, _secret, _encryptedEthAddress);
  aes.setupEncrypt(_usdtSolanaAddress, _secret, _encryptedUsdtSolanaAddress);
  aes.setupEncrypt(_usdcSolanaAddress, _secret, _encryptedUsdcSolanaAddress);
  aes.setupEncrypt(
    _arkAddress,
    _arkHash,
    _encryptedArkAddress,
    deterministicNonce: true,
  );
  aes.setupDecryptResult(_encryptedArkAddress, _arkHash, _arkAddress);
}

void main() {
  group('AesGcmCipher', () {
    // Fixed vectors. Every Branta SDK asserts the same strings, so a payment
    // written by one SDK stays readable and findable by every other. Do not
    // regenerate these from this code.
    test('encrypt fixed vector matches every sdk', () async {
      expect(
        await AesGcmCipher.encrypt(
          'hello world',
          'my-secret',
          deterministicNonce: true,
        ),
        equals('mPIKHc3ywVlsBHf3Lv2Rwpz2+fKE0kgUePq2m4fPIUidMuGEHVIB'),
      );
    });

    test('decrypt fixed vector returns plaintext', () async {
      expect(
        await AesGcmCipher.decrypt(
          'mPIKHc3ywVlsBHf3Lv2Rwpz2+fKE0kgUePq2m4fPIUidMuGEHVIB',
          'my-secret',
        ),
        equals('hello world'),
      );
    });

    test('encrypt derived key fixed vector matches every sdk', () async {
      // Key is the normalized hash of 'LNBC10U1PTestInvoice'. The value is
      // encrypted lowercased.
      const key =
          '261D7974DC0541402A222AC17973D3FF412878C1C179FCD4D866094D610B4496';
      expect(
        await AesGcmCipher.encrypt(
          'lnbc10u1ptestinvoice',
          key,
          deterministicNonce: true,
        ),
        equals('WywBRexAiHTi2mnHK/W1DIN79bF1XVhU3BdC3DWpUsdhs5NMbdyZyzWsdjfuFgIV'),
      );
    });

    test('encrypt and decrypt round-trips', () async {
      const address = '1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNa';
      const secret = 'test-secret';
      final encrypted = await AesGcmCipher.encrypt(address, secret);
      final decrypted = await AesGcmCipher.decrypt(encrypted, secret);
      expect(decrypted, equals(address));
    });

    test('deterministic nonce produces same ciphertext each time', () async {
      const value = 'lnbc100n1ptest';
      const secret = 'hash-key';
      final first = await AesGcmCipher.encrypt(
        value,
        secret,
        deterministicNonce: true,
      );
      final second = await AesGcmCipher.encrypt(
        value,
        secret,
        deterministicNonce: true,
      );
      expect(first, equals(second));
    });

    test('random nonce produces different ciphertext each time', () async {
      const value = '1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNa';
      const secret = 'test-secret';
      final first = await AesGcmCipher.encrypt(value, secret);
      final second = await AesGcmCipher.encrypt(value, secret);
      expect(first, isNot(equals(second)));
    });
  });

  group('BrantaEnvironment', () {
    test('localhost returns correct URL', () {
      expect(BrantaEnvironment.localhost.url, equals('http://localhost:3000'));
    });

    test('production returns correct URL', () {
      expect(
        BrantaEnvironment.production.url,
        equals('https://api.branta.pro'),
      );
    });

    test('staging returns correct URL', () {
      expect(
        BrantaEnvironment.staging.url,
        equals('https://api.staging.branta.pro'),
      );
    });
  });

  group('BrantaExtensions', () {
    test('isBolt11 recognizes bolt11 prefixes', () {
      expect('lnbc100'.isBolt11(), isTrue);
      expect('lntb100'.isBolt11(), isTrue);
      expect('lnbcrt100'.isBolt11(), isTrue);
      expect('LNBC100'.isBolt11(), isTrue);
      expect('bc1q'.isBolt11(), isFalse);
    });

    test('isArk recognizes mainnet and signet', () {
      expect('ark1qq'.isArk(), isTrue);
      expect('ARK1qq'.isArk(), isTrue);
      expect('tark1qq'.isArk(), isTrue);
      expect('bc1q'.isArk(), isFalse);
    });

    test('isSilentPayment recognizes mainnet and testnet', () {
      expect('sp1qq'.isSilentPayment(), isTrue);
      expect('tsp1qq'.isSilentPayment(), isTrue);
      expect('SP1qq'.isSilentPayment(), isTrue);
      expect('bc1q'.isSilentPayment(), isFalse);
    });

    test('getDerivedKeyType maps encryptable values', () {
      expect(
        _bolt11Invoice.getDerivedKeyType(),
        equals(DestinationType.bolt11),
      );
      expect(
        _arkAddress.getDerivedKeyType(),
        equals(DestinationType.arkAddress),
      );
      expect(
        'tark1qqjqtest'.getDerivedKeyType(),
        equals(DestinationType.arkAddress),
      );
      expect(
        'sp1qqwl5p9jhz'.getDerivedKeyType(),
        equals(DestinationType.silentPayment),
      );
      expect(_bitcoinAddress.getDerivedKeyType(), isNull);
    });

    // Fixed vectors, asserted by every Branta SDK.
    test('toNormalizedHash fixed vector matches every sdk', () {
      const test = '9F86D081884C7D659A2FEAA0C55AD015A3BF4F1B2B0B822CD15D6C15B0F00A08';
      expect('test'.toNormalizedHash(), equals(test));
      expect('TEST'.toNormalizedHash(), equals(test));
      expect(
        'LNBC10U1PTestInvoice'.toNormalizedHash(),
        equals(
          '261D7974DC0541402A222AC17973D3FF412878C1C179FCD4D866094D610B4496',
        ),
      );
    });

    test('toNormalizedHash returns 64-char uppercase hex and ignores case', () {
      final hash = 'Hello'.toNormalizedHash();
      expect(hash, hasLength(64));
      expect(hash, equals(hash.toUpperCase()));
      expect('Hello'.toNormalizedHash(), equals('hello'.toNormalizedHash()));
    });

    test('toUrlFragment percent-encodes names and values', () {
      expect({'zkId1': 'secret1'}.toUrlFragment(), equals('#k-zkId1=secret1'));
      expect({'a': 'b', 'c': 'd'}.toUrlFragment(), equals('#k-a=b&k-c=d'));
      expect(
        {'a/b': 'c d', 'x': 'y+z'}.toUrlFragment(),
        equals('#k-a%2Fb=c%20d&k-x=y%2Bz'),
      );
      expect({'a!b': "c'(d)*"}.toUrlFragment(), equals("#k-a!b=c'(d)*"));
    });
  });

  group('QRParser', () {
    test('bitcoin URI sets bitcoinAddress type and branta params', () {
      final parser = QRParser(
        'bitcoin:$_bitcoinAddress?branta_id=ID1&branta_secret=SEC1',
      );
      expect(parser.destination, equals(_bitcoinAddress));
      expect(parser.destinationType, equals(DestinationType.bitcoinAddress));
      expect(parser.hasBrantaParams(), isTrue);
      expect(parser.onChainEncryptionText, equals('ID1'));
      expect(parser.onChainEncryptionSecret, equals('SEC1'));
    });

    test('ERC-681 transfer binds the deposit address and one token', () {
      final parser = QRParser(
        'ethereum:$_baseUsdcContract@8453/transfer?address=$_deposit&uint256=1000000&branta_id=abc%2Bdef%3D&branta_secret=1234',
      );
      expect(parser.destination, equals(_deposit));
      expect(parser.destinationType, equals(DestinationType.usdcBase));
      expect(parser.destinations, hasLength(1));
      expect(parser.destinations.single.secretKey, isTrue);
      expect(parser.expectedSecretKeyTypes, equals([DestinationType.usdcBase]));
      expect(parser.onChainEncryptionText, equals('abc+def='));
      expect(parser.onChainEncryptionSecret, equals('1234'));
    });

    for (final rail in evmTokenRails) {
      test('every rail binds the deposit and one type: ${rail.type.jsonValue}', () {
        final parser = QRParser(
          'ethereum:${rail.contract}@${rail.chainId}/transfer?address=$_deposit&branta_id=a&branta_secret=b',
        );
        expect(parser.destination, equals(_deposit));
        expect(parser.destinationType, equals(rail.type));
        expect(parser.expectedSecretKeyTypes, equals([rail.type]));
      });
    }

    test('ERC-681 contract matches case-insensitively', () {
      final parser = QRParser(
        'ethereum:${_baseUsdcContract.toLowerCase()}@8453/transfer?address=$_deposit',
      );
      expect(parser.destinationType, equals(DestinationType.usdcBase));
    });

    test('ERC-681 uint256 is not part of the binding', () {
      for (final amount in ['1', '50000000', '999999999999999999999']) {
        final parser = QRParser(
          'ethereum:$_baseUsdcContract@8453/transfer?address=$_deposit&uint256=$amount',
        );
        expect(parser.destination, equals(_deposit));
        expect(parser.destinationType, equals(DestinationType.usdcBase));
      }
    });

    test('ERC-681 tolerates one leading slash and an upper-case scheme', () {
      expect(
        QRParser(
          'ethereum:/$_baseUsdcContract@8453/transfer?address=$_deposit',
        ).destinationType,
        equals(DestinationType.usdcBase),
      );
      expect(
        QRParser(
          'ETHEREUM:$_baseUsdcContract@8453/transfer?address=$_deposit',
        ).destinationType,
        equals(DestinationType.usdcBase),
      );
    });

    test('ERC-681 accepts an upper-case 0X deposit prefix', () {
      final parser = QRParser(
        'ethereum:$_baseUsdcContract@8453/transfer?address=0X${_deposit.substring(2)}',
      );
      expect(parser.destinationType, equals(DestinationType.usdcBase));
    });

    test('ERC-681 first address param wins', () {
      final parser = QRParser(
        'ethereum:$_baseUsdcContract@8453/transfer?address=$_deposit&address=$_swappedEvmAddress',
      );
      expect(parser.destination, equals(_deposit));
    });

    test('ERC-681 percent-encoded ampersand stays inside branta_id', () {
      final parser = QRParser(
        'ethereum:$_baseUsdcContract@8453/transfer?address=$_deposit&branta_id=a%26b&branta_secret=s',
      );
      expect(parser.onChainEncryptionText, equals('a&b'));
      expect(parser.onChainEncryptionSecret, equals('s'));
    });

    test('ERC-681 params in the fragment are not read', () {
      final parser = QRParser(
        'ethereum:$_baseUsdcContract@8453/transfer?address=$_deposit#&branta_id=abc&branta_secret=1234',
      );
      expect(parser.destinationType, equals(DestinationType.usdcBase));
      expect(parser.onChainEncryptionText, isNull);
    });

    test('ERC-681 query after a fragment is not read', () {
      final parser = QRParser(
        'ethereum:$_baseUsdcContract@8453/transfer#x?address=$_deposit&branta_id=a&branta_secret=b',
      );
      expect(parser.destinationType, isNull);
      expect(parser.onChainEncryptionText, isNull);
      expect(parser.expectedSecretKeyTypes, isNull);
    });

    test('ERC-681 fragment after the query is dropped', () {
      final parser = QRParser(
        'ethereum:$_baseUsdcContract@8453/transfer?address=$_deposit&branta_id=a&branta_secret=b#address=0x2',
      );
      expect(parser.destination, equals(_deposit));
      expect(parser.onChainEncryptionText, equals('a'));
    });

    test('bitcoin query after a fragment is not read', () {
      final parser = QRParser(
        'bitcoin:$_bitcoinAddress#x?branta_id=a&branta_secret=b',
      );
      expect(parser.onChainEncryptionText, isNull);
    });

    test('ERC-681 chain id beyond 15 digits is untyped', () {
      final parser = QRParser(
        'ethereum:$_baseUsdcContract@${'9' * 5000}/transfer?address=$_deposit',
      );
      expect(parser.destinationType, isNull);
    });

    test('ERC-681 leading-zero chain id still selects the rail', () {
      final parser = QRParser(
        'ethereum:$_baseUsdcContract@${'0' * 4500}8453/transfer?address=$_deposit',
      );
      expect(parser.destinationType, equals(DestinationType.usdcBase));
    });

    for (final text in [
      'ethereum://[bad/transfer',
      'solana://[bad/transfer',
      'bitcoin://[bad',
      'lightning://[bad',
    ]) {
      test('unparseable authority is an untyped destination: $text', () {
        final parser = QRParser(text);
        expect(parser.destination, equals(text));
        expect(parser.destinationType, isNull);
      });
    }

    for (final uri in <String>[
      // No chain id.
      'ethereum:$_baseUsdcContract/transfer?address=$_deposit&branta_id=abc&branta_secret=1234',
      // Payment-request prefix and ENS-style forms.
      'ethereum:pay-$_baseUsdcContract@8453/transfer?address=$_deposit&branta_id=abc&branta_secret=1234',
      'ethereum:vitalik.eth@8453/transfer?address=$_deposit&branta_id=abc&branta_secret=1234',
      // // makes the contract an authority, not a path.
      'ethereum://$_baseUsdcContract@8453/transfer?address=$_deposit&branta_id=abc&branta_secret=1234',
      // Only transfer is a payment. approve and transferFrom are not.
      'ethereum:$_baseUsdcContract@8453/approve?address=$_deposit&branta_id=abc&branta_secret=1234',
      'ethereum:$_baseUsdcContract@8453/transferFrom?address=$_deposit&branta_id=abc&branta_secret=1234',
      // Path parameters after the function name.
      'ethereum:$_baseUsdcContract@8453/transfer;x=1?address=$_deposit&branta_id=abc&branta_secret=1234',
      // Chain id forms that are not plain digits.
      'ethereum:$_baseUsdcContract@0x2105/transfer?address=$_deposit&branta_id=abc&branta_secret=1234',
      'ethereum:$_baseUsdcContract@-8453/transfer?address=$_deposit&branta_id=abc&branta_secret=1234',
      'ethereum:$_baseUsdcContract@+8453/transfer?address=$_deposit&branta_id=abc&branta_secret=1234',
      // No address, a truncated address, or an ENS recipient.
      'ethereum:$_baseUsdcContract@8453/transfer?branta_id=abc&branta_secret=1234',
      'ethereum:$_baseUsdcContract@8453/transfer?address=0x1234&branta_id=abc&branta_secret=1234',
      'ethereum:$_baseUsdcContract@8453/transfer?address=vitalik.eth&branta_id=abc&branta_secret=1234',
    ]) {
      test('incomplete ERC-681 form does not bind: $uri', () {
        final parser = QRParser(uri);
        expect(parser.destinationType, isNull);
        expect(parser.expectedSecretKeyTypes, isNull);
        expect(parser.onChainEncryptionText, isNull);
        expect(parser.destinations.single.secretKey, isFalse);
      });
    }

    test('unknown contract does not bind', () {
      final parser = QRParser(
        'ethereum:0x${'2' * 40}@8453/transfer?address=$_deposit&branta_id=a&branta_secret=b',
      );
      expect(parser.destinationType, isNull);
      expect(parser.onChainEncryptionText, isNull);
    });

    test('a contract on the wrong chain does not bind', () {
      final parser = QRParser(
        'ethereum:$_baseUsdcContract@1/transfer?address=$_deposit&branta_id=a&branta_secret=b',
      );
      expect(parser.destinationType, isNull);
      expect(parser.onChainEncryptionText, isNull);
    });

    for (final rail in solanaTokenRails) {
      test(
        'Solana Pay binds the recipient and one type: ${rail.type.jsonValue}',
        () {
          final parser = QRParser(
            'solana:$_solanaUsdtRecipient?spl-token=${rail.mint}&amount=1.5&branta_id=abc%2Bdef%3D&branta_secret=1234',
          );
          expect(parser.destination, equals(_solanaUsdtRecipient));
          expect(parser.destinationType, equals(rail.type));
          expect(parser.destinations, hasLength(1));
          expect(parser.destinations.single.secretKey, isTrue);
          expect(parser.expectedSecretKeyTypes, equals([rail.type]));
          expect(parser.onChainEncryptionText, equals('abc+def='));
          expect(parser.onChainEncryptionSecret, equals('1234'));
          expect(parser.hasUnverifiableInstruction, isFalse);
        },
      );
    }

    test('Solana Pay scheme and keys are case-insensitive, values are not', () {
      final parser = QRParser(
        'SOLANA:$_solanaUsdtRecipient?SPL-TOKEN=$_usdcMint&Branta_Id=AbC&BRANTA_SECRET=SeC',
      );
      expect(parser.destination, equals(_solanaUsdtRecipient));
      expect(parser.destinationType, equals(DestinationType.usdcSolana));
      expect(parser.onChainEncryptionText, equals('AbC'));
      expect(parser.onChainEncryptionSecret, equals('SeC'));
    });

    test('Solana Pay first repeated key wins', () {
      final parser = QRParser(
        'solana:$_solanaUsdtRecipient?spl-token=$_usdtMint&Spl-Token=$_usdcMint&branta_id=a&branta_id=b&branta_secret=s',
      );
      expect(parser.destinationType, equals(DestinationType.usdtSolana));
      expect(parser.onChainEncryptionText, equals('a'));
    });

    test('Solana Pay amount and other params are not bound', () {
      for (final extra in [
        'amount=1',
        'amount=999999999999.123456',
        'memo=hi%20there&reference=$_solanaUsdcRecipient&label=x',
      ]) {
        final parser = QRParser(
          'solana:$_solanaUsdtRecipient?spl-token=$_usdtMint&$extra&branta_id=a&branta_secret=b',
        );
        expect(parser.destinations, hasLength(1), reason: extra);
        expect(parser.destination, equals(_solanaUsdtRecipient), reason: extra);
        expect(
          parser.expectedSecretKeyTypes,
          equals([DestinationType.usdtSolana]),
        );
      }
    });

    test('Solana Pay recipient length accepts 32 and 44 characters', () {
      for (final recipient in ['1' * 32, '1' * 44]) {
        final parser = QRParser(
          'solana:$recipient?spl-token=$_usdtMint&branta_id=a&branta_secret=b',
        );
        expect(parser.destination, equals(recipient));
        expect(parser.destinationType, equals(DestinationType.usdtSolana));
      }
    });

    test('Solana Pay params in the fragment are not read', () {
      final parser = QRParser(
        'solana:$_solanaUsdtRecipient?spl-token=$_usdtMint#&branta_id=abc&branta_secret=1234',
      );
      expect(parser.destinationType, equals(DestinationType.usdtSolana));
      expect(parser.onChainEncryptionText, isNull);
      expect(parser.hasBrantaParams(), isFalse);
    });

    test('Solana Pay query after a fragment is not read', () {
      final parser = QRParser(
        'solana:$_solanaUsdtRecipient#x?spl-token=$_usdtMint&branta_id=a&branta_secret=b',
      );
      expect(parser.destinationType, isNull);
      expect(parser.expectedSecretKeyTypes, isNull);
      expect(parser.onChainEncryptionText, isNull);
      expect(parser.destinations.single.secretKey, isFalse);
    });

    test('Solana Pay fragment after the query is dropped', () {
      final parser = QRParser(
        'solana:$_solanaUsdtRecipient?spl-token=$_usdtMint&branta_id=a&branta_secret=b#x',
      );
      expect(parser.destination, equals(_solanaUsdtRecipient));
      expect(parser.onChainEncryptionSecret, equals('b'));
    });

    for (final entry in <String, String>{
      'no spl-token (native SOL)':
          'solana:$_solanaUsdtRecipient?amount=1&branta_id=abc&branta_secret=1234',
      'no query at all': 'solana:$_solanaUsdtRecipient',
      'empty spl-token':
          'solana:$_solanaUsdtRecipient?spl-token=&branta_id=abc&branta_secret=1234',
      'unlisted mint':
          'solana:$_solanaUsdtRecipient?spl-token=$_solanaUsdtRecipient&branta_id=abc&branta_secret=1234',
      'lowercased mint':
          'solana:$_solanaUsdtRecipient?spl-token=${_usdtMint.toLowerCase()}&branta_id=abc&branta_secret=1234',
      'uppercased mint':
          'solana:$_solanaUsdtRecipient?spl-token=${_usdtMint.toUpperCase()}&branta_id=abc&branta_secret=1234',
      'transaction request URL':
          'solana:https://example.com/pay?spl-token=$_usdtMint&branta_id=abc&branta_secret=1234',
      'empty recipient':
          'solana:?spl-token=$_usdtMint&branta_id=abc&branta_secret=1234',
      'non-base58 recipient':
          'solana:not-a-solana-address?spl-token=$_usdtMint&branta_id=abc&branta_secret=1234',
      'slash before the recipient':
          'solana:/$_solanaUsdtRecipient?spl-token=$_usdtMint&branta_id=abc&branta_secret=1234',
      'double slash before the recipient':
          'solana://$_solanaUsdtRecipient?spl-token=$_usdtMint&branta_id=abc&branta_secret=1234',
      'recipient too short':
          'solana:${'1' * 31}?spl-token=$_usdtMint&branta_id=abc&branta_secret=1234',
      'recipient too long':
          'solana:${'1' * 45}?spl-token=$_usdtMint&branta_id=abc&branta_secret=1234',
      'recipient with 0':
          'solana:${_solanaUsdtRecipient.substring(0, 43)}0?spl-token=$_usdtMint&branta_id=abc&branta_secret=1234',
      'recipient with O':
          'solana:${_solanaUsdtRecipient.substring(0, 43)}O?spl-token=$_usdtMint&branta_id=abc&branta_secret=1234',
      'recipient with I':
          'solana:${_solanaUsdtRecipient.substring(0, 43)}I?spl-token=$_usdtMint&branta_id=abc&branta_secret=1234',
      'recipient with l':
          'solana:${_solanaUsdtRecipient.substring(0, 43)}l?spl-token=$_usdtMint&branta_id=abc&branta_secret=1234',
      'percent-encoded recipient':
          'solana:%44cMXDhhFJnoutz8oisA9XKUZRAarDVDqtpGjAcjxcQYL?spl-token=$_usdtMint&branta_id=abc&branta_secret=1234',
      'path after the recipient':
          'solana:$_solanaUsdtRecipient/x?spl-token=$_usdtMint&branta_id=abc&branta_secret=1234',
      'wrong scheme':
          'sol:$_solanaUsdtRecipient?spl-token=$_usdtMint&branta_id=abc&branta_secret=1234',
    }.entries) {
      test('Solana Pay does not bind: ${entry.key}', () {
        final parser = QRParser(entry.value);
        expect(parser.destination, equals(entry.value));
        expect(parser.destinationType, isNull);
        expect(parser.expectedSecretKeyTypes, isNull);
        expect(parser.onChainEncryptionText, isNull);
        expect(parser.onChainEncryptionSecret, isNull);
        expect(parser.destinations.single.secretKey, isFalse);
        expect(parser.hasUnverifiableInstruction, isFalse);
      });
    }

    for (final rail in tronTokenRails) {
      test('tron: binds the recipient and one type: ${rail.type.jsonValue}', () {
        final parser = QRParser(
          'tron:$_usdtTronAddress?token=${rail.contract}&amount=50.0&branta_id=abc%2Bdef%3D&branta_secret=sec',
        );
        expect(parser.destination, equals(_usdtTronAddress));
        expect(parser.destinationType, equals(rail.type));
        expect(parser.destinations, hasLength(1));
        expect(parser.destinations.single.secretKey, isTrue);
        expect(parser.expectedSecretKeyTypes, equals([rail.type]));
        expect(parser.onChainEncryptionText, equals('abc+def='));
        expect(parser.onChainEncryptionSecret, equals('sec'));
        expect(parser.hasUnverifiableInstruction, isFalse);
      });
    }

    test('tron: keeps the recipient case, and the first repeated key wins', () {
      final parser = QRParser(
        'TRON:$_usdtTronAddress?TOKEN=$_tronUsdtContract&token=$_usdtTronAddress&branta_id=a&branta_id=b&branta_secret=s#token=$_usdtTronAddress',
      );
      expect(parser.destination, equals(_usdtTronAddress));
      expect(parser.destinationType, equals(DestinationType.usdtTron));
      expect(parser.onChainEncryptionText, equals('a'));
    });

    test('tron: params in the fragment are not read', () {
      final parser = QRParser(
        'tron:$_usdtTronAddress?token=$_tronUsdtContract#&branta_id=abc&branta_secret=1234',
      );
      expect(parser.destination, equals(_usdtTronAddress));
      expect(parser.onChainEncryptionText, isNull);
      expect(parser.onChainEncryptionSecret, isNull);
    });

    for (final entry in <String, String>{
      'no token (native TRX)':
          'tron:$_usdtTronAddress?amount=50.0&branta_id=abc&branta_secret=1234',
      'no query at all': 'tron:$_usdtTronAddress',
      'empty token':
          'tron:$_usdtTronAddress?token=&branta_id=abc&branta_secret=1234',
      'token equal to the recipient':
          'tron:$_usdtTronAddress?token=$_usdtTronAddress&branta_id=abc&branta_secret=1234',
      'lowercased contract':
          'tron:$_usdtTronAddress?token=${_tronUsdtContract.toLowerCase()}&branta_id=abc&branta_secret=1234',
      'uppercased contract':
          'tron:$_usdtTronAddress?token=${_tronUsdtContract.toUpperCase()}&branta_id=abc&branta_secret=1234',
      'URL recipient':
          'tron:https://example.com/pay?token=$_tronUsdtContract&branta_id=abc&branta_secret=1234',
      'short recipient':
          'tron:short?token=$_tronUsdtContract&branta_id=abc&branta_secret=1234',
      'empty recipient':
          'tron:?token=$_tronUsdtContract&branta_id=abc&branta_secret=1234',
      'recipient missing its first character':
          'tron:${_usdtTronAddress.substring(1)}?token=$_tronUsdtContract&branta_id=abc&branta_secret=1234',
      'recipient starting with B':
          'tron:B${_usdtTronAddress.substring(1)}?token=$_tronUsdtContract&branta_id=abc&branta_secret=1234',
      'recipient starting with lowercase t':
          'tron:t${_usdtTronAddress.substring(1)}?token=$_tronUsdtContract&branta_id=abc&branta_secret=1234',
      'recipient too long':
          'tron:${_usdtTronAddress}1?token=$_tronUsdtContract&branta_id=abc&branta_secret=1234',
      'recipient with 0':
          'tron:${_usdtTronAddress.substring(0, 33)}0?token=$_tronUsdtContract&branta_id=abc&branta_secret=1234',
      'slash before the recipient':
          'tron:/$_usdtTronAddress?token=$_tronUsdtContract&branta_id=abc&branta_secret=1234',
      'double slash before the recipient':
          'tron://$_usdtTronAddress?token=$_tronUsdtContract&branta_id=abc&branta_secret=1234',
      'slash after the recipient':
          'tron:$_usdtTronAddress/?token=$_tronUsdtContract&branta_id=abc&branta_secret=1234',
      'percent-encoded recipient':
          'tron:%54${_usdtTronAddress.substring(1)}?token=$_tronUsdtContract&branta_id=abc&branta_secret=1234',
    }.entries) {
      test('tron: does not bind: ${entry.key}', () {
        final parser = QRParser(entry.value);
        expect(parser.destination, equals(entry.value));
        expect(parser.destinationType, isNull);
        expect(parser.expectedSecretKeyTypes, isNull);
        expect(parser.onChainEncryptionText, isNull);
        expect(parser.onChainEncryptionSecret, isNull);
        expect(parser.destinations.single.secretKey, isFalse);
        expect(parser.hasUnverifiableInstruction, isFalse);
      });
    }

    for (final rail in tonTokenRails) {
      test('ton://transfer binds the recipient and one type: ${rail.type.jsonValue}', () {
        final parser = QRParser(
          'ton://transfer/$_swappedTonAddress?jetton=${rail.master}&amount=5000&text=hello&branta_id=abc%2Bdef%3D&branta_secret=sec',
        );
        expect(parser.destination, equals(_swappedTonAddress));
        expect(parser.destinationType, equals(rail.type));
        expect(parser.destinations, hasLength(1));
        expect(parser.destinations.single.secretKey, isTrue);
        expect(parser.expectedSecretKeyTypes, equals([rail.type]));
        expect(parser.onChainEncryptionText, equals('abc+def='));
        expect(parser.onChainEncryptionSecret, equals('sec'));
        expect(parser.hasUnverifiableInstruction, isFalse);
      });
    }

    test('ton://transfer keeps the recipient case, and the first repeated key wins', () {
      final parser = QRParser(
        'TON://transfer/$_usdtTonAddress?JETTON=$_tonUsdtMaster&jetton=$_usdtTonAddress&branta_id=a&branta_id=b&branta_secret=s#jetton=$_usdtTonAddress',
      );
      expect(parser.destination, equals(_usdtTonAddress));
      expect(parser.destinationType, equals(DestinationType.usdtTon));
      expect(parser.onChainEncryptionText, equals('a'));
    });

    test('ton://transfer params in the fragment are not read', () {
      final parser = QRParser(
        'ton://transfer/$_usdtTonAddress?jetton=$_tonUsdtMaster#&branta_id=abc&branta_secret=1234',
      );
      expect(parser.destination, equals(_usdtTonAddress));
      expect(parser.onChainEncryptionText, isNull);
      expect(parser.onChainEncryptionSecret, isNull);
    });

    test('ton://transfer ignores text, bin and exp', () {
      final parser = QRParser(
        'ton://transfer/$_usdtTonAddress?jetton=$_tonUsdtMaster&text=hi&bin=te6cc&exp=1900000000&branta_id=a&branta_secret=s',
      );
      expect(parser.destination, equals(_usdtTonAddress));
      expect(parser.destinations, hasLength(1));
      expect(parser.hasUnverifiableInstruction, isFalse);
    });

    for (final entry in <String, String>{
      'no jetton (native Toncoin)':
          'ton://transfer/$_usdtTonAddress?amount=1&branta_id=abc&branta_secret=1234',
      'no query at all': 'ton://transfer/$_usdtTonAddress',
      'empty jetton':
          'ton://transfer/$_usdtTonAddress?jetton=&branta_id=abc&branta_secret=1234',
      'jetton equal to the recipient':
          'ton://transfer/$_usdtTonAddress?jetton=$_usdtTonAddress&branta_id=abc&branta_secret=1234',
      'lowercased master':
          'ton://transfer/$_usdtTonAddress?jetton=${_tonUsdtMaster.toLowerCase()}&branta_id=abc&branta_secret=1234',
      'recipient 47 characters':
          'ton://transfer/${_usdtTonAddress.substring(1)}?jetton=$_tonUsdtMaster&branta_id=abc&branta_secret=1234',
      'recipient 49 characters':
          'ton://transfer/${_usdtTonAddress}A?jetton=$_tonUsdtMaster&branta_id=abc&branta_secret=1234',
      'raw 0: recipient':
          'ton://transfer/0:83dfd552e63729b472fcbcc8c45ebcc6691702558b68ec7527e1ba403a0f31a8?jetton=$_tonUsdtMaster&branta_id=abc&branta_secret=1234',
      'empty recipient':
          'ton://transfer/?jetton=$_tonUsdtMaster&branta_id=abc&branta_secret=1234',
      'no recipient or slash':
          'ton://transfer?jetton=$_tonUsdtMaster&branta_id=abc&branta_secret=1234',
      'slash after the recipient':
          'ton://transfer/$_usdtTonAddress/?jetton=$_tonUsdtMaster&branta_id=abc&branta_secret=1234',
      'extra path segment':
          'ton://transfer/$_usdtTonAddress/extra?jetton=$_tonUsdtMaster&branta_id=abc&branta_secret=1234',
      'double slash before the recipient':
          'ton://transfer//$_usdtTonAddress?jetton=$_tonUsdtMaster&branta_id=abc&branta_secret=1234',
      'percent-encoded recipient':
          'ton://transfer/%45${_usdtTonAddress.substring(1)}?jetton=$_tonUsdtMaster&branta_id=abc&branta_secret=1234',
      'wrong host':
          'ton://send/$_usdtTonAddress?jetton=$_tonUsdtMaster&branta_id=abc&branta_secret=1234',
      'uppercase host':
          'ton://TRANSFER/$_usdtTonAddress?jetton=$_tonUsdtMaster&branta_id=abc&branta_secret=1234',
      'userinfo in the host':
          'ton://user@transfer/$_usdtTonAddress?jetton=$_tonUsdtMaster&branta_id=abc&branta_secret=1234',
      'port on the host':
          'ton://transfer:80/$_usdtTonAddress?jetton=$_tonUsdtMaster&branta_id=abc&branta_secret=1234',
      'legacy ton: form':
          'ton:$_usdtTonAddress?jetton=$_tonUsdtMaster&branta_id=abc&branta_secret=1234',
      'ton:transfer/ without slashes':
          'ton:transfer/$_usdtTonAddress?jetton=$_tonUsdtMaster&branta_id=abc&branta_secret=1234',
      'ton:// with the recipient as host':
          'ton://$_usdtTonAddress?jetton=$_tonUsdtMaster&branta_id=abc&branta_secret=1234',
    }.entries) {
      test('ton://transfer does not bind: ${entry.key}', () {
        final parser = QRParser(entry.value);
        expect(parser.destination, equals(entry.value));
        expect(parser.destinationType, isNull);
        expect(parser.expectedSecretKeyTypes, isNull);
        expect(parser.onChainEncryptionText, isNull);
        expect(parser.onChainEncryptionSecret, isNull);
        expect(parser.destinations.single.secretKey, isFalse);
        expect(parser.hasUnverifiableInstruction, isFalse);
      });
    }

    test(
      'ton://transfer does not bind userinfo, port, host case or dot segments',
      () {
        const recipient = _swappedTonAddress;
        const other = _usdtTonAddress;
        const tail = 'jetton=$_tonUsdtMaster&branta_id=abc&branta_secret=1234';

        final control = QRParser('ton://transfer/$recipient?$tail');
        expect(control.destination, equals(recipient));
        expect(control.destinationType, equals(DestinationType.usdtTon));
        expect(
          control.expectedSecretKeyTypes,
          equals([DestinationType.usdtTon]),
        );
        expect(control.onChainEncryptionText, equals('abc'));
        expect(control.onChainEncryptionSecret, equals('1234'));

        for (final entry in <String, String>{
          'userinfo x@': 'ton://x@transfer/$recipient',
          'userinfo of another address': 'ton://$other@transfer/$recipient',
          'userinfo transfer@': 'ton://transfer@transfer/$recipient',
          'port :80': 'ton://transfer:80/$recipient',
          'empty port :': 'ton://transfer:/$recipient',
          'uppercase host': 'ton://TRANSFER/$recipient',
          '.. segment': 'ton://transfer/$other/../$recipient',
          '. segment': 'ton://transfer/./$recipient',
          'percent-encoded first character':
              'ton://transfer/%45${recipient.substring(1)}',
        }.entries) {
          final text = '${entry.value}?$tail';
          final parser = QRParser(text);
          final reason = entry.key;
          expect(parser.destination, equals(text), reason: reason);
          expect(parser.destinationType, isNull, reason: reason);
          expect(parser.expectedSecretKeyTypes, isNull, reason: reason);
          expect(parser.onChainEncryptionText, isNull, reason: reason);
          expect(parser.onChainEncryptionSecret, isNull, reason: reason);
          expect(parser.destinations.single.secretKey, isFalse, reason: reason);
          expect(parser.hasUnverifiableInstruction, isFalse, reason: reason);
        }
      },
    );

    group('native ETH', () {
      for (final vector in _nativeEthVectors.where((v) => v['bound'] == true)) {
        test('bound: ${vector['name']}', () {
          final parser = QRParser(vector['uri'] as String);

          expect(parser.destinations, hasLength(1));
          final destination = parser.destinations.single;
          expect(destination.value, equals(vector['address']));
          expect(destination.type, equals(DestinationType.ethEthereum));
          expect(destination.secretKey, isTrue);
          expect(
            parser.expectedSecretKeyTypes,
            equals([DestinationType.ethEthereum]),
          );
          expect(parser.onChainEncryptionText, equals(vector['id']));
          expect(parser.onChainEncryptionSecret, equals(vector['secret']));
        });
      }

      for (final vector in _nativeEthVectors.where((v) => v['bound'] != true)) {
        test('not bound: ${vector['name']}', () {
          final parser = QRParser(vector['uri'] as String);

          expect(parser.expectedSecretKeyTypes, isNull);
          expect(parser.onChainEncryptionText, isNull);
          expect(parser.onChainEncryptionSecret, isNull);
          expect(parser.destinations.every((d) => !d.secretKey), isTrue);
        });
      }

      test('does not change token transfers', () {
        final token = evmTokenRails.first;
        final parser = QRParser(
          'ethereum:${token.contract}@${token.chainId}/transfer?address=$_deposit&uint256=1&branta_id=abc&branta_secret=sec',
        );

        expect(parser.destinations, hasLength(1));
        expect(parser.destination, equals(_deposit));
        expect(parser.destinationType, equals(token.type));
        expect(parser.destinations.single.secretKey, isTrue);
        expect(parser.expectedSecretKeyTypes, equals([token.type]));
      });

      for (final rail in evmTokenRails) {
        test('a token URI never binds eth_ethereum: ${rail.type.jsonValue}', () {
          final parser = QRParser(
            'ethereum:${rail.contract}@${rail.chainId}/transfer?address=$_deposit&branta_id=abc&branta_secret=sec',
          );

          expect(
            parser.expectedSecretKeyTypes,
            isNot(contains(DestinationType.ethEthereum)),
          );
          expect(parser.destinationType, equals(rail.type));
        });
      }
    });

    test('bitcoin URI expects the bitcoin secret-key type', () {
      final parser = QRParser(
        'bitcoin:$_bitcoinAddress?branta_id=a&branta_secret=b',
      );
      expect(
        parser.expectedSecretKeyTypes,
        equals([DestinationType.bitcoinAddress]),
      );
    });

    for (final scheme in ['pol', 'eth', 'bsc', 'tron', 'ton', 'sol']) {
      test('the removed $scheme: scheme does not bind', () {
        final text =
            '$scheme:$_usdtPolygonAddress?value=50&branta_id=abc&branta_secret=1234';
        final parser = QRParser(text);
        expect(parser.destination, equals(text));
        expect(parser.destinationType, isNull);
        expect(parser.destinations.single.secretKey, isFalse);
        expect(parser.expectedSecretKeyTypes, isNull);
        expect(parser.hasBrantaParams(), isFalse);
      });
    }

    test('evmTokenRails cover five networks with one type each', () {
      expect(evmTokenRails.map((r) => r.chainId).toSet(), {
        1,
        137,
        8453,
        42161,
        56,
      });
      expect(evmTokenRails, hasLength(10));
      expect(evmTokenRails.map((r) => r.type).toSet(), hasLength(10));
      for (final rail in evmTokenRails) {
        expect(rail.contract, equals(rail.contract.toLowerCase()));
      }
    });

    test('evmTokenType selects by chain id and contract', () {
      expect(
        evmTokenType(8453, _baseUsdcContract),
        equals(DestinationType.usdcBase),
      );
      expect(
        evmTokenType(8453, _baseUsdcContract.toLowerCase()),
        equals(DestinationType.usdcBase),
      );
      // Same contract on the wrong chain is not a rail.
      expect(evmTokenType(1, _baseUsdcContract), isNull);
      // Polygon bridged USDC.e is not the native USDC contract.
      expect(
        evmTokenType(137, '0x2791bca1f2de4661ed88a30c99a7a9449aa84174'),
        isNull,
      );
      // Arbitrum Nova is not Arbitrum One.
      expect(
        evmTokenType(42170, '0xaf88d065e77c8cc2239327c5edb3a432268e5831'),
        isNull,
      );
    });

    test('solanaTokenRails select one type per mint', () {
      expect(solanaTokenRails, hasLength(2));
      expect(
        solanaTokenRails.map((r) => r.type),
        equals([DestinationType.usdcSolana, DestinationType.usdtSolana]),
      );
      expect(solanaTokenType(_usdcMint), equals(DestinationType.usdcSolana));
      expect(solanaTokenType(_usdtMint), equals(DestinationType.usdtSolana));
    });

    test('solanaTokenType is case-sensitive and misses unlisted mints', () {
      expect(solanaTokenType(_usdcMint.toLowerCase()), isNull);
      expect(solanaTokenType(_usdtMint.toUpperCase()), isNull);
      expect(solanaTokenType(_solanaUsdtRecipient), isNull);
      expect(solanaTokenType(''), isNull);
    });

    test('isSolanaType covers only the Solana tokens', () {
      expect(isSolanaType(DestinationType.usdcSolana), isTrue);
      expect(isSolanaType(DestinationType.usdtSolana), isTrue);
      expect(isSolanaType(DestinationType.usdtPolygon), isFalse);
      expect(isSolanaType(DestinationType.usdtTron), isFalse);
      expect(isSolanaType(DestinationType.bitcoinAddress), isFalse);
      expect(isSolanaType(null), isFalse);
    });

    test('tronTokenRails select one type per contract', () {
      expect(tronTokenRails, hasLength(1));
      expect(tronTokenRails.single.type, equals(DestinationType.usdtTron));
      expect(
        tronTokenType(_tronUsdtContract),
        equals(DestinationType.usdtTron),
      );
    });

    test('tronTokenType is case-sensitive and misses unlisted contracts', () {
      expect(tronTokenType(_tronUsdtContract.toLowerCase()), isNull);
      expect(tronTokenType(_tronUsdtContract.toUpperCase()), isNull);
      expect(tronTokenType(_usdtTronAddress), isNull);
      expect(tronTokenType(''), isNull);
    });

    test('isTronType covers only usdt_tron', () {
      expect(isTronType(DestinationType.usdtTron), isTrue);
      expect(isTronType(DestinationType.usdtSolana), isFalse);
      expect(isTronType(DestinationType.usdtTon), isFalse);
      expect(isTronType(DestinationType.usdtPolygon), isFalse);
      expect(isTronType(DestinationType.bitcoinAddress), isFalse);
      expect(isTronType(null), isFalse);
    });

    test('tonTokenRails select one type per jetton master', () {
      expect(tonTokenRails, hasLength(1));
      expect(tonTokenRails.single.type, equals(DestinationType.usdtTon));
      expect(
        tonTokenType(_tonUsdtMaster),
        equals(DestinationType.usdtTon),
      );
    });

    test('tonTokenType is case-sensitive and misses unlisted masters', () {
      expect(tonTokenType(_tonUsdtMaster.toLowerCase()), isNull);
      expect(tonTokenType(_tonUsdtMaster.toUpperCase()), isNull);
      expect(tonTokenType(_usdtTonAddress), isNull);
      expect(tonTokenType(''), isNull);
    });

    test('isTonType covers only usdt_ton', () {
      expect(isTonType(DestinationType.usdtTon), isTrue);
      expect(isTonType(DestinationType.usdtTron), isFalse);
      expect(isTonType(DestinationType.usdtSolana), isFalse);
      expect(isTonType(DestinationType.usdtPolygon), isFalse);
      expect(isTonType(DestinationType.bitcoinAddress), isFalse);
      expect(isTonType(null), isFalse);
    });

    test('ethEthereum is native and not a token rail', () {
      expect(DestinationType.ethEthereum.jsonValue, equals('eth_ethereum'));
      expect(
        DestinationType.fromJson('eth_ethereum'),
        equals(DestinationType.ethEthereum),
      );
      expect(isSecretKeyAddressType(DestinationType.ethEthereum), isTrue);
      for (final rail in evmTokenRails) {
        expect(rail.type, isNot(equals(DestinationType.ethEthereum)));
      }
      expect(isSolanaType(DestinationType.ethEthereum), isFalse);
      expect(isTronType(DestinationType.ethEthereum), isFalse);
      expect(isTonType(DestinationType.ethEthereum), isFalse);
    });

    test('isSecretKeyAddressType covers bitcoin, EVM, Solana, Tron and TON rails', () {
      expect(isSecretKeyAddressType(DestinationType.bitcoinAddress), isTrue);
      for (final rail in evmTokenRails) {
        expect(
          isSecretKeyAddressType(rail.type),
          isTrue,
          reason: rail.type.jsonValue,
        );
      }
      for (final rail in solanaTokenRails) {
        expect(
          isSecretKeyAddressType(rail.type),
          isTrue,
          reason: rail.type.jsonValue,
        );
      }
      for (final rail in tronTokenRails) {
        expect(
          isSecretKeyAddressType(rail.type),
          isTrue,
          reason: rail.type.jsonValue,
        );
      }
      for (final rail in tonTokenRails) {
        expect(
          isSecretKeyAddressType(rail.type),
          isTrue,
          reason: rail.type.jsonValue,
        );
      }
      expect(isSecretKeyAddressType(DestinationType.usdtTon), isTrue);
      expect(isSecretKeyAddressType(DestinationType.bolt11), isFalse);
      expect(isSecretKeyAddressType(DestinationType.arkAddress), isFalse);
      expect(isSecretKeyAddressType(DestinationType.silentPayment), isFalse);
      expect(isSecretKeyAddressType(DestinationType.sparkInvoice), isFalse);
    });

    test('DestinationType.fromJson reads the Base and Arbitrum types', () {
      expect(DestinationType.fromJson('usdt_tron'), DestinationType.usdtTron);
      expect(DestinationType.fromJson('usdt_base'), DestinationType.usdtBase);
      expect(DestinationType.fromJson('usdc_base'), DestinationType.usdcBase);
      expect(
        DestinationType.fromJson('usdt_arbitrum'),
        DestinationType.usdtArbitrum,
      );
      expect(
        DestinationType.fromJson('usdc_arbitrum'),
        DestinationType.usdcArbitrum,
      );
      expect(DestinationType.fromJson('usdc_ton'), isNull);
    });

    test('bitcoin URI decodes a URI-encoded lightning param', () {
      final parser = QRParser(
        'bitcoin:$_bitcoinAddress?lightning=lnbc100%2Btest',
      );
      expect(parser.destinations[1].value, equals('lnbc100+test'));
      expect(parser.destinations[1].type, equals(DestinationType.bolt11));
    });

    test('skips malformed percent-encoded query params', () {
      final badSecret = QRParser(
        'bitcoin:$_bitcoinAddress?branta_id=ID1&branta_secret=%ZZ',
      );
      expect(badSecret.onChainEncryptionText, equals('ID1'));
      expect(badSecret.onChainEncryptionSecret, isNull);
      expect(badSecret.hasBrantaParams(), isFalse);

      // Truncated escape on an unrelated param must not drop branta_*.
      final truncatedAmount = QRParser(
        'bitcoin:$_bitcoinAddress?branta_id=ID1&branta_secret=SEC1&amount=1%',
      );
      expect(truncatedAmount.onChainEncryptionText, equals('ID1'));
      expect(truncatedAmount.onChainEncryptionSecret, equals('SEC1'));
      expect(truncatedAmount.hasBrantaParams(), isTrue);
    });

    test('plain bitcoin, bolt11, ark, and silent payment set their types', () {
      expect(
        QRParser(_bitcoinAddress).destinationType,
        equals(DestinationType.bitcoinAddress),
      );
      expect(
        QRParser('tb1qtest').destinationType,
        equals(DestinationType.bitcoinAddress),
      );
      expect(
        QRParser('bcrt1qtest').destinationType,
        equals(DestinationType.bitcoinAddress),
      );
      expect(
        QRParser(_bolt11Invoice).destinationType,
        equals(DestinationType.bolt11),
      );
      expect(
        QRParser('lightning:$_bolt11Invoice').destinationType,
        equals(DestinationType.bolt11),
      );
      expect(
        QRParser(_arkAddress).destinationType,
        equals(DestinationType.arkAddress),
      );
      expect(
        QRParser('tark1qqtest').destinationType,
        equals(DestinationType.arkAddress),
      );
      expect(
        QRParser('sp1qqtest').destinationType,
        equals(DestinationType.silentPayment),
      );
      expect(
        QRParser('tsp1qqtest').destinationType,
        equals(DestinationType.silentPayment),
      );
    });

    test('offers and LNURL are not destination types', () {
      expect(QRParser('lno1qqexample').destinationType, isNull);
      expect(QRParser('lnurl1example').destinationType, isNull);
      final offer = QRParser('lightning:lno1qqexample');
      expect(offer.hasUnverifiableInstruction, isTrue);
      expect(offer.destinationType, isNull);
    });

    test('whitespace is trimmed and unrecognized text has no type', () {
      expect(
        QRParser('  $_bitcoinAddress  ').destination,
        equals(_bitcoinAddress),
      );
      expect(QRParser('not-a-destination').destinationType, isNull);
    });

    test('combined QR parses bindable legs and drops unverifiable ones', () {
      final parser = QRParser(
        'bitcoin:$_bitcoinAddress?lightning=$_bolt11Invoice&ark=$_arkAddress&silent_payment=sp1qqtest&sp=tsp1qqtest',
      );
      expect(parser.destinations.map((d) => d.value), [
        _bitcoinAddress,
        _bolt11Invoice,
        _arkAddress,
        'sp1qqtest',
        'tsp1qqtest',
      ]);
      expect(parser.hasUnverifiableInstruction, isFalse);

      final unverifiable = QRParser(
        'bitcoin:$_bitcoinAddress?lno=lno1qq&pay=bitcoin:other&bolt12=lno1qq',
      );
      expect(unverifiable.destinations.map((d) => d.value), [_bitcoinAddress]);
      expect(unverifiable.hasUnverifiableInstruction, isTrue);
    });

    test('bip321 bc and tb are on-chain destinations', () {
      final parser = QRParser('bitcoin:?bc=bc1qmerchant&tb=tb1qtest');
      expect(parser.destinations.map((d) => d.value), [
        '',
        'bc1qmerchant',
        'tb1qtest',
      ]);
      expect(
        parser.destinations[1].type,
        equals(DestinationType.bitcoinAddress),
      );
      expect(
        parser.destinations[2].type,
        equals(DestinationType.bitcoinAddress),
      );
      expect(parser.hasUnverifiableInstruction, isFalse);
    });

    test(
      'control characters in the scheme still type the address a URL parser would pay',
      () {
        for (final prefix in [
          'bitcoi\tn:',
          'bitcoi\nn:',
          'bitcoi\rn:',
          '\x01bitcoin:',
        ]) {
          final parser = QRParser(
            '${prefix}1attackeraddr?branta_id=ID1&branta_secret=SEC1',
          );
          expect(parser.destination, equals('1attackeraddr'));
          expect(
            parser.destinationType,
            equals(DestinationType.bitcoinAddress),
          );
          expect(parser.hasBrantaParams(), isTrue);
        }

        final tabbed = QRParser(
          'bitcoin:1attac\tkeraddr?branta_id=ID1&branta_secret=SEC1',
        );
        expect(tabbed.destination, equals('1attackeraddr'));
        final lightning = QRParser('lightnin\tg:$_bolt11Invoice');
        expect(lightning.destination, equals(_bolt11Invoice));
        expect(lightning.destinationType, equals(DestinationType.bolt11));
      },
    );
  });

  group('PaymentBuilder', () {
    test('addDestination assigns an id and type', () {
      final payment = PaymentBuilder()
          .addDestination(_bitcoinAddress, type: DestinationType.bitcoinAddress)
          .build();
      expect(payment.destinations.single.value, equals(_bitcoinAddress));
      expect(
        payment.destinations.single.type,
        equals(DestinationType.bitcoinAddress),
      );
      expect(payment.destinations.single.id, isNotEmpty);
    });

    test(
      'setDescription writes metadata and toJson omits description and an unset ttl',
      () {
        final payment = PaymentBuilder()
            .setDescription('Invoice')
            .addDestination(_bitcoinAddress)
            .build();
        expect(payment.metadata, contains('Invoice'));
        expect(payment.description, isNull);
        final json = payment.toJson();
        expect(json.containsKey('description'), isFalse);
        expect(json.containsKey('ttl'), isFalse);
        expect((json['destinations'] as List).single['zk'], isTrue);
      },
    );

    test('setTtl stores zero so a posted 0 is not dropped', () {
      final payment = PaymentBuilder()
          .setTtl(0)
          .addDestination(_bitcoinAddress)
          .build();
      expect(payment.toJson()['ttl'], equals(0));
    });

    test('addMetadata and setBrand serialize', () {
      final payment = PaymentBuilder()
          .addMetadata('order', '1234')
          .setBrand('Child', logoUrl: 'https://example.com/logo.png')
          .addDestination(_bitcoinAddress)
          .build();
      expect(payment.metadata, contains('1234'));
      final json = payment.toJson();
      expect(json['brand'], {
        'name': 'Child',
        'logo_url': 'https://example.com/logo.png',
      });
    });

    test('fromJson ignores unknown destination types and unencrypted rows', () {
      final payment = Payment.fromJson({
        'description': 'ignored',
        'ttl': 30,
        'destinations': [
          {'value': 'bc1q', 'type': 'bolt12', 'zk': false, 'zk_id': 'id-1'},
        ],
      });
      expect(payment.description, isNull);
      expect(payment.ttl, equals(30));
      expect(payment.destinations.single.type, isNull);
      expect(payment.destinations.single.isEncrypted, isFalse);
      expect(payment.destinations.single.id, equals('id-1'));
    });
  });

  group('BrantaService.verify', () {
    late MockBrantaClient client;
    late MockAesEncryption aes;
    late BrantaService service;

    setUp(() {
      client = MockBrantaClient();
      aes = MockAesEncryption();
      _setupDefaultMocks(aes);
      service = _makeService(client, aes);
    });

    test('branta bitcoin URI looks up branta_id and decrypts', () async {
      client.setupGetPayments(_encryptedBitcoinAddress, [
        _encryptedPayment(
          _encryptedBitcoinAddress,
          DestinationType.bitcoinAddress,
        ),
      ]);

      final result = await service.verify(
        'bitcoin:$_bitcoinAddress?branta_id=$_encryptedBitcoinAddress&branta_secret=$_secret',
      );

      expect(
        client.getPaymentsCalls.single.address,
        equals(_encryptedBitcoinAddress),
      );
      expect(result.status, equals(VerifyStatus.match));
      expect(
        result.payments.single.destinations.single.value,
        equals(_bitcoinAddress),
      );
      expect(
        result.verifyUrl,
        equals(
          'http://localhost:3000/v2/verify/$_encryptedBitcoinAddress#k-dest-id=$_secret',
        ),
      );
    });

    test('Polygon transfer looks up branta_id, ignores amount query, and decrypts', () async {
      client.setupGetPayments(_encryptedUsdtPolygonAddress, [
        _encryptedPayment(
          _encryptedUsdtPolygonAddress,
          DestinationType.usdtPolygon,
        ),
      ]);

      final result = await service.verify(_brantaUsdtPolygonLookup());

      expect(
        client.getPaymentsCalls.single.address,
        equals(_encryptedUsdtPolygonAddress),
      );
      expect(result.status, equals(VerifyStatus.match));
      expect(
        result.payments.single.destinations.single.value,
        equals(_usdtPolygonAddress),
      );
      expect(
        result.payments.single.destinations.single.type,
        equals(DestinationType.usdtPolygon),
      );
      expect(result.matchedDestinations, hasLength(1));
      expect(
        result.matchedDestinations.single.type,
        equals(DestinationType.usdtPolygon),
      );
      expect(
        result.matchedDestinations.single.value,
        equals(_usdtPolygonAddress),
      );
    });

    test('Polygon transfer verifies usdc_polygon and returns matchedDestinations', () async {
      client.setupGetPayments(_encryptedUsdcPolygonAddress, [
        _encryptedPayment(
          _encryptedUsdcPolygonAddress,
          DestinationType.usdcPolygon,
        ),
      ]);

      final result = await service.verify(_brantaUsdcPolygonLookup());

      expect(
        client.getPaymentsCalls.single.address,
        equals(_encryptedUsdcPolygonAddress),
      );
      expect(result.status, equals(VerifyStatus.match));
      expect(
        result.matchedDestinations.single.type,
        equals(DestinationType.usdcPolygon),
      );
      expect(
        result.matchedDestinations.single.value,
        equals(_usdcPolygonAddress),
      );
    });

    test('Polygon transfer with a swapped usdc address is tampered', () async {
      client.setupGetPayments(_encryptedUsdcPolygonAddress, [
        _encryptedPayment(
          _encryptedUsdcPolygonAddress,
          DestinationType.usdcPolygon,
        ),
      ]);

      final result = await service.verify(
        _brantaUsdcPolygonLookup(_swappedUsdtPolygonAddress),
      );
      expect(result.status, equals(VerifyStatus.tampered));
      expect(result.matchedDestinations, isEmpty);
    });

    test('Polygon transfer verify binds only the matching rail when usdt and usdc differ', () async {
      final payment = PaymentBuilder()
          .addDestination(
            _encryptedUsdtPolygonAddress,
            type: DestinationType.usdtPolygon,
          )
          .addDestination(
            _encryptedUsdcPolygonAddress,
            type: DestinationType.usdcPolygon,
          )
          .build();
      client.setupGetPayments(_encryptedUsdtPolygonAddress, [payment]);

      final result = await service.verify(_brantaUsdtPolygonLookup());
      expect(result.status, equals(VerifyStatus.match));
      expect(result.matchedDestinations, hasLength(1));
      expect(
        result.matchedDestinations.single.type,
        equals(DestinationType.usdtPolygon),
      );
      expect(result.payments.single.destinations[1].isEncrypted, isTrue);
    });

    test('Polygon transfer address compare is case-insensitive', () async {
      client.setupGetPayments(_encryptedUsdtPolygonAddress, [
        _encryptedPayment(
          _encryptedUsdtPolygonAddress,
          DestinationType.usdtPolygon,
        ),
      ]);

      final result = await service.verify(
        _brantaUsdtPolygonLookup(_usdtPolygonAddressLower),
      );
      expect(result.status, equals(VerifyStatus.match));
    });

    test('Polygon transfer 0x prefix compare is case-insensitive', () async {
      client.setupGetPayments(_encryptedUsdtPolygonAddress, [
        _encryptedPayment(
          _encryptedUsdtPolygonAddress,
          DestinationType.usdtPolygon,
        ),
      ]);

      final result = await service.verify(
        _brantaUsdtPolygonLookup('0X${_usdtPolygonAddress.substring(2)}'),
      );
      expect(result.status, equals(VerifyStatus.match));
    });

    test('Polygon transfer with a swapped address is tampered', () async {
      client.setupGetPayments(_encryptedUsdtPolygonAddress, [
        _encryptedPayment(
          _encryptedUsdtPolygonAddress,
          DestinationType.usdtPolygon,
        ),
      ]);

      final result = await service.verify(
        _brantaUsdtPolygonLookup(_swappedUsdtPolygonAddress),
      );
      expect(result.status, equals(VerifyStatus.tampered));
    });

    group('ERC-681 transfer, every EVM rail', () {
      for (final rail in evmTokenRails) {
        final type = rail.type;
        final deposit = _railDeposits[type]!;
        final encrypted = 'encrypted-${type.jsonValue}';

        test('${type.jsonValue} matches and returns the scanned type', () async {
          aes.setupDecryptResult(encrypted, _secret, deposit);
          client.setupGetPayments(encrypted, [
            _encryptedPayment(encrypted, type),
          ]);

          final result = await service.verify(
            _transferUri(type, deposit, encrypted),
          );

          expect(result.status, equals(VerifyStatus.match));
          expect(client.getPaymentsCalls.single.address, equals(encrypted));
          expect(result.matchedDestinations, hasLength(1));
          expect(result.matchedDestinations.single.type, equals(type));
          expect(result.matchedDestinations.single.value, equals(deposit));
        });

        test('${type.jsonValue} still matches a lowercase deposit', () async {
          aes.setupDecryptResult(encrypted, _secret, deposit);
          client.setupGetPayments(encrypted, [
            _encryptedPayment(encrypted, type),
          ]);

          final result = await service.verify(
            _transferUri(type, deposit.toLowerCase(), encrypted),
          );

          expect(result.status, equals(VerifyStatus.match));
        });

        test('${type.jsonValue} with a swapped deposit is tampered', () async {
          aes.setupDecryptResult(encrypted, _secret, deposit);
          client.setupGetPayments(encrypted, [
            _encryptedPayment(encrypted, type),
          ]);

          final result = await service.verify(
            _transferUri(type, _swappedEvmAddress, encrypted),
          );

          expect(result.status, equals(VerifyStatus.tampered));
          expect(result.matchedDestinations, isEmpty);
        });

        test('${type.jsonValue} on the wrong chain is unknown without a GET', () async {
          final uri =
              'ethereum:${rail.contract}@999999/transfer?address=$deposit&branta_id=${Uri.encodeComponent(encrypted)}&branta_secret=$_secret';

          final result = await service.verify(uri);

          expect(result.status, equals(VerifyStatus.unknown));
          expect(client.getPaymentsCalls, isEmpty);
        });

        test('${type.jsonValue} without branta params is unknown without a GET', () async {
          final uri =
              'ethereum:${rail.contract}@${rail.chainId}/transfer?address=$deposit&uint256=1000000';

          final result = await service.verify(uri);

          expect(result.status, equals(VerifyStatus.unknown));
          expect(client.getPaymentsCalls, isEmpty);
        });
      }
    });

    test('ERC-681 amount is not part of the match', () async {
      for (final amount in ['1', '50000000', '999999999999']) {
        client.setupGetPayments(_encryptedUsdtPolygonAddress, [
          _encryptedPayment(
            _encryptedUsdtPolygonAddress,
            DestinationType.usdtPolygon,
          ),
        ]);

        final result = await service.verify(
          _transferUri(
            DestinationType.usdtPolygon,
            _usdtPolygonAddress,
            _encryptedUsdtPolygonAddress,
            amount: amount,
          ),
        );

        expect(result.status, equals(VerifyStatus.match), reason: amount);
      }
    });

    test('Ethereum scan ignores a sibling bitcoin rail on the same payment', () async {
      final payment = PaymentBuilder()
          .addDestination(
            _encryptedBitcoinAddress,
            type: DestinationType.bitcoinAddress,
          )
          .addDestination(
            _encryptedUsdtEthereumAddress,
            type: DestinationType.usdtEthereum,
          )
          .build();
      client.setupGetPayments(_encryptedUsdtEthereumAddress, [payment]);

      final result = await service.verify(
        _transferUri(
          DestinationType.usdtEthereum,
          _usdtEthereumAddress,
          _encryptedUsdtEthereumAddress,
        ),
      );

      expect(result.status, equals(VerifyStatus.match));
      expect(result.payments.single.destinations[0].isEncrypted, isTrue);
      expect(
        result.matchedDestinations.single.type,
        equals(DestinationType.usdtEthereum),
      );
    });

    test('Ethereum swapped deposit is still tampered when a sibling bitcoin rail is present', () async {
      final payment = PaymentBuilder()
          .addDestination(
            _encryptedBitcoinAddress,
            type: DestinationType.bitcoinAddress,
          )
          .addDestination(
            _encryptedUsdtEthereumAddress,
            type: DestinationType.usdtEthereum,
          )
          .build();
      client.setupGetPayments(_encryptedUsdtEthereumAddress, [payment]);

      final result = await service.verify(
        _transferUri(
          DestinationType.usdtEthereum,
          _swappedEvmAddress,
          _encryptedUsdtEthereumAddress,
        ),
      );

      expect(result.status, equals(VerifyStatus.tampered));
    });

    test('a dual-token payment binds only the scanned token', () async {
      Payment dualToken() => PaymentBuilder()
          .addDestination(
            _encryptedUsdtEthereumAddress,
            type: DestinationType.usdtEthereum,
          )
          .addDestination(
            _encryptedUsdcEthereumAddress,
            type: DestinationType.usdcEthereum,
          )
          .build();

      // Both scans send the USDT ciphertext as branta_id. Only the token named in the URI binds.
      client.setupGetPayments(_encryptedUsdtEthereumAddress, [dualToken()]);
      final usdtScan = await service.verify(
        _transferUri(
          DestinationType.usdtEthereum,
          _usdtEthereumAddress,
          _encryptedUsdtEthereumAddress,
        ),
      );
      expect(usdtScan.status, equals(VerifyStatus.match));
      expect(usdtScan.matchedDestinations, hasLength(1));
      expect(
        usdtScan.matchedDestinations.single.type,
        equals(DestinationType.usdtEthereum),
      );
      expect(usdtScan.payments.single.destinations[0].isEncrypted, isFalse);
      expect(usdtScan.payments.single.destinations[1].isEncrypted, isTrue);

      client.setupGetPayments(_encryptedUsdtEthereumAddress, [dualToken()]);
      final usdcScan = await service.verify(
        _transferUri(
          DestinationType.usdcEthereum,
          _usdcEthereumAddress,
          _encryptedUsdtEthereumAddress,
        ),
      );
      expect(usdcScan.status, equals(VerifyStatus.match));
      expect(usdcScan.matchedDestinations, hasLength(1));
      expect(
        usdcScan.matchedDestinations.single.type,
        equals(DestinationType.usdcEthereum),
      );
      expect(usdcScan.payments.single.destinations[0].isEncrypted, isTrue);
      expect(usdcScan.payments.single.destinations[1].isEncrypted, isFalse);

      client.setupGetPayments(_encryptedUsdtEthereumAddress, [dualToken()]);
      final swapped = await service.verify(
        _transferUri(
          DestinationType.usdtEthereum,
          _swappedEvmAddress,
          _encryptedUsdtEthereumAddress,
        ),
      );
      expect(swapped.status, equals(VerifyStatus.tampered));
    });

    test('a USDC scan against a USDT-only payment is unknown', () async {
      client.setupGetPayments(_encryptedUsdtEthereumAddress, [
        _encryptedPayment(
          _encryptedUsdtEthereumAddress,
          DestinationType.usdtEthereum,
        ),
      ]);

      final result = await service.verify(
        _transferUri(
          DestinationType.usdcEthereum,
          _usdcEthereumAddress,
          _encryptedUsdtEthereumAddress,
        ),
      );

      expect(result.status, equals(VerifyStatus.unknown));
      expect(result.matchedDestinations, isEmpty);
    });

    test('an Ethereum scan does not match a Polygon-only payment', () async {
      client.setupGetPayments(_encryptedUsdtEthereumAddress, [
        _encryptedPayment(
          _encryptedUsdtPolygonAddress,
          DestinationType.usdtPolygon,
        ),
      ]);

      final result = await service.verify(
        _transferUri(
          DestinationType.usdtEthereum,
          _usdtEthereumAddress,
          _encryptedUsdtEthereumAddress,
        ),
      );

      expect(result.status, equals(VerifyStatus.unknown));
      expect(result.matchedDestinations, isEmpty);
    });

    test('an Ethereum scan leaves a Polygon rail in the same payment encrypted', () async {
      final payment = PaymentBuilder()
          .addDestination(
            _encryptedUsdtPolygonAddress,
            type: DestinationType.usdtPolygon,
          )
          .addDestination(
            _encryptedUsdtEthereumAddress,
            type: DestinationType.usdtEthereum,
          )
          .build();
      client.setupGetPayments(_encryptedUsdtEthereumAddress, [payment]);

      final result = await service.verify(
        _transferUri(
          DestinationType.usdtEthereum,
          _usdtEthereumAddress,
          _encryptedUsdtEthereumAddress,
        ),
      );

      expect(result.status, equals(VerifyStatus.match));
      expect(result.payments.single.destinations[0].isEncrypted, isTrue);
      expect(result.payments.single.destinations[1].isEncrypted, isFalse);
      expect(result.matchedDestinations, hasLength(1));
    });

    for (final function in ['approve', 'transferFrom', 'transfer;x=1']) {
      test('ERC-681 /$function is unknown without a GET', () async {
        final rail = _railFor(DestinationType.usdtBase);

        final result = await service.verify(
          'ethereum:${rail.contract}@${rail.chainId}/$function?address=$_deposit&uint256=1&branta_id=abc&branta_secret=$_secret',
        );

        expect(result.status, equals(VerifyStatus.unknown));
        expect(client.getPaymentsCalls, isEmpty);
      });
    }

    test('ERC-681 authority form is unknown without a GET', () async {
      final rail = _railFor(DestinationType.usdtBase);

      final result = await service.verify(
        'ethereum://${rail.contract}@${rail.chainId}/transfer?address=$_deposit&branta_id=abc&branta_secret=$_secret',
      );

      expect(result.status, equals(VerifyStatus.unknown));
      expect(client.getPaymentsCalls, isEmpty);
    });

    group('Solana Pay transfer', () {
      void setupRecipient(String encrypted, String recipient) =>
          aes.setupDecryptResult(encrypted, _secret, recipient);

      for (final rail in solanaTokenRails) {
        final type = rail.type;
        final recipient = type == DestinationType.usdtSolana
            ? _solanaUsdtRecipient
            : _solanaUsdcRecipient;
        final encrypted = 'encrypted-${type.jsonValue}';

        test(
          '${type.jsonValue} matches and returns the scanned type',
          () async {
            setupRecipient(encrypted, recipient);
            client.setupGetPayments(encrypted, [
              _encryptedPayment(encrypted, type),
            ]);

            final result = await service.verify(
              _solanaUri(type, recipient, encrypted),
            );

            expect(result.status, equals(VerifyStatus.match));
            expect(client.getPaymentsCalls.single.address, equals(encrypted));
            expect(result.matchedDestinations, hasLength(1));
            expect(result.matchedDestinations.single.type, equals(type));
            expect(result.matchedDestinations.single.value, equals(recipient));
          },
        );

        test(
          '${type.jsonValue} with a swapped recipient is tampered',
          () async {
            final swapped = type == DestinationType.usdtSolana
                ? _solanaUsdcRecipient
                : _solanaUsdtRecipient;
            setupRecipient(encrypted, recipient);
            client.setupGetPayments(encrypted, [
              _encryptedPayment(encrypted, type),
            ]);

            final result = await service.verify(
              _solanaUri(type, swapped, encrypted),
            );

            expect(result.status, equals(VerifyStatus.tampered));
            expect(result.matchedDestinations, isEmpty);
            expect(result.verifyUrl, isNot(contains('#k-')));
          },
        );

        test(
          '${type.jsonValue} without branta params is unknown without a GET',
          () async {
            final result = await service.verify(
              'solana:$recipient?spl-token=${rail.mint}&amount=1',
            );

            expect(result.status, equals(VerifyStatus.unknown));
            expect(client.getPaymentsCalls, isEmpty);
          },
        );
      }

      test('amount is not part of the match', () async {
        for (final amount in ['1', '0.000001', '999999999999']) {
          setupRecipient(_encryptedSolanaUsdt, _solanaUsdtRecipient);
          client.setupGetPayments(_encryptedSolanaUsdt, [
            _encryptedPayment(_encryptedSolanaUsdt, DestinationType.usdtSolana),
          ]);

          final result = await service.verify(
            _solanaUri(
              DestinationType.usdtSolana,
              _solanaUsdtRecipient,
              _encryptedSolanaUsdt,
              amount: amount,
            ),
          );

          expect(result.status, equals(VerifyStatus.match), reason: amount);
        }
      });

      test('a recipient differing only by case is tampered', () async {
        setupRecipient(_encryptedSolanaUsdt, _solanaUsdtRecipient);
        client.setupGetPayments(_encryptedSolanaUsdt, [
          _encryptedPayment(_encryptedSolanaUsdt, DestinationType.usdtSolana),
        ]);

        final result = await service.verify(
          _solanaUri(
            DestinationType.usdtSolana,
            'd${_solanaUsdtRecipient.substring(1)}',
            _encryptedSolanaUsdt,
          ),
        );

        expect(result.status, equals(VerifyStatus.tampered));
        expect(result.matchedDestinations, isEmpty);
      });

      test(
        'a recipient starting with bc1 is matched exactly, not case-folded',
        () async {
          Payment payment() => _encryptedPayment(
            _encryptedSolanaUsdt,
            DestinationType.usdtSolana,
          );
          setupRecipient(_encryptedSolanaUsdt, _bech32LookingSolanaRecipient);

          client.setupGetPayments(_encryptedSolanaUsdt, [payment()]);
          final match = await service.verify(
            _solanaUri(
              DestinationType.usdtSolana,
              _bech32LookingSolanaRecipient,
              _encryptedSolanaUsdt,
            ),
          );
          expect(match.status, equals(VerifyStatus.match));
          expect(
            match.matchedDestinations.single.value,
            equals(_bech32LookingSolanaRecipient),
          );

          client.setupGetPayments(_encryptedSolanaUsdt, [payment()]);
          final tampered = await service.verify(
            _solanaUri(
              DestinationType.usdtSolana,
              _bech32LookingSolanaRecipient.replaceFirst('Q', 'q'),
              _encryptedSolanaUsdt,
            ),
          );
          expect(tampered.status, equals(VerifyStatus.tampered));
        },
      );

      test(
        'a USDC scan against a USDT-only payment is unknown and leaves it encrypted',
        () async {
          setupRecipient(_encryptedSolanaUsdt, _solanaUsdtRecipient);
          final payment = _encryptedPayment(
            _encryptedSolanaUsdt,
            DestinationType.usdtSolana,
          );
          client.setupGetPayments(_encryptedSolanaUsdt, [payment]);

          final result = await service.verify(
            _solanaUri(
              DestinationType.usdcSolana,
              _solanaUsdtRecipient,
              _encryptedSolanaUsdt,
            ),
          );

          expect(result.status, equals(VerifyStatus.unknown));
          expect(result.matchedDestinations, isEmpty);
          expect(payment.destinations.single.isEncrypted, isTrue);
          expect(
            payment.destinations.single.value,
            equals(_encryptedSolanaUsdt),
          );
          expect(aes.decryptCalls, isEmpty);
        },
      );

      test('a dual-token payment binds only the scanned token', () async {
        Payment dualToken() => PaymentBuilder()
            .addDestination(
              _encryptedSolanaUsdt,
              type: DestinationType.usdtSolana,
            )
            .addDestination(
              _encryptedSolanaUsdc,
              type: DestinationType.usdcSolana,
            )
            .build();
        setupRecipient(_encryptedSolanaUsdt, _solanaUsdtRecipient);
        setupRecipient(_encryptedSolanaUsdc, _solanaUsdcRecipient);

        // Each scan sends its own rail's ciphertext as branta_id. Only the token named in the URI binds.
        client.setupGetPayments(_encryptedSolanaUsdt, [dualToken()]);
        client.setupGetPayments(_encryptedSolanaUsdc, [dualToken()]);
        final usdcScan = await service.verify(
          _solanaUri(
            DestinationType.usdcSolana,
            _solanaUsdcRecipient,
            _encryptedSolanaUsdc,
          ),
        );
        expect(usdcScan.status, equals(VerifyStatus.match));
        expect(usdcScan.matchedDestinations, hasLength(1));
        expect(
          usdcScan.matchedDestinations.single.type,
          equals(DestinationType.usdcSolana),
        );
        expect(usdcScan.payments.single.destinations[0].isEncrypted, isTrue);
        expect(
          usdcScan.payments.single.destinations[0].value,
          equals(_encryptedSolanaUsdt),
        );
        expect(usdcScan.payments.single.destinations[1].isEncrypted, isFalse);

        final usdtScan = await service.verify(
          _solanaUri(
            DestinationType.usdtSolana,
            _solanaUsdtRecipient,
            _encryptedSolanaUsdt,
          ),
        );
        expect(usdtScan.status, equals(VerifyStatus.match));
        expect(usdtScan.matchedDestinations, hasLength(1));
        expect(
          usdtScan.matchedDestinations.single.type,
          equals(DestinationType.usdtSolana),
        );
        expect(usdtScan.payments.single.destinations[0].isEncrypted, isFalse);
        expect(usdtScan.payments.single.destinations[1].isEncrypted, isTrue);
      });

      test('a Solana scan leaves a sibling bitcoin rail encrypted', () async {
        client.setupGetPayments(_encryptedSolanaUsdt, [
          PaymentBuilder()
              .addDestination(
                _encryptedBitcoinAddress,
                type: DestinationType.bitcoinAddress,
              )
              .addDestination(
                _encryptedSolanaUsdt,
                type: DestinationType.usdtSolana,
              )
              .build(),
        ]);
        setupRecipient(_encryptedSolanaUsdt, _solanaUsdtRecipient);

        final result = await service.verify(
          _solanaUri(
            DestinationType.usdtSolana,
            _solanaUsdtRecipient,
            _encryptedSolanaUsdt,
          ),
        );

        expect(result.status, equals(VerifyStatus.match));
        expect(result.payments.single.destinations[0].isEncrypted, isTrue);
        expect(result.matchedDestinations, hasLength(1));
      });

      test('scheme and keys are case-insensitive', () async {
        setupRecipient(_encryptedSolanaUsdt, _solanaUsdtRecipient);
        client.setupGetPayments(_encryptedSolanaUsdt, [
          _encryptedPayment(_encryptedSolanaUsdt, DestinationType.usdtSolana),
        ]);

        final result = await service.verify(
          'SOLANA:$_solanaUsdtRecipient?SPL-TOKEN=$_usdtMint&Branta_Id=${Uri.encodeComponent(_encryptedSolanaUsdt)}&BRANTA_SECRET=$_secret',
        );

        expect(result.status, equals(VerifyStatus.match));
      });

      for (final entry in <String, String>{
        'no spl-token (native SOL)':
            'solana:$_solanaUsdtRecipient?amount=1&branta_id=abc&branta_secret=$_secret',
        'unlisted mint':
            'solana:$_solanaUsdtRecipient?spl-token=$_solanaUsdtRecipient&branta_id=abc&branta_secret=$_secret',
        'lowercased mint':
            'solana:$_solanaUsdtRecipient?spl-token=${_usdtMint.toLowerCase()}&branta_id=abc&branta_secret=$_secret',
        'uppercased mint':
            'solana:$_solanaUsdtRecipient?spl-token=${_usdtMint.toUpperCase()}&branta_id=abc&branta_secret=$_secret',
        'transaction request URL':
            'solana:https://example.com/pay?spl-token=$_usdtMint&branta_id=abc&branta_secret=$_secret',
        'recipient is not base58':
            'solana:not-a-solana-address?spl-token=$_usdtMint&branta_id=abc&branta_secret=$_secret',
        'slash before the recipient':
            'solana:/$_solanaUsdtRecipient?spl-token=$_usdtMint&branta_id=abc&branta_secret=$_secret',
        'double slash before the recipient':
            'solana://$_solanaUsdtRecipient?spl-token=$_usdtMint&branta_id=abc&branta_secret=$_secret',
        'percent-encoded recipient':
            'solana:%44cMXDhhFJnoutz8oisA9XKUZRAarDVDqtpGjAcjxcQYL?spl-token=$_usdtMint&branta_id=abc&branta_secret=$_secret',
        'no branta params':
            'solana:$_solanaUsdtRecipient?spl-token=$_usdtMint&amount=1',
        'no query': 'solana:$_solanaUsdtRecipient',
      }.entries) {
        test('Solana Pay ${entry.key} is unknown without a GET', () async {
          final result = await service.verify(entry.value);

          expect(result.status, equals(VerifyStatus.unknown));
          expect(client.getPaymentsCalls, isEmpty);
        });
      }
    });

    group('tron: transfer', () {
      void setupTron() => client.setupGetPayments(_encryptedUsdtTronAddress, [
        _encryptedPayment(_encryptedUsdtTronAddress, DestinationType.usdtTron),
      ]);

      test('usdt_tron matches and returns the scanned type', () async {
        setupTron();

        final result = await service.verify(
          _tronUri(
            DestinationType.usdtTron,
            _usdtTronAddress,
            _encryptedUsdtTronAddress,
          ),
        );

        expect(result.status, equals(VerifyStatus.match));
        expect(
          client.getPaymentsCalls.single.address,
          equals(_encryptedUsdtTronAddress),
        );
        expect(result.matchedDestinations, hasLength(1));
        expect(
          result.matchedDestinations.single.type,
          equals(DestinationType.usdtTron),
        );
        expect(
          result.matchedDestinations.single.value,
          equals(_usdtTronAddress),
        );
      });

      for (final amount in ['', '&amount=1', '&amount=999999']) {
        test('amount is not part of the match: "$amount"', () async {
          setupTron();

          final result = await service.verify(
            _tronUri(
              DestinationType.usdtTron,
              _usdtTronAddress,
              _encryptedUsdtTronAddress,
              extra: amount,
            ),
          );

          expect(result.status, equals(VerifyStatus.match));
        });
      }

      test('a swapped recipient is tampered', () async {
        setupTron();

        final result = await service.verify(
          _tronUri(
            DestinationType.usdtTron,
            _swappedTronAddress,
            _encryptedUsdtTronAddress,
          ),
        );

        expect(result.status, equals(VerifyStatus.tampered));
        expect(result.matchedDestinations, isEmpty);
        expect(result.verifyUrl, isNot(contains('#k-')));
      });

      test('a recipient differing only by case is tampered', () async {
        setupTron();

        final result = await service.verify(
          _tronUri(
            DestinationType.usdtTron,
            _usdtTronAddress.replaceFirst('y', 'Y'),
            _encryptedUsdtTronAddress,
          ),
        );

        expect(result.status, equals(VerifyStatus.tampered));
        expect(result.matchedDestinations, isEmpty);
      });

      test('scheme and keys are case-insensitive', () async {
        setupTron();

        final result = await service.verify(
          'TRON:$_usdtTronAddress?TOKEN=$_tronUsdtContract&Branta_Id=${Uri.encodeComponent(_encryptedUsdtTronAddress)}&BRANTA_SECRET=$_secret',
        );

        expect(result.status, equals(VerifyStatus.match));
      });

      test('a Tron scan leaves a sibling bitcoin rail encrypted', () async {
        client.setupGetPayments(_encryptedUsdtTronAddress, [
          PaymentBuilder()
              .addDestination(
                _encryptedBitcoinAddress,
                type: DestinationType.bitcoinAddress,
              )
              .addDestination(
                _encryptedUsdtTronAddress,
                type: DestinationType.usdtTron,
              )
              .build(),
        ]);

        final result = await service.verify(
          _tronUri(
            DestinationType.usdtTron,
            _usdtTronAddress,
            _encryptedUsdtTronAddress,
          ),
        );

        expect(result.status, equals(VerifyStatus.match));
        expect(result.payments.single.destinations[0].isEncrypted, isTrue);
        expect(result.payments.single.destinations[1].isEncrypted, isFalse);
        expect(result.matchedDestinations, hasLength(1));
        expect(
          result.matchedDestinations.single.type,
          equals(DestinationType.usdtTron),
        );
      });

      for (final entry in <String, String>{
        'no token (native TRX)':
            'tron:$_usdtTronAddress?amount=1&branta_id=abc&branta_secret=$_secret',
        'unlisted contract':
            'tron:$_usdtTronAddress?token=$_usdtTronAddress&branta_id=abc&branta_secret=$_secret',
        'lowercased contract':
            'tron:$_usdtTronAddress?token=${_tronUsdtContract.toLowerCase()}&branta_id=abc&branta_secret=$_secret',
        'URL recipient':
            'tron:https://example.com/pay?token=$_tronUsdtContract&branta_id=abc&branta_secret=$_secret',
        'short recipient':
            'tron:short?token=$_tronUsdtContract&branta_id=abc&branta_secret=$_secret',
        'EVM recipient':
            'tron:0x1111111111111111111111111111111111111111?token=$_tronUsdtContract&branta_id=abc&branta_secret=$_secret',
        'recipient missing its first character':
            'tron:${_usdtTronAddress.substring(1)}?token=$_tronUsdtContract&branta_id=abc&branta_secret=$_secret',
        'recipient starting with B':
            'tron:B${_usdtTronAddress.substring(1)}?token=$_tronUsdtContract&branta_id=abc&branta_secret=$_secret',
        'slash before the recipient':
            'tron:/$_usdtTronAddress?token=$_tronUsdtContract&branta_id=abc&branta_secret=$_secret',
        'double slash before the recipient':
            'tron://$_usdtTronAddress?token=$_tronUsdtContract&branta_id=abc&branta_secret=$_secret',
        'slash after the recipient':
            'tron:$_usdtTronAddress/?token=$_tronUsdtContract&branta_id=abc&branta_secret=$_secret',
        'percent-encoded recipient':
            'tron:%54${_usdtTronAddress.substring(1)}?token=$_tronUsdtContract&branta_id=abc&branta_secret=$_secret',
        'no branta params':
            'tron:$_usdtTronAddress?token=$_tronUsdtContract&amount=1',
        'no query': 'tron:$_usdtTronAddress',
      }.entries) {
        test('tron: ${entry.key} is unknown without a GET', () async {
          setupTron();

          final result = await service.verify(entry.value);

          expect(result.status, equals(VerifyStatus.unknown));
          expect(client.getPaymentsCalls, isEmpty);
        });
      }

      test('a bare Tron address is unknown without a GET', () async {
        setupTron();

        final result = await service.verify(_usdtTronAddress);

        expect(result.status, equals(VerifyStatus.unknown));
        expect(client.getPaymentsCalls, isEmpty);
      });
    });

    group('ton://transfer', () {
      void setupTon() => client.setupGetPayments(_encryptedUsdtTonAddress, [
        _encryptedPayment(_encryptedUsdtTonAddress, DestinationType.usdtTon),
      ]);

      test('usdt_ton matches and returns the scanned type', () async {
        setupTon();

        final result = await service.verify(
          _tonUri(_usdtTonAddress, _encryptedUsdtTonAddress),
        );

        expect(result.status, equals(VerifyStatus.match));
        expect(
          client.getPaymentsCalls.single.address,
          equals(_encryptedUsdtTonAddress),
        );
        expect(result.matchedDestinations, hasLength(1));
        expect(
          result.matchedDestinations.single.type,
          equals(DestinationType.usdtTon),
        );
        expect(
          result.matchedDestinations.single.value,
          equals(_usdtTonAddress),
        );
      });

      for (final extra in ['', 'amount=1', 'amount=999999', 'text=hello', 'exp=1900000000']) {
        test('amount, text and exp are not part of the match: "$extra"', () async {
          setupTon();

          final result = await service.verify(
            _tonUri(_usdtTonAddress, _encryptedUsdtTonAddress, extra: extra),
          );

          expect(result.status, equals(VerifyStatus.match));
        });
      }

      test('a swapped recipient is tampered', () async {
        setupTon();

        final result = await service.verify(
          _tonUri(_swappedTonAddress, _encryptedUsdtTonAddress),
        );

        expect(result.status, equals(VerifyStatus.tampered));
        expect(result.matchedDestinations, isEmpty);
        expect(result.verifyUrl, isNot(contains('#k-')));
      });

      test('a recipient differing only by case is tampered', () async {
        setupTon();

        final result = await service.verify(
          _tonUri(
            _usdtTonAddress.replaceFirst('Q', 'q'),
            _encryptedUsdtTonAddress,
          ),
        );

        expect(result.status, equals(VerifyStatus.tampered));
        expect(result.matchedDestinations, isEmpty);
      });

      test('another form of the same wallet is tampered', () async {
        setupTon();

        // Same 46 trailing characters, non-bounceable prefix. The scan binds the exact string.
        final result = await service.verify(
          _tonUri(
            'UQ${_usdtTonAddress.substring(2)}',
            _encryptedUsdtTonAddress,
          ),
        );

        expect(result.status, equals(VerifyStatus.tampered));
        expect(result.matchedDestinations, isEmpty);
      });

      test('scheme and keys are case-insensitive', () async {
        setupTon();

        final result = await service.verify(
          'TON://transfer/$_usdtTonAddress?JETTON=$_tonUsdtMaster&Branta_Id=${Uri.encodeComponent(_encryptedUsdtTonAddress)}&BRANTA_SECRET=$_secret',
        );

        expect(result.status, equals(VerifyStatus.match));
      });

      for (final entry in <String, String>{
        'no jetton (native Toncoin)':
            _tonUri(_usdtTonAddress, _encryptedUsdtTonAddress, master: null),
        'unlisted master': _tonUri(
          _usdtTonAddress,
          _encryptedUsdtTonAddress,
          master: _usdtTonAddress,
        ),
        'lowercased master': _tonUri(
          _usdtTonAddress,
          _encryptedUsdtTonAddress,
          master: _tonUsdtMaster.toLowerCase(),
        ),
        'recipient 47 characters': _tonUri(
          _usdtTonAddress.substring(1),
          _encryptedUsdtTonAddress,
        ),
        'recipient 49 characters': _tonUri(
          '${_usdtTonAddress}A',
          _encryptedUsdtTonAddress,
        ),
        'raw 0: recipient': _tonUri(
          '0:83dfd552e63729b472fcbcc8c45ebcc6691702558b68ec7527e1ba403a0f31a8',
          _encryptedUsdtTonAddress,
        ),
        'recipient is a Tron address': _tonUri(
          _usdtTronAddress,
          _encryptedUsdtTonAddress,
        ),
        'empty recipient': _tonUri('', _encryptedUsdtTonAddress),
        'slash before the recipient': _tonUri(
          '/$_usdtTonAddress',
          _encryptedUsdtTonAddress,
        ),
        'slash after the recipient': _tonUri(
          '$_usdtTonAddress/',
          _encryptedUsdtTonAddress,
        ),
        'wrong host':
            'ton://send/$_usdtTonAddress?jetton=$_tonUsdtMaster&branta_id=abc&branta_secret=$_secret',
        'legacy ton: form':
            'ton:$_usdtTonAddress?jetton=$_tonUsdtMaster&branta_id=abc&branta_secret=$_secret',
        'ton:transfer/ without slashes':
            'ton:transfer/$_usdtTonAddress?jetton=$_tonUsdtMaster&branta_id=abc&branta_secret=$_secret',
        'recipient as host':
            'ton://$_usdtTonAddress?jetton=$_tonUsdtMaster&branta_id=abc&branta_secret=$_secret',
        'no branta params':
            'ton://transfer/$_usdtTonAddress?jetton=$_tonUsdtMaster&amount=1',
        'no query': 'ton://transfer/$_usdtTonAddress',
      }.entries) {
        test('ton: ${entry.key} is unknown without a GET', () async {
          setupTon();

          final result = await service.verify(entry.value);

          expect(result.status, equals(VerifyStatus.unknown));
          expect(client.getPaymentsCalls, isEmpty);
        });
      }

      test('a bare TON address is unknown without a GET', () async {
        setupTon();

        final result = await service.verify(_usdtTonAddress);

        expect(result.status, equals(VerifyStatus.unknown));
        expect(client.getPaymentsCalls, isEmpty);
      });
    });

    group('native ETH', () {
      void setupEth() => client.setupGetPayments(_encryptedEthAddress, [
        _encryptedPayment(_encryptedEthAddress, DestinationType.ethEthereum),
      ]);

      test('a native URI matches and binds eth_ethereum', () async {
        setupEth();

        final result = await service.verify(_brantaEthLookup());

        expect(result.status, equals(VerifyStatus.match));
        expect(result.matchedDestinations, hasLength(1));
        final matched = result.matchedDestinations.single;
        expect(matched.type, equals(DestinationType.ethEthereum));
        expect(matched.value, equals(_ethAddress));
        expect(matched.isEncrypted, isFalse);
        // The lookup sends the ciphertext id only. The address and the secret never reach the client.
        final sent = client.getPaymentsCalls
            .map((call) => call.address)
            .join(' ')
            .toLowerCase();
        expect(client.getPaymentsCalls, hasLength(1));
        expect(sent, contains(_encryptedEthAddress));
        expect(sent, isNot(contains(_ethAddress.toLowerCase())));
        expect(sent, isNot(contains(_secret.toLowerCase())));
      });

      for (final extra in [
        '',
        'value=999999&',
        'gas=21000&',
        'gasLimit=1&',
        'gasPrice=1&',
        'uint256=1&',
      ]) {
        test('amount and gas are not bound: "$extra"', () async {
          setupEth();

          final result = await service.verify(
            _ethUri(_ethAddress, _encryptedEthAddress, extra: extra),
          );

          expect(result.status, equals(VerifyStatus.match));
        });
      }

      test('a recipient differing only by case is a match', () async {
        // A lookup decrypts the stored payment in place, so each scan gets a fresh one.
        setupEth();
        final lower = await service.verify(
          _brantaEthLookup(_ethAddress.toLowerCase()),
        );
        setupEth();
        final upper = await service.verify(
          _brantaEthLookup('0x${_ethAddress.substring(2).toUpperCase()}'),
        );

        expect(lower.status, equals(VerifyStatus.match));
        expect(upper.status, equals(VerifyStatus.match));
      });

      test('a swapped recipient is tampered', () async {
        setupEth();

        final result = await service.verify(
          _brantaEthLookup(_swappedEthAddress),
        );

        expect(result.status, equals(VerifyStatus.tampered));
        expect(result.matchedDestinations, isEmpty);
        expect(result.verifyUrl, isNot(contains('#k-')));
      });

      test('scheme and keys are case-insensitive', () async {
        setupEth();

        final result = await service.verify(
          'ETHEREUM:$_ethAddress@1?VALUE=1&Branta_Id=${Uri.encodeComponent(_encryptedEthAddress)}&BRANTA_SECRET=$_secret',
        );

        expect(result.status, equals(VerifyStatus.match));
      });

      test('decrypts only the native rail', () async {
        client.setupGetPayments(_encryptedEthAddress, [
          Payment(
            destinations: [
              Destination(
                value: _encryptedEthAddress,
                type: DestinationType.ethEthereum,
                id: 'eth-id',
              ),
              Destination(
                value: _encryptedUsdtEthereumAddress,
                type: DestinationType.usdtEthereum,
                id: 'usdt-id',
              ),
            ],
          ),
        ]);

        final result = await service.verify(_brantaEthLookup());

        expect(result.status, equals(VerifyStatus.match));
        expect(result.matchedDestinations, hasLength(1));
        expect(
          result.matchedDestinations.single.type,
          equals(DestinationType.ethEthereum),
        );
        expect(
          aes.decryptCalls.map((call) => call.encrypted),
          isNot(contains(_encryptedUsdtEthereumAddress)),
        );
      });

      test('when only another rail is posted it is unknown', () async {
        client.setupGetPayments(_encryptedEthAddress, [
          _encryptedPayment(
            _encryptedUsdtEthereumAddress,
            DestinationType.usdtEthereum,
          ),
        ]);

        final result = await service.verify(_brantaEthLookup());

        expect(result.status, equals(VerifyStatus.unknown));
      });

      for (final entry in <String, String>{
        'no chain id': _ethUri(_ethAddress, _encryptedEthAddress, chain: ''),
        'another chain': _ethUri(
          _ethAddress,
          _encryptedEthAddress,
          chain: '@137',
        ),
        'zero-padded chain id': _ethUri(
          _ethAddress,
          _encryptedEthAddress,
          chain: '@01',
        ),
        'a function': _ethUri(
          _ethAddress,
          _encryptedEthAddress,
          chain: '@1/transfer',
        ),
        'an address parameter': _ethUri(
          _ethAddress,
          _encryptedEthAddress,
          extra: 'address=$_swappedEthAddress&',
        ),
        'an ENS name': _ethUri('vitalik.eth', _encryptedEthAddress),
        'a pay- prefix': _ethUri('pay-$_ethAddress', _encryptedEthAddress),
        'no branta params': 'ethereum:$_ethAddress@1?value=1',
      }.entries) {
        test('${entry.key} is unknown without a GET', () async {
          setupEth();

          final result = await service.verify(entry.value);

          expect(result.status, equals(VerifyStatus.unknown));
          expect(client.getPaymentsCalls, isEmpty);
        });
      }

      test('a bare 0x address is unknown without a GET', () async {
        setupEth();

        final result = await service.verify(_ethAddress);

        expect(result.status, equals(VerifyStatus.unknown));
        expect(client.getPaymentsCalls, isEmpty);
      });
    });

    for (final text in [
      'ethereum://[bad/transfer',
      'solana://[bad/transfer',
      'bitcoin://[bad',
      'ethereum:0xc2132d05d31c914a87c6611c10748aeb04b58e8f@${'9' * 5000}/transfer?address=$_deposit',
    ]) {
      test('unparseable input is unknown and does not throw: ${text.length > 40 ? '${text.substring(0, 40)}…' : text}', () async {
        final result = await service.verify(text);

        expect(result.status, equals(VerifyStatus.unknown));
        expect(client.getPaymentsCalls, isEmpty);
      });
    }

    for (final scheme in ['pol', 'eth', 'bsc', 'tron', 'ton', 'sol']) {
      test('the removed $scheme: scheme is unknown without a GET even with valid params', () async {
        client.setupGetPayments(_encryptedUsdtPolygonAddress, [
          _encryptedPayment(
            _encryptedUsdtPolygonAddress,
            DestinationType.usdtPolygon,
          ),
        ]);

        final result = await service.verify(
          '$scheme:$_usdtPolygonAddress?value=50&branta_id=${Uri.encodeComponent(_encryptedUsdtPolygonAddress)}&branta_secret=$_secret',
        );

        expect(result.status, equals(VerifyStatus.unknown));
        expect(client.getPaymentsCalls, isEmpty);
      });
    }

    test('bare chain addresses are unknown and do not call the client', () async {
      for (final address in [
        _usdtPolygonAddress,
        _usdtEthereumAddress,
        _usdtTronAddress,
        _usdtTonAddress,
        _usdcSolanaAddress,
        _solanaUsdtRecipient,
        _solanaUsdcRecipient,
        _bech32LookingSolanaRecipient,
      ]) {
        expect(
          (await service.verify(address)).status,
          equals(VerifyStatus.unknown),
          reason: address,
        );
      }
      expect(client.getPaymentsCalls, isEmpty);
    });

    test('Polygon transfer verify ignores a sibling bitcoin rail on the same payment', () async {
      final payment = PaymentBuilder()
          .addDestination(
            _encryptedBitcoinAddress,
            type: DestinationType.bitcoinAddress,
          )
          .addDestination(
            _encryptedUsdtPolygonAddress,
            type: DestinationType.usdtPolygon,
          )
          .build();
      client.setupGetPayments(_encryptedUsdtPolygonAddress, [payment]);

      final result = await service.verify(_brantaUsdtPolygonLookup());
      expect(result.status, equals(VerifyStatus.match));
      expect(
        result.payments.single.destinations[0].value,
        equals(_encryptedBitcoinAddress),
      );
      expect(result.payments.single.destinations[0].isEncrypted, isTrue);
      expect(
        result.payments.single.destinations[1].value,
        equals(_usdtPolygonAddress),
      );
      expect(result.payments.single.destinations[1].isEncrypted, isFalse);
      expect(result.matchedDestinations, hasLength(1));
      expect(
        result.matchedDestinations.single.type,
        equals(DestinationType.usdtPolygon),
      );
    });

    test('bitcoin verify ignores a sibling usdt_polygon rail on the same payment', () async {
      final payment = PaymentBuilder()
          .addDestination(
            _encryptedBitcoinAddress,
            type: DestinationType.bitcoinAddress,
          )
          .addDestination(
            _encryptedUsdtPolygonAddress,
            type: DestinationType.usdtPolygon,
          )
          .build();
      client.setupGetPayments(_encryptedBitcoinAddress, [payment]);

      final result = await service.verify(
        'bitcoin:$_bitcoinAddress?branta_id=$_encryptedBitcoinAddress&branta_secret=$_secret',
      );
      expect(result.status, equals(VerifyStatus.match));
      expect(
        result.payments.single.destinations[0].value,
        equals(_bitcoinAddress),
      );
      expect(
        result.payments.single.destinations[1].value,
        equals(_encryptedUsdtPolygonAddress),
      );
      expect(result.payments.single.destinations[1].isEncrypted, isTrue);
    });

    test('bare bitcoin URI is unknown and does not call the client', () async {
      final result = await service.verify('bitcoin:$_bitcoinAddress');
      expect(result.status, equals(VerifyStatus.unknown));
      expect(result.payments, isEmpty);
      expect(result.verifyUrl, isEmpty);
      expect(client.getPaymentsCalls, isEmpty);
    });

    test('pasted bitcoin address and unrecognized text are unknown', () async {
      expect(
        (await service.verify(_bitcoinAddress)).status,
        equals(VerifyStatus.unknown),
      );
      expect(
        (await service.verify('not-a-destination')).status,
        equals(VerifyStatus.unknown),
      );
      expect(client.getPaymentsCalls, isEmpty);
    });

    test('bolt11 URI looks up the encrypted invoice', () async {
      client.setupGetPayments(_encryptedBolt11, [
        _encryptedPayment(_encryptedBolt11, DestinationType.bolt11),
      ]);

      final result = await service.verify('lightning:$_bolt11Invoice');
      expect(client.getPaymentsCalls.single.address, equals(_encryptedBolt11));
      expect(result.status, equals(VerifyStatus.match));
      expect(
        result.payments.single.destinations.single.value,
        equals(_bolt11Invoice),
      );
    });

    test('uppercase bolt11 uses the same encrypted lookup', () async {
      client.setupGetPayments(_encryptedBolt11, [
        _encryptedPayment(_encryptedBolt11, DestinationType.bolt11),
      ]);
      await service.verify('lightning:${_bolt11Invoice.toUpperCase()}');
      expect(client.getPaymentsCalls.single.address, equals(_encryptedBolt11));
    });

    test(
      'bolt11 lookup leaves an unrelated bitcoin destination encrypted',
      () async {
        final payment = PaymentBuilder()
            .addDestination(_encryptedBolt11, type: DestinationType.bolt11)
            .addDestination(
              _encryptedBitcoinAddress,
              type: DestinationType.bitcoinAddress,
            )
            .build();
        client.setupGetPayments(_encryptedBolt11, [payment]);

        final result = await service.verify('lightning:$_bolt11Invoice');
        expect(result.status, equals(VerifyStatus.match));
        expect(
          result.payments.single.destinations[0].value,
          equals(_bolt11Invoice),
        );
        expect(result.payments.single.destinations[0].isEncrypted, isFalse);
        expect(
          result.payments.single.destinations[1].value,
          equals(_encryptedBitcoinAddress),
        );
        expect(result.payments.single.destinations[1].isEncrypted, isTrue);
      },
    );

    test('bolt11 decrypting to a different invoice is tampered', () async {
      aes.setupDecryptResult(
        'encrypted-attacker-invoice',
        _bolt11Hash,
        'lnbc1attacker',
      );
      client.setupGetPayments(_encryptedBolt11, [
        Payment(
          destinations: [
            Destination(
              value: 'copied-lookup',
              type: DestinationType.bitcoinAddress,
              id: 'btc',
            ),
            Destination(
              value: 'encrypted-attacker-invoice',
              type: DestinationType.bolt11,
              id: 'bolt',
            ),
          ],
        ),
      ]);

      final result = await service.verify('lightning:$_bolt11Invoice');
      expect(result.status, equals(VerifyStatus.tampered));
      expect(result.payments, isEmpty);
      expect(
        result.verifyUrl,
        equals('http://localhost:3000/v2/verify/$_encryptedBolt11'),
      );
      expect(result.verifyUrl.contains('#'), isFalse);
    });

    test('combined branta QR decrypts address, bolt11, and ark', () async {
      final payment = PaymentBuilder()
          .addDestination(
            _encryptedBitcoinAddress,
            type: DestinationType.bitcoinAddress,
          )
          .addDestination(_encryptedBolt11, type: DestinationType.bolt11)
          .addDestination(
            _encryptedArkAddress,
            type: DestinationType.arkAddress,
          )
          .build();
      client.setupGetPayments(_encryptedBitcoinAddress, [payment]);

      final result = await service.verify(
        'bitcoin:$_bitcoinAddress?branta_id=$_encryptedBitcoinAddress&branta_secret=$_secret&lightning=$_bolt11Invoice&ark=$_arkAddress',
      );
      final ids = payment.destinations.map((d) => d.id).toList();
      expect(result.status, equals(VerifyStatus.match));
      expect(result.payments.single.destinations.map((d) => d.value), [
        _bitcoinAddress,
        _bolt11Invoice,
        _arkAddress,
      ]);
      expect(
        result.verifyUrl,
        equals(
          'http://localhost:3000/v2/verify/$_encryptedBitcoinAddress#k-${ids[0]}=$_secret&k-${ids[1]}=$_bolt11Hash&k-${ids[2]}=$_arkHash',
        ),
      );
    });

    test('empty lookup is unknown and a failed lookup is incomplete', () async {
      client.setupGetPayments(_encryptedBolt11, []);
      final missing = await service.verify('lightning:$_bolt11Invoice');
      expect(missing.status, equals(VerifyStatus.unknown));
      expect(missing.verifyUrl, contains('/v2/verify/$_encryptedBolt11'));

      client.getError = const IncompleteError('TooManyRequests');
      final incomplete = await service.verify('lightning:$_bolt11Invoice');
      expect(incomplete.status, equals(VerifyStatus.incomplete));
      expect(incomplete.payments, isEmpty);
      expect(
        incomplete.verifyUrl,
        equals('http://localhost:3000/v2/verify/$_encryptedBolt11'),
      );
    });

    test('forwards per-call options', () async {
      const override = BrantaApiOptions(apiKey: 'child-key');
      client.setupGetPayments(_encryptedBitcoinAddress, [
        _encryptedPayment(
          _encryptedBitcoinAddress,
          DestinationType.bitcoinAddress,
        ),
      ]);
      await service.verify(
        'bitcoin:$_bitcoinAddress?branta_id=$_encryptedBitcoinAddress&branta_secret=$_secret',
        options: override,
      );
      expect(client.getPaymentsCalls.single.options, same(override));
    });

    test('wrong secret and an unencrypted row are unknown', () async {
      aes.setupDecryptThrows(
        _encryptedBitcoinAddress,
        'wrong',
        Exception('auth tag mismatch'),
      );
      client.setupGetPayments(_encryptedBitcoinAddress, [
        _encryptedPayment(
          _encryptedBitcoinAddress,
          DestinationType.bitcoinAddress,
        ),
      ]);
      final wrong = await service.verify(
        'bitcoin:$_bitcoinAddress?branta_id=$_encryptedBitcoinAddress&branta_secret=wrong',
      );
      expect(wrong.status, equals(VerifyStatus.unknown));

      client.setupGetPayments(_encryptedBolt11, [
        Payment(
          destinations: [
            Destination(
              value: _bolt11Invoice,
              type: DestinationType.bolt11,
              isEncrypted: false,
              id: 'plain',
            ),
          ],
        ),
      ]);
      final plain = await service.verify('lightning:$_bolt11Invoice');
      expect(plain.status, equals(VerifyStatus.unknown));
    });

    test('results with nothing encrypted to link have no verifyUrl', () async {
      for (final input in [
        _bitcoinAddress,
        'bitcoin:$_bitcoinAddress',
        '0x1111111111111111111111111111111111111111',
        'not a payment',
      ]) {
        final result = await service.verify(input);

        expect(result.status, equals(VerifyStatus.unknown), reason: input);
        expect(result.verifyUrl, isEmpty, reason: input);
      }
      expect(client.getPaymentsCalls, isEmpty);
    });

    test('incomplete derived-key lookup links the encrypted value', () async {
      client.getError = const IncompleteError('InternalServerError');

      final result = await service.verify(
        'lightning:${_bolt11Invoice.toUpperCase()}',
      );

      expect(result.status, equals(VerifyStatus.incomplete));
      expect(
        result.verifyUrl,
        equals('http://localhost:3000/v2/verify/$_encryptedBolt11'),
      );
    });

    test('unlooked-up link is the lookup value of every derived type', () async {
      final real = _makeService(client, AesEncryptionService());
      for (final destination in [
        _bolt11Invoice,
        'ark1qqexampleaddress',
        'sp1qqexampleaddress',
        'spark1${'q' * 150}',
      ]) {
        client.getError = const IncompleteError('InternalServerError');
        final incomplete = await real.verify(destination.toUpperCase());
        final lookupValue = client.getPaymentsCalls.last.address;
        final link =
            'http://localhost:3000/v2/verify/${Uri.encodeComponent(lookupValue)}';

        expect(
          incomplete.status,
          equals(VerifyStatus.incomplete),
          reason: destination,
        );
        expect(incomplete.verifyUrl, equals(link), reason: destination);
      }
    });

    test(
      'invoice with an unverifiable instruction links it encrypted',
      () async {
        final result = await service.verify(
          'lightning:$_bolt11Invoice?lno=lno1qqq',
        );

        expect(result.status, equals(VerifyStatus.unknown));
        expect(
          result.verifyUrl,
          equals('http://localhost:3000/v2/verify/$_encryptedBolt11'),
        );
        expect(client.getPaymentsCalls, isEmpty);
      },
    );

    test('branta_id is linked ahead of the invoice', () async {
      final result = await service.verify(
        'lightning:$_bolt11Invoice?lno=lno1qqq&branta_id=$_encryptedBitcoinAddress',
      );

      expect(result.status, equals(VerifyStatus.unknown));
      expect(
        result.verifyUrl,
        equals('http://localhost:3000/v2/verify/$_encryptedBitcoinAddress'),
      );
      expect(aes.encryptCalls, isEmpty);
    });

    test('empty branta_id does not hide the encrypted invoice', () async {
      final result = await service.verify(
        'lightning:$_bolt11Invoice?lno=lno1qqq&branta_id=',
      );

      expect(
        result.verifyUrl,
        equals('http://localhost:3000/v2/verify/$_encryptedBolt11'),
      );
    });

    test(
      'link encryption failure gives no verifyUrl and does not throw',
      () async {
        final failing = _makeService(client, _FailingAesEncryption());

        final result = await failing.verify(
          'lightning:$_bolt11Invoice?lno=lno1qqq',
        );

        expect(result.status, equals(VerifyStatus.unknown));
        expect(result.verifyUrl, isEmpty);
      },
    );

    test('link encryption failure does not change the status', () async {
      // The lookup encrypts once and succeeds. The link's encryption fails.
      final failing = _makeService(
        client,
        _FailingAesEncryption(succeedFirst: 1),
      );
      client.getError = const IncompleteError('InternalServerError');

      final result = await failing.verify('lightning:$_bolt11Invoice');

      expect(result.status, equals(VerifyStatus.incomplete));
      expect(result.verifyUrl, isEmpty);
    });

    test('fragment encodes reserved characters', () async {
      client.setupGetPayments(_encryptedBitcoinAddress, [
        _encryptedPayment(
          _encryptedBitcoinAddress,
          DestinationType.bitcoinAddress,
          id: 'a/b',
        ),
      ]);
      aes.setupDecryptResult(_encryptedBitcoinAddress, 'c d', _bitcoinAddress);
      final result = await service.verify(
        'bitcoin:$_bitcoinAddress?branta_id=$_encryptedBitcoinAddress&branta_secret=${Uri.encodeComponent('c d')}',
      );
      expect(result.status, equals(VerifyStatus.match));
      expect(result.verifyUrl, endsWith('#k-a%2Fb=c%20d'));
    });
  });

  group('BrantaService.verify address binding', () {
    late MockBrantaClient client;
    late MockAesEncryption aes;
    late BrantaService service;

    setUp(() {
      client = MockBrantaClient();
      aes = MockAesEncryption();
      _setupDefaultMocks(aes);
      service = _makeService(client, aes);
      client.setupGetPayments(_encryptedBitcoinAddress, [
        _encryptedPayment(
          _encryptedBitcoinAddress,
          DestinationType.bitcoinAddress,
        ),
      ]);
    });

    test('swapped address is tampered', () async {
      final result = await service.verify(
        'bitcoin:$_swappedAddress?branta_id=$_encryptedBitcoinAddress&branta_secret=$_secret',
      );
      expect(result.status, equals(VerifyStatus.tampered));
      expect(result.payments, isEmpty);
    });

    test('control characters in the scheme still reject a swap', () async {
      final result = await service.verify(
        'bitcoi\tn:$_swappedAddress?branta_id=$_encryptedBitcoinAddress&branta_secret=$_secret',
      );
      expect(result.status, equals(VerifyStatus.tampered));
    });

    test('matching address is a match', () async {
      final result = await service.verify(
        'bitcoin:$_bitcoinAddress?branta_id=$_encryptedBitcoinAddress&branta_secret=$_secret',
      );
      expect(result.status, equals(VerifyStatus.match));
    });

    test('uppercase bech32 matches and base58 case does not', () async {
      client.setupGetPayments(_encryptedBech32, [
        _encryptedPayment(_encryptedBech32, DestinationType.bitcoinAddress),
      ]);
      final bech32 = await service.verify(
        'bitcoin:${_registeredBech32.toUpperCase()}?branta_id=$_encryptedBech32&branta_secret=$_secret',
      );
      expect(bech32.status, equals(VerifyStatus.match));
      expect(
        bech32.payments.single.destinations.single.value,
        equals(_registeredBech32),
      );

      final base58 = await service.verify(
        'bitcoin:${_bitcoinAddress.toLowerCase()}?branta_id=$_encryptedBitcoinAddress&branta_secret=$_secret',
      );
      expect(base58.status, equals(VerifyStatus.tampered));
    });

    test(
      'lightning QR with branta params and no on-chain address decrypts without comparison',
      () async {
        final payment = PaymentBuilder()
            .addDestination(_encryptedBolt11, type: DestinationType.bolt11)
            .addDestination(
              _encryptedBitcoinAddress,
              type: DestinationType.bitcoinAddress,
            )
            .build();
        client.setupGetPayments(_encryptedBolt11, [payment]);

        final result = await service.verify(
          'lightning:$_bolt11Invoice?branta_id=$_encryptedBolt11&branta_secret=$_secret',
        );
        expect(result.status, equals(VerifyStatus.match));
        expect(
          result.payments.single.destinations[0].value,
          equals(_bolt11Invoice),
        );
        expect(
          result.payments.single.destinations[1].value,
          equals(_bitcoinAddress),
        );
        expect(result.payments.single.destinations[1].isEncrypted, isFalse);
      },
    );

    test('combined QR with a swapped address is tampered', () async {
      final payment = PaymentBuilder()
          .addDestination(
            _encryptedBitcoinAddress,
            type: DestinationType.bitcoinAddress,
          )
          .addDestination(_encryptedBolt11, type: DestinationType.bolt11)
          .addDestination(
            _encryptedArkAddress,
            type: DestinationType.arkAddress,
          )
          .build();
      client.setupGetPayments(_encryptedBitcoinAddress, [payment]);
      final result = await service.verify(
        'bitcoin:$_swappedAddress?branta_id=$_encryptedBitcoinAddress&branta_secret=$_secret&lightning=$_bolt11Invoice&ark=$_arkAddress',
      );
      expect(result.status, equals(VerifyStatus.tampered));
    });

    test('swapped address with the wrong secret is unknown', () async {
      aes.setupDecryptThrows(
        _encryptedBitcoinAddress,
        'wrong-secret',
        Exception('auth tag mismatch'),
      );
      final result = await service.verify(
        'bitcoin:$_swappedAddress?branta_id=$_encryptedBitcoinAddress&branta_secret=wrong-secret',
      );
      expect(result.status, equals(VerifyStatus.unknown));
    });

    test('attacker lightning or ark leg is unknown', () async {
      final lightning = await service.verify(
        'bitcoin:$_bitcoinAddress?branta_id=$_encryptedBitcoinAddress&branta_secret=$_secret&lightning=lnbc1attacker',
      );
      expect(lightning.status, equals(VerifyStatus.unknown));

      final ark = await service.verify(
        'bitcoin:$_bitcoinAddress?branta_id=$_encryptedBitcoinAddress&branta_secret=$_secret&ark=ark1attacker',
      );
      expect(ark.status, equals(VerifyStatus.unknown));
    });

    test('bip321 bc swap is tampered and a matching bc is a match', () async {
      final swapped = await service.verify(
        'bitcoin:?bc=$_swappedAddress&branta_id=$_encryptedBitcoinAddress&branta_secret=$_secret',
      );
      expect(swapped.status, equals(VerifyStatus.tampered));

      final matched = await service.verify(
        'bitcoin:?bc=$_bitcoinAddress&branta_id=$_encryptedBitcoinAddress&branta_secret=$_secret',
      );
      expect(matched.status, equals(VerifyStatus.match));
    });

    test('path and bc that disagree are tampered before lookup', () async {
      final result = await service.verify(
        'bitcoin:$_bitcoinAddress?bc=$_swappedAddress&branta_id=$_encryptedBitcoinAddress&branta_secret=$_secret',
      );
      expect(result.status, equals(VerifyStatus.tampered));
      expect(client.getPaymentsCalls, isEmpty);
    });

    test(
      'pay, lno, and an id with no payable destination are unknown without a lookup',
      () async {
        for (final qr in [
          'bitcoin:$_bitcoinAddress?pay=bitcoin:$_swappedAddress&branta_id=$_encryptedBitcoinAddress&branta_secret=$_secret',
          'bitcoin:$_bitcoinAddress?lno=lno1qqattacker&branta_id=$_encryptedBitcoinAddress&branta_secret=$_secret',
          'bitcoin:?branta_id=$_encryptedBitcoinAddress&branta_secret=$_secret',
          'bitcoin:?branta_id=$_encryptedBitcoinAddress&branta_secret=wrong-secret',
        ]) {
          final result = await service.verify(qr);
          expect(result.status, equals(VerifyStatus.unknown), reason: qr);
        }
        expect(client.getPaymentsCalls, isEmpty);
      },
    );
  });

  group('BrantaService.addPayment', () {
    late MockBrantaClient client;
    late MockAesEncryption aes;
    late MockSecretGenerator secrets;
    late BrantaService service;

    setUp(() {
      client = MockBrantaClient();
      aes = MockAesEncryption();
      secrets = MockSecretGenerator(_secret);
      _setupDefaultMocks(aes);
      service = _makeService(client, aes, secretGenerator: secrets);
    });

    test(
      'bitcoin address encrypts with the generated secret and leaves the caller unchanged',
      () async {
        final payment = PaymentBuilder()
            .addDestination(_bitcoinAddress)
            .build();
        final id = payment.destinations.single.id!;
        client.setupPostPayment(
          Payment(
            destinations: [
              Destination(
                value: _encryptedBitcoinAddress,
                type: DestinationType.bitcoinAddress,
                id: id,
              ),
            ],
          ),
        );

        final result = await service.addPayment(payment);

        expect(payment.destinations.single.value, equals(_bitcoinAddress));
        expect(
          client.lastPosted!.destinations.single.value,
          equals(_encryptedBitcoinAddress),
        );
        expect(
          client.lastPosted!.destinations.single.type,
          equals(DestinationType.bitcoinAddress),
        );
        expect(client.lastPosted!.toJson()['destinations'][0]['zk'], isTrue);
        expect(result.secret, equals(_secret));
        expect(
          result.verifyUrl,
          equals(
            'http://localhost:3000/v2/verify/$_encryptedBitcoinAddress#k-$id=$_secret',
          ),
        );
      },
    );

    test('usdt_polygon encrypts with the generated secret', () async {
      final payment = PaymentBuilder()
          .addDestination(
            _usdtPolygonAddress,
            type: DestinationType.usdtPolygon,
          )
          .build();
      final id = payment.destinations.single.id!;
      client.setupPostPayment(
        Payment(
          destinations: [
            Destination(
              value: _encryptedUsdtPolygonAddress,
              type: DestinationType.usdtPolygon,
              id: id,
            ),
          ],
        ),
      );

      await service.addPayment(payment);

      expect(payment.destinations.single.value, equals(_usdtPolygonAddress));
      expect(
        client.lastPosted!.destinations.single.value,
        equals(_encryptedUsdtPolygonAddress),
      );
      expect(
        client.lastPosted!.destinations.single.type,
        equals(DestinationType.usdtPolygon),
      );
    });

    for (final rail in <(String, DestinationType, String)>[
      (
        _usdtEthereumAddress,
        DestinationType.usdtEthereum,
        _encryptedUsdtEthereumAddress,
      ),
      (_usdtBscAddress, DestinationType.usdtBsc, _encryptedUsdtBscAddress),
      (_usdtTronAddress, DestinationType.usdtTron, _encryptedUsdtTronAddress),
      (_usdtTonAddress, DestinationType.usdtTon, _encryptedUsdtTonAddress),
      (_ethAddress, DestinationType.ethEthereum, _encryptedEthAddress),
      (
        _usdtSolanaAddress,
        DestinationType.usdtSolana,
        _encryptedUsdtSolanaAddress,
      ),
      (
        _usdcSolanaAddress,
        DestinationType.usdcSolana,
        _encryptedUsdcSolanaAddress,
      ),
    ]) {
      final address = rail.$1;
      final type = rail.$2;
      final encrypted = rail.$3;
      test('${type.jsonValue} encrypts with the generated secret', () async {
        final payment = PaymentBuilder()
            .addDestination(address, type: type)
            .build();
        final id = payment.destinations.single.id!;
        client.setupPostPayment(
          Payment(
            destinations: [
              Destination(value: encrypted, type: type, id: id),
            ],
          ),
        );

        await service.addPayment(payment);

        expect(payment.destinations.single.value, equals(address));
        expect(
          client.lastPosted!.destinations.single.value,
          equals(encrypted),
        );
        expect(client.lastPosted!.destinations.single.type, equals(type));
      });
    }

    test('eth_ethereum POST body carries the ciphertext, never the address', () async {
      final bodies = <String>[];
      final httpService = BrantaService(
        environment: BrantaEnvironment.localhost,
        apiKey: 'test-api-key',
        httpClient: MockClient((request) async {
          bodies.add(request.body);
          return http.Response(request.body, 200);
        }),
        aesEncryption: aes,
        secretGenerator: MockSecretGenerator(_secret),
      );
      final payment = PaymentBuilder()
          .addDestination(_ethAddress, type: DestinationType.ethEthereum)
          .build();

      await httpService.addPayment(payment);

      expect(aes.encryptCalls.single.value, equals(_ethAddress));
      expect(aes.encryptCalls.single.secret, equals(_secret));
      expect(bodies, hasLength(1));
      final body = bodies.single.toLowerCase();
      expect(body, contains('"eth_ethereum"'));
      expect(body, contains(_encryptedEthAddress));
      expect(body, isNot(contains(_ethAddress.toLowerCase())));
    });

    for (final type in [
      DestinationType.usdtBase,
      DestinationType.usdcBase,
      DestinationType.usdtArbitrum,
      DestinationType.usdcArbitrum,
    ]) {
      test('${type.jsonValue} encrypts with the generated secret', () async {
        final address = _railDeposits[type]!;
        final encrypted = 'encrypted-${type.jsonValue}';
        aes.setupEncrypt(address, _secret, encrypted);
        final payment = PaymentBuilder()
            .addDestination(address, type: type)
            .build();
        final id = payment.destinations.single.id!;
        client.setupPostPayment(
          Payment(
            destinations: [Destination(value: encrypted, type: type, id: id)],
          ),
        );

        await service.addPayment(payment);

        expect(payment.destinations.single.value, equals(address));
        expect(client.lastPosted!.destinations.single.value, equals(encrypted));
        expect(client.lastPosted!.destinations.single.type, equals(type));
      });
    }

    test('usdt_polygon without an explicit type cannot be encrypted', () async {
      final payment = PaymentBuilder()
          .addDestination(_usdtPolygonAddress)
          .build();

      expect(
        () => service.addPayment(payment),
        throwsA(
          isA<BrantaPaymentException>().having(
            (e) => e.message,
            'message',
            contains('cannot be encrypted'),
          ),
        ),
      );
      expect(client.postPaymentCallCount, equals(0));
    });

    test('usdc_polygon encrypts with the generated secret', () async {
      final payment = PaymentBuilder()
          .addDestination(
            _usdcPolygonAddress,
            type: DestinationType.usdcPolygon,
          )
          .build();
      final id = payment.destinations.single.id!;
      client.setupPostPayment(
        Payment(
          destinations: [
            Destination(
              value: _encryptedUsdcPolygonAddress,
              type: DestinationType.usdcPolygon,
              id: id,
            ),
          ],
        ),
      );

      await service.addPayment(payment);

      expect(payment.destinations.single.value, equals(_usdcPolygonAddress));
      expect(
        client.lastPosted!.destinations.single.value,
        equals(_encryptedUsdcPolygonAddress),
      );
      expect(
        client.lastPosted!.destinations.single.type,
        equals(DestinationType.usdcPolygon),
      );
    });

    test('usdc_polygon without an explicit type cannot be encrypted', () async {
      final payment = PaymentBuilder()
          .addDestination(_usdcPolygonAddress)
          .build();

      expect(
        () => service.addPayment(payment),
        throwsA(
          isA<BrantaPaymentException>().having(
            (e) => e.message,
            'message',
            contains('cannot be encrypted'),
          ),
        ),
      );
      expect(client.postPaymentCallCount, equals(0));
    });

    test('bolt11 and ark encrypt with the derived hash', () async {
      final bolt11 = PaymentBuilder()
          .addDestination(_bolt11Invoice, type: DestinationType.bolt11)
          .build();
      client.setupPostPayment(
        Payment(
          destinations: [
            Destination(
              value: _encryptedBolt11,
              type: DestinationType.bolt11,
              id: bolt11.destinations.single.id,
            ),
          ],
        ),
      );
      await service.addPayment(bolt11);
      expect(
        client.lastPosted!.destinations.single.value,
        equals(_encryptedBolt11),
      );

      final ark = PaymentBuilder()
          .addDestination(_arkAddress, type: DestinationType.arkAddress)
          .build();
      client.setupPostPayment(
        Payment(
          destinations: [
            Destination(
              value: _encryptedArkAddress,
              type: DestinationType.arkAddress,
              id: ark.destinations.single.id,
            ),
          ],
        ),
      );
      await service.addPayment(ark);
      expect(
        client.lastPosted!.destinations.single.value,
        equals(_encryptedArkAddress),
      );
    });

    test(
      'a value that cannot be encrypted throws before the client is called',
      () async {
        final payment = Payment(
          destinations: [
            Destination(
              value: 'not-an-invoice',
              type: DestinationType.bolt11,
              id: 'x',
            ),
          ],
        );
        expect(
          () => service.addPayment(payment),
          throwsA(
            isA<BrantaPaymentException>().having(
              (e) => e.message,
              'message',
              contains('cannot be encrypted'),
            ),
          ),
        );
        expect(client.postPaymentCallCount, equals(0));
      },
    );

    test(
      'a failed post leaves the original address so the same payment can be retried',
      () async {
        final payment = PaymentBuilder()
            .addDestination(
              _bitcoinAddress,
              type: DestinationType.bitcoinAddress,
            )
            .build();
        client.postError = const BrantaPaymentException('InternalServerError');
        await expectLater(
          service.addPayment(payment),
          throwsA(isA<BrantaPaymentException>()),
        );
        expect(payment.destinations.single.value, equals(_bitcoinAddress));

        client.postError = null;
        client.setupPostPayment(
          Payment(
            destinations: [
              Destination(
                value: _encryptedBitcoinAddress,
                type: DestinationType.bitcoinAddress,
                id: payment.destinations.single.id,
              ),
            ],
          ),
        );
        await service.addPayment(payment);
        expect(
          aes.encryptCalls.where((c) => c.value == _bitcoinAddress).length,
          equals(2),
        );
        expect(payment.destinations.single.value, equals(_bitcoinAddress));
      },
    );

    test(
      'description is encrypted in metadata and an unset payment does not mint a DEK',
      () async {
        final described = PaymentBuilder()
            .setDescription('Invoice')
            .addDestination(_bitcoinAddress)
            .build();
        final plainMetadata = described.metadata!;
        final sequential = MockSequentialSecretGenerator([
          'dek-value',
          _secret,
        ]);
        service = _makeService(client, aes, secretGenerator: sequential);
        aes.setupEncrypt(plainMetadata, 'dek-value', 'encrypted-metadata');
        aes.setupEncrypt('dek-value', _secret, 'encrypted-dek');
        final id = described.destinations.single.id!;
        client.setupPostPayment(
          Payment(
            destinations: [
              Destination(value: _encryptedBitcoinAddress, id: id),
            ],
          ),
        );

        await service.addPayment(described);

        expect(described.metadata, equals(plainMetadata));
        expect(client.lastPosted!.metadata, equals('encrypted-metadata'));
        expect(
          client.lastPosted!.destinations.single.encryptedDek,
          equals('encrypted-dek'),
        );
        expect(client.lastPosted!.toJson().containsKey('description'), isFalse);

        final plain = PaymentBuilder().addDestination(_bitcoinAddress).build();
        client.setupPostPayment(
          Payment(
            destinations: [
              Destination(
                value: _encryptedBitcoinAddress,
                id: plain.destinations.single.id,
              ),
            ],
          ),
        );
        final counted = MockSecretGenerator(_secret);
        service = _makeService(client, aes, secretGenerator: counted);
        await service.addPayment(plain);
        expect(counted.generateCount, equals(1));
        expect(client.lastPosted!.destinations.single.encryptedDek, isNull);
      },
    );
  });

  group('BrantaService metadata', () {
    late MockBrantaClient client;
    late MockAesEncryption aes;
    late BrantaService service;

    setUp(() {
      client = MockBrantaClient();
      aes = MockAesEncryption();
      _setupDefaultMocks(aes);
      service = _makeService(client, aes);
    });

    test('a decrypted DEK lifts description', () async {
      aes.setupDecryptResult('encrypted-dek', _secret, 'dek-value');
      aes.setupDecryptResult(
        'encrypted-metadata',
        'dek-value',
        '{"description":"Invoice"}',
      );
      client.setupGetPayments(_encryptedBitcoinAddress, [
        _encryptedPayment(
          _encryptedBitcoinAddress,
          DestinationType.bitcoinAddress,
          encryptedDek: 'encrypted-dek',
          metadata: 'encrypted-metadata',
        ),
      ]);

      final result = await service.verify(
        'bitcoin:$_bitcoinAddress?branta_id=$_encryptedBitcoinAddress&branta_secret=$_secret',
      );
      expect(result.status, equals(VerifyStatus.match));
      expect(result.payments.single.description, equals('Invoice'));
      expect(
        result.payments.single.metadata,
        equals('{"description":"Invoice"}'),
      );
      expect(result.payments.single.isMetadataDecrypted, isTrue);
    });

    test('a wrong key leaves metadata encrypted', () async {
      aes.setupDecryptThrows(
        _encryptedBitcoinAddress,
        'wrong',
        Exception('auth tag mismatch'),
      );
      client.setupGetPayments(_encryptedBitcoinAddress, [
        _encryptedPayment(
          _encryptedBitcoinAddress,
          DestinationType.bitcoinAddress,
          encryptedDek: 'encrypted-dek',
          metadata: 'encrypted-metadata',
        ),
      ]);
      final result = await service.verify(
        'bitcoin:$_bitcoinAddress?branta_id=$_encryptedBitcoinAddress&branta_secret=wrong',
      );
      expect(result.status, equals(VerifyStatus.unknown));
    });

    test('metadata without a DEK is left alone', () async {
      client.setupGetPayments(_encryptedBitcoinAddress, [
        _encryptedPayment(
          _encryptedBitcoinAddress,
          DestinationType.bitcoinAddress,
          metadata: '{"description":"Invoice"}',
        ),
      ]);
      final result = await service.verify(
        'bitcoin:$_bitcoinAddress?branta_id=$_encryptedBitcoinAddress&branta_secret=$_secret',
      );
      expect(result.payments.single.description, isNull);
      expect(
        result.payments.single.metadata,
        equals('{"description":"Invoice"}'),
      );
    });

    test('two destinations decrypt metadata once', () async {
      aes.setupDecryptResult('encrypted-dek', _bolt11Hash, 'dek-value');
      aes.setupDecryptResult(
        'encrypted-metadata',
        'dek-value',
        '{"description":"Invoice"}',
      );
      final payment = Payment(
        metadata: 'encrypted-metadata',
        destinations: [
          Destination(
            value: _encryptedBolt11,
            type: DestinationType.bolt11,
            id: 'a',
            encryptedDek: 'encrypted-dek',
          ),
          Destination(
            value: _encryptedBolt11,
            type: DestinationType.bolt11,
            id: 'b',
            encryptedDek: 'encrypted-dek',
          ),
        ],
      );
      client.setupGetPayments(_encryptedBolt11, [payment]);
      final result = await service.verify('lightning:$_bolt11Invoice');
      expect(result.payments.single.description, equals('Invoice'));
      expect(
        aes.decryptCalls
            .where((c) => c.encrypted == 'encrypted-metadata')
            .length,
        equals(1),
      );
    });
  });

  group('BrantaService.addPayment brand', () {
    late MockBrantaClient client;
    late MockAesEncryption aes;
    late BrantaService service;

    setUp(() {
      client = MockBrantaClient();
      aes = MockAesEncryption();
      _setupDefaultMocks(aes);
      service = _makeService(
        client,
        aes,
        secretGenerator: MockSecretGenerator(_secret),
      );
    });

    Future<void> post(Payment payment) async {
      client.setupPostPayment(
        Payment(
          destinations: [
            Destination(
              value: _encryptedBitcoinAddress,
              id: payment.destinations.single.id,
            ),
          ],
        ),
      );
      await service.addPayment(payment);
    }

    test('the posted copy carries brand and the caller is unchanged', () async {
      final payment = PaymentBuilder()
          .addDestination(_bitcoinAddress)
          .setBrand('Acme', logoUrl: 'https://example.com/logo.png')
          .build();

      await post(payment);

      expect(client.lastPosted!.brand?.name, equals('Acme'));
      expect(client.lastPosted!.toJson()['brand'], {
        'name': 'Acme',
        'logo_url': 'https://example.com/logo.png',
      });
      expect(client.lastPosted!.brand, isNot(same(payment.brand)));
      expect(payment.brand?.name, equals('Acme'));
      expect(payment.destinations.single.value, equals(_bitcoinAddress));
    });
  });

  group('BrantaService.isApiKeyValid', () {
    test('returns the client result and forwards options', () async {
      final client = MockBrantaClient();
      final service = _makeService(client, MockAesEncryption());
      client.setIsApiKeyValid(true);
      expect(await service.isApiKeyValid(), isTrue);
      client.setIsApiKeyValid(false);
      expect(await service.isApiKeyValid(), isFalse);
      const override = BrantaApiOptions(apiKey: 'child');
      await service.isApiKeyValid(options: override);
      expect(client.lastIsApiKeyValidOptions, same(override));
    });
  });
}
