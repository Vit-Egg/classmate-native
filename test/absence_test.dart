import 'package:classmate/data/bakalari/models.dart';
import 'package:classmate/features/absence/absence_page.dart';
import 'package:classmate/theme/cm_theme.dart';
import 'package:classmate/widgets/cm_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('procenta a skloňování', () {
    expect(pct(0.25), '25 %');
    expect(pct(0.075), '7,5 %');
    expect(plural(1, 'hodina', 'hodiny', 'hodin'), 'hodina');
    expect(plural(3, 'hodina', 'hodiny', 'hodin'), 'hodiny');
    expect(plural(7, 'hodina', 'hodiny', 'hodin'), 'hodin');
  });

  test('kolik hodin jde ještě zameškat', () {
    const s = AbsenceSubject(name: 'M', lessons: 40, missed: 5, late: 0, soon: 0, school: 0);
    // hranice 25 % ze 40 = 10 → nejvýš 9 hodin, zbývají 4
    expect(hoursLeft(s, 0.25), 4);
    const over = AbsenceSubject(name: 'M', lessons: 40, missed: 12, late: 0, soon: 0, school: 0);
    expect(hoursLeft(over, 0.25), lessThan(0));
  });

  test('osa grafu má hezká čísla', () {
    expect(niceScale(3).ticks, [0, 1, 2, 3]);
    expect(niceScale(7).top, 8);
    expect(niceScale(17).ticks, [0, 5, 10, 15, 20]);
  });

  testWidgets('grafy se vykreslí a ukážou bublinu po klepnutí', (t) async {
    t.view.physicalSize = const Size(900, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(dark: false, accentId: 'mint'),
      home: Scaffold(
        body: Column(children: [
          SizedBox(
            width: 520,
            child: CmBarChart(bars: [
              ChartBar(label: 'zář', segments: const [ChartSegment(3, Colors.green), ChartSegment(1, Colors.orange)], title: 'zář 2026', lines: const ['4 hodiny']),
              ChartBar(label: 'říj', segments: const [ChartSegment(6, Colors.green)], title: 'říj 2026', lines: const ['6 hodin']),
            ]),
          ),
          SizedBox(
            width: 520,
            child: CmLineChart(
              points: const [ChartPoint(x: 0, y: 2, title: '1. 9.', lines: ['celkem 2']), ChartPoint(x: 1, y: 8, title: '20. 10.', lines: ['celkem 8'])],
              startLabel: '1. 9.',
              endLabel: '20. 10.',
              color: Colors.green,
            ),
          ),
        ]),
      ),
    ));
    expect(t.takeException(), isNull);
    await t.tapAt(const Offset(30 + 120, 120)); // první sloupec
    await t.pump();
    expect(find.text('zář 2026'), findsOneWidget);
  });
}
