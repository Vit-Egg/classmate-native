import 'package:classmate/data/personal/personal_store.dart';
import 'package:classmate/data/sync/personal_sync.dart';
import 'package:flutter_test/flutter_test.dart';

/// Falešný server třídy s úkoly, testy a vlastními událostmi (jen to, co synchronizace používá).
class FakeClass implements SyncTransport {
  int _next = 100;
  final tasks = <int, Map<String, dynamic>>{};
  final tests = <int, Map<String, dynamic>>{};
  final events = <int, Map<String, dynamic>>{};
  final calls = <String>[];

  Map<String, dynamic>? _q(String path) => null;

  @override
  Future<dynamic> get(String path) async {
    calls.add('GET $path');
    final p = Uri.parse(path);
    switch (p.path) {
      case '/tasks':
        final done = p.queryParameters['status'] == 'done';
        return {'tasks': tasks.values.where((t) => (t['done'] == true) == done).toList()};
      case '/tests':
        return {'tests': tests.values.toList()};
      case '/calendar':
        return {'items': events.values.map((e) => {...e, 'type': 'other'}).toList()};
      case '/subjects':
        return {'subjects': [{'id': 7, 'name': 'Matematika'}]};
    }
    return _q(path);
  }

  @override
  Future<dynamic> post(String path, [Map<String, dynamic>? body]) async {
    calls.add('POST $path');
    final id = _next++;
    final b = {...?body, 'id': id};
    if (path == '/tasks') tasks[id] = {...b, 'due': b['due_date'], 'done': false};
    if (path == '/tests') tests[id] = {...b, 'subject': 'Matematika'};
    if (path == '/calendar/events') events[id] = b;
    return {'created': true, 'id': id};
  }

  @override
  Future<dynamic> put(String path, [Map<String, dynamic>? body]) async {
    calls.add('PUT $path');
    final m = RegExp(r'^/tasks/(\d+)/done$').firstMatch(path);
    if (m != null) tasks[int.parse(m.group(1)!)]!['done'] = body!['done'];
    final e = RegExp(r'^/calendar/events/(\d+)$').firstMatch(path);
    if (e != null) events[int.parse(e.group(1)!)]!.addAll(body!);
    return {};
  }

  @override
  Future<dynamic> patch(String path, [Map<String, dynamic>? body]) async {
    calls.add('PATCH $path');
    final m = RegExp(r'^/tasks/(\d+)$').firstMatch(path);
    if (m != null) tasks[int.parse(m.group(1)!)]!.addAll(body!);
    final t = RegExp(r'^/tests/(\d+)$').firstMatch(path);
    if (t != null) tests[int.parse(t.group(1)!)]!.addAll(body!);
    return {};
  }

  @override
  Future<dynamic> delete(String path) async {
    calls.add('DELETE $path');
    final id = int.parse(path.split('/').last);
    if (path.startsWith('/tasks')) tasks.remove(id);
    if (path.startsWith('/tests')) tests.remove(id);
    if (path.startsWith('/calendar')) events.remove(id);
    return {};
  }
}

const today = '2026-11-28';

PTask _task(String title, {bool done = false}) => PTask(id: newId(), title: title, done: done, createdAt: 1, updatedAt: 1);

void main() {
  test('nové osobní položky se nahrají jako soukromé a propojí se', () async {
    final srv = FakeClass();
    final local = PersonalData(
      tasks: [_task('Úkol A'), _task('Hotový', done: true)],
      tests: [PTest(id: 't1', subject: 'Matematika', date: '2026-12-03', topic: 'zlomky', createdAt: 1, updatedAt: 1)],
      events: [PEvent(id: 'e1', date: '2026-12-01', title: 'Zubař', start: '14:00', createdAt: 1, updatedAt: 1)],
    );
    final (out, rep) = await syncPersonal(local, srv, today: today);
    expect(rep.pushed, 4);
    expect(srv.tasks.values.every((t) => t['private'] == true), isTrue);
    expect(srv.tasks.values.where((t) => t['done'] == true).length, 1);
    expect(srv.tests.values.single['subject_id'], 7);
    expect(srv.events.values.single['private'], isTrue);
    expect(out.tasks.every((t) => t.remoteId != null && !t.dirty), isTrue);
    expect(out.tests.single.remoteId, isNotNull);
    expect(out.events.single.remoteId, isNotNull);

    // druhé kolo bez změn nic neposílá
    srv.calls.clear();
    final (_, rep2) = await syncPersonal(out, srv, today: today);
    expect(rep2.pushed + rep2.pulled + rep2.deleted, 0);
    expect(srv.calls.where((c) => !c.startsWith('GET')), isEmpty);
  });

  test('změna na webu se stáhne, změna v aplikaci se odešle', () async {
    final srv = FakeClass();
    var (data, _) = await syncPersonal(PersonalData(tasks: [_task('Původní')]), srv, today: today);
    final rid = data.tasks.single.remoteId!;

    srv.tasks[rid]!['title'] = 'Upraveno na webu';
    (data, _) = await syncPersonal(data, srv, today: today);
    expect(data.tasks.single.title, 'Upraveno na webu');

    await Future<void>.delayed(const Duration(milliseconds: 5)); // úprava až po synchronizaci
    final edited = data.tasks.single.copyWith(title: 'Upraveno v aplikaci', done: true);
    (data, _) = await syncPersonal(data.copyWith(tasks: [edited]), srv, today: today);
    expect(srv.tasks[rid]!['title'], 'Upraveno v aplikaci');
    expect(srv.tasks[rid]!['done'], isTrue);
    expect(data.tasks.single.dirty, isFalse);
  });

  test('soukromá položka z webu se přidá, cizí (třídní) ne', () async {
    final srv = FakeClass();
    srv.tasks[1] = {'id': 1, 'title': 'Z webu', 'private': true, 'done': false};
    srv.tasks[2] = {'id': 2, 'title': 'Úkol třídy', 'done': false};
    srv.events[3] = {'id': 3, 'title': 'Trénink', 'date': '2026-12-02', 'private': true};
    final (out, _) = await syncPersonal(const PersonalData(), srv, today: today);
    expect(out.tasks.map((t) => t.title), ['Z webu']);
    expect(out.events.single.title, 'Trénink');
  });

  test('mazání v aplikaci i na webu', () async {
    final srv = FakeClass();
    var (data, _) = await syncPersonal(PersonalData(tasks: [_task('Smažu v aplikaci'), _task('Smažu na webu')]), srv, today: today);
    final a = data.tasks.firstWhere((t) => t.title.contains('aplikaci'));
    final b = data.tasks.firstWhere((t) => t.title.contains('webu'));

    srv.tasks.remove(b.remoteId);
    data = data.copyWith(tasks: data.tasks.where((t) => t.id != a.id).toList(), deleted: ['task:${a.remoteId}']);
    (data, _) = await syncPersonal(data, srv, today: today);
    expect(srv.tasks, isEmpty);
    expect(data.tasks, isEmpty);
    expect(data.deleted, isEmpty);
  });

  test('test s předmětem, který třída nemá, zůstane jen v aplikaci', () async {
    final srv = FakeClass();
    final (out, rep) = await syncPersonal(PersonalData(tests: [PTest(id: 'x', subject: 'Klavír', date: '2026-12-05', createdAt: 1, updatedAt: 1)]), srv, today: today);
    expect(srv.tests, isEmpty);
    expect(out.tests.single.remoteId, isNull);
    expect(rep.skipped, isNotEmpty);
  });

  test('applySync nepřepíše položku, kterou uživatel mezitím změnil', () {
    final before = PersonalData(tasks: [PTask(id: 'a', title: 'A', createdAt: 1, updatedAt: 1)]);
    final after = PersonalData(tasks: [PTask(id: 'a', title: 'A', createdAt: 1, updatedAt: 5, remoteId: 9, syncedAt: 5)]);
    final current = PersonalData(tasks: [PTask(id: 'a', title: 'A změněno', createdAt: 1, updatedAt: 3), PTask(id: 'b', title: 'nový', createdAt: 4, updatedAt: 4)]);
    final merged = mergeSync(current, before, after);
    expect(merged.tasks.first.title, 'A změněno');
    expect(merged.tasks.first.remoteId, 9, reason: 'propojení se serverem se nesmí ztratit (jinak by vznikl duplikát)');
    expect(merged.tasks.first.dirty, isTrue);
    expect(merged.tasks.map((t) => t.id), ['a', 'b']);
  });
}
