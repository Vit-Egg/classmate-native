/// Synchronizace poznámek s Classmate třídy: text (dokument editoru), tabule (kresby), obrázky, připnutí, sdílení, koš.
///
/// - nová poznámka v aplikaci → vytvoří se na serveru (vlastní, soukromá, dokud ji uživatel nesdílí)
/// - změněná v aplikaci → odešle se s číslem verze; když se mezitím změnila i na webu (409), nic se nepřepíše:
///   změny z aplikace se uloží jako nová poznámka „(z aplikace)“ a webová verze se stáhne
/// - změněná na webu → stáhne se
/// - koš funguje oběma směry; poznámka smazaná na webu natrvalo zmizí i tady
/// - obrázky: místní soubory se nahrají na server, obrázky ze serveru se stáhnou do složky aplikace (srv_<poznámka>_<obrázek>.*)
library;

import 'dart:convert';
import 'dart:io';

import '../classroom/class_client.dart' show ClassError;
import '../notes/note_doc.dart';
import '../notes/notes_store.dart';
import '../personal/personal_store.dart' show newId;
import 'personal_sync.dart' show SyncTransport;

/// Server třídy ještě neumí poznámky pro aplikace (starší verze Classmate) – synchronizace poznámek se přeskočí.
ClassError notesUnsupported() => ClassError('Server třídy zatím neumí synchronizovat poznámky (potřebuje aktualizaci).', code: 'unsupported');

abstract class NotesTransport implements SyncTransport {
  Future<String> uploadImage(int noteId, List<int> bytes);
  Future<List<int>> downloadImage(String src);
}

class NotesReport {
  int pushed = 0, pulled = 0, deleted = 0, conflicts = 0;
  final problems = <String>[];
}

int? _int(dynamic v) => v is num ? v.toInt() : int.tryParse('$v');
final _srvName = RegExp(r'srv_(\d+)_(\d+)\.\w+$');
final _srvSrc = RegExp(r'^/poznamky/(\d+)/obrazek/(\d+)$');

/// Projde dokument a změní adresy obrázků.
Map<String, dynamic> _mapImages(Map<String, dynamic> doc, String? Function(String src) f) {
  dynamic walk(dynamic n) {
    if (n is Map) {
      final m = n.cast<String, dynamic>();
      if (m['type'] == 'image' && m['attrs'] is Map) {
        final a = (m['attrs'] as Map).cast<String, dynamic>();
        final to = f('${a['src'] ?? ''}');
        if (to == null) return null; // obrázek se vynechá
        return {...m, 'attrs': {...a, 'src': to}};
      }
      if (m['content'] is List) return {...m, 'content': [for (final c in m['content'] as List) ?walk(c)]};
      return m;
    }
    return n;
  }

  return (walk(doc) as Map).cast<String, dynamic>();
}

List<String> _imageSrcs(Map<String, dynamic> doc) {
  final out = <String>[];
  _mapImages(doc, (s) {
    out.add(s);
    return s;
  });
  return out;
}

/// Jedno kolo. [mediaDir] je složka s obrázky poznámek, [subjects] převod název předmětu → id na serveru.
Future<(List<PNote>, List<String>, NotesReport)> syncNotes(List<PNote> local, List<String> purged, NotesTransport api, {required Directory mediaDir}) async {
  final rep = NotesReport();

  // 1) natrvalo smazané v aplikaci
  final stillPurged = <String>[];
  for (final d in purged) {
    final id = d.split(':').last;
    try {
      try {
        await api.delete('/notes/$id');
      } catch (_) {}
      await api.delete('/notes/$id/purge');
      rep.deleted++;
    } on ClassError catch (e) {
      if (e.status != 404) stillPurged.add(d);
    }
  }

  // 2) stav na serveru
  final list = await api.get('/notes?all=true');
  final remote = {
    for (final n in (list is Map && list['notes'] is List ? list['notes'] as List : const []))
      if (n is Map) _int(n['id'])!: n.cast<String, dynamic>(),
  };
  final trashRaw = await api.get('/notes/trash');
  final trashed = {
    for (final n in (trashRaw is Map && trashRaw['notes'] is List ? trashRaw['notes'] as List : const []))
      if (n is Map) _int(n['id'])!,
  };
  Map<String, int>? subjects;
  Future<int?> subjectId(String? name) async {
    if (name == null || name.isEmpty) return null;
    subjects ??= {
      for (final s in ((await api.get('/subjects')) as Map)['subjects'] as List? ?? const [])
        if (s is Map) '${s['name']}'.trim().toLowerCase(): _int(s['id'])!,
    };
    return subjects![name.trim().toLowerCase()];
  }

  // obrázky: místní → server (nahrát), server → místní (stáhnout)
  Future<Map<String, dynamic>> docForServer(int noteId, Map<String, dynamic> doc, void Function(String from, String to) renamed) async {
    final uploads = <String, String>{};
    for (final src in _imageSrcs(doc)) {
      if (_srvSrc.hasMatch(src) || src.startsWith('http')) continue;
      final m = _srvName.firstMatch(src);
      if (m != null) {
        uploads[src] = '/poznamky/${m.group(1)}/obrazek/${m.group(2)}';
        continue;
      }
      final f = File(src);
      if (!f.existsSync()) continue;
      try {
        final to = await api.uploadImage(noteId, await f.readAsBytes());
        uploads[src] = to;
        // místní kopie dostane jméno podle serveru, ať se příště nenahrává znovu
        final mm = _srvSrc.firstMatch(to)!;
        final ext = src.contains('.') ? src.substring(src.lastIndexOf('.')) : '.png';
        final newPath = '${mediaDir.path}${Platform.pathSeparator}srv_${mm.group(1)}_${mm.group(2)}$ext';
        await f.copy(newPath);
        renamed(src, newPath);
      } on ClassError catch (e) {
        rep.problems.add('Obrázek se nenahrál: ${e.message}');
      }
    }
    return _mapImages(doc, (s) {
      if (_srvSrc.hasMatch(s) || s.startsWith('http')) return s;
      return uploads[s]; // nenahraný místní obrázek se na server neposílá
    });
  }

  Future<Map<String, dynamic>> docFromServer(Map<String, dynamic> doc) async {
    final local = <String, String>{};
    for (final src in _imageSrcs(doc)) {
      final m = _srvSrc.firstMatch(src);
      if (m == null) continue;
      final existing = mediaDir.listSync().whereType<File>().where((f) => _srvName.firstMatch(f.path)?.group(0)?.startsWith('srv_${m.group(1)}_${m.group(2)}.') == true).firstOrNull;
      if (existing != null) {
        local[src] = existing.path;
        continue;
      }
      try {
        final bytes = await api.downloadImage(src);
        final ext = bytes.length > 3 && bytes[0] == 0xFF ? '.jpg' : (bytes.length > 3 && bytes[0] == 0x47 ? '.gif' : (bytes.length > 3 && bytes[0] == 0x52 ? '.webp' : '.png'));
        final path = '${mediaDir.path}${Platform.pathSeparator}srv_${m.group(1)}_${m.group(2)}$ext';
        await File(path).writeAsBytes(bytes, flush: true);
        local[src] = path;
      } catch (_) {
        rep.problems.add('Obrázek se nestáhl.');
      }
    }
    return _mapImages(doc, (s) => local[s] ?? s);
  }

  Future<PNote> pull(PNote base, int rid, Map<String, dynamic> listed) async {
    final j = (await api.get('/notes/$rid?format=native')) as Map;
    if (!j.containsKey('rev')) throw notesUnsupported(); // starý server: bez dokumentu by se poznámka vyprázdnila
    final doc = j['doc'] is Map ? await docFromServer((j['doc'] as Map).cast<String, dynamic>()) : null;
    rep.pulled++;
    return base.synced(
      remoteId: rid,
      rev: _int(j['rev']),
      boardRev: _int(j['boardRev']),
      remoteUpdated: '${j['updated'] ?? listed['updated']}',
      title: '${j['title'] ?? ''}',
      subject: () => j['subject'] as String?,
      doc: doc ?? {'type': 'doc', 'content': [{'type': 'paragraph'}]},
      text: doc == null ? '' : docText(blocksFromJson(doc)),
      at: DateTime.tryParse('${j['updated'] ?? listed['updated']}')?.millisecondsSinceEpoch,
      board: '${j['board'] ?? ''}',
      pinned: j['pinned'] == true,
      shared: j['shared'] == true,
      deletedAt: () => null,
    );
  }

  Future<PNote> push(PNote n) async {
    var rid = n.remoteId;
    var cur = n;
    var rev = n.rev ?? 0;
    var boardRev = n.boardRev ?? 0;
    if (rid == null) {
      final res = (await api.post('/notes', {'client_id': n.id, 'title': n.title, 'subject_id': ?await subjectId(n.subject)})) as Map;
      rid = _int(res['id'])!;
      if (!res.containsKey('rev')) {
        try {
          await api.delete('/notes/$rid');
          await api.delete('/notes/$rid/purge');
        } catch (_) {}
        throw notesUnsupported();
      }
      rev = _int(res['rev']) ?? 0;
      boardRev = _int(res['boardRev']) ?? 0;
    }
    var doc = cur.doc;
    final serverDoc = await docForServer(rid, doc, (from, to) {
      doc = _mapImages(doc, (s) => s == from ? to : s);
    });
    final res = (await api.patch('/notes/$rid', {
      'title': cur.title,
      'subject_id': await subjectId(cur.subject),
      'doc': jsonEncode(serverDoc),
      'base_rev': rev,
      'board': cur.board,
      'board_base_rev': boardRev,
    })) as Map;
    final remoteListed = remote[rid];
    if (cur.pinned != (remoteListed?['pinned'] == true)) await api.put('/notes/$rid/pinned', {'pinned': cur.pinned});
    if (cur.shared != (remoteListed?['shared'] == true)) await api.put('/notes/$rid/shared', {'shared': cur.shared});
    final fresh = (await api.get('/notes/$rid?format=native')) as Map;
    rep.pushed++;
    return cur.synced(remoteId: rid, rev: _int(res['rev']) ?? _int(fresh['rev']), boardRev: _int(res['boardRev']) ?? _int(fresh['boardRev']), remoteUpdated: '${fresh['updated']}', doc: doc);
  }

  // 3) poznámky z aplikace
  final out = <PNote>[];
  final linked = <int>{};
  for (final n in local) {
    final rid = n.remoteId;
    try {
      if (rid == null) {
        if (n.deletedAt != null) {
          out.add(n); // v koši a nikdy nenahraná – zůstává jen tady
          continue;
        }
        out.add(await push(n));
        continue;
      }
      linked.add(rid);
      final r = remote[rid];
      final inTrash = trashed.contains(rid);
      if (r == null && !inTrash) {
        // smazaná na webu natrvalo
        if (n.dirty && n.deletedAt == null) {
          out.add(await push(n.unlinked()));
        } else {
          rep.deleted++;
        }
        continue;
      }
      if (n.deletedAt != null) {
        if (!inTrash) await api.delete('/notes/$rid');
        out.add(n.synced(deletedAt: () => n.deletedAt));
        continue;
      }
      if (inTrash) {
        if (n.dirty) {
          await api.post('/notes/$rid/restore');
          out.add(await push(n));
        } else {
          out.add(n.synced(deletedAt: () => DateTime.now().millisecondsSinceEpoch)); // smazaná na webu → do koše i tady
        }
        continue;
      }
      final changedRemote = '${r!['updated']}' != n.remoteUpdated;
      if (n.dirty) {
        try {
          out.add(await push(n));
        } on ClassError catch (e) {
          if (e.status != 409) rethrow;
          // změněná na obou místech: nic se nepřepíše
          rep.conflicts++;
          final mine = PNote(id: newId(), title: '${n.title.isEmpty ? 'Poznámka' : n.title} (z aplikace)', subject: n.subject, doc: n.doc, text: n.text, board: n.board, createdAt: n.createdAt, updatedAt: n.updatedAt);
          out.add(await push(mine));
          out.add(await pull(n, rid, r));
        }
      } else if (changedRemote) {
        out.add(await pull(n, rid, r));
      } else if (n.text.isEmpty) {
        // starší stažená poznámka bez textu pro náhled a hledání: doplní se z dokumentu (bez změny stavu synchronizace)
        final t = docText(blocksFromJson(n.doc));
        out.add(t.isEmpty ? n : n.copyWith(text: t, touch: false));
      } else {
        out.add(n);
      }
    } on ClassError catch (e) {
      if (e.auth || e.code == 'network' || e.code == 'unsupported') rethrow;
      rep.problems.add('${n.title.isEmpty ? 'Bez názvu' : n.title}: ${e.message}');
      out.add(n);
    }
  }

  // 4) poznámky z webu, které aplikace nezná
  for (final e in remote.entries) {
    if (linked.contains(e.key)) continue;
    final now = DateTime.now().millisecondsSinceEpoch;
    try {
      out.add(await pull(PNote(id: newId(), doc: const {'type': 'doc', 'content': []}, createdAt: now, updatedAt: now), e.key, e.value));
    } on ClassError catch (err) {
      if (err.auth || err.code == 'network' || err.code == 'unsupported') rethrow;
      rep.problems.add(err.message);
    }
  }
  return (out, stillPurged, rep);
}
