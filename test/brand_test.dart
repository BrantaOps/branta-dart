import 'dart:convert';

import 'package:branta/branta.dart';
import 'package:branta/src/services/http_branta_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

const _address = 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq';
const _logo = 'https://example.com/logo.png';
const _logoLight = 'https://example.com/logo-light.png';

const _expectedBrand = {
  'name': 'Acme',
  'logo_url': _logo,
  'logo_light_url': _logoLight,
};

void main() {
  group('PaymentBuilder brand', () {
    test('setBrand writes brand and the wire body has no child_platform', () {
      final payment = PaymentBuilder()
          .addDestination(_address)
          .setBrand('Acme', logoUrl: _logo, logoLightUrl: _logoLight)
          .build();

      final json = payment.toJson();
      expect(json['brand'], _expectedBrand);
      expect(json.containsKey('child_platform'), isFalse);
      expect(payment.brand?.name, 'Acme');
      expect(payment.brand?.logoUrl, _logo);
      expect(payment.brand?.logoLightUrl, _logoLight);
    });

    test('setBrand omits null logo keys', () {
      final json = PaymentBuilder()
          .addDestination(_address)
          .setBrand('Acme')
          .build()
          .toJson();
      expect(json['brand'], {'name': 'Acme'});
    });

    test('a Payment built with brand serializes as brand', () {
      final payment = Payment(
        destinations: [Destination(value: _address)],
        brand: const Platform(
          name: 'Acme',
          logoUrl: _logo,
          logoLightUrl: _logoLight,
        ),
      );
      final json = payment.toJson();
      expect(json['brand'], _expectedBrand);
      expect(json.containsKey('child_platform'), isFalse);
    });

    test('no brand key when brand is not set', () {
      final json = Payment(destinations: []).toJson();
      expect(json.containsKey('brand'), isFalse);
      expect(json.containsKey('child_platform'), isFalse);
    });
  });

  group('Payment.fromJson brand parsing', () {
    test('parses brand', () {
      final payment = Payment.fromJson({
        'destinations': [],
        'brand': {'name': 'Acme', 'logo_url': _logo},
      });
      expect(payment.brand?.name, 'Acme');
      expect(payment.brand?.logoUrl, _logo);
    });

    test('ignores child_platform, removed in 5.0', () {
      final payment = Payment.fromJson({
        'destinations': [],
        'child_platform': {'name': 'Old', 'logo_light_url': _logoLight},
      });
      expect(payment.brand, isNull);
    });

    test('brand is used when the response also carries child_platform', () {
      final payment = Payment.fromJson({
        'destinations': [],
        'brand': {'name': 'New'},
        'child_platform': {'name': 'Old'},
      });
      expect(payment.brand?.name, 'New');
    });

    test('a non-map brand is no brand, even with child_platform', () {
      final payment = Payment.fromJson({
        'destinations': [],
        'brand': 'nope',
        'child_platform': {'name': 'Old'},
      });
      expect(payment.brand, isNull);
    });

    test('no brand key leaves brand null', () {
      expect(Payment.fromJson({'destinations': []}).brand, isNull);
    });
  });

  group('HttpBrantaClient brand', () {
    HttpBrantaClient clientCapturing(
      void Function(Map<String, dynamic>) onBody,
    ) {
      return HttpBrantaClient(
        httpClient: MockClient((request) async {
          onBody(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response('', 201);
        }),
        defaultOptions: const BrantaApiOptions(
          environment: BrantaEnvironment.localhost,
          apiKey: 'key',
        ),
      );
    }

    test('POST body sends brand and never child_platform', () async {
      Map<String, dynamic>? body;
      final client = clientCapturing((b) => body = b);

      await client.postPayment(
        PaymentBuilder()
            .addDestination(_address)
            .setBrand('Acme', logoUrl: _logo, logoLightUrl: _logoLight)
            .build(),
      );

      expect(body!['brand'], _expectedBrand);
      expect(body!.containsKey('child_platform'), isFalse);
    });

    HttpBrantaClient clientReturning(Object body) => HttpBrantaClient(
      httpClient: MockClient((_) async => http.Response(jsonEncode(body), 200)),
      defaultOptions: const BrantaApiOptions(
        environment: BrantaEnvironment.localhost,
      ),
    );

    test('logo origin check covers brand', () async {
      final client = clientReturning([
        {
          'destinations': [
            {'value': 'x'},
          ],
          'brand': {'logo_url': 'https://attacker.example/logo.png'},
        },
      ]);
      await expectLater(
        client.getPayments('x'),
        throwsA(
          isA<BrantaPaymentException>().having(
            (e) => e.message,
            'message',
            contains('brand.logoUrl'),
          ),
        ),
      );
    });

    test('logo origin check covers a brand logo light url', () async {
      final client = clientReturning([
        {
          'destinations': [
            {'value': 'x'},
          ],
          'brand': {'logo_light_url': 'https://attacker.example/l.png'},
        },
      ]);
      await expectLater(
        client.getPayments('x'),
        throwsA(
          isA<BrantaPaymentException>().having(
            (e) => e.message,
            'message',
            contains('brand.logoLightUrl'),
          ),
        ),
      );
    });

    test('a same-origin brand passes the logo check', () async {
      final client = clientReturning([
        {
          'destinations': [
            {'value': 'x'},
          ],
          'brand': {'logo_url': 'http://localhost:3000/logo.png'},
        },
      ]);
      final payments = await client.getPayments('x');
      expect(payments.single.brand?.logoUrl, 'http://localhost:3000/logo.png');
    });
  });
}
