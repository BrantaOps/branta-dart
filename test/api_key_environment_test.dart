import 'dart:convert';

import 'package:branta/branta.dart';
import 'package:branta/src/helpers/branta_extensions.dart';
import 'package:branta/src/interfaces/branta_client.dart';
import 'package:branta/src/services/http_branta_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

final _hex = 'a' * 64;
final _liveKey = 'branta_live_$_hex';
final _stagingKey = 'branta_staging_$_hex';
final _devKey = 'branta_dev_$_hex';
const _address = 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq';

/// A client over a recording [MockClient]. [requests] collects every request that is actually sent.
HttpBrantaClient _client({
  required BrantaEnvironment environment,
  String? apiKey,
  required List<http.BaseRequest> requests,
  Duration? timeout,
}) {
  return HttpBrantaClient(
    httpClient: MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/v2/api-keys/health-check') {
        return http.Response('', 200);
      }
      return http.Response(jsonEncode({'destinations': []}), 201);
    }),
    defaultOptions: BrantaApiOptions(environment: environment, apiKey: apiKey),
    timeout: timeout,
  );
}

Payment _payment() => PaymentBuilder().addDestination(_address).build();

Matcher _wrongEnvironment({String? text}) => isA<BrantaPaymentException>()
    .having(
      (e) => e.reason,
      'reason',
      BrantaPaymentExceptionReason.apiKeyWrongEnvironment,
    )
    .having(
      (e) => e.message,
      'message',
      text == null ? isNotEmpty : contains(text),
    );

void main() {
  group('apiKeyEnvironment', () {
    test('names the environment a prefixed key was issued for', () {
      expect(apiKeyEnvironment(_liveKey), BrantaEnvironment.production);
      expect(apiKeyEnvironment(_stagingKey), BrantaEnvironment.staging);
      expect(apiKeyEnvironment(_devKey), BrantaEnvironment.localhost);
    });

    test('is null for a legacy key with no prefix', () {
      expect(apiKeyEnvironment(_hex), isNull);
      expect(apiKeyEnvironment('key'), isNull);
      expect(apiKeyEnvironment(''), isNull);
    });

    test('is case sensitive and needs the whole prefix', () {
      expect(apiKeyEnvironment('BRANTA_LIVE_$_hex'), isNull);
      expect(apiKeyEnvironment('branta_live$_hex'), isNull);
      expect(apiKeyEnvironment('xbranta_live_$_hex'), isNull);
    });
  });

  group('environmentLabel', () {
    test('capitalizes the environment name', () {
      expect(environmentLabel(BrantaEnvironment.production), 'Production');
      expect(environmentLabel(BrantaEnvironment.staging), 'Staging');
      expect(environmentLabel(BrantaEnvironment.localhost), 'Localhost');
    });
  });

  group('BrantaPaymentExceptionReason', () {
    test('has a stable value', () {
      expect(
        BrantaPaymentExceptionReason.apiKeyWrongEnvironment.value,
        'api_key_wrong_environment',
      );
    });

    test('an exception built without a reason has none', () {
      expect(const BrantaPaymentException('x').reason, isNull);
      expect(
        const BrantaPaymentException('x').toString(),
        'BrantaPaymentException: x',
      );
    });
  });

  group('postPayment key and environment', () {
    test('a matching key is sent', () async {
      final requests = <http.BaseRequest>[];
      await _client(
        environment: BrantaEnvironment.production,
        apiKey: _liveKey,
        requests: requests,
      ).postPayment(_payment());
      expect(requests.single.headers['Authorization'], 'Bearer $_liveKey');
    });

    test('a staging key on production throws and sends nothing', () async {
      final requests = <http.BaseRequest>[];
      final client = _client(
        environment: BrantaEnvironment.production,
        apiKey: _stagingKey,
        requests: requests,
      );
      await expectLater(
        client.postPayment(_payment()),
        throwsA(
          _wrongEnvironment(
            text:
                'This API key was issued for Staging but the SDK is set to '
                'Production. Use a Production key, or change the environment.',
          ),
        ),
      );
      expect(requests, isEmpty);
    });

    test('a live key on staging throws', () async {
      final requests = <http.BaseRequest>[];
      await expectLater(
        _client(
          environment: BrantaEnvironment.staging,
          apiKey: _liveKey,
          requests: requests,
        ).postPayment(_payment()),
        throwsA(_wrongEnvironment(text: 'issued for Production')),
      );
      expect(requests, isEmpty);
    });

    test(
      'a live key on localhost throws, a dev key on production throws',
      () async {
        final requests = <http.BaseRequest>[];
        await expectLater(
          _client(
            environment: BrantaEnvironment.localhost,
            apiKey: _liveKey,
            requests: requests,
          ).postPayment(_payment()),
          throwsA(_wrongEnvironment()),
        );
        await expectLater(
          _client(
            environment: BrantaEnvironment.production,
            apiKey: _devKey,
            requests: requests,
          ).postPayment(_payment()),
          throwsA(_wrongEnvironment(text: 'issued for Localhost')),
        );
        expect(requests, isEmpty);
      },
    );

    test('a dev key on localhost is sent', () async {
      final requests = <http.BaseRequest>[];
      await _client(
        environment: BrantaEnvironment.localhost,
        apiKey: _devKey,
        requests: requests,
      ).postPayment(_payment());
      expect(requests, hasLength(1));
    });

    test('a legacy key with no prefix is not checked', () async {
      final requests = <http.BaseRequest>[];
      for (final environment in BrantaEnvironment.values) {
        await _client(
          environment: environment,
          apiKey: _hex,
          requests: requests,
        ).postPayment(_payment());
      }
      expect(requests, hasLength(BrantaEnvironment.values.length));
    });

    test('a per-call environment override is checked', () async {
      final requests = <http.BaseRequest>[];
      final client = _client(
        environment: BrantaEnvironment.production,
        apiKey: _liveKey,
        requests: requests,
      );
      await expectLater(
        client.postPayment(
          _payment(),
          options: const BrantaApiOptions(
            environment: BrantaEnvironment.staging,
          ),
        ),
        throwsA(_wrongEnvironment()),
      );
      expect(requests, isEmpty);
    });

    test('a per-call key override is checked', () async {
      final requests = <http.BaseRequest>[];
      final client = _client(
        environment: BrantaEnvironment.production,
        apiKey: _liveKey,
        requests: requests,
      );
      await expectLater(
        client.postPayment(
          _payment(),
          options: BrantaApiOptions(apiKey: _stagingKey),
        ),
        throwsA(_wrongEnvironment()),
      );
      expect(requests, isEmpty);
    });

    test('no key is still Unauthorized, with no reason', () async {
      final requests = <http.BaseRequest>[];
      await expectLater(
        _client(
          environment: BrantaEnvironment.production,
          requests: requests,
        ).postPayment(_payment()),
        throwsA(
          isA<BrantaPaymentException>()
              .having((e) => e.message, 'message', 'Unauthorized')
              .having((e) => e.reason, 'reason', isNull),
        ),
      );
    });

    test('the message never contains the key', () async {
      final requests = <http.BaseRequest>[];
      try {
        await _client(
          environment: BrantaEnvironment.production,
          apiKey: _stagingKey,
          requests: requests,
        ).postPayment(_payment());
        fail('expected a throw');
      } on BrantaPaymentException catch (e) {
        expect(e.message, isNot(contains(_hex)));
      }
    });
  });

  group('isApiKeyValid key and environment', () {
    test('a matching key makes the request', () async {
      final requests = <http.BaseRequest>[];
      final valid = await _client(
        environment: BrantaEnvironment.production,
        apiKey: _liveKey,
        requests: requests,
      ).isApiKeyValid();
      expect(valid, isTrue);
      expect(requests.single.url.path, '/v2/api-keys/health-check');
    });

    test('a key for another environment is false with no request', () async {
      final requests = <http.BaseRequest>[];
      final valid = await _client(
        environment: BrantaEnvironment.production,
        apiKey: _stagingKey,
        requests: requests,
      ).isApiKeyValid();
      expect(valid, isFalse);
      expect(requests, isEmpty);
    });

    test('a legacy key is checked by the server', () async {
      final requests = <http.BaseRequest>[];
      final valid = await _client(
        environment: BrantaEnvironment.production,
        apiKey: _hex,
        requests: requests,
      ).isApiKeyValid();
      expect(valid, isTrue);
      expect(requests, hasLength(1));
    });

    test('a per-call environment override is checked', () async {
      final requests = <http.BaseRequest>[];
      final valid =
          await _client(
            environment: BrantaEnvironment.production,
            apiKey: _liveKey,
            requests: requests,
          ).isApiKeyValid(
            options: const BrantaApiOptions(
              environment: BrantaEnvironment.staging,
            ),
          );
      expect(valid, isFalse);
      expect(requests, isEmpty);
    });
  });

  group('getPayments uses no key', () {
    test('a lookup works whatever the key says', () async {
      final requests = <http.BaseRequest>[];
      await _client(
        environment: BrantaEnvironment.production,
        apiKey: _stagingKey,
        requests: requests,
      ).getPayments('value');
      expect(requests, hasLength(1));
      expect(requests.single.headers.containsKey('Authorization'), isFalse);
    });
  });

  group('BrantaService key and environment', () {
    test('addPayment throws before any request', () async {
      final requests = <http.BaseRequest>[];
      final service = BrantaService(
        environment: BrantaEnvironment.production,
        apiKey: _stagingKey,
        httpClient: MockClient((request) async {
          requests.add(request);
          return http.Response('{}', 201);
        }),
      );
      await expectLater(
        service.addPayment(_payment()),
        throwsA(_wrongEnvironment()),
      );
      expect(requests, isEmpty);
    });

    test('isApiKeyValid is false with no request', () async {
      final requests = <http.BaseRequest>[];
      final service = BrantaService(
        environment: BrantaEnvironment.staging,
        apiKey: _liveKey,
        httpClient: MockClient((request) async {
          requests.add(request);
          return http.Response('', 200);
        }),
      );
      expect(await service.isApiKeyValid(), isFalse);
      expect(requests, isEmpty);
    });
  });

  group('timeout', () {
    http.Client slow() => MockClient((request) async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      return http.Response('[]', 200);
    });

    test('BrantaService timeout makes a lookup incomplete', () async {
      final service = BrantaService(
        environment: BrantaEnvironment.localhost,
        httpClient: slow(),
        timeout: const Duration(milliseconds: 1),
      );
      final lightning = await service.verify(
        'lnbc1pjluezhpp5ccrkfj0aztlavk6z85k7ck0nxcdzmg6qgzn4qx8r7u85d3rsxp6sdq5g9kxy7fqd9h8vmmfvdjscqzzsxqyz5vqsp5',
      );
      expect(lightning.status, VerifyStatus.incomplete);
    });

    test('BrantaService timeout makes a post throw', () async {
      final service = BrantaService(
        environment: BrantaEnvironment.localhost,
        apiKey: 'key',
        httpClient: slow(),
        timeout: const Duration(milliseconds: 1),
      );
      await expectLater(service.addPayment(_payment()), throwsA(anything));
    });

    test('a timeout that is not positive is rejected', () {
      for (final bad in [Duration.zero, const Duration(seconds: -1)]) {
        expect(
          () => BrantaService(
            environment: BrantaEnvironment.localhost,
            timeout: bad,
          ),
          throwsA(isA<ArgumentError>()),
        );
        expect(
          () => HttpBrantaClient(
            httpClient: MockClient((_) async => http.Response('', 200)),
            defaultOptions: const BrantaApiOptions(
              environment: BrantaEnvironment.localhost,
            ),
            timeout: bad,
          ),
          throwsA(isA<ArgumentError>()),
        );
      }
    });

    test('a timeout is still validated when you pass your own client', () {
      expect(
        () => BrantaService(
          environment: BrantaEnvironment.localhost,
          client: _NoopClient(),
          timeout: Duration.zero,
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('no timeout keeps the 30 second default', () {
      expect(validateHttpTimeout(null), const Duration(seconds: 30));
      expect(
        validateHttpTimeout(const Duration(seconds: 5)),
        const Duration(seconds: 5),
      );
    });
  });
}

class _NoopClient implements BrantaClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
