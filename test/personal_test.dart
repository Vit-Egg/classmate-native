import 'package:classmate/data/bakalari/client.dart';
import 'package:classmate/data/bakalari/providers.dart';
import 'package:classmate/data/bakalari/session.dart';
import 'package:classmate/data/cache_store.dart';
import 'package:classmate/data/personal/personal_store.dart';
import 'package:classmate/features/testy/testy_page.dart';
import 'package:classmate/features/ukoly/item_dialogs.dart';
import 'package:classmate/features/ukoly/ukoly_page.dart';
import 'package:classmate/theme/cm_theme.dart';
import 'package:classmate/util/dates.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

ProviderContainer container() => ProviderContainer(overrides: [personalFileProvider.overrideWithValue(PersonalFile.memory())]);

Future<ProviderContainer> pumpPage(WidgetTester t, Widget page, {Size size = const Size(1280, 900)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final c = ProviderContainer(overrides: [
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
      home: Scaffold(body: page),
    ),
  ));
  await t.pump(const Duration(milliseconds: 300));
  return c;
}

void main() {
  test('úkoly: přidat, odškrtnout, upravit, smazat', () {
    final c = container();
    addTearDown(c.dispose);
    final store = c.read(personalProvider.notifier);
    final t = store.addTask(title: '  Referát  ', subject: 'Dějepis', due: '2026-12-01');
    expect(c.read(personalProvider).tasks.single.title, 'Referát');
    store.toggleTask(t.id);
    expect(c.read(personalProvider).tasks.single.done, true);
    store.updateTask(c.read(personalProvider).tasks.single.copyWith(due: () => null));
    expect(c.read(personalProvider).tasks.single.due, null);
    store.deleteTask(t.id);
    expect(c.read(personalProvider).tasks, isEmpty);
  });

  test('test opakovaný každý týden do konce června', () {
    final c = container();
    addTearDown(c.dispose);
    final created = c.read(personalProvider.notifier).addTest(subject: 'Matematika', date: '2026-06-01', weeklyUntil: schoolYearEnd('2026-06-01'));
    expect(created.map((t) => t.date), ['2026-06-01', '2026-06-08', '2026-06-15', '2026-06-22', '2026-06-29']);
    expect(schoolYearEnd('2026-11-27'), '2027-06-30');
  });

  test('data se uloží a znovu načtou z JSON', () {
    const d = PersonalData(tasks: [PTask(id: 'a', title: 'X', due: '2026-12-01', createdAt: 1, updatedAt: 2)], tests: [PTest(id: 'b', subject: 'M', date: '2026-12-02', oral: true, createdAt: 1, updatedAt: 1)]);
    final back = PersonalData.fromJson(d.toJson());
    expect(back.tasks.single.due, '2026-12-01');
    expect(back.tests.single.oral, true);
  });

  test('relativní dny a skupiny týdnů', () {
    expect(relativeDay('2026-11-28', '2026-11-27'), 'zítra');
    expect(relativeDay('2026-12-04', '2026-11-27'), 'za 7 dní');
    expect(relativeDay('2026-11-25', '2026-11-27'), 'před 2 dny');
    expect(weekLabel('2026-11-27', '2026-11-25'), 'Tento týden');
    expect(weekLabel('2026-12-01', '2026-11-25'), 'Příští týden');
    expect(weekLabel('2026-12-10', '2026-11-25'), 'Týden od 7. 12.');
  });

  testWidgets('stránka Úkoly: nový úkol přes dialog a odškrtnutí', (t) async {
    final c = await pumpPage(t, const UkolyPage());
    expect(find.text('Žádné úkoly. Užij si volno!'), findsOneWidget);
    await t.tap(find.text('Nový úkol'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'Naučit se slovíčka');
    await t.tap(find.text('Přidat úkol'));
    await t.pumpAndSettle();
    expect(find.text('Naučit se slovíčka'), findsOneWidget);
    expect(c.read(personalProvider).tasks.single.done, false);
    await t.tap(find.byTooltip('Označit jako hotové'));
    await t.pumpAndSettle();
    expect(c.read(personalProvider).tasks.single.done, true);
    expect(find.text('Naučit se slovíčka'), findsNothing); // přesunul se do Hotové
    await t.tap(find.text('Hotové'));
    await t.pumpAndSettle();
    expect(find.text('Naučit se slovíčka'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('stránka Testy: skupiny podle týdne, telefon bez přetečení', (t) async {
    final c = await pumpPage(t, const TestyPage(), size: const Size(390, 844));
    final today = todayIso();
    var d = today;
    while (parseIso(d).weekday > 5) {
      d = addDays(d, 1);
    }
    c.read(personalProvider.notifier).addTest(subject: 'Fyzika', date: d, topic: 'Optika');
    c.read(personalProvider.notifier).addTest(subject: 'Chemie', date: addDays(d, 7), oral: true);
    await t.pumpAndSettle();
    expect(find.text('Fyzika'), findsOneWidget);
    expect(find.text('Chemie'), findsOneWidget);
    expect(find.text('Zkoušení'), findsOneWidget);
    expect(find.text('Optika'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
