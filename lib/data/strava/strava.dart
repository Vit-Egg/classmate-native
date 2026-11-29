/// Strava.cz (školní obědy) přes interní JSON API app.strava.cz – převod `lib/strava.ts` ze starého Classmate.
/// API není oficiální. Strava.cz nemá obnovovací token, proto je heslo v zabezpečeném úložišti zařízení
/// (DPAPI / Keystore) a před načtením se aplikace přihlásí znovu. Jídelníček jde i bez přihlášení (jen číslo jídelny).
/// Server odmítá hlavičku application/json (chyba 555), JSON se posílá jako text/plain.
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../bakalari/providers.dart' show cacheStoreProvider;
import '../cache_store.dart';

enum StravaErrorKind { auth, network, api }

class StravaError implements Exception {
  StravaError(this.message, [this.kind = StravaErrorKind.api]);
  final String message;
  final StravaErrorKind kind;

  @override
  String toString() => message;
}

class Meal {
  const Meal({
    required this.id,
    required this.date,
    required this.soup,
    required this.label,
    required this.name,
    required this.price,
    required this.ordered,
    required this.canOrder,
    required this.canCancel,
    required this.allergens,
    required this.deadline,
  });
  final int id;
  final String date;
  final bool soup;
  final String label;
  final String name;
  final double price;
  final bool ordered;
  final bool canOrder;
  final bool canCancel;
  final List<String> allergens;
  final String deadline;

  Meal readOnly() => Meal(id: id, date: date, soup: soup, label: label, name: name, price: price, ordered: false, canOrder: false, canCancel: false, allergens: allergens, deadline: deadline);
}

class LunchDay {
  LunchDay(this.date);
  final String date;
  bool closed = false;
  final meals = <Meal>[];
}

/// Polévka nebo oběd (ne snídaně, svačina ani večeře) – pro stručný přehled na Dnes.
bool isLunch(Meal m) => m.soup || RegExp('ob[eě]d', caseSensitive: false).hasMatch(m.label);

/// Datum z API (2026-10-26 nebo 26.10.2026) → YYYY-MM-DD.
String _isoDate(dynamic v) {
  final s = v?.toString() ?? '';
  final iso = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
  if (iso != null) return '${iso[1]}-${iso[2]}-${iso[3]}';
  final cz = RegExp(r'^(\d{1,2})\.\s*(\d{1,2})\.\s*(\d{4})').firstMatch(s);
  return cz == null ? '' : '${cz[3]}-${cz[2]!.padLeft(2, '0')}-${cz[1]!.padLeft(2, '0')}';
}

double _num(dynamic v) => double.tryParse((v?.toString() ?? '').replaceAll(',', '.')) ?? 0;
String _s(dynamic v) => v == null ? '' : v.toString();

/// Jídelníček z odpovědi (klíče table0, table1… se seznamy jídel).
List<LunchDay> parseMenu(dynamic raw) {
  final days = <String, LunchDay>{};
  if (raw is! Map) return const [];
  for (final e in raw.entries) {
    if (!_s(e.key).startsWith('table') || e.value is! List) continue;
    for (final r in e.value as List) {
      if (r is! Map) continue;
      final date = _isoDate(r['datum']);
      if (date.isEmpty) continue;
      final day = days[date] ??= LunchDay(date);
      final omez = r['omezeniObj'] is Map ? r['omezeniObj'] as Map : const {};
      if (_s(omez['den']).trim().toUpperCase() == 'VP') {
        day.closed = true; // jídelna ten den nevaří
        continue;
      }
      final name = _s(r['nazev']).trim();
      final label = _s(r['druh_popis']).trim();
      if (name.isEmpty || name.toLowerCase() == label.toLowerCase() || RegExp(r'^oběd\s*\d*$', caseSensitive: false).hasMatch(name)) continue;
      final allergens = r['alergeny'] is List
          ? [for (final a in r['alergeny'] as List) a is List ? _s(a.length > 1 ? a[1] : a.first) : _s(a)].where((a) => a.isNotEmpty).toList()
          : <String>[];
      final druh = _s(r['druh']);
      day.meals.add(Meal(
        id: int.tryParse(_s(r['veta'])) ?? 0,
        date: date,
        soup: RegExp('^PO', caseSensitive: false).hasMatch(druh) || druh.toUpperCase() == 'P' || r['polevka'] == 'A',
        label: label.isEmpty ? 'Oběd' : label,
        name: name,
        price: _num(r['cena']),
        ordered: _num(r['pocet']) >= 1,
        canOrder: _s(omez['obj']).trim().isEmpty,
        canCancel: _s(omez['zm']).trim().isEmpty,
        allergens: allergens,
        deadline: _s(r['casKonec']),
      ));
    }
  }
  return days.values.toList()..sort((a, b) => a.date.compareTo(b.date));
}

class StravaSession {
  StravaSession({required this.sid, required this.s5url, required this.credit, required this.name, required this.canteenName});
  final String sid;
  final String s5url;
  final double credit;
  final String name;
  final String canteenName;
}

class StravaMenu {
  StravaMenu({required this.days, required this.credit, required this.canteenName, required this.anon, this.raw});
  final List<LunchDay> days;
  final double credit;
  final String canteenName;
  final bool anon;
  final dynamic raw;
}

/// Uložené propojení se Strava.cz.
class StravaAccount {
  const StravaAccount({required this.canteen, this.username = ''});
  final String canteen;
  final String username;
  bool get anon => username.isEmpty;
}

class StravaClient {
  StravaClient({Dio? dio, FlutterSecureStorage? storage, this.base = 'https://app.strava.cz'})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 20),
              validateStatus: (_) => true,
              responseType: ResponseType.plain,
              headers: {'Accept': 'application/json', 'User-Agent': 'Classmate/2.0'},
            )),
        _storage = storage ?? const FlutterSecureStorage();

  final Dio _dio;
  final FlutterSecureStorage _storage;
  final String base;
  StravaSession? _session;
  DateTime _sessionExp = DateTime.fromMillisecondsSinceEpoch(0);

  static const _kCanteen = 'strava.canteen', _kUser = 'strava.user', _kPass = 'strava.pass';
  static final _authRe = RegExp('heslo|jmen|přihl|login|password|user', caseSensitive: false);

  Future<dynamic> call(String endpoint, Map<String, dynamic> payload) async {
    final Response<String> r;
    try {
      r = await _dio.post<String>('$base/api/$endpoint', data: jsonEncode(payload), options: Options(contentType: 'text/plain;charset=UTF-8'));
    } on DioException {
      throw StravaError('Strava.cz teď není dostupná.', StravaErrorKind.network);
    }
    dynamic body;
    try {
      body = jsonDecode(r.data ?? '');
    } catch (_) {}
    if (r.statusCode == 555 || (body is Map && body['state'] == 'error')) {
      final msg = body is Map ? _s(body['message']) : '';
      final auth = _authRe.hasMatch(msg);
      throw StravaError(r.statusCode == 555 && auth ? 'Strava.cz odmítla přihlášení, zkontroluj jméno a heslo.' : (msg.isEmpty ? 'Strava.cz vrátila chybu.' : msg),
          auth ? StravaErrorKind.auth : StravaErrorKind.api);
    }
    if ((r.statusCode ?? 0) < 200 || (r.statusCode ?? 0) >= 300) throw StravaError('Strava.cz vrátila chybu ${r.statusCode}.');
    return body;
  }

  Future<StravaAccount?> account() async {
    final c = await _storage.read(key: _kCanteen);
    if (c == null || c.isEmpty) return null;
    return StravaAccount(canteen: c, username: await _storage.read(key: _kUser) ?? '');
  }

  Future<StravaSession> login(String canteen, String username, String password) async {
    final j = await call('login', {'cislo': canteen, 'jmeno': username, 'heslo': password, 'zustatPrihlasen': true, 'environment': 'W', 'lang': 'CZ'});
    if (j is! Map || j['sid'] == null) throw StravaError('Strava.cz odmítla přihlášení, zkontroluj jméno a heslo.', StravaErrorKind.auth);
    final u = j['uzivatel'] is Map ? j['uzivatel'] as Map : const {};
    return StravaSession(sid: _s(j['sid']), s5url: _s(j['s5url']), credit: _num(u['konto']), name: _s(u['jmeno']), canteenName: _s(u['nazevJidelny']));
  }

  /// Propojí účet: s jménem a heslem se ověří přihlášením, bez nich jen veřejný jídelníček.
  Future<String> connect(String canteen, String username, String password) async {
    canteen = canteen.trim();
    if (!RegExp(r'^\d{1,6}$').hasMatch(canteen)) throw StravaError('Číslo jídelny má jen číslice (najdeš ho na strava.cz u své jídelny).');
    String name;
    if (username.trim().isEmpty) {
      name = (await publicMenu(canteen)).canteenName;
    } else {
      final s = await login(canteen, username.trim(), password);
      _session = s;
      _sessionExp = DateTime.now().add(const Duration(minutes: 10));
      name = s.canteenName;
    }
    await _storage.write(key: _kCanteen, value: canteen);
    await _storage.write(key: _kUser, value: username.trim());
    if (username.trim().isEmpty) {
      await _storage.delete(key: _kPass);
    } else {
      await _storage.write(key: _kPass, value: password);
    }
    return name;
  }

  Future<void> disconnect() async {
    _session = null;
    await _storage.delete(key: _kCanteen);
    await _storage.delete(key: _kUser);
    await _storage.delete(key: _kPass);
  }

  Future<StravaSession> _sessionFor(StravaAccount acc, {bool fresh = false}) async {
    if (!fresh && _session != null && _sessionExp.isAfter(DateTime.now())) return _session!;
    final pass = await _storage.read(key: _kPass);
    if (pass == null) throw StravaError('Strava.cz není propojená.', StravaErrorKind.auth);
    final s = await login(acc.canteen, acc.username, pass);
    _session = s;
    _sessionExp = DateTime.now().add(const Duration(minutes: 10));
    return s;
  }

  /// Veřejný jídelníček bez přihlášení: bez cen, kreditu a objednávek.
  Future<StravaMenu> publicMenu(String canteen) async {
    dynamic raw;
    try {
      raw = await call('jidelnickyPage', {'cislo': canteen, 'lang': 'CZ'});
    } on StravaError catch (e) {
      if (e.kind == StravaErrorKind.api) throw StravaError('Jídelnu s tímhle číslem se nepodařilo najít. Zkontroluj číslo jídelny.');
      rethrow;
    }
    if (raw is! Map || raw['meals'] is! Map) throw StravaError('Jídelnu s tímhle číslem se nepodařilo najít. Zkontroluj číslo jídelny.');
    final days = parseMenu(raw['meals']);
    for (final d in days) {
      final ro = d.meals.map((m) => m.readOnly()).toList();
      d.meals
        ..clear()
        ..addAll(ro);
    }
    final canteenInfo = raw['canteen'] is Map ? raw['canteen'] as Map : const {};
    final nazev = canteenInfo['v_nazev'] is List && (canteenInfo['v_nazev'] as List).isNotEmpty ? _s((canteenInfo['v_nazev'] as List).first).trim() : '';
    return StravaMenu(days: days, credit: 0, canteenName: nazev, anon: true, raw: raw['meals']);
  }

  Future<StravaMenu> menu({bool fresh = false}) async {
    final acc = await account();
    if (acc == null) throw StravaError('Strava.cz není propojená.', StravaErrorKind.auth);
    if (acc.anon) return publicMenu(acc.canteen);
    final s = await _sessionFor(acc, fresh: fresh);
    try {
      final raw = await call('objednavky', {'cislo': acc.canteen, 'sid': s.sid, 's5url': s.s5url, 'lang': 'CZ', 'konto': s.credit, 'podminka': '', 'ignoreCert': false});
      return StravaMenu(days: parseMenu(raw), credit: s.credit, canteenName: s.canteenName, anon: false, raw: raw);
    } on StravaError catch (e) {
      if (!fresh && e.kind != StravaErrorKind.network) return menu(fresh: true); // vypršelo přihlášení: jednou znovu
      rethrow;
    }
  }

  /// Objedná nebo zruší jedno jídlo a ověří výsledek podle čerstvě načteného jídelníčku.
  Future<StravaMenu> order(int mealId, bool want, String expectName) async {
    final acc = await account();
    if (acc == null) throw StravaError('Strava.cz není propojená.', StravaErrorKind.auth);
    if (acc.anon) throw StravaError('Objednávat jde po přihlášení ke Strava.cz (v Nastavení).', StravaErrorKind.auth);
    // ID jídla se při změně jídelníčku mění: před zápisem se znovu načte menu a zkontroluje, že jde o totéž jídlo
    final before = await menu();
    final target = before.days.expand((d) => d.meals).where((m) => m.id == mealId).firstOrNull;
    if (target == null || target.name != expectName) throw StravaError('Jídelníček se mezitím změnil, obnov stránku a zkus to znovu.');
    if (want ? !target.canOrder : !target.canCancel) {
      throw StravaError(want ? 'Tohle jídlo už jde objednat jen v jídelně (termín uplynul).' : 'Tuhle objednávku už jde zrušit jen v jídelně (termín uplynul).');
    }
    if (want == target.ordered) return before;
    final s = _session!;
    final base = {'cislo': acc.canteen, 'sid': s.sid, 'lang': 'CZ', 'ignoreCert': 'false'};
    await call('pridejJidloS5', {...base, 'url': s.s5url, 'veta': '$mealId', 'pocet': want ? '1' : '0'});
    await call('saveOrders', {...base, 'url': s.s5url, 'xml': null});
    final after = await menu();
    final meal = after.days.expand((d) => d.meals).where((m) => m.id == mealId).firstOrNull;
    if (meal == null || meal.ordered != want) {
      throw StravaError(want ? 'Objednávka se neuložila (jídelna ji možná už nepřijímá).' : 'Zrušení se neuložilo (jídelna ho možná už nepřijímá).');
    }
    return after;
  }
}

// ------------------------------------------------------------ Riverpod

final stravaClientProvider = Provider<StravaClient>((ref) => StravaClient());

final stravaAccountProvider = FutureProvider<StravaAccount?>((ref) => ref.watch(stravaClientProvider).account());

class LunchState {
  const LunchState({this.menu, this.error, this.loading = false, this.fetchedAt});
  final StravaMenu? menu;
  final String? error;
  final bool loading;
  final DateTime? fetchedAt;
}

/// Jídelník s offline kopií (surová data v CacheStore) a obnovou nejvýš jednou za 2 minuty.
final lunchProvider = NotifierProvider<LunchController, LunchState>(LunchController.new);

class LunchController extends Notifier<LunchState> {
  CacheStore get _cache => ref.read(cacheStoreProvider);
  StravaClient get _client => ref.read(stravaClientProvider);

  @override
  LunchState build() {
    final acc = ref.watch(stravaAccountProvider).value;
    if (acc == null) return const LunchState();
    Future.microtask(() => refresh());
    return const LunchState(loading: true);
  }

  Future<void> refresh({bool force = false}) async {
    final acc = ref.read(stravaAccountProvider).value;
    if (acc == null) return;
    if (!force && state.fetchedAt != null && DateTime.now().difference(state.fetchedAt!) < const Duration(minutes: 2)) return;
    if (state.menu == null) {
      final c = await _cache.read('strava:menu');
      if (c != null && c.json is Map) {
        final j = c.json as Map;
        state = LunchState(
          menu: StravaMenu(days: parseMenu(j['raw']), credit: (j['credit'] as num?)?.toDouble() ?? 0, canteenName: _s(j['name']), anon: j['anon'] == true),
          loading: true,
          fetchedAt: null,
        );
      }
    }
    try {
      final m = await _client.menu();
      state = LunchState(menu: m, fetchedAt: DateTime.now());
      await _cache.write('strava:menu', {'raw': m.raw, 'credit': m.credit, 'name': m.canteenName, 'anon': m.anon});
    } on StravaError catch (e) {
      state = LunchState(menu: state.menu, error: e.message, fetchedAt: state.fetchedAt);
    }
  }

  /// Vrátí chybovou hlášku nebo null.
  Future<String?> order(Meal m, bool want) async {
    try {
      final after = await _client.order(m.id, want, m.name);
      state = LunchState(menu: after, fetchedAt: DateTime.now());
      await _cache.write('strava:menu', {'raw': after.raw, 'credit': after.credit, 'name': after.canteenName, 'anon': after.anon});
      return null;
    } on StravaError catch (e) {
      return e.message;
    }
  }

  Future<String?> connect(String canteen, String user, String pass) async {
    try {
      await _client.connect(canteen, user, pass);
      await _cache.clear('strava:');
      state = const LunchState(loading: true);
      ref.invalidate(stravaAccountProvider);
      return null;
    } on StravaError catch (e) {
      return e.message;
    }
  }

  Future<void> disconnect() async {
    await _client.disconnect();
    await _cache.clear('strava:');
    ref.invalidate(stravaAccountProvider);
  }
}
