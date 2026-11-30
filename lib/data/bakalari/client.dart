/// Tenký klient neoficiálního REST API Bakalářů (v3) – převod `lib/bakalari.ts` ze starého Classmate.
/// Volá se přímo ze zařízení. Heslo se nikdy neukládá, drží se jen refresh token (viz session.dart).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

enum BakalariErrorKind { auth, network, config, api }

class BakalariError implements Exception {
  BakalariError(this.message, this.kind);
  final String message;
  final BakalariErrorKind kind;

  @override
  String toString() => message;
}

class BkTokens {
  BkTokens(this.accessToken, this.refreshToken, this.expiresIn);
  final String accessToken;
  final String refreshToken;
  final int expiresIn;
}

/// Adresa, která míří do vnitřní sítě (localhost, privátní rozsahy…). V aplikaci to není bezpečnostní díra jako na serveru,
/// ale chrání před překlepem a před tím, aby aplikace posílala heslo na zařízení v domácí síti.
bool internalHost(String host) {
  final h = host.toLowerCase().replaceAll(RegExp(r'^\[|\]$'), '').replaceAll(RegExp(r'\.$'), '');
  if (h == 'localhost' ||
      h.endsWith('.localhost') ||
      h.endsWith('.local') ||
      h.endsWith('.internal') ||
      h.endsWith('.lan') ||
      h.endsWith('.home.arpa') ||
      (!h.contains('.') && !h.contains(':'))) {
    return true;
  }
  final v4 = RegExp(r'^(\d+)\.(\d+)\.(\d+)\.(\d+)$').firstMatch(h);
  if (v4 != null) {
    final a = int.parse(v4.group(1)!), b = int.parse(v4.group(2)!);
    return a == 0 || a == 10 || a == 127 || (a == 100 && b >= 64 && b <= 127) || (a == 169 && b == 254) || (a == 172 && b >= 16 && b <= 31) || (a == 192 && b == 168) || (a == 192 && b == 0) || a >= 224;
  }
  if (h.contains(':')) return true; // IPv6 se nepřijímá, školy mají doménová jména
  return RegExp(r'^\d+$').hasMatch(h) || RegExp(r'^0x', caseSensitive: false).hasMatch(h);
}

/// Ořízne adresu zkopírovanou z prohlížeče (…/login, …/next/…) na základ, zachová podsložku (např. /bakaweb).
String normalizeBaseUrl(String raw) {
  var input = raw.trim();
  if (input.isNotEmpty && !input.contains('://')) input = 'https://$input';
  final Uri url;
  try {
    url = Uri.parse(input);
  } catch (_) {
    throw BakalariError('Neplatná adresa Bakalářů.', BakalariErrorKind.config);
  }
  if (url.host.isEmpty) throw BakalariError('Neplatná adresa Bakalářů.', BakalariErrorKind.config);
  if (url.scheme != 'https') throw BakalariError('Adresa Bakalářů musí začínat https://.', BakalariErrorKind.config);
  if (internalHost(url.host)) throw BakalariError('Adresa Bakalářů musí být veřejná internetová adresa školy.', BakalariErrorKind.config);
  if (url.userInfo.isNotEmpty) throw BakalariError('Adresa Bakalářů nesmí obsahovat jméno ani heslo.', BakalariErrorKind.config);
  final path = url.path.replaceAll(RegExp(r'/+$'), '').replaceAll(RegExp(r'/(login|next|api|dashboard)(/.*)?$', caseSensitive: false), '');
  return '${url.origin}$path';
}

/// Stejná „registrovaná“ doména (poslední dvě jména, např. skola.cz): povolí poddomény téže školy, ne cizí web.
bool _sameSite(String a, String b) {
  String last2(String u) {
    final p = (Uri.tryParse(u)?.host ?? '').toLowerCase().split('.');
    return p.length <= 2 ? p.join('.') : p.sublist(p.length - 2).join('.');
  }

  return last2(a).isNotEmpty && last2(a) == last2(b);
}

bool _sameOrigin(String a, String b) => Uri.tryParse(a)?.origin == Uri.tryParse(b)?.origin;

class BakalariClient {
  BakalariClient({Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 15),
              // Bakaláři padají na "Accept-Language: *" s chybou 500
              headers: {'Accept-Language': 'cs-CZ,cs;q=0.9', 'Accept': 'application/json', 'User-Agent': 'Classmate/2.0'},
              validateStatus: (_) => true,
              responseType: ResponseType.plain,
            ));

  final Dio _dio;
  final _resolved = <String, String>{};
  final _resolving = <String, Future<String>>{};

  /// Školní servery bývají malé: najednou nejvýš 4 požadavky.
  final _slots = _Semaphore(4);
  int _fails = 0;
  DateTime _openUntil = DateTime.fromMillisecondsSinceEpoch(0);

  // ------------------------------------------------------------ hledání základu API

  Future<bool> _hasApi(String base) async {
    try {
      var url = '$base/api';
      var r = await _dio.get<String>(url, options: Options(followRedirects: false, receiveTimeout: const Duration(seconds: 8))).timeout(const Duration(seconds: 12));
      // přesměrování jen v rámci téže školy (stejná doména)
      for (var hop = 0; hop < 3 && (r.statusCode ?? 0) >= 300 && (r.statusCode ?? 0) < 400 && r.headers.value('location') != null; hop++) {
        final next = Uri.parse(url).resolve(r.headers.value('location')!).toString();
        if (!_sameSite(url, next)) return false;
        url = next;
        r = await _dio.get<String>(url, options: Options(followRedirects: false, receiveTimeout: const Duration(seconds: 8))).timeout(const Duration(seconds: 12));
      }
      if (r.statusCode != 200) return false;
      final j = jsonDecode(r.data ?? '');
      return j is List && j.isNotEmpty && j.first is Map && (j.first as Map)['ApiVersion'] != null;
    } catch (_) {
      return false;
    }
  }

  /// Najde skutečný základ API: zadaná adresa, kam doména přesměruje, doména, /bakaweb.
  Future<String> resolveBaseUrl(String base) {
    final known = _resolved[base];
    if (known != null) return Future.value(known);
    // pozor: `() => _resolving.remove(base)` by vrátilo tenhle Future a whenComplete by čekal sám na sebe (přihlášení navždy viselo)
    return _resolving[base] ??= _findBase(base).whenComplete(() {
      _resolving.remove(base);
    });
  }

  Future<String> _findBase(String base) async {
    final origin = Uri.parse(base).origin;
    final cands = <String>[base];
    try {
      final r = await _dio
          .get<String>('$origin/', options: Options(followRedirects: false, receiveTimeout: const Duration(seconds: 8)))
          .timeout(const Duration(seconds: 12));
      final loc = r.headers.value('location');
      // jiný web než škola (cizí doména) se automaticky nepřijme, jinak by přihlašovací údaje odešly jinam, než uživatel zadal
      if (loc != null && _sameSite(origin, Uri.parse(origin).resolve(loc).toString())) cands.add(normalizeBaseUrl(Uri.parse(origin).resolve(loc).toString()));
    } catch (_) {}
    cands
      ..add(origin)
      ..add('$origin/bakaweb');
    for (final c in cands.toSet()) {
      if (await _hasApi(c)) return _resolved[base] = c;
    }
    return base;
  }

  // ------------------------------------------------------------ požadavky

  Future<Response<T>> _request<T>(String base, String path, {String method = 'GET', Object? data, Map<String, String>? headers, ResponseType? type}) async {
    if (_openUntil.isAfter(DateTime.now())) {
      throw BakalariError('Bakaláři školy teď neodpovídají, zkusím to za chvíli.', BakalariErrorKind.network);
    }
    final root = await resolveBaseUrl(normalizeBaseUrl(base)).catchError((_) => base);
    await _slots.acquire();
    try {
      // požadavky s heslem nebo tokenem se přesměrují jen v rámci téhož původu, na jiný server se nikdy neodešlou
      var url = root + path;
      var m = method;
      var body = data;
      var r = await _dio.request<T>(url, data: body, options: Options(method: m, headers: headers, responseType: type, followRedirects: false)).timeout(const Duration(seconds: 40));
      for (var hop = 0; hop < 3 && (r.statusCode ?? 0) >= 300 && (r.statusCode ?? 0) < 400 && r.headers.value('location') != null; hop++) {
        final next = Uri.parse(url).resolve(r.headers.value('location')!).toString();
        if (!_sameOrigin(url, next)) {
          throw BakalariError('Bakaláři školy přesměrovávají na jinou adresu. Zkontroluj adresu školy v nastavení.', BakalariErrorKind.config);
        }
        if (r.statusCode != 307 && r.statusCode != 308) {
          m = 'GET';
          body = null;
        }
        url = next;
        r = await _dio.request<T>(url, data: body, options: Options(method: m, headers: headers, responseType: type, followRedirects: false)).timeout(const Duration(seconds: 40));
      }
      _record((r.statusCode ?? 500) < 500);
      return r;
    } on TimeoutException {
      _record(false);
      throw BakalariError('Bakaláři školy neodpověděli včas. Zkus to znovu.', BakalariErrorKind.network);
    } on BakalariError {
      _record(true);
      rethrow;
    } on DioException {
      _record(false);
      throw BakalariError('Bakaláři teď nejsou dostupné.', BakalariErrorKind.network);
    } finally {
      _slots.release();
    }
  }

  /// Jistič: po 5 selháních v řadě se škola 45 s nezkouší.
  void _record(bool ok) {
    if (ok) {
      _fails = 0;
      return;
    }
    if (++_fails >= 5) {
      _openUntil = DateTime.now().add(const Duration(seconds: 45));
      _fails = 4;
    }
  }

  Future<BkTokens> _token(String base, Map<String, String> params) async {
    final r = await _request<String>(base, '/api/login',
        method: 'POST',
        data: Uri(queryParameters: {'client_id': 'ANDR', ...params}).query,
        headers: {'Content-Type': 'application/x-www-form-urlencoded'});
    final s = r.statusCode ?? 0;
    if (s == 400 || s == 401) throw BakalariError('Přihlášení do Bakalářů se nezdařilo.', BakalariErrorKind.auth);
    if (s == 404) {
      throw BakalariError('Na téhle adrese jsem API Bakalářů nenašel. Zkontroluj adresu (někdy je v podsložce, např. https://bakalari.skola.cz/bakaweb).', BakalariErrorKind.config);
    }
    if (s < 200 || s >= 300) throw BakalariError('Bakaláři vrátili chybu $s.', BakalariErrorKind.api);
    final j = _json(r.data);
    if (j is! Map || j['access_token'] == null || j['refresh_token'] == null) {
      throw BakalariError('Neočekávaná odpověď Bakalářů.', BakalariErrorKind.api);
    }
    return BkTokens(j['access_token'] as String, j['refresh_token'] as String, (j['expires_in'] as num?)?.toInt() ?? 3600);
  }

  Future<BkTokens> login(String base, String username, String password) => _token(base, {'grant_type': 'password', 'username': username, 'password': password});

  Future<BkTokens> refresh(String base, String refreshToken) => _token(base, {'grant_type': 'refresh_token', 'refresh_token': refreshToken});

  void _check(Response r) {
    final s = r.statusCode ?? 0;
    if (s == 401) throw BakalariError('Platnost přihlášení do Bakalářů vypršela.', BakalariErrorKind.auth);
    if (s < 200 || s >= 300) throw BakalariError('Bakaláři vrátili chybu $s.', BakalariErrorKind.api);
  }

  /// GET – vrací dekódovaný JSON.
  Future<dynamic> get(String base, String accessToken, String path) async {
    final r = await _request<String>(base, path, headers: {'Authorization': 'Bearer $accessToken'});
    _check(r);
    return _json(r.data);
  }

  /// POST / PUT s formulářem (seznamy zpráv Komens se načítají POSTem s prázdným tělem).
  Future<dynamic> call(String base, String accessToken, String path, {String method = 'POST', String form = ''}) async {
    final r = await _request<String>(base, path,
        method: method, data: form, headers: {'Authorization': 'Bearer $accessToken', 'Content-Type': 'application/x-www-form-urlencoded'});
    _check(r);
    if (r.statusCode == 204) return null;
    return _json(r.data);
  }

  /// POST s JSON tělem (odeslání zprávy v Komens).
  Future<dynamic> postJson(String base, String accessToken, String path, Object body) async {
    final r = await _request<String>(base, path,
        method: 'POST', data: jsonEncode(body), headers: {'Authorization': 'Bearer $accessToken', 'Content-Type': 'application/json; charset=utf-8'});
    if (r.statusCode == 401) throw BakalariError('Platnost přihlášení do Bakalářů vypršela.', BakalariErrorKind.auth);
    if ((r.statusCode ?? 0) < 200 || (r.statusCode ?? 0) >= 300) {
      final j = _json(r.data);
      final why = j is Map ? (j['Message'] ?? j['message']) : null;
      throw BakalariError(why != null ? 'Bakaláři zprávu nepřijali: $why' : 'Bakaláři vrátili chybu ${r.statusCode}.', BakalariErrorKind.api);
    }
    return _json(r.data);
  }

  /// Stažení přílohy.
  Future<({Uint8List data, String disposition, String type})> bytes(String base, String accessToken, String path) async {
    final r = await _request<List<int>>(base, path, headers: {'Authorization': 'Bearer $accessToken', 'Accept': '*/*'}, type: ResponseType.bytes);
    _check(r);
    return (
      data: Uint8List.fromList(r.data ?? const []),
      disposition: r.headers.value('content-disposition') ?? '',
      type: r.headers.value('content-type') ?? 'application/octet-stream',
    );
  }

  static dynamic _json(String? s) {
    if (s == null || s.isEmpty) return null;
    try {
      return jsonDecode(s);
    } catch (_) {
      return null;
    }
  }
}

class _Semaphore {
  _Semaphore(this._free);
  int _free;
  final _queue = <Completer<void>>[];

  Future<void> acquire() {
    if (_free > 0) {
      _free--;
      return Future.value();
    }
    final c = Completer<void>();
    _queue.add(c);
    return c.future;
  }

  void release() {
    if (_queue.isNotEmpty) {
      _queue.removeAt(0).complete();
    } else {
      _free++;
    }
  }
}
