import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../personal/personal_store.dart' show newId;
import '../settings.dart';
import 'note_doc.dart';

/// Osobní poznámka. [doc] je ProseMirror JSON (stejný formát jako na serveru třídy), [text] prostý text pro hledání.
@immutable
class PNote {
  const PNote({
    required this.id,
    this.title = '',
    this.subject,
    required this.doc,
    this.text = '',
    this.pinned = false,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.board = '',
    this.remoteId,
    this.rev,
    this.boardRev,
    this.syncedAt,
    this.remoteUpdated,
    this.shared = false,
  });

  final String id;
  final String title;
  final String? subject;
  final Map<String, dynamic> doc;
  final String text;
  final bool pinned;
  final int createdAt;
  final int updatedAt;
  final int? deletedAt;

  /// Tabule (kresby) ve formátu webu – viz board_scene.dart. Prázdný řetězec = nic nenakresleno.
  final String board;

  /// Propojení se serverem třídy: id poznámky, čísla verzí textu a tabule, kdy se naposledy shodovala (updatedAt v tu chvíli)
  /// a čas poslední změny na serveru (ISO, jak ho vrací /notes).
  final int? remoteId;
  final int? rev;
  final int? boardRev;
  final int? syncedAt;
  final String? remoteUpdated;

  /// sdílená se třídou (jen ke čtení pro spolužáky)
  final bool shared;

  bool get dirty => remoteId == null || syncedAt == null || updatedAt > syncedAt!;

  PNote copyWith({String? title, String? Function()? subject, Map<String, dynamic>? doc, String? text, bool? pinned, int? Function()? deletedAt, String? board, bool? shared, bool touch = true}) =>
      PNote(
        id: id,
        title: title ?? this.title,
        subject: subject != null ? subject() : this.subject,
        doc: doc ?? this.doc,
        text: text ?? this.text,
        pinned: pinned ?? this.pinned,
        createdAt: createdAt,
        updatedAt: touch ? DateTime.now().millisecondsSinceEpoch : updatedAt,
        deletedAt: deletedAt != null ? deletedAt() : this.deletedAt,
        board: board ?? this.board,
        remoteId: remoteId,
        rev: rev,
        boardRev: boardRev,
        syncedAt: syncedAt,
        remoteUpdated: remoteUpdated,
        shared: shared ?? this.shared,
      );

  /// Stav po synchronizaci (bez neodeslaných změn).
  PNote synced({
    int? remoteId,
    int? rev,
    int? boardRev,
    String? remoteUpdated,
    String? title,
    String? Function()? subject,
    Map<String, dynamic>? doc,
    String? text,
    String? board,
    bool? pinned,
    bool? shared,
    int? Function()? deletedAt,
    int? at,
  }) {
    // at: čas změny na serveru (stažená poznámka si nechá datum z webu, ne čas synchronizace)
    final now = at ?? DateTime.now().millisecondsSinceEpoch;
    return PNote(
      id: id,
      title: title ?? this.title,
      subject: subject != null ? subject() : this.subject,
      doc: doc ?? this.doc,
      text: text ?? this.text,
      pinned: pinned ?? this.pinned,
      createdAt: createdAt,
      updatedAt: now,
      deletedAt: deletedAt != null ? deletedAt() : this.deletedAt,
      board: board ?? this.board,
      remoteId: remoteId ?? this.remoteId,
      rev: rev ?? this.rev,
      boardRev: boardRev ?? this.boardRev,
      syncedAt: now,
      remoteUpdated: remoteUpdated ?? this.remoteUpdated,
      shared: shared ?? this.shared,
    );
  }

  /// Bez propojení se serverem (kopie poznámky, nebo když ji server smazal natrvalo).
  PNote unlinked() => PNote(id: id, title: title, subject: subject, doc: doc, text: text, pinned: pinned, createdAt: createdAt, updatedAt: updatedAt, deletedAt: deletedAt, board: board);

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'subject': subject,
    'doc': doc,
    'text': text,
    'pinned': pinned,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
    'deletedAt': deletedAt,
    if (board.isNotEmpty) 'board': board,
    'remoteId': ?remoteId,
    'rev': ?rev,
    'boardRev': ?boardRev,
    'syncedAt': ?syncedAt,
    'remoteUpdated': ?remoteUpdated,
    if (shared) 'shared': true,
  };

  factory PNote.fromJson(Map<String, dynamic> j) => PNote(
    id: j['id'] as String,
    title: j['title'] as String? ?? '',
    subject: j['subject'] as String?,
    doc: (j['doc'] as Map?)?.cast<String, dynamic>() ?? docToJson([Block(BType.paragraph)]),
    text: j['text'] as String? ?? '',
    pinned: j['pinned'] == true,
    createdAt: (j['createdAt'] as num?)?.toInt() ?? 0,
    updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
    deletedAt: (j['deletedAt'] as num?)?.toInt(),
    board: j['board'] as String? ?? '',
    remoteId: (j['remoteId'] as num?)?.toInt(),
    rev: (j['rev'] as num?)?.toInt(),
    boardRev: (j['boardRev'] as num?)?.toInt(),
    syncedAt: (j['syncedAt'] as num?)?.toInt(),
    remoteUpdated: j['remoteUpdated'] as String?,
    shared: j['shared'] == true,
  );

  /// počet obrázků (pro trofeje)
  int get images => blocksFromJson(doc).where((b) => b.type == BType.image).length;
}

/// Soubor s poznámkami ve složce aplikace (zápis přes dočasný soubor). Obrázky jsou vedle ve složce notes_media.
class NotesFile {
  NotesFile(this.dir);
  final Directory? dir;

  static Future<NotesFile> open() async => NotesFile(await getApplicationSupportDirectory());
  factory NotesFile.memory() => NotesFile(null);

  File? get _file => dir == null ? null : File('${dir!.path}${Platform.pathSeparator}notes.json');

  Directory mediaDir() {
    final d = Directory('${(dir ?? Directory.systemTemp).path}${Platform.pathSeparator}notes_media');
    d.createSync(recursive: true);
    return d;
  }

  List<PNote> read() {
    final f = _file;
    if (f == null || !f.existsSync()) return const [];
    try {
      return [for (final n in (jsonDecode(f.readAsStringSync()) as Map)['notes'] as List) PNote.fromJson((n as Map).cast<String, dynamic>())];
    } catch (_) {
      try {
        f.copySync('${f.path}.broken-${DateTime.now().millisecondsSinceEpoch}');
      } catch (_) {}
      return const [];
    }
  }

  Future<void> write(List<PNote> notes) async {
    final f = _file;
    if (f == null) return;
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(
      jsonEncode({
        'v': 1,
        'notes': [for (final n in notes) n.toJson()],
      }),
      flush: true,
    );
    await tmp.rename(f.path);
  }
}

final notesFileProvider = Provider<NotesFile>((ref) => throw UnimplementedError('přepíše se v main()'));

final notesProvider = NotifierProvider<NotesStore, List<PNote>>(NotesStore.new);

class NotesStore extends Notifier<List<PNote>> {
  NotesFile get _file => ref.read(notesFileProvider);
  Future<void> _pending = Future.value();

  @override
  List<PNote> build() {
    final all = ref.read(notesFileProvider).read();
    // koš: po 30 dnech se smaže natrvalo
    final limit = DateTime.now().subtract(const Duration(days: 30)).millisecondsSinceEpoch;
    return all.where((n) => n.deletedAt == null || n.deletedAt! > limit).toList();
  }

  void _set(List<PNote> n) {
    state = n;
    // zápisy jdou za sebou, aby se nepředbíhaly
    _pending = _pending.then((_) => _file.write(n)).catchError((_) {});
  }

  PNote? byId(String id) => state.where((n) => n.id == id).firstOrNull;

  PNote create({String? subject}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final n = PNote(id: newId(), subject: subject, doc: docToJson([Block(BType.paragraph)]), createdAt: now, updatedAt: now);
    _set([n, ...state]);
    return n;
  }

  void update(PNote n) => _set([for (final x in state) x.id == n.id ? n : x]);

  /// Uloží obsah z editoru (bloky → JSON + prostý text).
  void saveDoc(String id, List<Block> blocks) {
    final n = byId(id);
    if (n == null) return;
    update(n.copyWith(doc: docToJson(blocks), text: docText(blocks)));
  }

  void togglePin(String id) {
    final n = byId(id);
    if (n != null) update(n.copyWith(pinned: !n.pinned, touch: false));
  }

  void trash(String id) {
    final n = byId(id);
    if (n != null) update(n.copyWith(deletedAt: () => DateTime.now().millisecondsSinceEpoch, touch: false));
  }

  void restore(String id) {
    final n = byId(id);
    if (n != null) update(n.copyWith(deletedAt: () => null, touch: false));
  }

  void purge(String id) {
    final rid = byId(id)?.remoteId;
    if (rid != null) {
      // smaže se natrvalo i na serveru třídy (při další synchronizaci)
      final p = ref.read(sharedPrefsProvider);
      p.setStringList('notesPurged', [...?p.getStringList('notesPurged'), 'note:$rid']);
    }
    _set(state.where((n) => n.id != id).toList());
  }

  /// Uloží tabule z editoru.
  void saveBoard(String id, String board) {
    final n = byId(id);
    if (n != null && n.board != board) update(n.copyWith(board: board));
  }

  void setShared(String id, bool v) {
    final n = byId(id);
    if (n != null) update(n.copyWith(shared: v));
  }

  /// Odpojí poznámky od serveru (jiný účet nebo server): zapomene propojení, ať se nic nepřepíše ani nesmaže cizímu účtu.
  void detachFromServer() {
    final p = ref.read(sharedPrefsProvider);
    p.remove('notesPurged');
    _set([for (final n in state) n.unlinked()]);
  }

  /// Výsledek synchronizace poznámek: co uživatel mezitím změnil, zůstane (jen si vezme propojení se serverem).
  void applySync(List<PNote> before, List<PNote> after) => _set(mergeNotes(state, before, after));

  PNote duplicate(String id) {
    final n = byId(id)!;
    final now = DateTime.now().millisecondsSinceEpoch;
    final c = PNote(id: newId(), title: n.title.isEmpty ? '' : '${n.title} (kopie)', subject: n.subject, doc: n.doc, text: n.text, board: n.board, createdAt: now, updatedAt: now);
    _set([c, ...state]);
    return c;
  }
}

/// Sloučí výsledek synchronizace [after] (spočítaný z [before]) do aktuálního seznamu [current].
List<PNote> mergeNotes(List<PNote> current, List<PNote> before, List<PNote> after) {
  final wasBy = {for (final n in before) n.id: n};
  final resBy = {for (final n in after) n.id: n};
  final out = <PNote>[];
  for (final c in current) {
    final w = wasBy[c.id];
    final r = resBy[c.id];
    if (w == null || w.updatedAt != c.updatedAt) {
      // nová nebo mezitím upravená: zůstává, ale propojení se serverem se převezme (jinak by vznikl duplikát)
      out.add(
        r != null && w != null
            ? PNote(
                id: c.id,
                title: c.title,
                subject: c.subject,
                doc: c.doc,
                text: c.text,
                pinned: c.pinned,
                createdAt: c.createdAt,
                updatedAt: c.updatedAt,
                deletedAt: c.deletedAt,
                board: c.board,
                remoteId: r.remoteId,
                rev: r.rev,
                boardRev: r.boardRev,
                syncedAt: c.syncedAt,
                remoteUpdated: r.remoteUpdated,
                shared: c.shared,
              )
            : c,
      );
    } else if (r != null) {
      out.add(r);
    }
  }
  final have = {for (final n in out) n.id};
  for (final r in after) {
    if (!have.contains(r.id) && !wasBy.containsKey(r.id)) out.add(r);
  }
  return out;
}
