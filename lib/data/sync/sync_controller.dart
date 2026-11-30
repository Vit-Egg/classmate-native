import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../classroom/class_client.dart';
import '../notes/notes_store.dart';
import '../personal/personal_store.dart';
import '../settings.dart';
import 'notes_sync.dart';
import 'personal_sync.dart';

class _ClassTransport implements NotesTransport {
  _ClassTransport(this.c);
  final ClassClient c;
  @override
  Future<dynamic> get(String path) => c.get(path);
  @override
  Future<dynamic> post(String path, [Map<String, dynamic>? body]) => c.post(path, body);
  @override
  Future<dynamic> put(String path, [Map<String, dynamic>? body]) => c.put(path, body);
  @override
  Future<dynamic> patch(String path, [Map<String, dynamic>? body]) => c.patch(path, body);
  @override
  Future<dynamic> delete(String path) => c.delete(path);
  @override
  Future<String> uploadImage(int noteId, List<int> bytes) => c.uploadImage(noteId, bytes);
  @override
  Future<List<int>> downloadImage(String src) => c.downloadImage(src);
}

class SyncState {
  const SyncState({this.enabled = true, this.running = false, this.lastOk, this.error, this.report});
  final bool enabled;
  final bool running;
  final DateTime? lastOk;
  final String? error;
  final String? report;

  SyncState copyWith({bool? enabled, bool? running, DateTime? Function()? lastOk, String? Function()? error, String? Function()? report}) => SyncState(
    enabled: enabled ?? this.enabled,
    running: running ?? this.running,
    lastOk: lastOk != null ? lastOk() : this.lastOk,
    error: error != null ? error() : this.error,
    report: report != null ? report() : this.report,
  );
}

/// Kdy se synchronizuje: po spuštění, chvíli po každé změně a každých 5 minut – jen s připojenou třídou a zapnutou volbou.
/// Synchronizují se osobní úkoly, testy, události a poznámky (i s tabulemi a obrázky).
final personalSyncProvider = NotifierProvider<PersonalSyncCtl, SyncState>(PersonalSyncCtl.new);

class PersonalSyncCtl extends Notifier<SyncState> {
  Timer? _debounce;
  Timer? _periodic;
  bool _again = false;
  bool _applying = false; // změna od synchronizace samotné nespouští další kolo
  bool _consent = false; // uživatel synchronizaci výslovně zapnul, takže se smí místní data přenést i na nový účet

  @override
  SyncState build() {
    final enabled = ref.read(sharedPrefsProvider).getBool('syncPersonal') ?? true;
    ref.onDispose(() {
      _debounce?.cancel();
      _periodic?.cancel();
    });
    // změna osobních dat → za 3 s synchronizovat (víc změn za sebou = jedna synchronizace)
    ref.listen(personalProvider, (prev, next) => _changed(const Duration(seconds: 3)));
    // poznámky se píšou průběžně: až po chvíli klidu (každé odeslání je na serveru i verze v historii)
    ref.listen(notesProvider, (prev, next) => _changed(const Duration(seconds: 15)));
    ref.listen(classStatusProvider, (prev, next) {
      if (next.connected && prev?.connected != true) schedule(delay: const Duration(seconds: 1));
    });
    _periodic = Timer.periodic(const Duration(minutes: 5), (_) => schedule(delay: Duration.zero));
    return SyncState(enabled: enabled);
  }

  void _changed(Duration delay) {
    if (_applying) return;
    if (state.running) {
      _again = true;
    } else {
      schedule(delay: delay);
    }
  }

  bool get _active => state.enabled && ref.read(classStatusProvider).connected;

  void setEnabled(bool v) {
    ref.read(sharedPrefsProvider).setBool('syncPersonal', v);
    state = state.copyWith(enabled: v, error: () => null);
    if (v) {
      _consent = true;
      schedule(delay: Duration.zero);
    }
  }

  void schedule({Duration delay = const Duration(seconds: 3)}) {
    if (!_active) return;
    _debounce?.cancel();
    _debounce = Timer(delay, run);
  }

  /// Otisk připojeného účtu: adresa serveru + e-mail. Vazby na server (remoteId) platí jen pro tento účet.
  String? _identity() {
    final st = ref.read(classStatusProvider);
    final email = st.user?.email.trim().toLowerCase() ?? '';
    final url = st.url;
    if (url == null || email.isEmpty) return null;
    final u = Uri.tryParse(url);
    final origin = u == null || u.host.isEmpty ? url.toLowerCase() : '${u.scheme.toLowerCase()}://${u.host.toLowerCase()}${u.hasPort ? ':${u.port}' : ''}';
    return '$origin|$email';
  }

  /// Vrací true, když se smí synchronizovat. Po přechodu na jiný účet nebo server se místní data odpojí od původních vazeb
  /// a synchronizace se vypne, dokud ji uživatel sám nezapne: soukromá data se tak nikdy sama neodešlou jinam.
  Future<bool> _sameAccount(bool consent) async {
    final id = _identity();
    if (id == null) return false;
    final prefs = ref.read(sharedPrefsProvider);
    final bound = prefs.getString('syncIdentity');
    if (bound == null) {
      // stávající instalace: dosavadní vazby patří právě tomuto přihlášenému účtu
      await prefs.setString('syncIdentity', id);
      return true;
    }
    if (bound == id) return true;
    ref.read(personalProvider.notifier).detachFromServer();
    ref.read(notesProvider.notifier).detachFromServer();
    await prefs.setString('syncIdentity', id);
    if (consent) return true; // zapnuto výslovně: data se přenesou na nový účet jako nové položky
    await prefs.setBool('syncPersonal', false);
    state = state.copyWith(
      enabled: false,
      error: () => 'Připojil ses k jinému účtu nebo serveru. Synchronizace osobních dat je vypnutá, aby se tvoje místní úkoly a poznámky samy neodeslaly jinam. Zapni ji v Nastavení, pokud je tam chceš přenést.',
    );
    return false;
  }

  Future<void> run() async {
    if (!_active || state.running) return;
    state = state.copyWith(running: true);
    final consent = _consent;
    _consent = false;
    if (!await _sameAccount(consent)) {
      state = state.copyWith(running: false);
      return;
    }
    final api = _ClassTransport(ref.read(classClientProvider));
    try {
      do {
        _again = false;
        // osobní úkoly, testy, události
        final store = ref.read(personalProvider.notifier);
        final before = ref.read(personalProvider);
        final (after, rep) = await syncPersonal(before, api);
        _apply(() => store.applySync(before, after));

        // poznámky
        final problems = <String>[...rep.skipped];
        final notes = ref.read(notesProvider.notifier);
        final nBefore = ref.read(notesProvider);
        final prefs = ref.read(sharedPrefsProvider);
        final purged = prefs.getStringList('notesPurged') ?? const <String>[];
        try {
          final (nAfter, stillPurged, nRep) = await syncNotes(nBefore, purged, api, mediaDir: ref.read(notesFileProvider).mediaDir());
          _apply(() => notes.applySync(nBefore, nAfter));
          final added = (prefs.getStringList('notesPurged') ?? const <String>[]).where((d) => !purged.contains(d));
          await prefs.setStringList('notesPurged', [...stillPurged, ...added]);
          if (nRep.conflicts > 0) {
            problems.add('${nRep.conflicts == 1 ? 'Jedna poznámka se změnila' : '${nRep.conflicts} poznámky se změnily'} v aplikaci i na webu – tvoje verze je uložená jako nová poznámka „(z aplikace)“.');
          }
          problems.addAll(nRep.problems);
        } on ClassError catch (e) {
          if (e.code != 'unsupported') rethrow;
          problems.add(e.message);
        }
        state = state.copyWith(lastOk: () => DateTime.now(), error: () => null, report: () => problems.isEmpty ? null : problems.join('\n'));
      } while (_again);
    } on ClassError catch (e) {
      if (e.auth) await ref.read(classStatusProvider.notifier).logout();
      state = state.copyWith(error: () => e.message);
    } catch (e) {
      state = state.copyWith(error: () => 'Synchronizace se nepovedla: $e');
    } finally {
      state = state.copyWith(running: false);
    }
  }

  void _apply(void Function() fn) {
    _applying = true;
    try {
      fn();
    } finally {
      _applying = false;
    }
  }
}
