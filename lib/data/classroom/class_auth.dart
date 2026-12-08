/// Přihlášení ke třídě v prohlížeči (OAuth 2.1 + PKCE, stejný autorizační server jako pro MCP na serveru třídy).
/// Aplikace se zaregistruje (dynamická registrace), otevře přihlašovací stránku třídy v prohlížeči a na chvíli
/// poslouchá na 127.0.0.1, kam ji prohlížeč po schválení vrátí s kódem. Kód vymění za přístupový a obnovovací token.
/// Obnovovací token je v DPAPI / Keystore; heslo aplikace nikdy nevidí.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'class_client.dart' show ClassError, ClassUser;

class ClassClient {
  ClassClient({FlutterSecureStorage? storage, Dio? dio})
      : _storage = storage ?? const FlutterSecureStorage(),
        _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 20),
              validateStatus: (_) => true,
              responseType: ResponseType.plain,
              headers: {'Accept': 'application/json', 'User-Agent': 'Classmate-native/2.0'},
            ));

  final FlutterSecureStorage _storage;
  final Dio _dio;
  String? baseUrl;
  String? _access;
  String? _refresh;
  String? _clientId;
  DateTime _accessExp = DateTime.fromMillisecondsSinceEpoch(0);
  ClassUser? user;
  Future<void>? _refreshing;

  static const _kUrl = 'class.url', _kRefresh = 'class.refresh', _kClient = 'class.client', _kUser = 'class.user';

  bool get connected => baseUrl != null && _refresh != null && _clientId != null;

  Future<void> load() async {
    baseUrl = await _storage.read(key: _kUrl);
    // uložená stará adresa třídy → nová (přihlášení i tokeny platí dál, server je stejný)
    if (baseUrl != null && moved(baseUrl!) != baseUrl) {
      baseUrl = moved(baseUrl!);
      await _storage.write(key: _kUrl, value: baseUrl);
    }
    _refresh = await _storage.read(key: _kRefresh);
    _clientId = await _storage.read(key: _kClient);
    final u = await _storage.read(key: _kUser);
    if (u != null) {
      try {
        user = ClassUser.fromJson(jsonDecode(u) as Map);
      } catch (_) {}
    }
  }

  static String normalizeUrl(String raw) {
    var s = raw.trim();
    if (s.isEmpty) throw ClassError('Napiš adresu Classmate třídy.');
    if (!s.contains('://')) s = 'https://$s';
    final u = Uri.tryParse(s);
    if (u == null || u.host.isEmpty) throw ClassError('Neplatná adresa.');
    if (u.scheme != 'https' && u.host != 'localhost' && u.host != '127.0.0.1') throw ClassError('Adresa musí začínat https://.');
    return moved(u.origin);
  }

  /// Staré adresy stejného serveru třídy a adresa veřejného webu vedou na app.classmate.buzz.
  static String moved(String origin) => switch (origin) {
        'https://classmate.cz' || 'https://www.classmate.cz' || 'https://app.classmate.cz' || 'https://classmate.buzz' || 'https://www.classmate.buzz' => 'https://app.classmate.buzz',
        _ => origin,
      };

  static String _rand(int bytes) {
    final r = Random.secure();
    return base64UrlEncode(List.generate(bytes, (_) => r.nextInt(256))).replaceAll('=', '');
  }

  /// PKCE: code_challenge = BASE64URL(SHA-256(verifier)) bez „=“.
  static String pkceChallenge(String verifier) => base64UrlEncode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');

  Future<dynamic> _http(String method, String url, {Map<String, dynamic>? body, bool form = false, Map<String, String>? headers}) async {
    final Response<String> r;
    try {
      r = await _dio.request<String>(url,
          data: body == null ? null : (form ? Uri(queryParameters: body.map((k, v) => MapEntry(k, '$v'))).query : jsonEncode(body)),
          options: Options(method: method, contentType: body == null ? null : (form ? 'application/x-www-form-urlencoded' : 'application/json'), headers: headers));
    } on DioException {
      throw ClassError('Server třídy teď není dostupný.', code: 'network');
    }
    dynamic j;
    try {
      j = r.data == null || r.data!.isEmpty ? null : jsonDecode(r.data!);
    } catch (_) {}
    final s = r.statusCode ?? 0;
    if (s < 200 || s >= 300) {
      if (j is Map && j['error'] is String) throw ClassError('${j['error_description'] ?? j['error']}', code: '${j['error']}', status: s);
      final e = j is Map && j['error'] is Map ? j['error'] as Map : const {};
      throw ClassError('${e['message'] ?? 'Server třídy vrátil chybu $s.'}', code: '${e['code'] ?? 'error'}', status: s);
    }
    return j;
  }

  /// Otevře přihlášení v prohlížeči a počká na návrat (nejvýš 10 minut).
  Future<ClassUser> loginInBrowser(String url, Future<bool> Function(Uri) openBrowser) async {
    final base = normalizeUrl(url);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    try {
      final redirect = 'http://127.0.0.1:${server.port}/classmate-login';
      final reg = await _http('POST', '$base/oauth/register', body: {
        'client_name': Platform.isAndroid ? 'Classmate pro Android' : 'Classmate pro Windows',
        'redirect_uris': [redirect],
        'grant_types': ['authorization_code', 'refresh_token'],
        'token_endpoint_auth_method': 'none',
      });
      final clientId = '${(reg as Map)['client_id']}';
      final verifier = _rand(48);
      final state = _rand(16);
      final auth = Uri.parse('$base/oauth/authorize').replace(queryParameters: {
        'response_type': 'code',
        'client_id': clientId,
        'redirect_uri': redirect,
        'code_challenge': pkceChallenge(verifier),
        'code_challenge_method': 'S256',
        'state': state,
        'scope': 'classmate',
      });
      if (!await openBrowser(auth)) throw ClassError('Nepodařilo se otevřít prohlížeč.');

      String? code;
      String? err;
      await for (final req in server.timeout(const Duration(minutes: 10), onTimeout: (sink) => sink.close())) {
        if (req.uri.path != '/classmate-login') {
          req.response.statusCode = 404;
          await req.response.close();
          continue;
        }
        final q = req.uri.queryParameters;
        if (q['state'] != state) {
          // cizí nebo neplatný návrat: odmítne se a čeká se dál na ten správný (do časového limitu)
          req.response
            ..statusCode = 400
            ..headers.contentType = ContentType.text
            ..write('Neplatný požadavek.');
          await req.response.close();
          continue;
        }
        if (q['error'] != null) {
          err = q['error'] == 'access_denied' ? 'Přihlášení jsi v prohlížeči zamítl(a).' : 'Přihlášení se nepovedlo (${q['error']}).';
        } else if (q['code'] == null || !RegExp(r'^[A-Za-z0-9._~-]{8,512}$').hasMatch(q['code']!)) {
          err = 'Přihlášení se nepovedlo (server nevrátil platný kód).';
        } else {
          code = q['code'];
        }
        final ok = err == null;
        final shown = (err ?? '').replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.html
          ..write('<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Classmate</title>'
              '<body style="font-family:system-ui;background:#0f1013;color:#f1f2f4;display:grid;place-items:center;height:100vh;margin:0">'
              '<div style="text-align:center;padding:20px"><h1 style="font-size:28px">${ok ? 'Přihlášeno ✓' : 'Nepovedlo se'}</h1>'
              '<p style="color:#8d939c">${ok ? 'Můžeš zavřít tuhle stránku a vrátit se do aplikace Classmate.' : shown}</p></div>');
        await req.response.close();
        break;
      }
      if (err != null) throw ClassError(err);
      if (code == null) throw ClassError('Přihlášení vypršelo. Zkus to znovu.');

      final t = await _http('POST', '$base/oauth/token', form: true, body: {
        'grant_type': 'authorization_code',
        'code': code,
        'code_verifier': verifier,
        'client_id': clientId,
        'redirect_uri': redirect,
      });
      baseUrl = base;
      _clientId = clientId;
      await _storeTokens(t);
      await _storage.write(key: _kUrl, value: base);
      await _storage.write(key: _kClient, value: clientId);
      final me = await get('/auth/me');
      user = ClassUser.fromJson(me is Map && me['user'] is Map ? me['user'] as Map : const {});
      await _storage.write(key: _kUser, value: jsonEncode(user!.toJson()));
      return user!;
    } finally {
      await server.close(force: true);
    }
  }

  Future<void> _storeTokens(dynamic t) async {
    if (t is! Map || t['access_token'] == null || t['refresh_token'] == null) throw ClassError('Neočekávaná odpověď serveru třídy.');
    _access = '${t['access_token']}';
    _refresh = '${t['refresh_token']}';
    _accessExp = DateTime.now().add(Duration(seconds: ((t['expires_in'] as num?)?.toInt() ?? 3600) - 60));
    await _storage.write(key: _kRefresh, value: _refresh);
  }

  /// Platný přístupový token; obnovovací token se při obnově mění, proto běží jen jedna obnova naráz.
  Future<void> _ensureAccess({bool force = false}) {
    if (!force && _access != null && _accessExp.isAfter(DateTime.now())) return Future.value();
    return _refreshing ??= () async {
      try {
        if (!connected) throw ClassError('Třída není připojená.', status: 401);
        final t = await _http('POST', '$baseUrl/oauth/token', form: true, body: {'grant_type': 'refresh_token', 'refresh_token': _refresh!, 'client_id': _clientId!});
        await _storeTokens(t);
      } on ClassError catch (e) {
        if (e.status == 400 || e.status == 401) throw ClassError('Přihlášení ke třídě vypršelo, připoj se znovu v Nastavení.', status: 401);
        rethrow;
      } finally {
        _refreshing = null;
      }
    }();
  }

  Future<dynamic> _send(String method, String path, {Map<String, dynamic>? body}) async {
    if (baseUrl == null) throw ClassError('Třída není připojená.');
    await _ensureAccess();
    try {
      return await _http(method, '$baseUrl/api/v1$path', body: body, headers: {'Authorization': 'Bearer $_access'});
    } on ClassError catch (e) {
      if (!e.auth) rethrow;
      await _ensureAccess(force: true);
      return _http(method, '$baseUrl/api/v1$path', body: body, headers: {'Authorization': 'Bearer $_access'});
    }
  }

  Future<dynamic> get(String path) => _send('GET', path);
  Future<dynamic> post(String path, [Map<String, dynamic>? body]) => _send('POST', path, body: body ?? const {});
  Future<dynamic> put(String path, [Map<String, dynamic>? body]) => _send('PUT', path, body: body ?? const {});
  Future<dynamic> patch(String path, [Map<String, dynamic>? body]) => _send('PATCH', path, body: body ?? const {});

  /// Nahraje obrázek do poznámky na serveru; vrátí adresu pro dokument (/poznamky/<id>/obrazek/<iid>).
  Future<String> uploadImage(int noteId, List<int> bytes) async {
    if (baseUrl == null) throw ClassError('Třída není připojená.');
    Future<String> once() async {
      await _ensureAccess();
      final Response<String> r;
      try {
        r = await _dio.post<String>('$baseUrl/api/v1/notes/$noteId/images',
            data: Stream.value(bytes), options: Options(headers: {'Authorization': 'Bearer $_access', 'Content-Type': 'application/octet-stream', 'Content-Length': bytes.length}));
      } on DioException {
        throw ClassError('Server třídy teď není dostupný.', code: 'network');
      }
      final s = r.statusCode ?? 0;
      dynamic j;
      try {
        j = jsonDecode(r.data ?? '');
      } catch (_) {}
      if (s < 200 || s >= 300) {
        final e = j is Map && j['error'] is Map ? j['error'] as Map : const {};
        throw ClassError('${e['message'] ?? 'Obrázek se nenahrál ($s).'}', status: s);
      }
      return '${(j as Map)['src']}';
    }

    try {
      return await once();
    } on ClassError catch (e) {
      if (!e.auth) rethrow;
      await _ensureAccess(force: true);
      return once();
    }
  }

  /// Stáhne obrázek poznámky podle adresy z dokumentu (/poznamky/<id>/obrazek/<iid>).
  Future<List<int>> downloadImage(String src) async {
    final m = RegExp(r'^/poznamky/(\d+)/obrazek/(\d+)$').firstMatch(src);
    if (baseUrl == null || m == null) throw ClassError('Neplatný obrázek.');
    await _ensureAccess();
    final Response<List<int>> r;
    try {
      r = await _dio.get<List<int>>('$baseUrl/api/v1/notes/${m.group(1)}/images/${m.group(2)}',
          options: Options(responseType: ResponseType.bytes, headers: {'Authorization': 'Bearer $_access', 'Accept': '*/*'}));
    } on DioException {
      throw ClassError('Server třídy teď není dostupný.', code: 'network');
    }
    if ((r.statusCode ?? 0) != 200) throw ClassError('Obrázek se nestáhl (${r.statusCode}).', status: r.statusCode ?? 0);
    return r.data ?? const [];
  }
  Future<dynamic> delete(String path) => _send('DELETE', path);

  Future<void> logout() async {
    try {
      if (baseUrl != null && _refresh != null) await _http('POST', '$baseUrl/oauth/revoke', form: true, body: {'token': _refresh!, 'client_id': _clientId ?? ''});
    } catch (_) {}
    baseUrl = null;
    _access = null;
    _refresh = null;
    _clientId = null;
    user = null;
    for (final k in [_kUrl, _kRefresh, _kClient, _kUser]) {
      await _storage.delete(key: k);
    }
  }
}
