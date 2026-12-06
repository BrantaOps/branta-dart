import 'dart:convert';
import 'dart:io';

import 'package:branta/branta.dart';
import 'package:branta/src/classes/qr_parser.dart';
import 'package:branta/src/enums/destination_type.dart' hide DestinationType;
import 'package:branta/src/helpers/aes_gcm_cipher.dart';
import 'package:branta/src/helpers/branta_extensions.dart';
import 'package:branta/src/interfaces/branta_client.dart';
import 'package:test/test.dart';

/// Spark invoices. The vectors in `test/fixtures/spark-invoices.json` are shared by every Branta SDK:
/// `parse` is what the QR parser reports for a bare input, and `crypto` pins the derived key and the
/// deterministic ciphertext. Run from the package root.
final Map<String, dynamic> _fixture =
    jsonDecode(File('test/fixtures/spark-invoices.json').readAsStringSync())
        as Map<String, dynamic>;

final List<Map<String, dynamic>> _parse = (_fixture['parse'] as List)
    .cast<Map<String, dynamic>>();
final List<Map<String, dynamic>> _crypto = (_fixture['crypto'] as List)
    .cast<Map<String, dynamic>>();

final String _withAmount = _crypto[0]['invoice'] as String;
final String _noAmount = _crypto[1]['invoice'] as String;
const String _sparkAddress =
    'spark1pgssyuuuhnrrdjswal5c3s3rafw9w3y5dd4cjy3duxlf7hjzkp0rqx6dj6mrhu';
const String _bitcoinAddress = 'bc1qgw3dzmhnyvcswc9r0v0z0ajtp8ulm4nuyeahwr';

Payment _clone(Payment payment) =>
    Payment.fromJson(jsonDecode(jsonEncode(payment.toJson())));

/// Keeps what addPayment posts and answers GETs from it. Encryption is real on both sides.
class _FakeServer implements BrantaClient {
  final Map<String, Payment> stored = {};
  final List<Payment> posted = [];
  final List<String> gets = [];

  @override
  Future<List<Payment>> getPayments(
    String destinationValue, {
    BrantaApiOptions? options,
  }) async {
    gets.add(destinationValue);
    final payment = stored[destinationValue];
    return payment == null ? [] : [_clone(payment)];
  }

  @override
  Future<Payment?> postPayment(
    Payment payment, {
    BrantaApiOptions? options,
  }) async {
    posted.add(_clone(payment));
    for (final destination in payment.destinations) {
      stored[destination.value] = _clone(payment);
    }
    return payment;
  }

  @override
  Future<bool> isApiKeyValid({BrantaApiOptions? options}) async => true;
}

({BrantaService service, _FakeServer server}) _makeService() {
  final server = _FakeServer();
  final service = BrantaService(
    environment: BrantaEnvironment.staging,
    client: server,
  );
  return (service: service, server: server);
}

Future<void> _post(BrantaService service, String invoice) async {
  await service.addPayment(
    PaymentBuilder()
        .addDestination(invoice, type: DestinationType.sparkInvoice)
        .setTtl(3600)
        .build(),
  );
}

void main() {
  group('QRParser spark invoices', () {
    for (final vector in _parse) {
      test('qrParser_spark_${vector['name']}', () {
        final result = QRParser(vector['input'] as String);

        expect(result.destination, equals(vector['value']));
        final expectedType = vector['type'] as String?;
        expect(result.destinationType?.jsonValue, equals(expectedType));
        // A Spark invoice is looked up from the value. It carries no Branta params and no secret-key address.
        expect(result.expectedSecretKeyTypes, isNull);
        expect(result.hasBrantaParams(), isFalse);
      });
    }

    test('the same invoice after lightning: is looked up by value format', () {
      final result = QRParser('lightning:$_withAmount');

      expect(result.destination, equals(_withAmount));
      expect(result.hasUnverifiableInstruction, isFalse);
      expect(_withAmount.getDerivedKeyType(), DestinationType.sparkInvoice);
    });

    test('a spark param on a bitcoin: URI is ignored', () {
      final result = QRParser('bitcoin:$_bitcoinAddress?spark=$_withAmount');

      expect(result.destination, equals(_bitcoinAddress));
      expect(result.destinations, hasLength(1));
      expect(result.hasUnverifiableInstruction, isFalse);
    });

    test(
      'bitcoin:?spark=<invoice> with no address has no destination value',
      () {
        final result = QRParser('bitcoin:?spark=$_withAmount');

        expect(result.destination, isEmpty);
        expect(result.destinations.every((d) => d.value.isEmpty), isTrue);
      },
    );

    for (final param in ['lightning', 'ark', 'sp', 'silent_payment']) {
      test('an invoice in the $param= param is a derived-key destination', () {
        final result = QRParser('bitcoin:$_bitcoinAddress?$param=$_withAmount');

        expect(result.hasUnverifiableInstruction, isFalse);
        expect(
          result.destinations.map((d) => d.type),
          contains(DestinationType.sparkInvoice),
        );
        expect(result.destinations.map((d) => d.value), contains(_withAmount));
      });
    }
  });

  group('String extensions', () {
    test('getDerivedKeyType returns sparkInvoice for a Spark invoice', () {
      final invoice = 'spark1p${'q' * 150}';
      expect(invoice.getDerivedKeyType(), DestinationType.sparkInvoice);
      expect(
        invoice.toUpperCase().getDerivedKeyType(),
        DestinationType.sparkInvoice,
      );
    });

    test('getDerivedKeyType returns null for a Spark address', () {
      expect(_sparkAddress.getDerivedKeyType(), isNull);
    });

    test('isSparkInvoice accepts all five network prefixes', () {
      for (final prefix in [
        'spark1',
        'sparkrt1',
        'sparkt1',
        'sparks1',
        'sparkl1',
      ]) {
        expect('$prefix${'q' * 120}'.isSparkInvoice(), isTrue, reason: prefix);
      }
    });

    test('isSparkInvoice needs more than 100 characters', () {
      expect('spark1${'q' * 94}'.isSparkInvoice(), isFalse);
      expect('spark1${'q' * 95}'.isSparkInvoice(), isTrue);
    });

    test(
      'isSparkInvoice rejects characters outside Bech32 and unlisted prefixes',
      () {
        expect('spark1${'q' * 120}b'.isSparkInvoice(), isFalse);
        expect('sparkx1${'q' * 120}'.isSparkInvoice(), isFalse);
        expect('spark${'q' * 120}'.isSparkInvoice(), isFalse);
        expect(''.isSparkInvoice(), isFalse);
      },
    );

    test('isSecretKeyAddressType is false for spark_invoice', () {
      expect(isSecretKeyAddressType(DestinationType.sparkInvoice), isFalse);
    });
  });

  group('DestinationType', () {
    test('sparkInvoice serializes to spark_invoice', () {
      expect(DestinationType.sparkInvoice.jsonValue, equals('spark_invoice'));
      expect(
        DestinationType.fromJson('spark_invoice'),
        DestinationType.sparkInvoice,
      );
    });
  });

  group('spark_invoice derived key', () {
    for (final vector in _crypto) {
      test('derivedKey_matchesEverySdk_${vector['name']}', () async {
        final invoice = vector['invoice'] as String;
        final secret = vector['secret'] as String;
        final lookupValue = vector['lookupValue'] as String;
        final lowered = invoice.toLowerCase();

        expect(invoice.toNormalizedHash(), equals(secret));
        expect(
          await AesGcmCipher.encrypt(lowered, secret, deterministicNonce: true),
          equals(lookupValue),
        );
        expect(
          await AesGcmCipher.decrypt(lookupValue, secret),
          equals(lowered),
        );
        // The same ciphertext whatever case the invoice was scanned in.
        expect(invoice.toUpperCase().toNormalizedHash(), equals(secret));
      });
    }
  });

  group('addPayment', () {
    test('posts the derived-key ciphertext and no plaintext', () async {
      final (:service, :server) = _makeService();
      final payment = PaymentBuilder()
          .addDestination(_withAmount, type: DestinationType.sparkInvoice)
          .setTtl(3600)
          .build();

      await service.addPayment(payment);

      expect(server.posted, hasLength(1));
      final destination = server.posted.single.destinations.single;
      expect(destination.type, DestinationType.sparkInvoice);
      expect(destination.value, equals(_crypto[0]['lookupValue']));
      final body = jsonEncode(server.posted.map((p) => p.toJson()).toList());
      expect(body, isNot(contains(_withAmount)));
      expect(body, isNot(contains(_withAmount.substring(0, 40))));
      expect(body, contains('"type":"spark_invoice"'));
      // The caller's Payment is unchanged, so a failed post can be retried.
      expect(payment.destinations.single.value, equals(_withAmount));
    });

    test(
      'an invoice without a type is detected and encrypted the same way',
      () async {
        final (:service, :server) = _makeService();
        await service.addPayment(
          PaymentBuilder().addDestination(_noAmount).build(),
        );

        final destination = server.posted.single.destinations.single;
        expect(destination.type, DestinationType.sparkInvoice);
        expect(destination.value, equals(_crypto[1]['lookupValue']));
      },
    );

    test('a Spark address throws because it is not an invoice', () async {
      final (:service, :server) = _makeService();
      final payment = PaymentBuilder()
          .addDestination(_sparkAddress, type: DestinationType.sparkInvoice)
          .build();

      await expectLater(
        service.addPayment(payment),
        throwsA(
          isA<BrantaPaymentException>().having(
            (e) => e.message,
            'message',
            contains('cannot be encrypted'),
          ),
        ),
      );
      expect(server.posted, isEmpty);
    });
  });

  group('verify', () {
    for (final shape in <String, String Function(String)>{
      'as scanned': (invoice) => invoice,
      'uppercase (QR alphanumeric mode)': (invoice) => invoice.toUpperCase(),
      'after lightning:': (invoice) => 'lightning:$invoice',
    }.entries) {
      test('a posted Spark invoice is a match, ${shape.key}', () async {
        final (:service, server: _) = _makeService();
        await _post(service, _withAmount);

        final result = await service.verify(shape.value(_withAmount));

        expect(result.status, VerifyStatus.match);
        expect(result.matchedDestinations, hasLength(1));
        expect(
          result.matchedDestinations.single.type,
          DestinationType.sparkInvoice,
        );
        expect(
          result.matchedDestinations.single.value,
          equals(_withAmount.toLowerCase()),
        );
      });
    }

    test('a different invoice is unknown', () async {
      final (:service, server: _) = _makeService();
      await _post(service, _withAmount);

      // Same address and fields, so the invoice differs only in its last character.
      final altered =
          _withAmount.substring(0, _withAmount.length - 1) +
          (_withAmount.endsWith('v') ? 'w' : 'v');
      final result = await service.verify(altered);

      expect(result.status, VerifyStatus.unknown);
    });

    test(
      'a hit with no decrypting spark_invoice destination is unknown, never tampered',
      () async {
        final (:service, :server) = _makeService();
        // A payment stored under the invoice's lookup value that holds no spark_invoice destination.
        final lookup = _crypto[0]['lookupValue'] as String;
        server.stored[lookup] = Payment(
          destinations: [
            Destination(
              value: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
              type: DestinationType.bolt11,
              id: 'x',
              isEncrypted: true,
            ),
          ],
        );

        final result = await service.verify(_withAmount);

        expect(result.status, VerifyStatus.unknown);
        expect(server.gets, equals([lookup]));
      },
    );

    test('a Spark address is unknown without a lookup', () async {
      final (:service, :server) = _makeService();

      final result = await service.verify(_sparkAddress);

      expect(result.status, VerifyStatus.unknown);
      expect(server.gets, isEmpty);
    });

    test('a spark: URI is unknown without a lookup', () async {
      final (:service, :server) = _makeService();
      await _post(service, _withAmount);

      final result = await service.verify('spark:$_withAmount');

      expect(result.status, VerifyStatus.unknown);
      expect(server.gets, isEmpty);
    });

    test(
      'bitcoin:?spark=<invoice> with no address is unknown without a lookup',
      () async {
        final (:service, :server) = _makeService();
        await _post(service, _withAmount);

        final result = await service.verify('bitcoin:?spark=$_withAmount');

        expect(result.status, VerifyStatus.unknown);
        expect(server.gets, isEmpty);
      },
    );

    test('a spark param on a bitcoin: URI is not bound', () async {
      final (:service, :server) = _makeService();
      await _post(service, _withAmount);

      final result = await service.verify(
        'bitcoin:$_bitcoinAddress?spark=$_withAmount',
      );

      // A bare on-chain address is unknown and does not GET.
      expect(result.status, VerifyStatus.unknown);
      expect(server.gets, isEmpty);
    });
  });
}
