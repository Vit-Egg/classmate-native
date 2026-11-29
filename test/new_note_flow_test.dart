import 'package:classmate/app/app.dart';
import 'package:classmate/app/router.dart';
import 'package:classmate/data/bakalari/client.dart';
import 'package:classmate/data/bakalari/providers.dart';
import 'package:classmate/data/bakalari/session.dart';
import 'package:classmate/data/cache_store.dart';
import 'package:classmate/data/notes/notes_store.dart';
import 'package:classmate/data/personal/personal_store.dart';
import 'package:classmate/data/settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Nová poznámka otevře editor', (t) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    t.view.physicalSize = const Size(1280, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final c = ProviderContainer(overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      personalFileProvider.overrideWithValue(PersonalFile.memory()),
      notesFileProvider.overrideWithValue(NotesFile.memory()),
      bakalariSessionProvider.overrideWithValue(BakalariSession(BakalariClient())),
      cacheStoreProvider.overrideWithValue(CacheStore.memory()),
    ]);
    addTearDown(c.dispose);
    await t.pumpWidget(UncontrolledProviderScope(container: c, child: const ClassmateApp()));
    router.go('/poznamky');
    await t.pump(const Duration(milliseconds: 600));
    await t.tap(find.text('Nová poznámka'));
    await t.pump(const Duration(milliseconds: 600));
    expect(c.read(notesProvider).length, 1);
    expect(router.routerDelegate.currentConfiguration.uri.path, startsWith('/poznamky/'));
    expect(find.text('B'), findsOneWidget, reason: 'editor s panelem nástrojů');
    await t.pumpWidget(const SizedBox());
  });
}
