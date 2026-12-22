/// Why a [BrantaPaymentException] was thrown, for the cases a caller can act on.
enum BrantaPaymentExceptionReason {
  /// The API key was issued for a different environment than the one the SDK is set to. Nothing was sent.
  apiKeyWrongEnvironment('api_key_wrong_environment');

  const BrantaPaymentExceptionReason(this.value);

  /// The stable wire-style name, the same in every Branta SDK.
  final String value;
}

class BrantaPaymentException implements Exception {
  final String message;
  final BrantaPaymentExceptionReason? reason;
  const BrantaPaymentException(this.message, {this.reason});

  @override
  String toString() => 'BrantaPaymentException: $message';
}
