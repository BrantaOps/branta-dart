import 'dart:io' as io;

import 'package:branta/branta.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

class _MetricsHttpClient extends http.BaseClient {
  final http.Client _inner = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final token = io.Platform.environment['BRANTA_INTEGRATION_METRICS_TOKEN'];
    if (token != null && token.isNotEmpty) {
      request.headers['X-Branta-Integration-Token'] = token;
    }
    return _inner.send(request);
  }

  @override
  void close() {
    _inner.close();
    super.close();
  }
}

BrantaService _makeService(BrantaEnvironment environment) {
  final apiKey = io.Platform.environment['BRANTA_API_KEY'] ?? '';
  return BrantaService(
    environment: environment,
    apiKey: apiKey,
    httpClient: _MetricsHttpClient(),
  );
}

void main() {
  // Live lookups of the published example QR codes. Skipped unless
  // BRANTA_RUN_INTEGRATION=1 — local `dart test` and PR CI must not hit Guardrail.
  final skipLive = io.Platform.environment['BRANTA_RUN_INTEGRATION'] == '1'
      ? null
      : 'Live lookups skipped unless BRANTA_RUN_INTEGRATION=1';

  group('Production', () {
    late BrantaService service;

    setUpAll(() {
      service = _makeService(BrantaEnvironment.production);
    });

    const onChain = 'bitcoin:bc1qu3k6geqdjncaarsu2vq56tt8php5vsug9kasmq';
    const lightning =
        'lightning:lnbc17760n1p4r4tqupp5yuapqmxldkc8smuwa6t8shkdg9gezulu0vc7htepfsvweph8kqfsdphgfexzmn5vysygetkv4kx7ur9wgsyc6t8dp6xu6twvusy27rpd4cxcegcqzzsxq97zvuqsp53564rg6w4xjqy7jamcfqxyy83a0j8nzfs0wpevs37t5ln49q6hrs9qxpqysgq47hpqmv34g25le8sceq9jdvul2nz7ucyu0vucv56nlfe40x7n3jsu8duxjrn6tgvdspt872crk9zeatafznm9c57m039z7wyx6g3njsqkchkdh';
    const brantaOnChain =
        'bitcoin:bc1q6745z6cy3u0k9nprurh3x804c4r7u3u8vxca2n?branta_id=Qy4e3KJ9yRs%2BVWq59aSTC6o%2F6vbCnw0v7ZutEs1mxjpGM2i5DgVVl7G0TwFO9CqQ1ws3zNqogQu%2B2%2Bx3U%2BQ8%2FSZtwgjezw%3D%3D&branta_secret=f9b0fd20-b402-4cd2-b68f-3ae3db52dbf5';
    const brantaLightning =
        'lightning:lnbc17760n1p4r4flypp5k56kq3v2935rl3glkqu9vngfueud2zj87hjcff3t0kn0yrge0pfqdzjgfexzmn5vysz6gzyv4mx2mr0wpjhygzvd9nksarwd9hxwgz6v4ex7gztdehhwmr9v3nk2gz90psk6urvv5cqzzsxq97zvuqsp5hut3t0l0s5mvp9yr06v4253kqtf452z6c65s6g9sga445hc03v6s9qxpqysgqqm430zkk9uymjgvllr3aha88hc6q59etxasfqswn8r8pfm3dstlpp46azv906xtcj3wzprxup5fxn65a5wymt7zzq9sw9qdzx8rgdhcpk80nrg';
    const brantaUnified =
        'bitcoin:bc1qu3k6geqdjncaarsu2vq56tt8php5vsug9kasmq?lightning=lnbc17760n1p4r4tqupp5yuapqmxldkc8smuwa6t8shkdg9gezulu0vc7htepfsvweph8kqfsdphgfexzmn5vysygetkv4kx7ur9wgsyc6t8dp6xu6twvusy27rpd4cxcegcqzzsxq97zvuqsp53564rg6w4xjqy7jamcfqxyy83a0j8nzfs0wpevs37t5ln49q6hrs9qxpqysgq47hpqmv34g25le8sceq9jdvul2nz7ucyu0vucv56nlfe40x7n3jsu8duxjrn6tgvdspt872crk9zeatafznm9c57m039z7wyx6g3njsqkchkdh&branta_id=%2BbcErHkjD6aDfvhegd1CPRgQQwes64aMIqPXCRBVKP88d982zJt7TUHTq%2B11O9ij9HFzXC%2BTvh%2ByFoECrvZKpv%2FVuGGLIA%3D%3D&branta_secret=c4ba0501-059e-459b-9b11-64d97f158291';
    const notFound = 'bitcoin:bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4';

    test('on-chain address returns unknown', () async {
      expect(
        (await service.verify(onChain)).status,
        equals(VerifyStatus.unknown),
      );
    });

    test('lightning returns a match', () async {
      expect(
        (await service.verify(lightning)).status,
        equals(VerifyStatus.match),
      );
    });

    test('branta on-chain returns a match', () async {
      expect(
        (await service.verify(brantaOnChain)).status,
        equals(VerifyStatus.match),
      );
    });

    test('branta lightning returns a match', () async {
      expect(
        (await service.verify(brantaLightning)).status,
        equals(VerifyStatus.match),
      );
    });

    test('branta unified returns a match', () async {
      expect(
        (await service.verify(brantaUnified)).status,
        equals(VerifyStatus.match),
      );
    });

    test('not found returns unknown', () async {
      expect(
        (await service.verify(notFound)).status,
        equals(VerifyStatus.unknown),
      );
    });

    // Tron examples from the docs. They expire 2027-12-02 and need regenerating then.
    const tronUsdt =
        'tron:TBXSw8fM4jpQkGc6zZjsVABFpVN7UvXPdV?token=TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t&branta_id=fM8foOG94'
        'i%2BbBwS04LKo8S3RNXK%2FeHDQ6D5ynVumLn1Xg6%2FJF6h2Mv%2F4H7CKYG1w%2FkqPE7VCuRIG%2B3q35rg%3D&branta_sec'
        'ret=8a1e8a6c-8103-41ca-b70f-bcb241212bc1';
    const tronTampered =
        'tron:TD5gsCwxykWsLN9aPrq2TAfNjByuZKYp4E?token=TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t&branta_id=fM8foOG94'
        'i%2BbBwS04LKo8S3RNXK%2FeHDQ6D5ynVumLn1Xg6%2FJF6h2Mv%2F4H7CKYG1w%2FkqPE7VCuRIG%2B3q35rg%3D&branta_sec'
        'ret=8a1e8a6c-8103-41ca-b70f-bcb241212bc1';
    const bareTron = 'TBXSw8fM4jpQkGc6zZjsVABFpVN7UvXPdV';

    test('Tron USDT returns a match bound to usdt_tron', () async {
      final result = await service.verify(tronUsdt);
      expect(result.status, equals(VerifyStatus.match));
      expect(
        result.matchedDestinations.map((d) => d.type?.jsonValue),
        equals(['usdt_tron']),
      );
    });

    test('Tron USDT with a swapped recipient returns tampered', () async {
      final result = await service.verify(tronTampered);
      expect(result.status, equals(VerifyStatus.tampered));
      expect(result.payments, isEmpty);
      expect(result.verifyUrl, isNot(contains('#k-')));
    });

    test('a bare Tron address returns unknown', () async {
      expect(
        (await service.verify(bareTron)).status,
        equals(VerifyStatus.unknown),
      );
    });
  }, skip: skipLive);

  group('Staging', () {
    late BrantaService service;

    setUpAll(() {
      service = _makeService(BrantaEnvironment.staging);
    });

    const onChain = 'bitcoin:bc1qgw3dzmhnyvcswc9r0v0z0ajtp8ulm4nuyeahwr';
    const bolt11 =
        'lightning:lnbc10u1p4w23tzpp50uc6g4020tt3ffp5xfpp83k0lcv2spytpymuupqrnsj0eth8jqgsdqhgfexzmn5vys8xarpva5kuecxq97zvuqsp5tj2a5fd84lhdddzfqz2lwmjqg7n9gp28yy5vtqd78muyzdt5tmsq9qypsqqcqpf6yv66fkcq609xzk0fcqx82hd7fsjhwrzj8xmq743v5lrtssrj95r94hyeumqeejgqvtxqy7ks7ec0uc5lc5zxg240xtwgzjtwkmh3aqqm8gyny';
    const brantaOnChain =
        'bitcoin:bc1qgw3dzmhnyvcswc9r0v0z0ajtp8ulm4nuyeahwr?branta_id=6SpYCe23r79x0t8rNvmjWqhrg8hen4xz%2FYSXhNJ9HLSYrTRPnm%2BSwAuf6NOKobnwE%2B3MQBNkyTnCtIWpKKX2E9ZUWVedig%3D%3D&branta_secret=05eb145d-b5cb-452a-9256-0bdfd9a15ffa';
    const ark =
        'ark1qztwuhx7vpytv4dcfeqjsepx3kxstnarelmry2smrfdgt2dv87fas7gtqkk';
    const silentPayment =
        'sp1qqgste7k9hx0qftg6qmwlkqtwuy6cycyavzmzj85c6qdfhjdpdjtdgqjuexzk6murw56suy3e0rd2cgqvycxttddwsvgxe2usfpxumr70xc9pkqwv';
    // The docs example expires 2027-12-06. A Spark address is only an identity key, so it is never looked up.
    const sparkInvoice =
        'spark1pgssynwnuajy2r67vwxc9uur5zx5l6rnpx2k6mkk5nzdmxx35fve2u5gzf2ssqgjzqq6yjrrzlq8q54wj53nhqakktjz5r2ev4kxcmmhypmk7unvvssr5psgelzd9kqxrg5q5gpjqmynkf9y6x82r8g2ngsnyp9093l8ffk3d36ntnzax0k2ftg7egfqgqta0pqp5sqvrjekqrz3wket4dtskkx6dh6cqea7zmqhnej0yfn9ja0ak3cnh4cct87xns376p3ecu86tulkzd2yp5d25mmwvvzk44m790nrkfvpvwrd8jv';
    const sparkAddress =
        'spark1pgssyuuuhnrrdjswal5c3s3rafw9w3y5dd4cjy3duxlf7hjzkp0rqx6dj6mrhu';
    const brantaUnified =
        'bitcoin:bc1q6745z6cy3u0k9nprurh3x804c4r7u3u8vxca2n?lightning=lnbc10u1p4w23tzpp5s6jc8gvun27un7g7q9kmh2vak78r83766heesd9fepa5s56hrpsqdqhgfexzmn5vys8xarpva5kuecxq97zvuqsp5gt4k9wwdgf85g066a05zrnlkh3jc2ng3mh9mw6yw7z03l4kmqzys9qypsqqcqpf7pk6xjfksy8sqhv24es2qgtp0e88wvt2gdv2zceealhjwh0memhzktgnfhdvzc9a6kt74w5jf5c8v9t20k38snawrgngr0sjw9a58fqqn9lwtq&branta_id=NxkrlFgIvGg6f8YZmFAf8qTUza8nXfn%2Bb9H3W7czFAo5Lp4cSpgRSmJgx7P9vaOYu7lkP6XXKvTshQfkXxxRrxJ%2BE7zdpA%3D%3D&branta_secret=6acf2637-511a-4b89-ba2c-f5914d7e669c';
    const notFound = 'bitcoin:bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4';

    test('on-chain address returns unknown', () async {
      expect(
        (await service.verify(onChain)).status,
        equals(VerifyStatus.unknown),
      );
    });

    test('bolt11 returns a match', () async {
      expect((await service.verify(bolt11)).status, equals(VerifyStatus.match));
    });

    test('branta on-chain returns a match', () async {
      expect(
        (await service.verify(brantaOnChain)).status,
        equals(VerifyStatus.match),
      );
    });

    test('ark returns a match', () async {
      expect((await service.verify(ark)).status, equals(VerifyStatus.match));
    });

    test('silent payment returns a match', () async {
      expect(
        (await service.verify(silentPayment)).status,
        equals(VerifyStatus.match),
      );
    });

    test('spark invoice returns a match', () async {
      final result = await service.verify(sparkInvoice);
      expect(result.status, equals(VerifyStatus.match));
      expect(
        result.matchedDestinations.map((d) => d.type?.jsonValue),
        equals(['spark_invoice']),
      );
      expect(result.matchedDestinations.single.value, equals(sparkInvoice));
    });

    test('uppercase spark invoice returns a match', () async {
      expect(
        (await service.verify(sparkInvoice.toUpperCase())).status,
        equals(VerifyStatus.match),
      );
    });

    test('spark address returns unknown', () async {
      expect(
        (await service.verify(sparkAddress)).status,
        equals(VerifyStatus.unknown),
      );
    });

    test('branta unified returns a match', () async {
      expect(
        (await service.verify(brantaUnified)).status,
        equals(VerifyStatus.match),
      );
    });

    test('not found returns unknown', () async {
      expect(
        (await service.verify(notFound)).status,
        equals(VerifyStatus.unknown),
      );
    });

    // ERC-681 examples from the docs: one transfer per EVM rail, plus a swapped-address copy of five.
    const evmMatches = <String, String>{
      'Polygon USDT':
        'ethereum:0xc2132d05d31c914a87c6611c10748aeb04b58e8f@137/transfer?address=0x278297528c32eCa'
        '01295B0d2135984d3442ec963&uint256=50000000&branta_id=4WYE9J4TjNitdX7AL%2Fw7frpYdKGwSKHCS5z'
        'pFXl%2FlQGwpsQi4%2Fgv5MxgujPFzYMbIKqg2rtyYGpzJCllEA6Qudbi7lLkiA%3D%3D&branta_secret=c0fab1'
        'ee-1526-4efa-b991-9ee138a44cd2',
      'Polygon USDC':
        'ethereum:0x3c499c542cEF5E3811e1192ce70d8cC03d5c3359@137/transfer?address=0xAb5801a7D398351'
        'b8bE11C439e05C5B3259aeC9B&uint256=50000000&branta_id=8rnGGWZcg%2Fg3He1OK6yZ6OLOEyusldwIDao'
        'PImRzWjoUGguyXKotuF8ZlGbCZN9TRqx3PdXjvHDdwffdVvIZxmZ00xJvxA%3D%3D&branta_secret=0515039f-2'
        'c31-4467-b62a-4e919079a44e',
      'Ethereum USDT':
        'ethereum:0xdAC17F958D2ee523a2206206994597C13D831ec7@1/transfer?address=0xBF555025393918743'
        '2Ef4dccE8089765d3DCb47f&uint256=1000000&branta_id=hEdYLfbK2EqIn7Sj3Z7o6MVOcwOtPmA9eup2Xt3b'
        '58MzqVmu5RnLKh1WcEn5086MgRznzA7vtdw04YpQo9%2BJPzDATs7MGQ%3D%3D&branta_secret=a8065c37-6728'
        '-487e-b94a-58990fa494f4',
      'Ethereum USDC':
        'ethereum:0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48@1/transfer?address=0x11111111111111111'
        '11111111111111111111112&uint256=1000000&branta_id=kZfmySkTUMNBaltxtHmPwulVBnXTWhPTV%2Byvgb'
        'wciaikaJNobP%2BQSO5lnxnhWPp1QiULnzas%2Brh%2FYCZSMotBN2lmbPDI5A%3D%3D&branta_secret=3e8ba7a'
        '8-f7b2-4ec5-bd78-aced1e2ec747',
      'BNB USDT':
        'ethereum:0x55d398326f99059fF775485246999027B3197955@56/transfer?address=0x1111111111111111'
        '111111111111111111111113&uint256=1000000000000000000&branta_id=mkuZIr%2BgINAnuduVhc5cj5N3%'
        '2FlmqYKntp28Vl4MyEkmI%2F%2BgXFuJ3qCT4TJq4js2UkYVWQMCSa7%2Bc15%2BPqv13ncsqx9daEA%3D%3D&bran'
        'ta_secret=15a81c25-62dc-4dc9-8c45-4aa7965235a1',
      'BNB USDC':
        'ethereum:0x8AC76a51cc950d9822D68b83fE1Ad97B32Cd580d@56/transfer?address=0x1111111111111111'
        '111111111111111111111114&uint256=1000000000000000000&branta_id=lnOeOCF%2BtcA3WPbDLiKThwXQj'
        'GwKXRnKleDRo7vLEpRyvfeb%2BNvH9FIFXv2lppn39%2Bi%2For1aMtA%2F814DjFAg0sH2hARAzw%3D%3D&branta'
        '_secret=0edd3453-4249-4d54-aa06-5329b6d506c7',
      'Base USDT':
        'ethereum:0xfde4C96c8593536E31F229EA8f37b2ADa2699bb2@8453/transfer?address=0x11111111111111'
        '11111111111111111111111115&uint256=1000000&branta_id=vBvqB0uhBi6objCfmXR%2B4cvofi%2FSwC08%'
        '2BCANwZrDPFVKfTg24qBWk6xuBoPifgofkUkK8q3n3a3Djh9nb%2Bh%2B8%2FaC%2Bh%2FjVw%3D%3D&branta_sec'
        'ret=5f204ca2-8c06-47ee-b339-8df769ec4988',
      'Base USDC':
        'ethereum:0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913@8453/transfer?address=0x11111111111111'
        '11111111111111111111111116&uint256=1000000&branta_id=4y98sndEJvATBQawsOIcank8PyVpdUhfk2X4Z'
        '7FTok6P%2BdsOZE7xY%2F%2FiIbmYFMnEwbLN%2BdcKcX0ipyFg3jKEQcb3zB%2F8XA%3D%3D&branta_secret=82'
        'af0fe5-14ce-400d-8a66-22c8bc9f2af8',
      'Arbitrum USDT':
        'ethereum:0xFd086bC7CD5C481DCC9C85ebE478A1C0b69FCbb9@42161/transfer?address=0x1111111111111'
        '111111111111111111111111117&uint256=1000000&branta_id=mfFg02EOgLqYr8LHE%2FFUrNtHKsHbKG2qIx'
        '8flxggEoYZiYELfgMu67F2BdBsPi9HLQ6PtJPm%2FATA4GxOps2Fgby9jpe1Hg%3D%3D&branta_secret=53d713a'
        'd-f65e-4af1-b83c-b9f46500c0d5',
      'Arbitrum USDC':
        'ethereum:0xaf88d065e77c8cC2239327C5EDb3A432268e5831@42161/transfer?address=0x1111111111111'
        '111111111111111111111111118&uint256=1000000&branta_id=SFlYfTXtcslM7BM07KJYow6YzeoijFMpQAse'
        'sIRDbphUzXsaHggmMximxaWhv178SssuaxhbDrqHk5KJAqKXqfwKegFpbQ%3D%3D&branta_secret=e7d829e9-18'
        'da-4831-aba7-678645e22c95',
    };
    const evmTampered = <String, String>{
      'Tampered Polygon USDT':
        'ethereum:0xc2132d05d31c914a87c6611c10748aeb04b58e8f@137/transfer?address=0x222222222222222'
        '2222222222222222222222222&uint256=50000000&branta_id=4WYE9J4TjNitdX7AL%2Fw7frpYdKGwSKHCS5z'
        'pFXl%2FlQGwpsQi4%2Fgv5MxgujPFzYMbIKqg2rtyYGpzJCllEA6Qudbi7lLkiA%3D%3D&branta_secret=c0fab1'
        'ee-1526-4efa-b991-9ee138a44cd2',
      'Tampered Ethereum USDT':
        'ethereum:0xdAC17F958D2ee523a2206206994597C13D831ec7@1/transfer?address=0x22222222222222222'
        '22222222222222222222222&uint256=1000000&branta_id=hEdYLfbK2EqIn7Sj3Z7o6MVOcwOtPmA9eup2Xt3b'
        '58MzqVmu5RnLKh1WcEn5086MgRznzA7vtdw04YpQo9%2BJPzDATs7MGQ%3D%3D&branta_secret=a8065c37-6728'
        '-487e-b94a-58990fa494f4',
      'Tampered BNB USDT':
        'ethereum:0x55d398326f99059fF775485246999027B3197955@56/transfer?address=0x2222222222222222'
        '222222222222222222222222&uint256=1000000000000000000&branta_id=mkuZIr%2BgINAnuduVhc5cj5N3%'
        '2FlmqYKntp28Vl4MyEkmI%2F%2BgXFuJ3qCT4TJq4js2UkYVWQMCSa7%2Bc15%2BPqv13ncsqx9daEA%3D%3D&bran'
        'ta_secret=15a81c25-62dc-4dc9-8c45-4aa7965235a1',
      'Tampered Base USDT':
        'ethereum:0xfde4C96c8593536E31F229EA8f37b2ADa2699bb2@8453/transfer?address=0x22222222222222'
        '22222222222222222222222222&uint256=1000000&branta_id=vBvqB0uhBi6objCfmXR%2B4cvofi%2FSwC08%'
        '2BCANwZrDPFVKfTg24qBWk6xuBoPifgofkUkK8q3n3a3Djh9nb%2Bh%2B8%2FaC%2Bh%2FjVw%3D%3D&branta_sec'
        'ret=5f204ca2-8c06-47ee-b339-8df769ec4988',
      'Tampered Arbitrum USDT':
        'ethereum:0xFd086bC7CD5C481DCC9C85ebE478A1C0b69FCbb9@42161/transfer?address=0x2222222222222'
        '222222222222222222222222222&uint256=1000000&branta_id=mfFg02EOgLqYr8LHE%2FFUrNtHKsHbKG2qIx'
        '8flxggEoYZiYELfgMu67F2BdBsPi9HLQ6PtJPm%2FATA4GxOps2Fgby9jpe1Hg%3D%3D&branta_secret=53d713a'
        'd-f65e-4af1-b83c-b9f46500c0d5',
    };

    evmMatches.forEach((name, uri) {
      test('$name returns a match', () async {
        final result = await service.verify(uri);
        expect(result.status, equals(VerifyStatus.match));
        expect(result.matchedDestinations, isNotEmpty);
      });
    });

    evmTampered.forEach((name, uri) {
      test('$name with a swapped address returns tampered', () async {
        final result = await service.verify(uri);
        expect(result.status, equals(VerifyStatus.tampered));
        expect(result.payments, isEmpty);
        expect(result.verifyUrl, isNot(contains('#k-')));
      });
    });

    test('a bare 0x address returns unknown', () async {
      expect(
        (await service.verify('0x278297528c32eCa01295B0d2135984d3442ec963')).status,
        equals(VerifyStatus.unknown),
      );
    });

    // Solana Pay examples from the docs. They expire 2027-12-01 and need regenerating then.
    const solanaMatches = <String, (String, String)>{
      'Solana USDC': (
        'solana:H7yyW3Sf7DMRwpovc3DaAsJrkrZ7qxthwdxi45V1EgvA?spl-token=EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v'
            '&amount=1&branta_id=1hcPwW0XevzHtnYOhdFw0AHlAOAVq54M5XrasR5t1uMngeqvm9cX6LJ%2FOZMOAuj3mVQbJjByWAYk%2BpRj'
            '%2FGbL2oPUq1hBOaRx&branta_secret=18fc5035-d9ba-40b8-a488-91e57e30d6c8',
        'usdc_solana',
      ),
      'Solana USDT': (
        'solana:DcMXDhhFJnoutz8oisA9XKUZRAarDVDqtpGjAcjxcQYL?spl-token=Es9vMFrzaCERmJfrF4H2FYD4KCoNkY11McCe8BenwNYB'
            '&amount=1&branta_id=vk1kLGXiz5%2F%2BzcEW8m%2FFgYIwk3J8Sb33iip%2Bra2gAjMIubRpxO039LmRYVhxiTRsXOHFoWcNTNNEeKv'
            'Ad4CHOPmF0Dxb9VOk&branta_secret=0dbbefdb-241a-465f-9292-9f6ff5373ca0',
        'usdt_solana',
      ),
    };
    const solanaTampered = <String, String>{
      'Tampered Solana USDC':
          'solana:DcMXDhhFJnoutz8oisA9XKUZRAarDVDqtpGjAcjxcQYL?spl-token=EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v'
          '&amount=1&branta_id=1hcPwW0XevzHtnYOhdFw0AHlAOAVq54M5XrasR5t1uMngeqvm9cX6LJ%2FOZMOAuj3mVQbJjByWAYk%2BpRj'
          '%2FGbL2oPUq1hBOaRx&branta_secret=18fc5035-d9ba-40b8-a488-91e57e30d6c8',
      'Tampered Solana USDT':
          'solana:H7yyW3Sf7DMRwpovc3DaAsJrkrZ7qxthwdxi45V1EgvA?spl-token=Es9vMFrzaCERmJfrF4H2FYD4KCoNkY11McCe8BenwNYB'
          '&amount=1&branta_id=vk1kLGXiz5%2F%2BzcEW8m%2FFgYIwk3J8Sb33iip%2Bra2gAjMIubRpxO039LmRYVhxiTRsXOHFoWcNTNNEeKv'
          'Ad4CHOPmF0Dxb9VOk&branta_secret=0dbbefdb-241a-465f-9292-9f6ff5373ca0',
    };

    solanaMatches.forEach((name, example) {
      test('$name returns a match', () async {
        final result = await service.verify(example.$1);
        expect(result.status, equals(VerifyStatus.match));
        expect(
          result.matchedDestinations.map((d) => d.type?.jsonValue),
          equals([example.$2]),
        );
      });
    });

    solanaTampered.forEach((name, uri) {
      test('$name with a swapped recipient returns tampered', () async {
        final result = await service.verify(uri);
        expect(result.status, equals(VerifyStatus.tampered));
        expect(result.payments, isEmpty);
        expect(result.verifyUrl, isNot(contains('#k-')));
      });
    });

    test('a bare Solana address returns unknown', () async {
      expect(
        (await service.verify(
          'H7yyW3Sf7DMRwpovc3DaAsJrkrZ7qxthwdxi45V1EgvA',
        )).status,
        equals(VerifyStatus.unknown),
      );
    });

    // Tron examples from the docs. They expire 2027-12-02 and need regenerating then.
    const tronUsdt =
        'tron:TBXSw8fM4jpQkGc6zZjsVABFpVN7UvXPdV?token=TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t&branta_id=wXFtIbtQ2'
        'Ld8ZMi4kJjdvju3HQboo%2FqvtYRHXobJPWtpb6XcqSftSezRaostYsNMvcv8U0Bw5MWMS4T9F1o%3D&branta_secret=d655f3'
        'dd-05d3-42b4-ae2f-51d550b86272';
    const tronTampered =
        'tron:TD5gsCwxykWsLN9aPrq2TAfNjByuZKYp4E?token=TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t&branta_id=wXFtIbtQ2'
        'Ld8ZMi4kJjdvju3HQboo%2FqvtYRHXobJPWtpb6XcqSftSezRaostYsNMvcv8U0Bw5MWMS4T9F1o%3D&branta_secret=d655f3'
        'dd-05d3-42b4-ae2f-51d550b86272';
    const bareTron = 'TBXSw8fM4jpQkGc6zZjsVABFpVN7UvXPdV';

    test('Tron USDT returns a match bound to usdt_tron', () async {
      final result = await service.verify(tronUsdt);
      expect(result.status, equals(VerifyStatus.match));
      expect(
        result.matchedDestinations.map((d) => d.type?.jsonValue),
        equals(['usdt_tron']),
      );
    });

    test('Tron USDT with a swapped recipient returns tampered', () async {
      final result = await service.verify(tronTampered);
      expect(result.status, equals(VerifyStatus.tampered));
      expect(result.payments, isEmpty);
      expect(result.verifyUrl, isNot(contains('#k-')));
    });

    test('a bare Tron address returns unknown', () async {
      expect(
        (await service.verify(bareTron)).status,
        equals(VerifyStatus.unknown),
      );
    });

    const tronWithoutBranta =
        'tron:TBXSw8fM4jpQkGc6zZjsVABFpVN7UvXPdV?token=TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t';
    const tronWithoutToken =
        'tron:TBXSw8fM4jpQkGc6zZjsVABFpVN7UvXPdV?branta_id=wXFtIbtQ2Ld8ZMi4kJjdvju3HQboo%2FqvtYRHXobJPWtpb6Xc'
        'qSftSezRaostYsNMvcv8U0Bw5MWMS4T9F1o%3D&branta_secret=d655f3dd-05d3-42b4-ae2f-51d550b86272';

    test('Tron USDT without Branta params returns unknown', () async {
      expect(
        (await service.verify(tronWithoutBranta)).status,
        equals(VerifyStatus.unknown),
      );
    });

    test('Tron without a token returns unknown', () async {
      expect(
        (await service.verify(tronWithoutToken)).status,
        equals(VerifyStatus.unknown),
      );
    });

    // TON and native ETH examples from the docs. They expire 2027-12-04 and need regenerating then.
    const tonUsdt =
        'ton://transfer/EQDtFpEwcFAEcRe5mLVh2N6C0y-_tur3BYOM93pEZPw390by?jetton=EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs'
        '&branta_id=1gVqK%2BJEduLueAPOVVn%2FLwcfANIiPdU%2BhmruYrQcyHEPADC7oo%2BBOrJHQ6QUkekzakpKTtawdnGK4eR5GaNKndooVd2qbR2eOpC5tg%3D%3D'
        '&branta_secret=196d0478-3b6f-4214-84e6-3d01786bd367';
    const tonTampered =
        'ton://transfer/UQDYzZmfsrGzhObKJUw4gzdeIxEai3jAFbiGKGwxvxHinf4K?jetton=EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs'
        '&branta_id=1gVqK%2BJEduLueAPOVVn%2FLwcfANIiPdU%2BhmruYrQcyHEPADC7oo%2BBOrJHQ6QUkekzakpKTtawdnGK4eR5GaNKndooVd2qbR2eOpC5tg%3D%3D'
        '&branta_secret=196d0478-3b6f-4214-84e6-3d01786bd367';
    const bareTon = 'EQDtFpEwcFAEcRe5mLVh2N6C0y-_tur3BYOM93pEZPw390by';
    const tonWithoutBranta =
        'ton://transfer/EQDtFpEwcFAEcRe5mLVh2N6C0y-_tur3BYOM93pEZPw390by?jetton=EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs';
    const tonWithoutJetton =
        'ton://transfer/EQDtFpEwcFAEcRe5mLVh2N6C0y-_tur3BYOM93pEZPw390by'
        '?branta_id=1gVqK%2BJEduLueAPOVVn%2FLwcfANIiPdU%2BhmruYrQcyHEPADC7oo%2BBOrJHQ6QUkekzakpKTtawdnGK4eR5GaNKndooVd2qbR2eOpC5tg%3D%3D'
        '&branta_secret=196d0478-3b6f-4214-84e6-3d01786bd367';

    test('TON USDT returns a match bound to usdt_ton', () async {
      final result = await service.verify(tonUsdt);
      expect(result.status, equals(VerifyStatus.match));
      expect(
        result.matchedDestinations.map((d) => d.type?.jsonValue),
        equals(['usdt_ton']),
      );
    });

    test('TON USDT with a swapped recipient returns tampered', () async {
      final result = await service.verify(tonTampered);
      expect(result.status, equals(VerifyStatus.tampered));
      expect(result.payments, isEmpty);
      expect(result.verifyUrl, isNot(contains('#k-')));
    });

    test('a bare TON address returns unknown', () async {
      expect(
        (await service.verify(bareTon)).status,
        equals(VerifyStatus.unknown),
      );
    });

    test('TON USDT without Branta params returns unknown', () async {
      expect(
        (await service.verify(tonWithoutBranta)).status,
        equals(VerifyStatus.unknown),
      );
    });

    test('TON without a jetton returns unknown', () async {
      expect(
        (await service.verify(tonWithoutJetton)).status,
        equals(VerifyStatus.unknown),
      );
    });

    const nativeEth =
        'ethereum:0x278297528c32eCa01295B0d2135984d3442ec963@1?value=10000000000000000'
        '&branta_id=5S1FWw40XxU%2FX05OI53OqGfKyOMJnLg6qqMqfCB8M8Bc1a%2B6FXhuKSeEcwr5S5w9LSGhoQqD%2FQN7NGNIeUYi%2FGU0HfpH7w%3D%3D'
        '&branta_secret=fd040b80-ffee-4407-ac47-2265b230e5cc';
    const nativeEthTampered =
        'ethereum:0x2222222222222222222222222222222222222222@1?value=10000000000000000'
        '&branta_id=5S1FWw40XxU%2FX05OI53OqGfKyOMJnLg6qqMqfCB8M8Bc1a%2B6FXhuKSeEcwr5S5w9LSGhoQqD%2FQN7NGNIeUYi%2FGU0HfpH7w%3D%3D'
        '&branta_secret=fd040b80-ffee-4407-ac47-2265b230e5cc';
    const bareEth = '0x278297528c32eCa01295B0d2135984d3442ec963';
    const nativeEthWithoutBranta =
        'ethereum:0x278297528c32eCa01295B0d2135984d3442ec963@1?value=10000000000000000';
    const nativeEthWithoutChainId =
        'ethereum:0x278297528c32eCa01295B0d2135984d3442ec963?value=10000000000000000'
        '&branta_id=5S1FWw40XxU%2FX05OI53OqGfKyOMJnLg6qqMqfCB8M8Bc1a%2B6FXhuKSeEcwr5S5w9LSGhoQqD%2FQN7NGNIeUYi%2FGU0HfpH7w%3D%3D'
        '&branta_secret=fd040b80-ffee-4407-ac47-2265b230e5cc';
    const nativeEthWithAddressParam =
        'ethereum:0x278297528c32eCa01295B0d2135984d3442ec963@1?address=0x2222222222222222222222222222222222222222&value=10000000000000000'
        '&branta_id=5S1FWw40XxU%2FX05OI53OqGfKyOMJnLg6qqMqfCB8M8Bc1a%2B6FXhuKSeEcwr5S5w9LSGhoQqD%2FQN7NGNIeUYi%2FGU0HfpH7w%3D%3D'
        '&branta_secret=fd040b80-ffee-4407-ac47-2265b230e5cc';

    test('Native ETH returns a match bound to eth_ethereum only', () async {
      final result = await service.verify(nativeEth);
      expect(result.status, equals(VerifyStatus.match));
      expect(
        result.matchedDestinations.map((d) => d.type?.jsonValue),
        equals(['eth_ethereum']),
      );
    });

    test('Tampered Native ETH returns tampered', () async {
      final result = await service.verify(nativeEthTampered);
      expect(result.status, equals(VerifyStatus.tampered));
      expect(result.payments, isEmpty);
      expect(result.verifyUrl, isNot(contains('#k-')));
    });

    for (final entry in <String, String>{
      'Bare ETH address': bareEth,
      'Native ETH without Branta': nativeEthWithoutBranta,
      'Native ETH without chain id': nativeEthWithoutChainId,
      'Native ETH with an address param': nativeEthWithAddressParam,
    }.entries) {
      test('${entry.key} returns unknown', () async {
        expect(
          (await service.verify(entry.value)).status,
          equals(VerifyStatus.unknown),
        );
      });
    }
  }, skip: skipLive);

  // Shared-key brand examples from the docs (staging only). Both expire 2027-12-05 and need
  // regenerating then. The brand is the main card and the publishing platform comes back as
  // parentPlatform.
  group('Staging brands', () {
    final service = _makeService(BrantaEnvironment.staging);
    const brandWithLogo =
        'bitcoin:bc1qgw3dzmhnyvcswc9r0v0z0ajtp8ulm4nuyeahwr'
        '?branta_id=DKc5dg1kCGEdiIO27S4p2aVKOKL804Kv3p6BslsE52o7cZkJHQj0h3%2F96w11k%2BlReBoVQRdU5jAeLvlqBb7gIjxqfBS3Rw%3D%3D'
        '&branta_secret=83e36aa5-f69d-47a3-9a9a-e6297d670f6f';
    const brandNameOnly =
        'bitcoin:bc1qgw3dzmhnyvcswc9r0v0z0ajtp8ulm4nuyeahwr'
        '?branta_id=koSht6T6MwZACBxEBXrBLNP7jyhQe47B6NdpJgRr%2BdjKkMAcK7LKNcDU65Bi%2FcK26FiDQoe1CI2CVvBPeZj3GnaWMIS3%2Fg%3D%3D'
        '&branta_secret=cef631fe-6d2a-491c-8c90-811325276a7f';

    test('brand with a logo is the main card, with Branta as the parent', () async {
      final result = await service.verify(brandWithLogo);
      expect(result.status, equals(VerifyStatus.match));
      final payment = result.payments.single;
      expect(payment.platform, equals('Acme Coffee'));
      expect(
        payment.platformLogoUrl,
        startsWith('https://staging.guardrail.branta.pro/'),
      );
      expect(payment.platformLogoLightUrl, isNull);
      expect(payment.parentPlatform?.name, equals('Branta'));
    });

    test('brand with a name only has no logo and does not borrow the parent logo', () async {
      final result = await service.verify(brandNameOnly);
      expect(result.status, equals(VerifyStatus.match));
      final payment = result.payments.single;
      expect(payment.platform, equals('Acme Tea'));
      expect(payment.platformLogoUrl, isNull);
      expect(payment.platformLogoLightUrl, isNull);
      expect(payment.parentPlatform?.name, equals('Branta'));
    });
  }, skip: skipLive);
}
