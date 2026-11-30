import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

/// Osobní úkol (bez třídy uložený jen v zařízení; později se synchronizuje přes třídu nebo classmate-sync).
@immutable
class PTask {
  const PTask({
    required this.id,
    required this.title,
    this.subject,
    this.due,
    this.note = '',
    this.done = false,
    this.doneAt,
    required this.createdAt,
    required this.updatedAt,
    this.remoteId,
    this.syncedAt,
  });

  final String id;
  final String title;
  final String? subject;

  /// YYYY-MM-DD
  final String? due;
  final String note;
  final bool done;

  /// kdy byl úkol odškrtnut (ms) – pro trofeje
  final int? doneAt;
  final int createdAt;
  final int updatedAt;

  /// id na serveru třídy (soukromý úkol) a kdy se naposledy shodoval se serverem (updatedAt v tu chvíli)
  final int? remoteId;
  final int? syncedAt;

  /// Stav po synchronizaci: hodnoty ze serveru nebo jen nové propojení (updatedAt = syncedAt, tj. „bez neodeslaných změn“).
  PTask synced({int? remoteId, String? title, String? Function()? subject, String? Function()? due, String? note, bool? done}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final d = done ?? this.done;
    return PTask(
      id: id,
      title: title ?? this.title,
      subject: subject != null ? subject() : this.subject,
      due: due != null ? due() : this.due,
      note: note ?? this.note,
      done: d,
      doneAt: d ? (doneAt ?? now) : null,
      createdAt: createdAt,
      updatedAt: now,
      remoteId: remoteId ?? this.remoteId,
      syncedAt: now,
    );
  }

  bool get dirty => remoteId == null || syncedAt == null || updatedAt > syncedAt!;

  /// Bez propojení se serverem (po přechodu na jiný účet nebo server).
  PTask unlinked() => PTask(id: id, title: title, subject: subject, due: due, note: note, done: done, doneAt: doneAt, createdAt: createdAt, updatedAt: updatedAt);

  PTask copyWith({String? title, String? Function()? subject, String? Function()? due, String? note, bool? done}) => PTask(
    id: id,
    title: title ?? this.title,
    subject: subject != null ? subject() : this.subject,
    due: due != null ? due() : this.due,
    note: note ?? this.note,
    done: done ?? this.done,
    doneAt: done == null ? doneAt : (done ? (doneAt ?? DateTime.now().millisecondsSinceEpoch) : null),
    createdAt: createdAt,
    updatedAt: DateTime.now().millisecondsSinceEpoch,
    remoteId: remoteId,
    syncedAt: syncedAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'subject': subject,
    'due': due,
    'note': note,
    'done': done,
    'doneAt': doneAt,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
    'remoteId': remoteId,
    'syncedAt': syncedAt,
  };

  factory PTask.fromJson(Map<String, dynamic> j) => PTask(
    id: j['id'] as String,
    title: j['title'] as String? ?? '',
    subject: j['subject'] as String?,
    due: j['due'] as String?,
    note: j['note'] as String? ?? '',
    done: j['done'] == true,
    doneAt: (j['doneAt'] as num?)?.toInt(),
    createdAt: (j['createdAt'] as num?)?.toInt() ?? 0,
    updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
    remoteId: (j['remoteId'] as num?)?.toInt(),
    syncedAt: (j['syncedAt'] as num?)?.toInt(),
  );
}

/// Osobní test nebo zkoušení.
@immutable
class PTest {
  const PTest({
    required this.id,
    required this.subject,
    required this.date,
    this.topic = '',
    this.oral = false,
    this.makeup = false,
    required this.createdAt,
    required this.updatedAt,
    this.remoteId,
    this.syncedAt,
  });

  final String id;
  final String subject;

  /// YYYY-MM-DD
  final String date;
  final String topic;
  final bool oral;
  final bool makeup;
  final int createdAt;
  final int updatedAt;
  final int? remoteId;
  final int? syncedAt;

  bool get dirty => remoteId == null || syncedAt == null || updatedAt > syncedAt!;

  /// Bez propojení se serverem (po přechodu na jiný účet nebo server).
  PTest unlinked() => PTest(id: id, subject: subject, date: date, topic: topic, oral: oral, makeup: makeup, createdAt: createdAt, updatedAt: updatedAt);

  PTest synced({int? remoteId, String? date, String? topic, bool? oral, bool? makeup, String? subject}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return PTest(
      id: id,
      subject: subject ?? this.subject,
      date: date ?? this.date,
      topic: topic ?? this.topic,
      oral: oral ?? this.oral,
      makeup: makeup ?? this.makeup,
      createdAt: createdAt,
      updatedAt: now,
      remoteId: remoteId ?? this.remoteId,
      syncedAt: now,
    );
  }

  PTest copyWith({String? subject, String? date, String? topic, bool? oral, bool? makeup}) => PTest(
    id: id,
    subject: subject ?? this.subject,
    date: date ?? this.date,
    topic: topic ?? this.topic,
    oral: oral ?? this.oral,
    makeup: makeup ?? this.makeup,
    createdAt: createdAt,
    updatedAt: DateTime.now().millisecondsSinceEpoch,
    remoteId: remoteId,
    syncedAt: syncedAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'subject': subject,
    'date': date,
    'topic': topic,
    'oral': oral,
    'makeup': makeup,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
    'remoteId': remoteId,
    'syncedAt': syncedAt,
  };

  factory PTest.fromJson(Map<String, dynamic> j) => PTest(
    id: j['id'] as String,
    subject: j['subject'] as String? ?? '',
    date: j['date'] as String? ?? '',
    topic: j['topic'] as String? ?? '',
    oral: j['oral'] == true,
    makeup: j['makeup'] == true,
    createdAt: (j['createdAt'] as num?)?.toInt() ?? 0,
    updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
    remoteId: (j['remoteId'] as num?)?.toInt(),
    syncedAt: (j['syncedAt'] as num?)?.toInt(),
  );
}

/// Vlastní událost v kalendáři (zubař, trénink, výlet…).
@immutable
class PEvent {
  const PEvent({required this.id, required this.date, required this.title, this.start, this.end, this.note = '', required this.createdAt, required this.updatedAt, this.remoteId, this.syncedAt});

  final String id;

  /// YYYY-MM-DD
  final String date;
  final String title;

  /// HH:MM, volitelné
  final String? start;
  final String? end;
  final String note;
  final int createdAt;
  final int updatedAt;
  final int? remoteId;
  final int? syncedAt;

  bool get dirty => remoteId == null || syncedAt == null || updatedAt > syncedAt!;

  /// Bez propojení se serverem (po přechodu na jiný účet nebo server).
  PEvent unlinked() => PEvent(id: id, date: date, title: title, start: start, end: end, note: note, createdAt: createdAt, updatedAt: updatedAt);

  PEvent synced({int? remoteId, String? date, String? title, String? Function()? start, String? Function()? end, String? note}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return PEvent(
      id: id,
      date: date ?? this.date,
      title: title ?? this.title,
      start: start != null ? start() : this.start,
      end: end != null ? end() : this.end,
      note: note ?? this.note,
      createdAt: createdAt,
      updatedAt: now,
      remoteId: remoteId ?? this.remoteId,
      syncedAt: now,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'date': date,
    'title': title,
    'start': start,
    'end': end,
    'note': note,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
    'remoteId': remoteId,
    'syncedAt': syncedAt,
  };

  factory PEvent.fromJson(Map<String, dynamic> j) => PEvent(
    id: j['id'] as String,
    date: j['date'] as String? ?? '',
    title: j['title'] as String? ?? '',
    start: j['start'] as String?,
    end: j['end'] as String?,
    note: j['note'] as String? ?? '',
    createdAt: (j['createdAt'] as num?)?.toInt() ?? 0,
    updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
    remoteId: (j['remoteId'] as num?)?.toInt(),
    syncedAt: (j['syncedAt'] as num?)?.toInt(),
  );
}

@immutable
class PersonalData {
  const PersonalData({this.tasks = const [], this.tests = const [], this.events = const [], this.deleted = const []});
  final List<PTask> tasks;
  final List<PTest> tests;
  final List<PEvent> events;

  /// Smazané položky, které už byly na serveru třídy („task:12“, „test:5“, „event:7“) – smažou se tam při další synchronizaci.
  final List<String> deleted;

  PersonalData copyWith({List<PTask>? tasks, List<PTest>? tests, List<PEvent>? events, List<String>? deleted}) =>
      PersonalData(tasks: tasks ?? this.tasks, tests: tests ?? this.tests, events: events ?? this.events, deleted: deleted ?? this.deleted);

  Map<String, dynamic> toJson() => {
    'v': 1,
    'tasks': [for (final t in tasks) t.toJson()],
    'tests': [for (final t in tests) t.toJson()],
    'events': [for (final e in events) e.toJson()],
    'deleted': deleted,
  };

  factory PersonalData.fromJson(Map<String, dynamic> j) => PersonalData(
    tasks: [for (final t in (j['tasks'] as List? ?? const [])) PTask.fromJson((t as Map).cast<String, dynamic>())],
    tests: [for (final t in (j['tests'] as List? ?? const [])) PTest.fromJson((t as Map).cast<String, dynamic>())],
    events: [for (final e in (j['events'] as List? ?? const [])) PEvent.fromJson((e as Map).cast<String, dynamic>())],
    deleted: [for (final d in (j['deleted'] as List? ?? const [])) '$d'],
  );
}

/// Soubor s osobními daty ve složce aplikace. Zápis přes dočasný soubor, aby se při pádu nic neztratilo.
class PersonalFile {
  PersonalFile(this.file);
  final File? file;

  static Future<PersonalFile> open() async {
    final dir = await getApplicationSupportDirectory();
    return PersonalFile(File('${dir.path}${Platform.pathSeparator}personal.json'));
  }

  /// Jen v paměti (testy).
  factory PersonalFile.memory() => PersonalFile(null);

  PersonalData read() {
    final f = file;
    if (f == null || !f.existsSync()) return const PersonalData();
    try {
      return PersonalData.fromJson(jsonDecode(f.readAsStringSync()) as Map<String, dynamic>);
    } catch (_) {
      // poškozený soubor se nepřepíše, jen se odloží stranou
      try {
        f.copySync('${f.path}.broken-${DateTime.now().millisecondsSinceEpoch}');
      } catch (_) {}
      return const PersonalData();
    }
  }

  Future<void> write(PersonalData d) async {
    final f = file;
    if (f == null) return;
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(d.toJson()), flush: true);
    await tmp.rename(f.path);
  }
}

final personalFileProvider = Provider<PersonalFile>((ref) => throw UnimplementedError('přepíše se v main()'));

final personalProvider = NotifierProvider<PersonalStore, PersonalData>(PersonalStore.new);

final _rnd = Random.secure();
String newId() => '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${_rnd.nextInt(1 << 32).toRadixString(36)}';

class PersonalStore extends Notifier<PersonalData> {
  Future<void> _pending = Future.value();

  @override
  PersonalData build() => ref.read(personalFileProvider).read();

  void _set(PersonalData d) {
    state = d;
    // zápisy jdou za sebou (stejný dočasný soubor), aby se nepředbíhaly; chyba jednoho zápisu nezastaví další
    _pending = _pending.then((_) => ref.read(personalFileProvider).write(d)).catchError((_) {});
  }

  int get _now => DateTime.now().millisecondsSinceEpoch;

  PTask addTask({required String title, String? subject, String? due, String note = ''}) {
    final t = PTask(id: newId(), title: title.trim(), subject: subject, due: due, note: note.trim(), createdAt: _now, updatedAt: _now);
    _set(state.copyWith(tasks: [...state.tasks, t]));
    return t;
  }

  void updateTask(PTask t) => _set(state.copyWith(tasks: [for (final x in state.tasks) x.id == t.id ? t : x]));

  void toggleTask(String id) => _set(state.copyWith(tasks: [for (final x in state.tasks) x.id == id ? x.copyWith(done: !x.done) : x]));

  void deleteTask(String id) {
    final r = state.tasks.where((x) => x.id == id).firstOrNull?.remoteId;
    _set(state.copyWith(tasks: state.tasks.where((x) => x.id != id).toList(), deleted: [...state.deleted, if (r != null) 'task:$r']));
  }

  /// Test nebo zkoušení; s [weeklyUntil] se vytvoří každý týden ve stejný den až do toho data.
  List<PTest> addTest({required String subject, required String date, String topic = '', bool oral = false, bool makeup = false, String? weeklyUntil}) {
    final dates = <String>[date];
    if (weeklyUntil != null) {
      var d = DateTime.parse(date);
      final end = DateTime.parse(weeklyUntil);
      while (true) {
        d = DateTime(d.year, d.month, d.day + 7);
        if (d.isAfter(end) || dates.length >= 60) break;
        dates.add('${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}');
      }
    }
    final created = [for (final x in dates) PTest(id: newId(), subject: subject, date: x, topic: topic.trim(), oral: oral, makeup: makeup, createdAt: _now, updatedAt: _now)];
    _set(state.copyWith(tests: [...state.tests, ...created]));
    return created;
  }

  void updateTest(PTest t) => _set(state.copyWith(tests: [for (final x in state.tests) x.id == t.id ? t : x]));

  PEvent addEvent({required String date, required String title, String? start, String? end, String note = ''}) {
    final e = PEvent(id: newId(), date: date, title: title.trim(), start: start, end: end, note: note.trim(), createdAt: _now, updatedAt: _now);
    _set(state.copyWith(events: [...state.events, e]));
    return e;
  }

  void updateEvent(PEvent e) => _set(state.copyWith(events: [for (final x in state.events) x.id == e.id ? e : x]));

  void deleteEvent(String id) {
    final r = state.events.where((x) => x.id == id).firstOrNull?.remoteId;
    _set(state.copyWith(events: state.events.where((x) => x.id != id).toList(), deleted: [...state.deleted, if (r != null) 'event:$r']));
  }

  void deleteTest(String id) {
    final r = state.tests.where((x) => x.id == id).firstOrNull?.remoteId;
    _set(state.copyWith(tests: state.tests.where((x) => x.id != id).toList(), deleted: [...state.deleted, if (r != null) 'test:$r']));
  }

  /// Výsledek synchronizace se zapíše do aktuálního stavu (viz [mergeSync]).
  void applySync(PersonalData before, PersonalData after) => _set(mergeSync(state, before, after));

  /// Odpojí místní data od serveru (jiný účet nebo server): zapomene propojení a čekající smazání, ať se nic nesmaže ani nepřepíše cizímu účtu.
  void detachFromServer() => _set(PersonalData(tasks: [for (final t in state.tasks) t.unlinked()], tests: [for (final t in state.tests) t.unlinked()], events: [for (final e in state.events) e.unlinked()]));
}

/// Výsledek synchronizace se zapíše do aktuálního stavu. Položku, kterou uživatel mezitím změnil, synchronizace nepřepíše
/// (odešle se příště), jen jí doplní propojení se serverem. [before] je stav, ze kterého synchronizace vycházela.
PersonalData mergeSync(PersonalData current, PersonalData before, PersonalData after) {
  final sent = before.deleted.toSet();
  return PersonalData(
    tasks: _merge<PTask>(
      current.tasks,
      before.tasks,
      after.tasks,
      (x) => x.id,
      (x) => x.updatedAt,
      (c, r) => PTask(
        id: c.id,
        title: c.title,
        subject: c.subject,
        due: c.due,
        note: c.note,
        done: c.done,
        doneAt: c.doneAt,
        createdAt: c.createdAt,
        updatedAt: c.updatedAt,
        remoteId: r.remoteId,
        syncedAt: c.syncedAt,
      ),
    ),
    tests: _merge<PTest>(
      current.tests,
      before.tests,
      after.tests,
      (x) => x.id,
      (x) => x.updatedAt,
      (c, r) =>
          PTest(id: c.id, subject: c.subject, date: c.date, topic: c.topic, oral: c.oral, makeup: c.makeup, createdAt: c.createdAt, updatedAt: c.updatedAt, remoteId: r.remoteId, syncedAt: c.syncedAt),
    ),
    events: _merge<PEvent>(
      current.events,
      before.events,
      after.events,
      (x) => x.id,
      (x) => x.updatedAt,
      (c, r) => PEvent(id: c.id, date: c.date, title: c.title, start: c.start, end: c.end, note: c.note, createdAt: c.createdAt, updatedAt: c.updatedAt, remoteId: r.remoteId, syncedAt: c.syncedAt),
    ),
    deleted: [...after.deleted, ...current.deleted.where((d) => !sent.contains(d))],
  );
}

List<T> _merge<T>(List<T> cur, List<T> was, List<T> res, String Function(T) id, int Function(T) upd, T Function(T cur, T res) keepLink) {
  final wasBy = {for (final x in was) id(x): x};
  final resBy = {for (final x in res) id(x): x};
  final out = <T>[];
  for (final c in cur) {
    final w = wasBy[id(c)];
    final r = resBy[id(c)];
    if (w == null || upd(w) != upd(c)) {
      out.add(r != null && w != null ? keepLink(c, r) : c); // nová nebo mezitím upravená položka zůstává
    } else if (r != null) {
      out.add(r);
    } // jinak ji synchronizace smazala (smazaná na serveru)
  }
  final have = {for (final x in out) id(x)};
  for (final r in res) {
    if (!have.contains(id(r)) && !wasBy.containsKey(id(r))) out.add(r); // nová ze serveru
  }
  return out;
}
