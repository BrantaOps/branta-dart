import 'dart:convert';
import 'package:crypto/crypto.dart';
import '../enums/branta_environment.dart';
import '../enums/destination_type.dart';

/// `encodeURIComponent`: percent-encode, but leave `! ' ( ) *` alone.
String encodeUriComponent(String value) {
  return Uri.encodeComponent(value)
      .replaceAll('%21', '!')
      .replaceAll('%27', "'")
      .replaceAll('%28', '(')
      .replaceAll('%29', ')')
      .replaceAll('%2A', '*');
}

// Keys are issued as <prefix><64 hex>. The prefix names the environment that issued the key. Keys issued before
// prefixes existed have none, and are not checked.
const List<(String, BrantaEnvironment)> _apiKeyPrefixes = [
  ('branta_live_', BrantaEnvironment.production),
  ('branta_staging_', BrantaEnvironment.staging),
  ('branta_dev_', BrantaEnvironment.localhost),
];

/// The environment a key was issued for, or null for a key with no recognized prefix.
BrantaEnvironment? apiKeyEnvironment(String apiKey) {
  for (final (prefix, environment) in _apiKeyPrefixes) {
    if (apiKey.startsWith(prefix)) return environment;
  }
  return null;
}

/// `Production`, `Staging`, `Localhost`: the names every Branta SDK uses in messages.
String environmentLabel(BrantaEnvironment environment) =>
    environment.name[0].toUpperCase() + environment.name.substring(1);

// One of the five Spark network prefixes, then only Bech32 characters. Letter case is ignored. Checksum and signature
// are the wallet's job, so they are not checked here.
final RegExp _sparkInvoice = RegExp(
  r'^spark(?:rt|t|s|l)?1[qpzry9x8gf2tvdw0s3jn54khce6mua7l]+$',
  caseSensitive: false,
);

// A Spark address is 68 to 70 characters and has no signature. The shortest signed invoice is well over 150.
const int _sparkInvoiceMinLength = 101;

extension StringBrantaExtensions on String {
  bool isBolt11() {
    final lower = toLowerCase();
    return lower.startsWith('lnbc') ||
        lower.startsWith('lntb') ||
        lower.startsWith('lnbcrt');
  }

  bool isArk() {
    final lower = toLowerCase();
    return lower.startsWith('ark1') || lower.startsWith('tark1');
  }

  bool isSilentPayment() {
    final lower = toLowerCase();
    return lower.startsWith('sp1') || lower.startsWith('tsp1');
  }

  /// A signed Spark invoice (sats or a Spark token). A Spark address, which is only an identity key, is not one.
  bool isSparkInvoice() =>
      length >= _sparkInvoiceMinLength && _sparkInvoice.hasMatch(this);

  /// bolt11, Ark, silent payments, and Spark invoices encrypt with a key derived from the value.
  DestinationType? getDerivedKeyType() {
    if (isBolt11()) return DestinationType.bolt11;
    if (isArk()) return DestinationType.arkAddress;
    if (isSilentPayment()) return DestinationType.silentPayment;
    if (isSparkInvoice()) return DestinationType.sparkInvoice;
    return null;
  }

  String toNormalizedHash() {
    final normalized = toLowerCase();
    final bytes = utf8.encode(normalized);
    final hash = sha256.convert(bytes);
    return hash.bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join()
        .toUpperCase();
  }
}

extension MapUrlFragmentExtension on Map<String, String> {
  String toUrlFragment() {
    if (isEmpty) return '';
    final fragments = entries.map(
      (e) => 'k-${encodeUriComponent(e.key)}=${encodeUriComponent(e.value)}',
    );
    return '#${fragments.join('&')}';
  }
}
