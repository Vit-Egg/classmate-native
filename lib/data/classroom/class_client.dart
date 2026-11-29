/// Volitelné připojení ke třídě: server třídního Classmate (např. classmate.cz), REST API /api/v1.
/// Přihlášení e-mailem a heslem (+2FA) vydá token zařízení; ten je v DPAPI / Keystore, heslo se neukládá.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../bakalari/providers.dart' show cacheStoreProvider;
import '../settings.dart';
import 'class_auth.dart';

export 'class_auth.dart' show ClassClient;

class ClassError implements Exception {
  ClassError(this.message, {this.code = 'error', this.status = 0});
  final String message;
  final String code;
  final int status;
  bool get auth => status == 401;

  @override
  String toString() => message;
}

class ClassUser {
  const ClassUser({required this.name, required this.email, required this.className, required this.school, required this.role, required this.board});
  final String name;
  final String email;
  final String className;
  final String school;
  final String role;
  final bool board;

  factory ClassUser.fromJson(Map j) => ClassUser(
        name: '${j['name'] ?? ''}',
        email: '${j['email'] ?? ''}',
        className: '${j['class'] ?? ''}',
        school: '${j['school'] ?? ''}',
        role: '${j['role'] ?? ''}',
        board: j['boardEnabled'] == true,
      );
  Map<String, dynamic> toJson() => {'name': name, 'email': email, 'class': className, 'school': school, 'role': role, 'boardEnabled': board};
}

// ------------------------------------------------------------ Riverpod

/// V main() se přepíše načteným klientem; bez toho je třída prostě nepřipojená.
final classClientProvider = Provider<ClassClient>((ref) => ClassClient());

class ClassStatus {
  const ClassStatus({required this.connected, this.user, this.url});
  final bool connected;
  final ClassUser? user;
  final String? url;
}

final classStatusProvider = NotifierProvider<ClassStatusCtl, ClassStatus>(ClassStatusCtl.new);

class ClassStatusCtl extends Notifier<ClassStatus> {
  ClassClient get _c => ref.read(classClientProvider);

  @override
  ClassStatus build() {
    final c = ref.read(classClientProvider);
    return ClassStatus(connected: c.connected, user: c.user, url: c.baseUrl);
  }

  void _done() {
    state = ClassStatus(connected: _c.connected, user: _c.user, url: _c.baseUrl);
    ref.read(settingsProvider.notifier).setClassConnected(_c.connected);
  }

  /// Přihlášení v prohlížeči; vyhodí ClassError, když se nepovede.
  Future<void> login(String url, Future<bool> Function(Uri) openBrowser) async {
    await _c.loginInBrowser(url, openBrowser);
    _done();
  }

  Future<void> logout() async {
    await _c.logout();
    await ref.read(cacheStoreProvider).clear('class:');
    _done();
  }
}

/// Data třídy s offline kopií: nejdřív uložená kopie, pak čerstvá ze serveru.
class ClassResult<T> {
  const ClassResult({this.data, this.error});
  final T? data;
  final String? error;
}

Stream<ClassResult<dynamic>> _watch(Ref ref, String path) async* {
  final st = ref.watch(classStatusProvider);
  if (!st.connected) return;
  final cache = ref.read(cacheStoreProvider);
  final key = 'class:${path.replaceAll('/', '_')}';
  final c = await cache.read(key);
  if (c != null) yield ClassResult(data: c.json);
  try {
    final j = await ref.read(classClientProvider).get(path);
    await cache.write(key, j);
    yield ClassResult(data: j);
  } on ClassError catch (e) {
    if (e.auth) {
      await ref.read(classStatusProvider.notifier).logout();
      yield ClassResult(data: c?.json, error: 'Přihlášení ke třídě vypršelo, připoj se znovu v Nastavení.');
    } else {
      yield ClassResult(data: c?.json, error: e.message);
    }
  }
}

final classTasksProvider = StreamProvider.autoDispose<ClassResult<dynamic>>((ref) => _watch(ref, '/tasks?status=open'));
final classDoneTasksProvider = StreamProvider.autoDispose<ClassResult<dynamic>>((ref) => _watch(ref, '/tasks?status=done'));
final classTestsProvider = StreamProvider.autoDispose<ClassResult<dynamic>>((ref) => _watch(ref, '/tests'));
final boardProvider = StreamProvider.autoDispose<ClassResult<dynamic>>((ref) => _watch(ref, '/board'));
final cashProvider = StreamProvider.autoDispose<ClassResult<dynamic>>((ref) => _watch(ref, '/cash'));
final dutyProvider = StreamProvider.autoDispose<ClassResult<dynamic>>((ref) => _watch(ref, '/duty'));
final classmatesProvider = StreamProvider.autoDispose<ClassResult<dynamic>>((ref) => _watch(ref, '/classmates'));

/// Seznam z odpovědi: j[key] jako seznam map.
List<Map<String, dynamic>> listOf(dynamic j, String key) =>
    j is Map && j[key] is List ? (j[key] as List).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList() : const [];
