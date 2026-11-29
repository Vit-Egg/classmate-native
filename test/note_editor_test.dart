import 'package:classmate/data/notes/notes_store.dart';
import 'package:classmate/data/settings.dart';
import 'package:classmate/features/poznamky/note_editor.dart';
import 'package:classmate/theme/cm_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('panel nástrojů editoru je vodorovně, ne pod sebou', (t) async {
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
    final b = t.getRect(find.text('B')), i = t.getRect(find.text('I')), h1 = t.getRect(find.text('H1'));
    expect(b.top, i.top, reason: 'B a I musí být na stejném řádku');
    expect(i.left, greaterThan(b.right));
    expect(h1.top, b.top);
    expect(t.getSize(find.ancestor(of: find.text('B'), matching: find.byType(Container)).first).width, lessThan(60));
    expect(t.takeException(), isNull);
  });
}
