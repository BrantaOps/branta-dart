import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import '../classes/branta_api_options.dart';
import '../exceptions/branta_payment_exception.dart';
import '../exceptions/incomplete_error.dart';
import '../helpers/branta_extensions.dart';
import '../interfaces/branta_client.dart';
import '../models/payment.dart';
import '../sdk_version.dart';

/// Default wall-clock timeout for every HTTP call (GET, POST, health-check).
const Duration httpTimeout = Duration(seconds: 30);

/// [timeout] must be positive. Null means the 30 second default.
Duration validateHttpTimeout(Duration? timeout) {
  if (timeout == null) return httpTimeout;
  if (timeout <= Duration.zero) {
    throw ArgumentError.value(
      timeout,
      'timeout',
      'Branta: timeout must be a positive Duration.',
    );
  }
  return timeout;
}

class HttpBrantaClient implements BrantaClient {
  final http.Client _httpClient;
  final BrantaApiOptions _defaultOptions;
  final Duration _timeout;

  HttpBrantaClient({
    required http.Client httpClient,
    required BrantaApiOptions defaultOptions,
    Duration? timeout,
  }) : _httpClient = httpClient,
       _defaultOptions = defaultOptions,
       _timeout = validateHttpTimeout(timeout);

  @override
  Future<List<Payment>> getPayments(
    String destinationValue, {
    BrantaApiOptions? options,
  }) async {
    final baseUrl = _resolveBaseUrl(options);
    final encoded = encodeUriComponent(destinationValue);

    final http.Response response;
    try {
      response = await _send(
        'GET',
        Uri.parse('$baseUrl/v2/payments/$encoded'),
        headers: _buildAuthHeaders(options),
      );
    } on IncompleteError {
      rethrow;
    } on BrantaPaymentException {
      rethrow;
    } on TimeoutException {
      throw const IncompleteError('Timeout');
    } catch (e) {
      throw IncompleteError(e.toString());
    }

    if (response.statusCode == 404) return [];
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw IncompleteError(_statusText(response.statusCode));
    }
    if (response.body.isEmpty) return [];

    final List<Payment> payments;
    try {
      final decoded = jsonDecode(response.body);
      payments = decoded is List
          ? decoded
                .whereType<Map>()
                .map((e) => Payment.fromJson(Map<String, dynamic>.from(e)))
                .toList()
          : <Payment>[];
    } catch (_) {
      // Not JSON, or a row with the wrong shape. The lookup did not finish.
      throw const IncompleteError('Malformed response body');
    }

    _verifyLogoUrls(baseUrl, payments);
    return payments;
  }

  @override
  Future<Payment?> postPayment(
    Payment payment, {
    BrantaApiOptions? options,
  }) async {
    final baseUrl = _resolveBaseUrl(options);
    final body = jsonEncode(payment.toJson());

    final headers = _buildAuthHeaders(options, requireApiKey: true);
    headers['Content-Type'] = 'application/json';
    // POST only, and not part of the HMAC input. GETs stay anonymous.
    headers['X-Branta-SDK'] = 'dart/$brantaSdkVersion';
    _applyHmacHeaders(headers, baseUrl, body, options);

    final response = await _send(
      'POST',
      Uri.parse('$baseUrl/v2/payments'),
      headers: headers,
      body: body,
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw BrantaPaymentException(_statusText(response.statusCode));
    }
    if (response.body.isEmpty) return null;

    final decoded = jsonDecode(response.body);
    if (decoded is! Map) return null;
    return Payment.fromJson(Map<String, dynamic>.from(decoded));
  }

  @override
  Future<bool> isApiKeyValid({BrantaApiOptions? options}) async {
    final baseUrl = _resolveBaseUrl(options);
    // A key issued for another environment is not valid here. Skip the request.
    if (_wrongEnvironmentMessage(options) != null) return false;
    final response = await _send(
      'GET',
      Uri.parse('$baseUrl/v2/api-keys/health-check'),
      headers: _buildAuthHeaders(options, requireApiKey: true),
    );
    return response.statusCode >= 200 && response.statusCode < 300;
  }

  /// Sends an [http.AbortableRequest] and completes [abortTrigger] when the
  /// wall-clock timeout elapses so IO/Browser clients cancel the socket.
  Future<http.Response> _send(
    String method,
    Uri url, {
    Map<String, String>? headers,
    String? body,
  }) async {
    final abort = Completer<void>();
    var timedOut = false;
    final timer = Timer(_timeout, () {
      timedOut = true;
      if (!abort.isCompleted) abort.complete();
    });

    try {
      final request = http.AbortableRequest(
        method,
        url,
        abortTrigger: abort.future,
      );
      if (headers != null) request.headers.addAll(headers);
      if (body != null) request.body = body;

      // IOClient / BrowserClient cancel when abortTrigger completes.
      // MockClient ignores it — race so unit tests still terminate.
      final result = Completer<http.StreamedResponse>();
      _httpClient
          .send(request)
          .then(
            (streamed) {
              if (!result.isCompleted) result.complete(streamed);
            },
            onError: (Object error, StackTrace stack) {
              if (!result.isCompleted) result.completeError(error, stack);
            },
          );
      abort.future.then((_) {
        if (!result.isCompleted) {
          result.completeError(http.RequestAbortedException(url));
        }
      });

      final streamed = await result.future;
      return await http.Response.fromStream(streamed);
    } on http.RequestAbortedException {
      if (timedOut) {
        throw TimeoutException('Timeout', _timeout);
      }
      rethrow;
    } finally {
      timer.cancel();
    }
  }

  /// Why the API key cannot be used in the configured environment, or null if it can (or there is no key).
  String? _wrongEnvironmentMessage(BrantaApiOptions? options) {
    final apiKey = options?.apiKey ?? _defaultOptions.apiKey;
    final environment = options?.environment ?? _defaultOptions.environment;
    if (apiKey == null || environment == null) return null;
    final keyEnvironment = apiKeyEnvironment(apiKey);
    if (keyEnvironment == null || keyEnvironment == environment) return null;
    final issued = environmentLabel(keyEnvironment);
    final set = environmentLabel(environment);
    return 'This API key was issued for $issued but the SDK is set to $set. '
        'Use a $set key, or change the environment.';
  }

  Map<String, String> _buildAuthHeaders(
    BrantaApiOptions? options, {
    bool requireApiKey = false,
  }) {
    final headers = <String, String>{};
    if (requireApiKey) {
      final apiKey = options?.apiKey ?? _defaultOptions.apiKey;
      if (apiKey == null) throw const BrantaPaymentException('Unauthorized');
      final wrongEnvironment = _wrongEnvironmentMessage(options);
      if (wrongEnvironment != null) {
        throw BrantaPaymentException(
          wrongEnvironment,
          reason: BrantaPaymentExceptionReason.apiKeyWrongEnvironment,
        );
      }
      headers['Authorization'] = 'Bearer $apiKey';
    }
    return headers;
  }

  void _applyHmacHeaders(
    Map<String, String> headers,
    String baseUrl,
    String body,
    BrantaApiOptions? options,
  ) {
    final hmacSecret = options?.hmacSecret ?? _defaultOptions.hmacSecret;
    if (hmacSecret == null) return;

    final timestamp = (DateTime.now().millisecondsSinceEpoch ~/ 1000)
        .toString();
    final trimmedBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final message = 'POST|$trimmedBase/v2/payments|$body|$timestamp';

    final digest = Hmac(
      sha256,
      utf8.encode(hmacSecret),
    ).convert(utf8.encode(message));
    headers['X-HMAC-Signature'] = digest.toString();
    headers['X-HMAC-Timestamp'] = timestamp;
  }

  String _resolveBaseUrl(BrantaApiOptions? options) {
    final environment = options?.environment ?? _defaultOptions.environment;
    if (environment == null) {
      throw StateError('Branta: environment is a required option.');
    }
    return environment.url;
  }

  void _verifyLogoUrls(String baseUrl, List<Payment> payments) {
    final baseUri = Uri.tryParse(baseUrl);
    if (baseUri == null || !baseUri.hasScheme) return;
    final baseOrigin = baseUri.origin;

    void check(String? logoUrl, String fieldName) {
      if (logoUrl == null || logoUrl.isEmpty) return;

      final logoUri = Uri.tryParse(logoUrl);
      String? logoOrigin;
      if (logoUri != null && logoUri.hasScheme) {
        try {
          logoOrigin = logoUri.origin;
        } catch (_) {
          logoOrigin = null;
        }
      }
      if (logoOrigin != baseOrigin) {
        throw BrantaPaymentException(
          '$fieldName domain does not match the configured API domain',
        );
      }
    }

    for (final payment in payments) {
      check(payment.platformLogoUrl, 'platformLogoUrl');
      check(payment.platformLogoLightUrl, 'platformLogoLightUrl');
      check(payment.parentPlatform?.logoUrl, 'parentPlatform.logoUrl');
      check(
        payment.parentPlatform?.logoLightUrl,
        'parentPlatform.logoLightUrl',
      );
      check(payment.brand?.logoUrl, 'brand.logoUrl');
      check(payment.brand?.logoLightUrl, 'brand.logoLightUrl');
    }
  }

  String _statusText(int status) {
    const map = {
      400: 'BadRequest',
      401: 'Unauthorized',
      403: 'Forbidden',
      404: 'NotFound',
      409: 'Conflict',
      422: 'UnprocessableEntity',
      429: 'TooManyRequests',
      500: 'InternalServerError',
      502: 'BadGateway',
      503: 'ServiceUnavailable',
      504: 'GatewayTimeout',
    };
    return map[status] ?? status.toString();
  }

  void dispose() => _httpClient.close();
}
