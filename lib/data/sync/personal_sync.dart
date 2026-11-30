/// Synchronizace osobních úkolů, testů a událostí přes server třídy.
/// Osobní položky se na serveru ukládají jako soukromé (vidí je jen uživatel, i na webu Classmate). Propojení drží remoteId.
///
/// Pravidla:
/// - nová položka v aplikaci → vytvoří se na serveru (soukromá)
/// - změněná v aplikaci (updatedAt > syncedAt) → odešle se; jinak vyhrává stav ze serveru (změna na webu)
/// - smazaná v aplikaci → smaže se na serveru; smazaná na serveru → zmizí z aplikace (pokud ji uživatel mezitím neměnil)
/// - soukromá položka ze serveru, kterou aplikace nezná → přidá se
library;

import '../../util/dates.dart';
import '../personal/personal_store.dart';

/// To, co synchronizace potřebuje od serveru (ClassClient; v testech falešný server).
abstract class SyncTransport {
  Future<dynamic> get(String path);
  Future<dynamic> post(String path, [Map<String, dynamic>? body]);
  Future<dynamic> put(String path, [Map<String, dynamic>? body]);
  Future<dynamic> patch(String path, [Map<String, dynamic>? body]);
  Future<dynamic> delete(String path);
}

class SyncReport {
  SyncReport();
  int pushed = 0;
  int pulled = 0;
  int deleted = 0;
  final skipped = <String>[];

  @override
  String toString() => 'odesláno $pushed, staženo $pulled, smazáno $deleted${skipped.isEmpty ? '' : ', přeskočeno ${skipped.length}'}';
}

List<Map<String, dynamic>> _list(dynamic j, String key) => j is Map && j[key] is List ? (j[key] as List).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList() : const [];

int? _int(dynamic v) => v is num ? v.toInt() : int.tryParse('$v');

String _fold(String s) => s.trim().toLowerCase();

/// Jedno kolo synchronizace. Vrací nový stav osobních dat (uloží ho PersonalStore.applySync).
Future<(PersonalData, SyncReport)> syncPersonal(PersonalData local, SyncTransport api, {String? today}) async {
  final rep = SyncReport();
  final day = today ?? todayIso();

  // 1) smazané v aplikaci
  final stillDeleted = <String>[];
  for (final d in local.deleted) {
    final parts = d.split(':');
    final path = switch (parts.first) {
      'task' => '/tasks/${parts.last}',
      'test' => '/tests/${parts.last}',
      'event' => '/calendar/events/${parts.last}',
      _ => null,
    };
    if (path == null) continue;
    try {
      await api.delete(path);
      rep.deleted++;
    } catch (e) {
      // už neexistuje = hotovo; jiná chyba = zkusí se příště
      if (!'$e'.toLowerCase().contains('neexist')) stillDeleted.add(d);
    }
  }
  final gone = {for (final d in local.deleted) d};

  // 2) stav na serveru (jen soukromé položky)
  final open = _list(await api.get('/tasks?status=open'), 'tasks');
  final done = _list(await api.get('/tasks?status=done'), 'tasks');
  final rTasks = {
    for (final t in [...open, ...done])
      if (t['private'] == true) _int(t['id'])!: t,
  };
  final rTests = {
    for (final t in _list(await api.get('/tests'), 'tests'))
      if (t['private'] == true) _int(t['id'])!: t,
  };
  // kalendář umí nejvýš 120 dní; starší a vzdálenější události se nechávají být
  final calFrom = addDays(day, -1), calTo = addDays(day, 118);
  final cal = _list(await api.get('/calendar?from=$calFrom&to=$calTo&kinds=other'), 'items');
  final rEvents = {
    for (final e in cal)
      if (e['private'] == true && e['id'] != null) _int(e['id'])!: e,
  };
  Map<String, int>? subjects;
  Future<int?> subjectId(String name) async {
    subjects ??= {for (final s in _list(await api.get('/subjects'), 'subjects')) _fold('${s['name']}'): _int(s['id'])!};
    return subjects![_fold(name)];
  }

  // 3) úkoly
  final tasks = <PTask>[];
  for (final t in local.tasks) {
    final r = t.remoteId == null ? null : rTasks.remove(t.remoteId);
    if (t.remoteId == null) {
      final sid = t.subject == null ? null : await subjectId(t.subject!);
      final res = await api.post('/tasks', {'client_id': t.id, 'title': t.title, 'private': true, 'subject_id': ?sid, 'due_date': ?t.due, if (t.note.isNotEmpty) 'note': t.note});
      final id = _int((res as Map)['id'])!;
      if (t.done) await api.put('/tasks/$id/done', {'done': true});
      tasks.add(t.synced(remoteId: id));
      rep.pushed++;
    } else if (r == null) {
      if (gone.contains('task:${t.remoteId}')) continue;
      if (t.dirty) {
        // smazaná na serveru, ale v aplikaci mezitím změněná → vytvoří se znovu
        final res = await api.post('/tasks', {'client_id': t.id, 'title': t.title, 'private': true, 'due_date': ?t.due, if (t.note.isNotEmpty) 'note': t.note});
        final id = _int((res as Map)['id'])!;
        if (t.done) await api.put('/tasks/$id/done', {'done': true});
        tasks.add(t.synced(remoteId: id));
        rep.pushed++;
      } else {
        rep.deleted++; // smazaná jinde
      }
    } else if (t.dirty) {
      await api.patch('/tasks/${t.remoteId}', {'title': t.title, 'due': ?t.due, 'note': t.note});
      if ((r['done'] == true) != t.done) await api.put('/tasks/${t.remoteId}/done', {'done': t.done});
      tasks.add(t.synced());
      rep.pushed++;
    } else {
      final changed = '${r['title']}' != t.title || r['due'] != t.due || '${r['note'] ?? ''}' != t.note || (r['done'] == true) != t.done;
      tasks.add(changed ? t.synced(title: '${r['title']}', due: () => r['due'] as String?, note: '${r['note'] ?? ''}', done: r['done'] == true) : t);
      if (changed) rep.pulled++;
    }
  }
  for (final r in rTasks.values) {
    final now = DateTime.now().millisecondsSinceEpoch;
    tasks.add(
      PTask(
        id: newId(),
        title: '${r['title']}',
        subject: r['subject'] as String?,
        due: r['due'] as String?,
        note: '${r['note'] ?? ''}',
        done: r['done'] == true,
        doneAt: r['done'] == true ? now : null,
        createdAt: now,
        updatedAt: now,
        remoteId: _int(r['id']),
        syncedAt: now,
      ),
    );
    rep.pulled++;
  }

  // 4) testy (server vrací jen nadcházející; proběhlé se nechávají být)
  final tests = <PTest>[];
  for (final t in local.tests) {
    final r = t.remoteId == null ? null : rTests.remove(t.remoteId);
    final past = t.date.compareTo(day) < 0;
    if (t.remoteId == null) {
      if (past) {
        tests.add(t);
        continue;
      }
      final sid = await subjectId(t.subject);
      if (sid == null) {
        rep.skipped.add('test ${t.subject} ${t.date}: předmět není v rozvrhu třídy');
        tests.add(t);
        continue;
      }
      final res = await api.post('/tests', {'client_id': t.id, 'subject_id': sid, 'date': t.date, if (t.topic.isNotEmpty) 'topic': t.topic, 'private': true, 'oral': t.oral, 'makeup': t.makeup, 'outside_lesson': true});
      tests.add(t.synced(remoteId: _int((res as Map)['id'])));
      rep.pushed++;
    } else if (r == null) {
      if (gone.contains('test:${t.remoteId}')) continue;
      if (past) {
        tests.add(t); // proběhlý test server nevypisuje – to není smazání
      } else if (t.dirty) {
        tests.add(PTest(id: t.id, subject: t.subject, date: t.date, topic: t.topic, oral: t.oral, makeup: t.makeup, createdAt: t.createdAt, updatedAt: t.updatedAt)); // znovu vytvořit příště
      } else {
        rep.deleted++;
      }
    } else if (t.dirty) {
      await api.patch('/tests/${t.remoteId}', {'date': t.date, 'topic': t.topic, 'oral': t.oral, 'outside_lesson': true});
      tests.add(t.synced());
      rep.pushed++;
    } else {
      final changed = '${r['date']}' != t.date || '${r['topic'] ?? ''}' != t.topic || (r['oral'] == true) != t.oral;
      tests.add(changed ? t.synced(date: '${r['date']}', topic: '${r['topic'] ?? ''}', oral: r['oral'] == true) : t);
      if (changed) rep.pulled++;
    }
  }
  for (final r in rTests.values) {
    final now = DateTime.now().millisecondsSinceEpoch;
    tests.add(
      PTest(
        id: newId(),
        subject: '${r['subject'] ?? ''}',
        date: '${r['date']}',
        topic: '${r['topic'] ?? ''}',
        oral: r['oral'] == true,
        makeup: r['makeup'] == true,
        createdAt: now,
        updatedAt: now,
        remoteId: _int(r['id']),
        syncedAt: now,
      ),
    );
    rep.pulled++;
  }

  // 5) vlastní události
  final events = <PEvent>[];
  bool inWindow(String d) => d.compareTo(calFrom) >= 0 && d.compareTo(calTo) <= 0;
  Map<String, dynamic> eventBody(PEvent e) => {'title': e.title, 'date': e.date, 'start': ?e.start, 'end': ?e.end, if (e.note.isNotEmpty) 'note': e.note};
  for (final e in local.events) {
    final r = e.remoteId == null ? null : rEvents.remove(e.remoteId);
    if (e.remoteId == null) {
      if (!inWindow(e.date)) {
        events.add(e);
        continue;
      }
      final res = await api.post('/calendar/events', {'client_id': e.id, ...eventBody(e), 'private': true});
      events.add(e.synced(remoteId: _int((res as Map)['id'])));
      rep.pushed++;
    } else if (r == null) {
      if (gone.contains('event:${e.remoteId}')) continue;
      if (!inWindow(e.date)) {
        events.add(e);
      } else if (e.dirty) {
        events.add(PEvent(id: e.id, date: e.date, title: e.title, start: e.start, end: e.end, note: e.note, createdAt: e.createdAt, updatedAt: e.updatedAt));
      } else {
        rep.deleted++;
      }
    } else if (e.dirty) {
      await api.put('/calendar/events/${e.remoteId}', eventBody(e));
      events.add(e.synced());
      rep.pushed++;
    } else {
      final changed = '${r['title']}' != e.title || '${r['date']}' != e.date || r['start'] != e.start || r['end'] != e.end || '${r['note'] ?? ''}' != e.note;
      events.add(changed ? e.synced(title: '${r['title']}', date: '${r['date']}', start: () => r['start'] as String?, end: () => r['end'] as String?, note: '${r['note'] ?? ''}') : e);
      if (changed) rep.pulled++;
    }
  }
  for (final r in rEvents.values) {
    final now = DateTime.now().millisecondsSinceEpoch;
    events.add(
      PEvent(
        id: newId(),
        date: '${r['date']}',
        title: '${r['title']}',
        start: r['start'] as String?,
        end: r['end'] as String?,
        note: '${r['note'] ?? ''}',
        createdAt: now,
        updatedAt: now,
        remoteId: _int(r['id']),
        syncedAt: now,
      ),
    );
    rep.pulled++;
  }

  return (PersonalData(tasks: tasks, tests: tests, events: events, deleted: stillDeleted), rep);
}
