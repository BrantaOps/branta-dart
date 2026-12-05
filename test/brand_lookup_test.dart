import 'dart:convert';
import 'dart:io';

import 'package:branta/branta.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

/// Verify of a shared-key brand lookup. The cases in `test/fixtures/brand-lookups.json` are shared by
/// every Branta SDK: the raw lookup body for a brand and what the wallet must be able to read after
/// verify. A null expectation means the field is absent. Run from the package root.
final List<Map<String, dynamic>> _cases =
    ((jsonDecode(File('test/fixtures/brand-lookups.json').readAsStringSync())
                as Map<String, dynamic>)['cases']
            as List)
        .cast<Map<String, dynamic>>();

BrantaService _serviceReturning(Object? body) => BrantaService(
  // Staging, so the logo urls in the fixture are the same origin as the API.
  environment: BrantaEnvironment.staging,
  httpClient: MockClient((_) async => http.Response(jsonEncode(body), 200)),
);

void main() {
  group('verify of a shared-key brand lookup', () {
    for (final brandCase in _cases) {
      test('${brandCase['name']}', () async {
        final result = await _serviceReturning(brandCase['response'])
            .verify(brandCase['uri'] as String);

        expect(result.status, equals(VerifyStatus.match));
        expect(result.payments, hasLength(1));
        final payment = result.payments.single;
        final expected = brandCase['expected'] as Map<String, dynamic>;

        // The brand arrives as the main card, in the same fields as any platform.
        expect(payment.platform, equals(expected['platform']));
        expect(payment.platformLogoUrl, equals(expected['platformLogoUrl']));
        expect(
          payment.platformLogoLightUrl,
          equals(expected['platformLogoLightUrl']),
        );

        final parent = expected['parentPlatform'] as Map<String, dynamic>?;
        if (parent == null) {
          expect(payment.parentPlatform, isNull);
        } else {
          expect(payment.parentPlatform, isNotNull);
          expect(payment.parentPlatform!.name, equals(parent['name']));
          expect(payment.parentPlatform!.logoUrl, equals(parent['logoUrl']));
          expect(
            payment.parentPlatform!.logoLightUrl,
            equals(parent['logoLightUrl']),
          );
        }

        // A lookup carries the brand as the platform, never as a separate brand.
        expect(payment.brand, isNull);
        // ignore: deprecated_member_use_from_same_package
        expect(payment.childPlatform, isNull);
        expect(result.matchedDestinations, hasLength(1));
        expect(
          result.matchedDestinations.single.value,
          equals('bc1qgw3dzmhnyvcswc9r0v0z0ajtp8ulm4nuyeahwr'),
        );
      });
    }
  });
}
