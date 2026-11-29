import 'package:classmate/data/bakalari/client.dart';
import 'package:classmate/data/bakalari/providers.dart';
import 'package:classmate/data/bakalari/session.dart';
import 'package:classmate/data/cache_store.dart';
import 'package:classmate/data/personal/personal_store.dart';
import 'package:classmate/data/settings.dart';
import 'package:classmate/features/kalendar/kalendar_page.dart';
import 'package:classmate/theme/cm_theme.dart';
import 'package:classmate/util/dates.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ProviderContainer> pump(WidgetTester t, {Size size = const Size(1280, 1000)}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final c = ProviderContainer(overrides: [
    sharedPrefsProvider.overrideWithValue(prefs),
    personalFileProvider.overrideWithValue(PersonalFile.memory()),
    bakalariSessionProvider.overrideWithValue(BakalariSession(BakalariClient())),
    cacheStoreProvider.overrideWithValue(CacheStore.memory()),
  ]);
  addTearDown(c.dispose);
  await t.pumpWidget(UncontrolledProviderScope(
    container: c,
    child: MaterialApp(
      theme: buildTheme(dark: false, accentId: 'mint'),
      locale: const Locale('cs'),
      supportedLocales: const [Locale('cs')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const Scaffold(body: KalendarPage()),
    ),
  ));
  await t.pump(const Duration(milliseconds: 400));
  return c;
}

void main() {
  test('relativní popisky a dlouhé datum', () {
    expect(calRelative('2026-11-29', '2026-11-27'), 'pozítří');
    expect(calRelative('2026-12-18', '2026-11-27'), 'za 3 týdny');
    expect(calRelative('2027-02-01', '2026-11-27'), 'za 2 měs.');
    expect(longDate('2026-11-30'), 'Pondělí 30. listopadu 2026');
  });

  testWidgets('měsíc: položky z testů, úkolů a událostí, dialog dne', (t) async {
    final c = await pump(t);
    final today = todayIso();
    c.read(personalProvider.notifier)
      ..addTest(subject: 'Fyzika', date: today)
      ..addTask(title: 'Referát', due: today)
      ..addEvent(date: today, title: 'Zubař', start: '14:00');
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Test: Fyzika'), findsOneWidget);
    expect(find.text('Referát'), findsOneWidget);
    expect(find.text('Zubař'), findsOneWidget);
    expect(t.takeException(), isNull);

    // vypnout vrstvu Úkoly
    await t.tap(find.text('Úkoly'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Referát'), findsNothing);

    // dialog dne
    await t.tap(find.text('Zubař'));
    await t.pumpAndSettle();
    expect(find.text('+ Událost'), findsOneWidget);
    expect(find.text('14:00'), findsOneWidget);
  });

  testWidgets('seznam na 60 dní a telefon bez přetečení', (t) async {
    final c = await pump(t, size: const Size(390, 844));
    c.read(personalProvider.notifier).addEvent(date: addDays(todayIso(), 3), title: 'Výlet');
    await t.tap(find.text('Seznam'));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Výlet'), findsOneWidget);
    expect(find.text('za 3 dny'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
