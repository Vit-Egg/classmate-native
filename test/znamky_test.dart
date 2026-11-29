import 'package:classmate/data/bakalari/models.dart';
import 'package:classmate/features/znamky/marks_widgets.dart';
import 'package:classmate/features/znamky/predictor.dart';
import 'package:classmate/features/znamky/znamky_page.dart';
import 'package:classmate/theme/cm_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Mark mk(String id, double? v, {double w = 1, String date = '2026-11-20', String text = '', double? percent}) => Mark(
      id: id,
      subjectId: 'M',
      subject: 'Matematika',
      caption: 'Test $id',
      theme: '',
      text: text.isNotEmpty ? text : (v == null ? 'N' : (v == v.roundToDouble() ? '${v.toInt()}' : '${v.floor()}-')),
      value: v,
      percent: percent,
      weight: w,
      date: date,
      isNew: false,
    );

Future<void> pump(WidgetTester t, Widget child, {Size size = const Size(1280, 1000)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(theme: buildTheme(dark: false, accentId: 'mint'), home: Scaffold(body: SingleChildScrollView(child: child))));
  await t.pump(const Duration(milliseconds: 400));
}

void main() {
  test('známka z hodnoty: 1,5 → 2, 2 → 2, null zůstane', () {
    expect(gradeOf(1.5), 2);
    expect(gradeOf(2), 2);
    expect(gradeOf(4.5), 5);
    expect(gradeOf(null), null);
    expect(cs2(1.666), '1,67');
  });

  test('N je jen známka bez čísla i bez procent', () {
    expect(isN(mk('a', null)), true);
    expect(isN(mk('b', null, percent: 80)), false);
    expect(isN(mk('c', 2)), false);
  });

  test('průměr předmětu: z Bakalářů, jinak vážený', () {
    expect(subjectAverage(MarksSubject(id: 'M', name: 'M', averageText: '1,75', marks: [mk('a', 3)])), 1.75);
    expect(subjectAverage(MarksSubject(id: 'M', name: 'M', averageText: '', marks: [mk('a', 1, w: 3), mk('b', 3)])), 1.5);
  });

  test('předvídač: kolik jedniček je potřeba na cíl', () {
    // známky 3 a 3 (váha 1) → průměr 3; na průměr 2 s váhou 1 potřebuji n jedniček: (6 + n) / (2 + n) <= 2 → n >= 2
    expect(needed(sum: 6, weights: 2, g: 1, w: 1, target: 2), 2);
    // s váhou 2: (6 + 2n) / (2 + 2n) <= 2 → n >= 1
    expect(needed(sum: 6, weights: 2, g: 1, w: 2, target: 2), 1);
  });

  testWidgets('předvídač: přidání známky změní průměr', (t) async {
    final subj = MarksSubject(id: 'M', name: 'Matematika', averageText: '', marks: [mk('a', 3), mk('b', 3)]);
    await pump(t, Padding(padding: const EdgeInsets.all(20), child: MarkPredictor(subjects: [subj])));
    expect(t.takeException(), isNull);
    expect(find.text('3,00'), findsNWidgets(2)); // teď i s přidanými
    await t.tap(find.text('Přidat známku')); // výchozí jednička
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('2,33'), findsOneWidget);
    expect(find.textContaining('▼'), findsOneWidget);
  });

  testWidgets('předvídač na telefonu nepřeteče', (t) async {
    final subj = MarksSubject(id: 'M', name: 'Matematika', averageText: '', marks: [mk('a', 2)]);
    await pump(t, Padding(padding: const EdgeInsets.all(16), child: MarkPredictor(subjects: [subj])), size: const Size(390, 900));
    expect(t.takeException(), isNull);
  });

  testWidgets('řádek se známkou a proužek rozdělení', (t) async {
    await pump(
      t,
      Column(children: [
        MarkRow(mark: mk('a', 1.5), showSubject: true),
        GradeStrip(marks: [mk('a', 1), mk('b', 2), mk('c', null)]),
      ]),
    );
    expect(t.takeException(), isNull);
    expect(find.text('1-'), findsOneWidget);
    expect(find.text('Matematika'), findsOneWidget);
    expect(find.textContaining('váha 1'), findsOneWidget);
  });
}
