import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'client.dart';
import 'models.dart';
import 'normalize.dart';

/// Přihlášení k Bakalářům v tomhle zařízení.
/// Heslo se použije jen jednou při přihlášení a nikam se neukládá; refresh token je v DPAPI (Windows) / Keystore (Android).
class BakalariSession {
  BakalariSession(this.client, {FlutterSecureStorage? storage}) : _storage = storage ?? const FlutterSecureStorage();

  final BakalariClient client;
  final FlutterSecureStorage _storage;

  static const _kUrl = 'bk.url';
  static const _kRefresh = 'bk.refresh';
  static const _kUser = 'bk.user';

  String? baseUrl;
  BkUser? user;
  String? _access;
  DateTime _accessExp = DateTime.fromMillisecondsSinceEpoch(0);
  Future<String>? _refreshing;
  int _authFails = 0;
  DateTime? _authFailSince;

  /// Volá se, když propojení definitivně vypršelo (UI nabídne nové přihlášení).
  void Function()? onDisconnected;

  bool get connected => baseUrl != null;

  Future<void> load() async {
    baseUrl = await _storage.read(key: _kUrl);
    final u = await _storage.read(key: _kUser);
    if (u != null) {
      try {
        final j = jsonDecode(u) as Map<String, dynamic>;
        user = BkUser(fullName: j['fullName'] ?? '', classAbbrev: j['class'] ?? '', schoolName: j['school'] ?? '', userType: j['type'] ?? '');
      } catch (_) {}
    }
    if (baseUrl != null && await _storage.read(key: _kRefresh) == null) baseUrl = null;
  }

  /// Přihlášení jménem a heslem. Vrátí údaje o žákovi z /api/3/user.
  Future<BkUser> login(String rawUrl, String username, String password) async {
    final url = normalizeBaseUrl(rawUrl);
    final base = await client.resolveBaseUrl(url);
    final t = await client.login(base, username.trim(), password);
    // nejdřív se ověří profil; dosavadní propojení zůstane platné, dokud se nové celé nepotvrdí
    final me = normalizeUser((await client.get(base, t.accessToken, '/api/3/user') as Map).cast<String, dynamic>());
    _remember(t);
    await _storage.write(key: _kRefresh, value: t.refreshToken);
    await _storage.write(key: _kUrl, value: base);
    baseUrl = base;
    user = me;
    await _storage.write(key: _kUser, value: jsonEncode({'fullName': me.fullName, 'class': me.classAbbrev, 'school': me.schoolName, 'type': me.userType}));
    _authFails = 0;
    return me;
  }

  Future<void> logout() async {
    baseUrl = null;
    user = null;
    _access = null;
    await _storage.delete(key: _kRefresh);
    await _storage.delete(key: _kUrl);
    await _storage.delete(key: _kUser);
  }

  void _remember(BkTokens t) {
    _access = t.accessToken;
    _accessExp = DateTime.now().add(Duration(seconds: t.expiresIn - 60));
  }

  /// Platný přístupový token. Refresh token se po každém použití mění, proto obnova běží jen jednou naráz.
  Future<String> accessToken() {
    if (_access != null && _accessExp.isAfter(DateTime.now())) return Future.value(_access!);
    return _refreshing ??= _refresh().whenComplete(() {
      _refreshing = null;
    });
  }

  Future<String> _refresh() async {
    final base = baseUrl;
    final rt = await _storage.read(key: _kRefresh);
    if (base == null || rt == null) throw BakalariError('Bakaláři nejsou připojeny.', BakalariErrorKind.config);
    try {
      final t = await client.refresh(base, rt);
      await _storage.write(key: _kRefresh, value: t.refreshToken);
      _remember(t);
      _authFails = 0;
      _authFailSince = null;
      return t.accessToken;
    } on BakalariError catch (e) {
      if (e.kind != BakalariErrorKind.auth) rethrow;
      // jedno odmítnutí ještě neznamená konec propojení (výpadek Bakalářů); odpojí se až po opakovaných odmítnutích za 20 minut
      _authFailSince ??= DateTime.now();
      if (++_authFails >= 3 && DateTime.now().difference(_authFailSince!) >= const Duration(minutes: 20)) {
        await logout();
        onDisconnected?.call();
        rethrow;
      }
      throw BakalariError('Bakaláři teď přihlášení neověřily, zkusím to znovu.', BakalariErrorKind.network);
    }
  }

  /// GET s automatickou obnovou tokenu; při 401 se jednou zkusí znovu s novým tokenem.
  Future<dynamic> get(String path) => _withToken((t) => client.get(baseUrl!, t, path));

  Future<dynamic> call(String path, {String method = 'POST', String form = ''}) => _withToken((t) => client.call(baseUrl!, t, path, method: method, form: form));

  Future<dynamic> postJson(String path, Object body) => _withToken((t) => client.postJson(baseUrl!, t, path, body));

  Future<T> _withToken<T>(Future<T> Function(String token) fn) async {
    if (baseUrl == null) throw BakalariError('Bakaláři nejsou připojeny.', BakalariErrorKind.config);
    try {
      return await fn(await accessToken());
    } on BakalariError catch (e) {
      if (e.kind != BakalariErrorKind.auth) rethrow;
      _access = null;
      return fn(await accessToken());
    }
  }
}
