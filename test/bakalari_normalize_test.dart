import 'package:classmate/data/bakalari/client.dart';
import 'package:classmate/data/bakalari/models.dart';
import 'package:classmate/data/bakalari/normalize.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('adresa', () {
    test('ořízne odkaz z prohlížeče, zachová podsložku', () {
      expect(normalizeBaseUrl('https://bakalari.skola.cz/login'), 'https://bakalari.skola.cz');
      expect(normalizeBaseUrl('https://bakalari.dubno.cz/bakaweb/next/prehled.aspx'), 'https://bakalari.dubno.cz/bakaweb');
      expect(normalizeBaseUrl('bakalari.skola.cz'), 'https://bakalari.skola.cz');
    });
    test('odmítne http a vnitřní adresy', () {
      expect(() => normalizeBaseUrl('http://bakalari.skola.cz'), throwsA(isA<BakalariError>()));
      expect(() => normalizeBaseUrl('https://192.168.0.10'), throwsA(isA<BakalariError>()));
      expect(() => normalizeBaseUrl('https://localhost'), throwsA(isA<BakalariError>()));
    });
  });

  test('známky: hodnota, minus, N, procenta, body, váha', () {
    expect(markValue('1-'), 1.5);
    expect(markValue('3'), 3);
    expect(markValue('N'), null);
    final d = normalizeMarks({
      'Subjects': [
        {
          'Subject': {'Id': 'M', 'Name': 'Matematika'},
          'AverageText': '1,50',
          'Marks': [
            {'Id': 'a', 'MarkText': '1', 'Weight': 2, 'MarkDate': '2026-10-01T00:00:00+02:00', 'Caption': 'Test'},
            {'Id': 'b', 'MarkText': '2-', 'Weight': 1, 'MarkDate': '2026-10-05T00:00:00+02:00'},
            {'Id': 'c', 'MarkText': '85 %', 'Weight': 1, 'MarkDate': '2026-10-06'},
            {'Id': 'd', 'IsPoints': true, 'PointsText': '18', 'MaxPoints': 20, 'CalculatedMarkText': '1', 'Weight': 1, 'MarkDate': '2026-10-07'},
          ],
        },
      ],
    });
    final m = d.subjects.single.marks;
    expect(m[0].value, 1);
    expect(m[0].weight, 2);
    expect(m[0].date, '2026-10-01');
    expect(m[1].value, 2.5);
    expect(m[1].caption, 'Známka');
    expect(m[2].value, null);
    expect(m[2].percent, 85);
    expect(m[3].text, '18/20');
    expect(m[3].percent, 90);
    expect(m[3].value, 1);
    expect(weightedAverage(m), closeTo((1 * 2 + 2.5 + 1) / 4, 1e-9));
  });

  test('rozvrh: předměty, suplování, zrušená hodina, skupiny', () {
    final t = normalizeTimetable({
      'Hours': [
        {'Id': 3, 'Caption': '1', 'BeginTime': '8:00', 'EndTime': '8:45'},
        {'Id': 4, 'Caption': '2', 'BeginTime': '8:55', 'EndTime': '9:40'},
      ],
      'Subjects': [
        {'Id': 'Ch', 'Name': 'Chemie', 'Abbrev': 'Ch'},
      ],
      'Teachers': [
        {'Id': 'T1', 'Abbrev': 'Nov', 'Name': 'Jan Novák'},
      ],
      'Rooms': [
        {'Id': 'R1', 'Abbrev': '204', 'Name': 'Laboratoř'},
      ],
      'Groups': [
        {'Id': 'G1', 'Abbrev': '1.B', 'Name': '1.B'},
        {'Id': 'G2', 'Abbrev': 'sk1', 'Name': 'skupina 1'},
      ],
      'Days': [
        {
          'DayOfWeek': 1,
          'Date': '2026-11-23T00:00:00+01:00',
          'Atoms': [
            {'HourId': 3, 'SubjectId': 'Ch', 'TeacherId': 'T1', 'RoomId': 'R1', 'GroupIds': ['G1']},
            {
              'HourId': 4,
              'GroupIds': ['G2'],
              'Change': {'ChangeType': 'Canceled', 'Description': 'Odpadá z důvodu akce'},
            },
          ],
        },
      ],
    });
    expect(t.hours.map((h) => h.hour), [1, 2]);
    expect(t.days.single.date, '2026-11-23');
    final a = t.lessons[0];
    expect([a.subject, a.teacher, a.teacherName, a.room, a.roomName, a.hour], ['Chemie', 'Nov', 'Jan Novák', '204', 'Laboratoř', 1]);
    expect(a.groupLabels, ['celá třída']);
    final b = t.lessons[1];
    expect(b.change?.kind, ChangeKind.cancelled);
    expect(b.change?.label, 'Odpadá');
    expect(b.change?.text, 'Odpadá z důvodu akce');
    expect(b.subject, 'Zrušeno');
    expect(b.groupLabels, ['sk1 skupina 1']);
  });

  test('absence: součet, řazení, bez prázdného předmětu', () {
    final a = normalizeAbsence({
      'PercentageThreshold': 0,
      'Absences': [
        {'Date': '2026-10-01T00:00:00', 'Ok': 3, 'Missed': 1, 'Unsolved': 1},
        {'Date': '2026-11-01T00:00:00', 'Ok': 2},
      ],
      'AbsencesPerSubject': [
        {'SubjectName': 'Matematika', 'LessonsCount': 40, 'Base': 3},
        {'SubjectName': ' ', 'LessonsCount': 10, 'Base': 1},
      ],
    });
    expect(a.threshold, 0.25);
    expect(a.days.first.date, '2026-11-01');
    expect(a.days.last.hours, 5);
    expect(a.subjects.map((s) => s.name), ['Matematika']);
  });

  test('Komens: HTML na prostý text', () {
    expect(toPlainText('<p>Ahoj&nbsp;třído</p><ul><li>bod</li></ul>'), 'Ahoj třído\n• bod');
    expect(toPlainText('&lt;b&gt;tučně&lt;/b&gt; &amp; dál'), 'tučně & dál');
    final m = normalizeKomens({'Id': '1', 'Title': ' ', 'Read': false, 'Sender': {'Name': 'Třídní'}});
    expect(m.title, '(bez předmětu)');
    expect(m.read, false);
    expect(m.sender, 'Třídní');
  });

  test('Komens: typy zpráv, skupiny a výběr příjemců', () {
    final t = normalizeKomensTypes({
      'MessageTypes': [
        {
          'Abbreviation': 'OBECNA',
          'Name': 'Obecná zpráva',
          'HasTitle': true,
          'ShowEmailNotification': true,
          'RecipientsTypes': [
            {
              'Code': 'U',
              'Name': 'Učitelé',
              'TypeOfSelection': 'MANY',
              'Recipients': [
                {'Code': 'T1', 'DisplayName': 'Mgr. Novák', 'IsDefault': true},
                {'Code': '', 'Name': 'bez kódu'},
              ],
            },
            {'Code': 'V', 'Name': 'Vedení', 'TypeOfSelection': 'ZERO'},
          ],
        },
        {'Abbreviation': 'HOD', 'Name': 'Hodnocení', 'SuperType': 'Rating'},
        {'Name': 'bez zkratky'},
      ],
    });
    expect(t.length, 1);
    expect(t.single.code, 'OBECNA');
    expect(t.single.canEmail, true);
    expect(t.single.groups.map((g) => g.selection), [KomensSelection.many, KomensSelection.none]);
    expect(t.single.groups.first.recipients.single.name, 'Mgr. Novák');
    expect(t.single.groups.first.recipients.single.isDefault, true);
  });
}
