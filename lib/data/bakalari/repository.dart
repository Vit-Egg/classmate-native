import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../cache_store.dart';
import 'client.dart';
import 'models.dart';
import 'normalize.dart';
import 'session.dart';

enum LoadError { auth, network, disconnected }

/// Výsledek načtení: data (může být i stará kopie), jestli jsou zastaralá a proč.
class BkResult<T> {
  const BkResult({this.data, this.stale = false, this.error, this.fetchedAt});
  final T? data;
  final bool stale;
  final LoadError? error;
  final DateTime? fetchedAt;
}

/// Data z Bakalářů s offline kopií – stejná strategie jako `cached()` v sync.ts starého Classmate:
/// čerstvá kopie se vrátí hned; starší než TTL se vrátí hned a obnoví na pozadí (nový stav přijde dalším prvkem streamu);
/// bez kopie se čeká na Bakaláře.
class BakalariRepository {
  BakalariRepository(this.session, this.cache);

  final BakalariSession session;
  final CacheStore cache;
  final _inflight = <String, Future<BkResult<dynamic>>>{};

  static const ttlActual = Duration(minutes: 5);
  static const ttlPermanent = Duration(hours: 6);
  static const ttlMarks = Duration(minutes: 5);
  static const staleMax = Duration(days: 30); // v aplikaci je lepší ukázat i starou kopii než nic (offline)

  /// Stream: nejdřív uložená kopie (je-li), pak čerstvá data.
  Stream<BkResult<T>> watch<T>(String key, Duration ttl, Future<dynamic> Function() fetch, T Function(Map<String, dynamic>) normalize, {bool force = false}) async* {
    final entry = await cache.read('bk:$key');
    T? fromCache;
    if (entry != null && entry.json is Map) {
      try {
        fromCache = normalize((entry.json as Map).cast<String, dynamic>());
      } catch (_) {}
    }
    if (fromCache != null) {
      yield BkResult(data: fromCache, fetchedAt: entry!.fetchedAt);
      if (!force && entry.age < ttl) return;
    }
    if (!session.connected) {
      if (fromCache == null) yield const BkResult(error: LoadError.disconnected);
      return;
    }
    final r = await (_inflight['bk:$key'] ??= _refresh(key, fetch).whenComplete(() {
      _inflight.remove('bk:$key'); // blok, ne `=>`: vrácený Future by whenComplete čekal sám na sebe
    }));
    if (r.error != null) {
      yield BkResult(data: fromCache, stale: true, error: r.error, fetchedAt: entry?.fetchedAt);
    } else {
      yield BkResult(data: normalize((r.data as Map).cast<String, dynamic>()), fetchedAt: r.fetchedAt);
    }
  }

  Future<BkResult<dynamic>> _refresh(String key, Future<dynamic> Function() fetch) async {
    try {
      final raw = await fetch();
      final json = raw is Map ? raw : <String, dynamic>{'_list': raw};
      await cache.write('bk:$key', json);
      return BkResult(data: json, fetchedAt: DateTime.now());
    } on BakalariError catch (e) {
      return BkResult(error: e.kind == BakalariErrorKind.auth || e.kind == BakalariErrorKind.config ? LoadError.disconnected : LoadError.network);
    } catch (_) {
      return const BkResult(error: LoadError.network);
    }
  }

  // ------------------------------------------------------------ jednotlivé zdroje

  Stream<BkResult<Timetable>> permanentTimetable({bool force = false}) =>
      watch('tt:permanent', ttlPermanent, () => session.get('/api/3/timetable/permanent'), normalizeTimetable, force: force);

  /// Rozvrh týdne s daným pondělím (YYYY-MM-DD) včetně suplování.
  Stream<BkResult<Timetable>> week(String monday, {bool force = false}) =>
      watch('tt:$monday', ttlActual, () => session.get('/api/3/timetable/actual?date=$monday'), normalizeTimetable, force: force);

  Stream<BkResult<MarksData>> marks({bool force = false}) => watch('marks', ttlMarks, () => session.get('/api/3/marks'), normalizeMarks, force: force);

  Stream<BkResult<List<FinalTerm>>> finalMarks({bool force = false}) => watch('final', ttlMarks, () => session.get('/api/3/marks/final'), normalizeFinal, force: force);

  Stream<BkResult<AbsenceData>> absence({bool force = false}) => watch('absence', ttlMarks, () => session.get('/api/3/absence/student'), normalizeAbsence, force: force);

  Stream<BkResult<List<HomeworkItem>>> homework({bool force = false}) {
    final today = DateTime.now();
    String d(DateTime x) => x.toIso8601String().substring(0, 10);
    return watch('homework', ttlMarks, () => session.get('/api/3/homeworks?from=${d(today.subtract(const Duration(days: 14)))}&to=${d(today.add(const Duration(days: 400)))}'),
        normalizeHomework,
        force: force);
  }

  Stream<BkResult<List<KomensMessage>>> komens(KomensBox box, {bool force = false}) =>
      watch('komens:${box.name}', ttlMarks, () => session.call('/api/3/komens/messages/${box.name}'), normalizeKomensList, force: force);

  /// Detail zprávy; nepřečtená se v Bakalářích označí jako přečtená.
  Future<KomensMessage?> komensDetail(KomensBox box, String id) async {
    final j = await session.get('/api/3/komens/messages/${box.name}/${Uri.encodeComponent(id)}');
    final raw = j is Map ? j['Message'] : null;
    if (raw is! Map) return null;
    var m = normalizeKomens(raw.cast<String, dynamic>());
    if (!m.read && box != KomensBox.sent) {
      try {
        await session.call('/api/3/komens/message/${Uri.encodeComponent(id)}/mark-as-read', method: 'PUT');
        m = m.markRead();
      } catch (_) {}
    }
    return m;
  }

  /// Příloha zprávy (Komens) nebo úkolu → uloží se do složky Stažené soubory (na Androidu do složky aplikace) a vrátí cestu.
  Future<String> downloadAttachment(String id, String name) async {
    final r = await session.client.bytes(session.baseUrl!, await session.accessToken(), '/api/3/komens/attachment/${Uri.encodeComponent(id)}');
    final dir = await _downloadsDir();
    final safe = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_');
    var file = File('${dir.path}${Platform.pathSeparator}$safe');
    // nepřepisovat existující soubor: „zprava (2).pdf“
    var n = 2;
    while (await file.exists()) {
      final dot = safe.lastIndexOf('.');
      final base = dot > 0 ? safe.substring(0, dot) : safe;
      final ext = dot > 0 ? safe.substring(dot) : '';
      file = File('${dir.path}${Platform.pathSeparator}$base ($n)$ext');
      n++;
    }
    await file.writeAsBytes(r.data, flush: true);
    return file.path;
  }

  static Future<Directory> _downloadsDir() async {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      final d = await getDownloadsDirectory();
      if (d != null) return d;
    }
    final d = Directory('${(await getApplicationDocumentsDirectory()).path}${Platform.pathSeparator}Prilohy');
    await d.create(recursive: true);
    return d;
  }

  /// Typy zpráv, které smí uživatel v Komens posílat, i s příjemci.
  Future<List<KomensType>> komensTypes() async {
    final j = await session.get('/api/3/komens/message-types');
    return normalizeKomensTypes(j is Map ? j.cast<String, dynamic>() : const {});
  }

  /// Odešle zprávu (nebo odpověď s [previousId]). Hodnoty se ověří proti tomu, co Bakaláři povolují.
  Future<void> komensSend(
      {required KomensType type,
      required KomensGroup group,
      required List<String> recipients,
      required String title,
      required String text,
      String? previousId,
      bool email = false,
      bool confirm = false}) async {
    if (group.selection != KomensSelection.none) {
      if (recipients.isEmpty) throw BakalariError('Vyber aspoň jednoho příjemce.', BakalariErrorKind.config);
      if (group.selection == KomensSelection.one && recipients.length > 1) throw BakalariError('U tohohle typu jde vybrat jen jednoho příjemce.', BakalariErrorKind.config);
      final ok = group.recipients.map((r) => r.code).toSet();
      if (recipients.any((r) => !ok.contains(r))) throw BakalariError('Vybraný příjemce není dostupný.', BakalariErrorKind.config);
    }
    if (text.trim().isEmpty) throw BakalariError('Napiš text zprávy.', BakalariErrorKind.config);
    // stejné tělo jako komensSend() v komens.ts starého Classmate
    await session.postJson('/api/3/komens/message', {
      'MessageType': type.code,
      'Title': type.hasTitle ? title : '',
      'Text': text,
      'RecipientType': group.code,
      'Recipients': group.selection == KomensSelection.none ? <String>[] : recipients,
      'Lifetime': null,
      'DateFrom': null,
      'DateTo': null,
      'PreviousMessageId': (previousId == null || previousId.isEmpty) ? null : previousId,
      'CopyForClassTeacher': false,
      'CopyForParent': false,
      'EmailNotification': type.canEmail && email,
      'SendAsDirector': false,
      'RequireConfirmation': type.canConfirm && confirm,
      'TypeOfRatingId': null,
      'Scale': null,
      'Attachments': <Object>[],
      'DraftDate': null,
    });
    await cache.clear('bk:komens:sent');
  }

  /// Pondělí týdne daného dne.
  static String mondayOf(DateTime d) {
    final m = DateTime(d.year, d.month, d.day).subtract(Duration(days: d.weekday - 1));
    return m.toIso8601String().substring(0, 10);
  }

  Future<void> forget() => cache.clear('bk:');
}
