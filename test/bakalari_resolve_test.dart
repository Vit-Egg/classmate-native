import 'dart:convert';
import 'dart:typed_data';

import 'package:classmate/data/bakalari/client.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Falešný školní server: kořen přesměruje na /bakaweb/login, API je v /bakaweb.
class _School implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    final p = o.uri.path;
    ResponseBody json(Object j, [int s = 200]) => ResponseBody.fromString(jsonEncode(j), s, headers: {'content-type': ['application/json']});
    if (p == '/') return ResponseBody.fromString('', 302, headers: {'location': ['/bakaweb/login']});
    if (p == '/bakaweb/api') return json([{'ApiVersion': '3.52.1', 'BaseUrl': 'api/3'}]);
    if (p == '/bakaweb/api/login') {
      final form = Uri.splitQueryString(await utf8.decodeStream(body!));
      if (form['password'] == 'dobre') return json({'access_token': 'a', 'refresh_token': 'r', 'expires_in': 3600});
      return json({'error': 'invalid_grant'}, 400);
    }
    return ResponseBody.fromString('nenalezeno', 404);
  }

  @override
  void close({bool force = false}) {}
}

BakalariClient _client() => BakalariClient(dio: Dio(BaseOptions(validateStatus: (_) => true, responseType: ResponseType.plain))..httpClientAdapter = _School());

void main() {
  test('hledání adresy API skončí (dřív whenComplete čekal sám na sebe a přihlášení viselo)', () async {
    final c = _client();
    expect(await c.resolveBaseUrl('https://bakalari.skola.cz').timeout(const Duration(seconds: 5)), 'https://bakalari.skola.cz/bakaweb');
    // podruhé z paměti
    expect(await c.resolveBaseUrl('https://bakalari.skola.cz').timeout(const Duration(seconds: 1)), 'https://bakalari.skola.cz/bakaweb');
  });

  test('přihlášení vrátí tokeny, špatné heslo srozumitelnou chybu', () async {
    final c = _client();
    final base = await c.resolveBaseUrl('https://bakalari.skola.cz');
    final t = await c.login(base, 'zak', 'dobre').timeout(const Duration(seconds: 5));
    expect(t.refreshToken, 'r');
    await expectLater(c.login(base, 'zak', 'spatne').timeout(const Duration(seconds: 5)),
        throwsA(isA<BakalariError>().having((e) => e.kind, 'kind', BakalariErrorKind.auth)));
  });
}
