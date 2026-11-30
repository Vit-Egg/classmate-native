import 'dart:convert';
import 'dart:math';

import 'package:classmate/app/nav.dart';
import 'package:classmate/app/search.dart';
import 'package:classmate/data/notes/notes_store.dart';
import 'package:classmate/data/personal/personal_store.dart';
import 'package:classmate/data/study/gemini.dart';
import 'package:classmate/data/study/study.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeAi extends Gemini {
  final calls = <String>[];
  @override
  Future<String> generate({required String system, required String user, bool json = false, double temperature = 0.4, int maxTokens = 8192}) async {
    calls.add(user);
    if (!json) return '## Pohyb\n- **Rychlost** je dráha za čas: \$v = s / t\$\n${'Text souhrnu. ' * 40}';
    if (system.contains('kartiček')) return jsonEncode([for (var i = 0; i < 8; i++) {'q': 'Otázka $i', 'a': 'Odpověď $i'}]);
    return jsonEncode([
      for (var i = 0; i < 6; i++) {'q': 'Kolik je $i + 1?', 'options': ['${i + 1}', '${i + 2}', '${i + 3}', '${i + 4}'], 'correct': 0, 'why': 'Sčítání.'},
    ]);
  }
}

PNote _note(String title, String subject, String text, int at) => PNote(id: title, title: title, subject: subject, doc: const {'type': 'doc'}, text: text, createdAt: at, updatedAt: at);

void main() {
  test('kartičky a otázky z odpovědi AI (i v bloku ```json)', () {
    final cards = parseCards('```json\n${jsonEncode([for (var i = 0; i < 6; i++) {'q': 'q$i', 'a': 'a$i'}, {'q': '', 'a': 'prázdná se zahodí'}])}\n```');
    expect(cards.length, 6);
    final quiz = parseQuiz(jsonEncode([
      for (var i = 0; i < 5; i++) {'q': 'Q$i', 'options': ['A', 'B', 'C', 'D'], 'correct': 2, 'why': ''},
      {'q': 'špatná', 'options': ['A', 'A', 'B', 'C'], 'correct': 0},
    ]), Random(3));
    expect(quiz.length, 5);
    for (final q in quiz) {
      expect(q.options[q.correct], 'C', reason: 'po zamíchání musí index ukazovat pořád na správnou odpověď');
    }
    expect(() => parseCards('[]'), throwsA(isA<AiError>()));
  });

  test('podklady: jen poznámky k předmětu, nejnovější první, ne smazané', () {
    final notes = [
      _note('Stará', 'Fyzika', 'x' * 100, 1),
      _note('Nová', 'fyzika', 'y' * 100, 5),
      _note('Krátká', 'Fyzika', 'krátké', 9),
      _note('Matika', 'Matematika', 'z' * 100, 9),
    ];
    expect(notesFor('Fyzika', notes).map((n) => n.title), ['Nová', 'Stará']);
  });

  test('celá sada: souhrn, kartičky, procvičování; otisk pozná změnu poznámek', () async {
    final ai = FakeAi();
    const t = StudyTest(key: 'p:1', subject: 'Fyzika', date: '2026-12-05', topic: 'pohyb');
    final notes = notesFor('Fyzika', [_note('Hodina', 'Fyzika', 'Rychlost a dráha. ' * 10, 1)]);
    final steps = <int>[];
    final set = await generateSet(ai, t, notes, steps.add);
    expect(steps, [0, 1, 2]);
    expect(set.summary, contains('## Pohyb'));
    expect(set.cards.length, 8);
    expect(set.quiz.length, 6);
    expect(ai.calls.first, contains('Rychlost a dráha'));
    expect(ai.calls.first, contains('Zadání testu nebo zkoušení: pohyb'));
    final round = StudySet.fromJson(jsonDecode(jsonEncode(set.toJson())) as Map);
    expect(round.cards.length, 8);
    expect(round.fingerprint, set.fingerprint);
    expect(fingerprintOf(t, notesFor('Fyzika', [_note('Hodina', 'Fyzika', 'Úplně jiné poznámky. ' * 10, 2)])), isNot(set.fingerprint));
  });

  test('vyhledávání bez diakritiky: stránky, poznámky, předměty, úkoly', () {
    final hits = searchAll(
      'cestina',
      pages: navItems,
      notes: [_note('Čeština – sloh', 'Čeština', 'úvaha', 1)],
      subjects: ['Čeština', 'Matematika'],
      personal: PersonalData(tasks: [PTask(id: 't', title: 'Čeština: přečíst knihu', createdAt: 1, updatedAt: 1)]),
    );
    expect(hits.map((h) => h.kind), containsAll(['Předmět', 'Poznámka', 'Úkol']));
    expect(hits.first.kind, 'Předmět', reason: 'přesná shoda začátku názvu je první');
    expect(searchAll('znamk', pages: navItems, notes: const [], subjects: const [], personal: const PersonalData()).first.path, '/znamky');
    expect(searchAll('', pages: navItems, notes: const [], subjects: const [], personal: const PersonalData()).length, navItems.length);
    expect(fold('Žluťoučký kůň'), 'zlutoucky kun');
  });
}
