import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Uložená kopie odpovědi (surový JSON) s časem stažení.
class CacheEntry {
  CacheEntry(this.json, this.fetchedAt);
  final dynamic json;
  final DateTime fetchedAt;

  Duration get age => DateTime.now().difference(fetchedAt);
}

/// Jednoduchá offline cache v souborech (jeden soubor na klíč) ve složce aplikace.
/// Drží surová data z Bakalářů, normalizace běží při čtení – při změně normalizace se nemusí nic mazat.
/// Později ji nahradí databáze (drift), rozhraní zůstane stejné.
class CacheStore {
  CacheStore._(this._dir);

  final Directory _dir;
  final _mem = <String, CacheEntry>{};

  /// Jen v paměti (testy) – soubory se zapisují do dočasné složky systému.
  factory CacheStore.memory() => CacheStore._(Directory.systemTemp.createTempSync('cm_cache_'));

  static Future<CacheStore> open() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}cache');
    await dir.create(recursive: true);
    return CacheStore._(dir);
  }

  File _file(String key) => File('${_dir.path}${Platform.pathSeparator}${key.replaceAll(RegExp(r'[^a-zA-Z0-9_.-]'), '_')}.json');

  Future<CacheEntry?> read(String key) async {
    final hit = _mem[key];
    if (hit != null) return hit;
    final f = _file(key);
    if (!await f.exists()) return null;
    try {
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      return _mem[key] = CacheEntry(j['data'], DateTime.fromMillisecondsSinceEpoch(j['at'] as int));
    } catch (_) {
      return null;
    }
  }

  Future<void> write(String key, dynamic json) async {
    final e = CacheEntry(json, DateTime.now());
    _mem[key] = e;
    final f = _file(key);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode({'at': e.fetchedAt.millisecondsSinceEpoch, 'data': json}), flush: true);
    await tmp.rename(f.path);
  }

  /// Smaže všechno s daným začátkem klíče (např. „bk:“ při odhlášení z Bakalářů).
  Future<void> clear(String prefix) async {
    _mem.removeWhere((k, _) => k.startsWith(prefix));
    final p = prefix.replaceAll(RegExp(r'[^a-zA-Z0-9_.-]'), '_');
    await for (final f in _dir.list()) {
      if (f is File && f.uri.pathSegments.last.startsWith(p)) await f.delete();
    }
  }
}
