import 'package:classmate/data/bakalari/client.dart';
import 'package:classmate/data/bakalari/models.dart';
import 'package:classmate/data/bakalari/providers.dart';
import 'package:classmate/data/bakalari/session.dart';
import 'package:classmate/data/cache_store.dart';
import 'package:classmate/data/personal/personal_store.dart';
import 'package:classmate/data/settings.dart';
import 'package:classmate/features/dnes/day_schedule.dart';
import 'package:classmate/features/dnes/dnes_page.dart';
import 'package:classmate/theme/cm_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Slot s(int hour, String b, String e, {bool cancelled = false, bool self = false, String subject = 'Matematika'}) {
  int m(String t) => int.parse(t.split(':')[0]) * 60 + int.parse(t.split(':')[1]);
  return Slot(hour: hour, begin: m(b), end: m(e), subject: subject, cancelled: cancelled, selfStudy: self, room: '204');
}

void main() {
  final day = [s(1, '8:00', '8:45'), s(2, '8:55', '9:40', subject: 'Německý jazyk'), s(3, '10:00', '10:45', cancelled: true)];

  test('stav dne: před, v hodině, přestávka, po škole', () {
    expect(dayState(day, 7 * 60 + 30), isA<DayBefore>());
    final inLesson = dayState(day, 8 * 60 + 15) as DayIn;
    expect(inLesson.slot.hour, 1);
    expect(inLesson.left, 30);
    expect(inLesson.progress, closeTo(15 / 45, 1e-9));
    final brk = dayState(day, 8 * 60 + 50) as DayBreak;
    expect(brk.next.hour, 2);
    expect(brk.minutes, 5);
    // 3. hodina odpadá, takže po 2. hodině je konec
    expect(dayState(day, 9 * 60 + 41), isA<DayAfter>());
    expect(dayState(const [], 600), isA<DayNone>());
    expect(dayState([s(1, '8:00', '8:45', self: true)], 470), isA<DayHome>());
  });

  test('věta pod pozdravem', () {
    expect(dayLineText(dayState(day, 7 * 60)), 'Začínáš v 08:00 hodinou matematika, končíš v 09:40.');
    expect(dayLineText(dayState(day, 8 * 60 + 50)), 'Přestávka. Další je německý jazyk v učebně 204 za 5 minut.');
    expect(dayLineText(dayState(day, 9 * 60 + 39.5)), contains('za 30 vteřin'));
  });

  test('oslovení v 5. pádu', () {
    for (final (a, b) in [
      ('Šimon', 'Šimone'),
      ('Lukáš', 'Lukáši'),
      ('Honza', 'Honzo'),
      ('Marek', 'Marku'),
      ('Petr', 'Petře'),
      ('Pavel', 'Pavle'),
      ('Zdeněk', 'Zdeňku'),
      ('Ondřej', 'Ondřeji'),
      ('Eliška', 'Eliško'),
      ('Lucie', 'Lucie'),
      ('Vít', 'Víte'),
      ('Daniel', 'Danieli'),
      ('Dominik', 'Dominiku'),
      ('Julia', 'Julie'),
      ('Ester', 'Ester'),
    ]) {
      expect(vocative(a), b, reason: a);
    }
  });

  test('jméno z Bakalářů', () {
    expect(firstNameFromBakalari('Novák Jan, 1.B'), 'Jan');
    expect(firstNameFromBakalari('Novák Jan , 1. B'), 'Jan');
    expect(firstNameFromBakalari('Jan Novák'), 'Jan');
  });

  test('pozdrav je pro stejnou hodinu stejný', () {
    final a = greeting(8, dow: 3, date: '2026-11-25');
    expect(greeting(8, dow: 3, date: '2026-11-25'), a);
    expect(greeting(2), anyOf('Ještě vzhůru', 'Dobrou noc', 'Noční sova', 'Dobrý večer'));
  });

  test('nejbližší školní den přeskočí víkend a zrušené hodiny', () {
    Lesson l(int day, int hour, {bool cancelled = false}) => Lesson(
          day: day,
          hour: hour,
          subject: 'M',
          subjectId: 'M',
          room: '1',
          teacher: 'A',
          groups: const [],
          cycles: const [],
          change: cancelled ? const LessonChange(ChangeKind.cancelled, 'Odpadá') : null,
        );
    final week2 = Timetable(hours: const [TtHour(1, '8:00', '8:45'), TtHour(2, '8:55', '9:40')], days: const [], lessons: [l(1, 1, cancelled: true), l(2, 2)], subjects: const [], groups: const []);
    // pátek 27. 11. 2026 → pondělí odpadá → úterý 1. 12.
    final n = nextSchoolDay('2026-11-27', [('2026-11-23', null), ('2026-11-30', week2)]);
    expect(n?.date, '2026-12-01');
    expect(n?.begin, '8:55');
  });

  test('rozložení Dnes doplní chybějící panely', () {
    final l = parseLayout('kl,sr,xx');
    expect(l.first, ('k', WCol.l));
    expect(l[1], ('s', WCol.r));
    expect(l.length, todayWidgets.length);
    expect(serializeLayout(parseLayout(null)).startsWith('rl,sl,ol,tr,kr'), true);
  });

  testWidgets('stránka Dnes bez Bakalářů: pozdrav, výzva k přihlášení, úkoly', (t) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    t.view.physicalSize = const Size(1280, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final c = ProviderContainer(overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      personalFileProvider.overrideWithValue(PersonalFile.memory()),
      bakalariSessionProvider.overrideWithValue(BakalariSession(BakalariClient())),
      cacheStoreProvider.overrideWithValue(CacheStore.memory()),
    ]);
    addTearDown(c.dispose);
    c.read(personalProvider.notifier).addTask(title: 'Přinést přezůvky');
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(theme: buildTheme(dark: true, accentId: 'violet'), home: const Scaffold(body: DnesPage())),
    ));
    await t.pump(const Duration(milliseconds: 1500));
    expect(t.takeException(), isNull);
    expect(find.textContaining('Bakalářů'), findsOneWidget);
    expect(find.text('Přinést přezůvky'), findsOneWidget);
    expect(find.text('Upravit stránku'), findsOneWidget);
    await t.tap(find.text('Upravit stránku'));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Upravit stránku Dnes'), findsOneWidget);
    // zavřít, ať se ukončí časovač hodin
    await t.tap(find.text('Hotovo'));
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpWidget(const SizedBox());
  });
}
