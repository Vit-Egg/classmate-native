import 'package:classmate/data/bakalari/models.dart';
import 'package:classmate/features/rozvrh/timetable_view.dart';
import 'package:classmate/theme/cm_theme.dart';
import 'package:classmate/util/dates.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ukázkový týden: běžné hodiny, dělená hodina (dvě skupiny), zrušená hodina, suplování, samostudium a celodenní akce v pátek.
Timetable sample() {
  const hours = [TtHour(1, '8:00', '8:45'), TtHour(2, '8:55', '9:40'), TtHour(3, '10:00', '10:45'), TtHour(4, '10:55', '11:40')];
  Lesson l(int day, int hour, String subject, {String room = '204', String teacher = 'Nov', LessonChange? change, List<String> groups = const []}) => Lesson(
        day: day,
        hour: hour,
        subject: subject,
        subjectId: change?.kind == ChangeKind.cancelled ? '' : subject,
        room: room,
        teacher: teacher,
        groups: groups,
        cycles: const [],
        change: change,
        theme: 'Opakování',
        teacherName: 'Jan Novák',
      );
  return Timetable(
    hours: hours,
    days: const [TtDay(1), TtDay(2), TtDay(3), TtDay(4), TtDay(5, description: 'Exkurze do muzea')],
    lessons: [
      l(1, 1, 'Matematika'),
      l(1, 2, 'Český jazyk a literatura'),
      l(1, 3, 'Anglický jazyk', groups: ['sk1']),
      l(1, 3, 'Německý jazyk', groups: ['sk2']),
      l(2, 1, 'Chemie', change: const LessonChange(ChangeKind.cancelled, 'Odpadá')),
      l(2, 2, 'Fyzika', change: const LessonChange(ChangeKind.substitution, 'Suplování', 'za Mgr. Dvořák')),
      l(3, 1, 'Informatika', room: 'SamS'),
      l(3, 4, 'Tělesná výchova'),
      l(4, 2, 'Dějepis'),
      l(5, 1, 'Biologie'),
    ],
    subjects: const [],
    groups: const [],
  );
}

Future<void> pump(WidgetTester t, Size size, Widget child, {bool dark = false}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(dark: dark, accentId: 'mint'),
    home: Scaffold(body: SingleChildScrollView(padding: const EdgeInsets.all(20), child: child)),
  ));
  await t.pump(const Duration(milliseconds: 300));
}

void main() {
  final monday = mondayOf(todayIso());

  testWidgets('počítač, na šířku: dny, hodiny, celodenní akce, bez přetečení', (t) async {
    await pump(t, const Size(1280, 900), TimetableView(tt: sample(), monday: monday, permanent: false));
    expect(t.takeException(), isNull);
    for (final d in ['Pondělí', 'Úterý', 'Středa', 'Čtvrtek', 'Pátek']) {
      expect(find.text(d), findsOneWidget);
    }
    expect(find.text('Matematika'), findsOneWidget);
    expect(find.text('Anglický jazyk'), findsOneWidget);
    expect(find.text('Německý jazyk'), findsOneWidget);
    expect(find.text('Exkurze do muzea'), findsOneWidget);
    // pátek je jedna sloučená buňka – Biologie se v mřížce neukáže
    expect(find.text('Biologie'), findsNothing);
    expect(find.text('Odpadá'), findsOneWidget);
    expect(find.text('Suplování'), findsOneWidget);
    expect(find.textContaining('Samostudium'), findsOneWidget);
  });

  testWidgets('počítač, na výšku a tmavý motiv', (t) async {
    await pump(t, const Size(1280, 900), TimetableView(tt: sample(), monday: monday, permanent: false, vertical: true), dark: true);
    expect(t.takeException(), isNull);
    expect(find.text('Matematika'), findsOneWidget);
    expect(find.text('Exkurze do muzea'), findsOneWidget);
  });

  testWidgets('úzké okno (pod 700 px) se posouvá do strany, nepřeteče', (t) async {
    await pump(t, const Size(900, 900), TimetableView(tt: sample(), monday: monday, permanent: false));
    expect(t.takeException(), isNull);
  });

  testWidgets('telefon: záložky dnů a seznam hodin s volnem', (t) async {
    await pump(t, const Size(390, 844), TimetableView(tt: sample(), monday: monday, permanent: false));
    expect(t.takeException(), isNull);
    // záložka Po
    await t.tap(find.text('Po'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Matematika'), findsOneWidget);
    // středa: 1. hodina, pak 2.–3. volno, 4. hodina
    await t.tap(find.text('St'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('volno'), findsNWidgets(2));
    expect(t.takeException(), isNull);
  });

  testWidgets('klepnutí na hodinu otevře podrobnosti s tématem', (t) async {
    await pump(t, const Size(1280, 900), TimetableView(tt: sample(), monday: monday, permanent: false));
    await t.tap(find.text('Matematika'));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Téma hodiny'), findsOneWidget);
    expect(find.text('Opakování'), findsOneWidget);
    expect(find.text('Jan Novák'), findsOneWidget);
    await t.tap(find.text('Zavřít'));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Téma hodiny'), findsNothing);
  });

  testWidgets('stálý rozvrh: bez dat a bez celodenní akce', (t) async {
    await pump(t, const Size(1280, 900), TimetableView(tt: sample(), monday: null, permanent: true));
    expect(t.takeException(), isNull);
    expect(find.text('Exkurze do muzea'), findsNothing);
    expect(find.text('Biologie'), findsOneWidget);
  });

  test('sloučení sudého a lichého týdne ve stálém rozvrhu', () {
    Lesson c(String cycle, {String subject = 'Fyzika'}) =>
        Lesson(day: 1, hour: 1, subject: subject, subjectId: subject, room: '1', teacher: 'A', groups: const [], cycles: [cycle]);
    final merged = mergeCycles([c('sudý'), c('lichý'), c('sudý', subject: 'Chemie')]);
    expect(merged.length, 2);
    expect(merged.firstWhere((l) => l.subject == 'Fyzika').cycles, isEmpty);
    expect(merged.firstWhere((l) => l.subject == 'Chemie').cycles, ['sudý']);
  });
}
