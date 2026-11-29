import 'dart:convert';
import 'dart:io';

import 'package:classmate/data/classroom/class_client.dart' show ClassError;
import 'package:classmate/data/notes/notes_store.dart';
import 'package:classmate/data/sync/notes_sync.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _doc(String text) => {
  'type': 'doc',
  'content': [
    {
      'type': 'paragraph',
      'content': [
        {'type': 'text', 'text': text},
      ],
    },
  ],
};

/// Falešný server třídy s poznámkami (chová se jako API v1 po rozšíření pro aplikace).
class FakeNotes implements NotesTransport {
  FakeNotes({this.native = true});
  final bool native;
  int _next = 1;
  int _clock = 1000;
  final notes = <int, Map<String, dynamic>>{};
  final trash = <int>{};
  final images = <int, List<int>>{};

  String _now() => DateTime.fromMillisecondsSinceEpoch(_clock++ * 1000).toIso8601String();

  @override
  Future<dynamic> get(String path) async {
    final u = Uri.parse(path);
    if (u.path == '/notes') {
      return {
        'notes': [
          for (final e in notes.entries)
            if (!trash.contains(e.key)) {'id': e.key, 'title': e.value['title'], 'pinned': e.value['pinned'] ?? false, 'shared': e.value['shared'] ?? false, 'updated': e.value['updated'], 'preview': ''},
        ],
      };
    }
    if (u.path == '/notes/trash') return {'notes': [for (final id in trash) {'id': id}]};
    if (u.path == '/subjects') return {'subjects': [{'id': 3, 'name': 'Fyzika'}]};
    final m = RegExp(r'^/notes/(\d+)$').firstMatch(u.path);
    if (m != null) {
      final n = notes[int.parse(m.group(1)!)]!;
      if (!native) return {'id': int.parse(m.group(1)!), 'title': n['title'], 'markdown': 'x', 'updated': n['updated']};
      return {'id': int.parse(m.group(1)!), 'title': n['title'], 'doc': n['doc'], 'board': n['board'] ?? '', 'rev': n['rev'], 'boardRev': n['boardRev'], 'pinned': n['pinned'] ?? false, 'shared': n['shared'] ?? false, 'updated': n['updated']};
    }
    throw ClassError('neznámá cesta $path', status: 404);
  }

  @override
  Future<dynamic> post(String path, [Map<String, dynamic>? body]) async {
    if (path == '/notes') {
      final id = _next++;
      notes[id] = {'title': body?['title'] ?? '', 'doc': null, 'rev': 0, 'boardRev': 0, 'updated': _now()};
      return native ? {'created': true, 'id': id, 'rev': 0, 'boardRev': 0} : {'created': true, 'id': id};
    }
    final r = RegExp(r'^/notes/(\d+)/restore$').firstMatch(path);
    if (r != null) trash.remove(int.parse(r.group(1)!));
    return {};
  }

  @override
  Future<dynamic> patch(String path, [Map<String, dynamic>? body]) async {
    final id = int.parse(RegExp(r'^/notes/(\d+)$').firstMatch(path)!.group(1)!);
    final n = notes[id]!;
    if (body!['base_rev'] != null && body['base_rev'] != n['rev']) throw ClassError('Poznámka se mezitím změnila jinde.', code: 'conflict', status: 409);
    n['title'] = body['title'];
    n['doc'] = body['doc'] is String ? jsonDecode(body['doc'] as String) : body['doc'];
    n['rev'] = (n['rev'] as int) + 1;
    if (body['board'] != null) {
      n['board'] = body['board'];
      n['boardRev'] = (n['boardRev'] as int) + 1;
    }
    n['updated'] = _now();
    return {'updated': true, 'rev': n['rev'], 'boardRev': n['boardRev']};
  }

  @override
  Future<dynamic> put(String path, [Map<String, dynamic>? body]) async {
    final m = RegExp(r'^/notes/(\d+)/(pinned|shared)$').firstMatch(path)!;
    notes[int.parse(m.group(1)!)]![m.group(2)!] = body![m.group(2)!];
    return {};
  }

  @override
  Future<dynamic> delete(String path) async {
    final m = RegExp(r'^/notes/(\d+)(/purge)?$').firstMatch(path)!;
    final id = int.parse(m.group(1)!);
    if (m.group(2) != null) {
      notes.remove(id);
      trash.remove(id);
    } else {
      trash.add(id);
    }
    return {};
  }

  @override
  Future<String> uploadImage(int noteId, List<int> bytes) async {
    final id = 100 + images.length;
    images[id] = bytes;
    return '/poznamky/$noteId/obrazek/$id';
  }

  @override
  Future<List<int>> downloadImage(String src) async => images[int.parse(src.split('/').last)]!;

  /// změna na webu
  void webEdit(int id, String text) {
    final n = notes[id]!;
    n['doc'] = _doc(text);
    n['rev'] = (n['rev'] as int) + 1;
    n['updated'] = _now();
  }
}

PNote _note(String title, String text, {String board = ''}) => PNote(id: 'n-$title', title: title, doc: _doc(text), text: text, board: board, createdAt: 1, updatedAt: 1);

void main() {
  late Directory media;
  setUp(() => media = Directory.systemTemp.createTempSync('cm_notes_'));
  tearDown(() => media.deleteSync(recursive: true));

  test('nová poznámka s tabulí a obrázkem se nahraje a propojí', () async {
    final srv = FakeNotes();
    final img = File('${media.path}${Platform.pathSeparator}moje.png')..writeAsBytesSync([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]);
    final n = _note('Fyzika', 'síla', board: '{"type":"excalidraw","elements":[]}').copyWith(
      doc: {
        'type': 'doc',
        'content': [
          {'type': 'paragraph', 'content': [{'type': 'text', 'text': 'síla'}]},
          {'type': 'image', 'attrs': {'src': img.path}},
        ],
      },
      pinned: true,
    );
    final (out, _, rep) = await syncNotes([n], const [], srv, mediaDir: media);
    expect(rep.pushed, 1);
    final s = srv.notes.values.single;
    expect(s['title'], 'Fyzika');
    expect(s['board'], contains('excalidraw'));
    expect(s['pinned'], isTrue);
    expect('${s['doc']}', contains('/poznamky/1/obrazek/100'));
    final local = out.single;
    expect(local.remoteId, 1);
    expect(local.dirty, isFalse);
    expect('${local.doc}', contains('srv_1_100'), reason: 'místní obrázek dostane jméno podle serveru a příště se nenahrává znovu');

    // druhé kolo nic neposílá
    final (_, _, rep2) = await syncNotes(out, const [], srv, mediaDir: media);
    expect(rep2.pushed + rep2.pulled, 0);
    expect(srv.images.length, 1);
  });

  test('změna na webu se stáhne, poznámka z webu se přidá', () async {
    final srv = FakeNotes();
    var (out, _, _) = await syncNotes([_note('A', 'puvodni')], const [], srv, mediaDir: media);
    srv.webEdit(1, 'z webu');
    final id = (await srv.post('/notes', {'title': 'Jen na webu'}) as Map)['id'] as int;
    srv.webEdit(id, 'webová');
    (out, _, _) = await syncNotes(out, const [], srv, mediaDir: media);
    expect(out.length, 2);
    expect('${out.firstWhere((n) => n.remoteId == 1).doc}', contains('z webu'));
    expect(out.firstWhere((n) => n.remoteId == id).title, 'Jen na webu');
  });

  test('změna na obou místech: nic se nepřepíše, moje verze je nová poznámka', () async {
    final srv = FakeNotes();
    var (out, _, _) = await syncNotes([_note('A', 'puvodni')], const [], srv, mediaDir: media);
    srv.webEdit(1, 'web');
    await Future<void>.delayed(const Duration(milliseconds: 5)); // úprava až po synchronizaci
    final mine = out.single.copyWith(doc: _doc('aplikace'));
    final (res, _, rep) = await syncNotes([mine], const [], srv, mediaDir: media);
    expect(rep.conflicts, 1);
    expect('${srv.notes[1]!['doc']}', contains('web'));
    expect(srv.notes.values.where((n) => '${n['title']}'.contains('(z aplikace)')).length, 1);
    expect(res.map((n) => n.title), containsAll(['A', 'A (z aplikace)']));
  });

  test('koš oběma směry a trvalé smazání', () async {
    final srv = FakeNotes();
    var (out, _, _) = await syncNotes([_note('A', 'a'), _note('B', 'b')], const [], srv, mediaDir: media);
    final a = out.firstWhere((n) => n.title == 'A');
    // A do koše v aplikaci, B do koše na webu
    out = [for (final n in out) n.title == 'A' ? n.copyWith(deletedAt: () => 5, touch: false) : n];
    srv.trash.add(out.firstWhere((n) => n.title == 'B').remoteId!);
    (out, _, _) = await syncNotes(out, const [], srv, mediaDir: media);
    expect(srv.trash, contains(a.remoteId));
    expect(out.firstWhere((n) => n.title == 'B').deletedAt, isNotNull);

    // trvalé smazání v aplikaci
    final (rest, still, _) = await syncNotes(out.where((n) => n.title != 'A').toList(), ['note:${a.remoteId}'], srv, mediaDir: media);
    expect(still, isEmpty);
    expect(srv.notes.containsKey(a.remoteId), isFalse);
    expect(rest.length, 1);
  });

  test('starý server bez podpory: synchronizace poznámek se zastaví a nic nevyprázdní', () async {
    final srv = FakeNotes(native: false);
    srv.notes[9] = {'title': 'Na webu', 'rev': 0, 'boardRev': 0, 'updated': 'x'};
    await expectLater(syncNotes([_note('A', 'a')], const [], srv, mediaDir: media), throwsA(isA<ClassError>().having((e) => e.code, 'code', 'unsupported')));
    expect(srv.notes.keys, [9], reason: 'zkušební poznámka se po zjištění zase smaže');
  });
}
