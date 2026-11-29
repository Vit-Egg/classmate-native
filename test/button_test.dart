import 'package:classmate/theme/cm_theme.dart';
import 'package:classmate/widgets/cm_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('CmButton reaguje na kliknutí (i v hlavičce stránky)', (t) async {
    var n = 0;
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(dark: true, accentId: 'mint'),
      home: Scaffold(body: CmPageHead(title: 'X', actions: [CmButton(label: 'Nová poznámka', primary: true, onPressed: () => n++)])),
    ));
    await t.tap(find.text('Nová poznámka'));
    await t.pump(const Duration(milliseconds: 200));
    expect(n, 1);
  });
}
