import 'package:classmate/features/poznamky/math_editor.dart';
import 'package:classmate/features/poznamky/math_model.dart';
import 'package:classmate/theme/cm_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('LaTeX tam a zpět', () {
    for (final tex in [
      r'\frac{a+1}{b}',
      r'x^{2}+y_{1}',
      r'\sqrt{x}',
      r'\sqrt[3]{8}',
      r'\left(a+b\right)^{2}',
      r'\sum_{i=1}^{n}i',
      r'\int_{0}^{1}x',
      r'\lim_{x\to \infty }',
      r'\overrightarrow{AB}',
      r'\binom{n}{k}',
    ]) {
      expect(rowTex(parseTex(tex)).replaceAll(' ', ''), tex.replaceAll(' ', ''), reason: tex);
    }
  });

  test('znaky a funkce se převedou na příkazy', () {
    final r = parseTex(r'\alpha \leq \pi');
    expect(rowPlain(r).replaceAll(' ', ''), 'α≤π');
    expect(textTex('sin x ≤ π'), r'\sin  x \leq  \pi ');
  });

  testWidgets('zlomek: píše se do čitatele i jmenovatele', (tester) async {
    String out = '';
    final key = GlobalKey<MathFieldState>();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(dark: false, accentId: 'green'),
        home: Scaffold(
          body: MathField(key: key, tex: '', onChanged: (t) => out = t),
        ),
      ),
    );
    key.currentState!.insertStruct('frac');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), '1');
    await tester.pumpAndSettle();
    expect(out, r'\frac{1}{}');
    await tester.enterText(find.byType(TextField).at(2), '2');
    await tester.pumpAndSettle();
    expect(out, r'\frac{1}{2}');
  });

  testWidgets('napsání ^ udělá mocninu', (tester) async {
    String out = '';
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(dark: false, accentId: 'green'),
        home: Scaffold(
          body: MathField(tex: '', onChanged: (t) => out = t),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).first, 'x^');
    await tester.pumpAndSettle();
    expect(out, r'x^{}');
    await tester.enterText(find.byType(TextField).at(1), '2');
    await tester.pumpAndSettle();
    expect(out, r'x^{2}');
  });
}
