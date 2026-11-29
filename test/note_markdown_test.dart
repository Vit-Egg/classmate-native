import 'package:classmate/data/notes/note_doc.dart';
import 'package:classmate/data/notes/notes_store.dart';
import 'package:classmate/data/settings.dart';
import 'package:classmate/features/poznamky/note_editor.dart';
import 'package:classmate/theme/cm_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<(ProviderContainer, String)> _open(WidgetTester t) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  t.view.physicalSize = const Size(1280, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final c = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs), notesFileProvider.overrideWithValue(NotesFile.memory())]);
  addTearDown(c.dispose);
  final n = c.read(notesProvider.notifier).create();
  await t.pumpWidget(UncontrolledProviderScope(
    container: c,
    child: MaterialApp(theme: buildTheme(dark: true, accentId: 'mint'), home: Scaffold(body: NoteEditorPage(id: n.id))),
  ));
  await t.pump(const Duration(milliseconds: 300));
  return (c, n.id);
}

Finder get _body => find.byType(TextField).at(1);

List<Block> _blocks(WidgetTester t) => (t.state(find.byType(NoteEditorPage)) as dynamic).blocks as List<Block>;
String _text(WidgetTester t, Block b) => ((t.state(find.byType(NoteEditorPage)) as dynamic).ctrls[b.id] as TextEditingController).text;

void main() {
  testWidgets('„- “ udělá odrážku a psaní pokračuje ve stejném poli', (t) async {
    await _open(t);
    await t.tap(_body);
    await t.pump();
    await t.enterText(_body, '- ');
    await t.pump();
    await t.pump();
    expect(_blocks(t).first.type, BType.bullet);
    // pole má pořád fokus: další znaky jdou do odrážky
    final field = t.widget<TextField>(find.byType(TextField).at(1));
    expect(field.focusNode!.hasFocus, isTrue);
    t.testTextInput.updateEditingValue(const TextEditingValue(text: 'první', selection: TextSelection.collapsed(offset: 5)));
    await t.pump();
    expect(_text(t, _blocks(t).first), 'první');
    await t.pumpWidget(const SizedBox());
    expect(t.takeException(), isNull);
  });

  testWidgets('vložení víc řádků se rozdělí na bloky i s Markdownem', (t) async {
    await _open(t);
    await t.tap(_body);
    await t.pump();
    t.testTextInput.updateEditingValue(const TextEditingValue(text: 'úvod\n# Nadpis\n- bod\nkonec', selection: TextSelection.collapsed(offset: 25)));
    await t.pump();
    await t.pump();
    final b = _blocks(t);
    expect(b.map((x) => x.type).toList(), [BType.paragraph, BType.heading, BType.bullet, BType.paragraph]);
    expect(b.map((x) => _text(t, x)).toList(), ['úvod', 'Nadpis', 'bod', 'konec']);
    await t.pumpWidget(const SizedBox());
    expect(t.takeException(), isNull);
  });

  testWidgets('Shift+Enter (jeden nový řádek) blok nedělí', (t) async {
    await _open(t);
    await t.tap(_body);
    await t.pump();
    await t.enterText(_body, 'a');
    await t.pump();
    t.testTextInput.updateEditingValue(const TextEditingValue(text: 'a\n', selection: TextSelection.collapsed(offset: 2)));
    await t.pump();
    await t.pump();
    expect(_blocks(t).length, 1);
    await t.pumpWidget(const SizedBox());
  });
}
