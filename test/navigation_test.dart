import 'package:classmate/app/app.dart';
import 'package:classmate/app/router.dart';
import 'package:classmate/data/bakalari/client.dart';
import 'package:classmate/data/bakalari/providers.dart';
import 'package:classmate/data/bakalari/session.dart';
import 'package:classmate/data/cache_store.dart';
import 'package:classmate/data/personal/personal_store.dart';
import 'package:classmate/data/settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('přechod mezi stránkami: stará stránka zmizí hned, nová se nepřekrývá', (t) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    t.view.physicalSize = const Size(1280, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        personalFileProvider.overrideWithValue(PersonalFile.memory()),
        bakalariSessionProvider.overrideWithValue(BakalariSession(BakalariClient())),
        cacheStoreProvider.overrideWithValue(CacheStore.memory()),
      ],
      child: const ClassmateApp(),
    ));
    router.go('/nastaveni');
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('Motiv'), findsOneWidget);

    // klik na Úkoly v postranním menu
    await t.tap(find.text('Úkoly').first);
    await t.pump(); // jediný snímek
    expect(find.text('Motiv'), findsNothing, reason: 'stará stránka nesmí zůstat pod novou');
    expect(find.text('Nový úkol'), findsOneWidget);
    expect(find.byType(Rise), findsOneWidget, reason: 'jen jedna stránka naráz');

    await t.pump(const Duration(milliseconds: 600));
    await t.pumpWidget(const SizedBox());
  });
}
