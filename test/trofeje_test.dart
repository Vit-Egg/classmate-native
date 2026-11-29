import 'package:classmate/data/bakalari/client.dart';
import 'package:classmate/data/bakalari/models.dart';
import 'package:classmate/data/bakalari/providers.dart';
import 'package:classmate/data/bakalari/session.dart';
import 'package:classmate/data/cache_store.dart';
import 'package:classmate/data/notes/notes_store.dart';
import 'package:classmate/data/personal/personal_store.dart';
import 'package:classmate/data/settings.dart';
import 'package:classmate/features/trofeje/achievements.dart';
import 'package:classmate/features/trofeje/trofeje_page.dart';
import 'package:classmate/theme/cm_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Mark mk(String id, double v, String date, {String subject = 'M'}) =>
    Mark(id: id, subjectId: subject, subject: subject, caption: '', theme: '', text: '', value: v, percent: null, weight: 1, date: date, isNew: false);

void main() {
  test('statistiky známek: série, jedničky v jednom dni, návrat, dokonalý předmět', () {
    final marks = MarksData([
      MarksSubject(id: 'M', name: 'M', averageText: '', marks: [mk('1', 1, '2026-10-01'), mk('2', 1, '2026-10-01'), mk('3', 1, '2026-10-02')]),
      MarksSubject(id: 'F', name: 'F', averageText: '', marks: [mk('4', 4, '2026-10-03', subject: 'F'), mk('5', 1, '2026-10-04', subject: 'F')]),
    ]);
    final s = collectStats(marks: marks, personal: const PersonalData(), activeDays: const [], firstUse: null, bakalari: true, today: '2026-11-27');
    expect(s.marks, 5);
    expect(s.ones, 4);
    expect(s.run1, 3);
    expect(s.onesInDay, 2);
    expect(s.comebacks, 1);
    expect(s.perfectSubjects, 1);
    expect(s.avg, closeTo(8 / 5, 1e-9));
  });

  test('úkoly: série dní, předstih, noc; aplikace: dny v řadě', () {
    int at(String d, int h) => DateTime.parse('${d}T${h.toString().padLeft(2, '0')}:00:00').millisecondsSinceEpoch;
    PTask t(String id, String doneDay, int hour, {String? due}) => PTask(id: id, title: id, due: due, done: true, doneAt: at(doneDay, hour), createdAt: 0, updatedAt: 0);
    final p = PersonalData(tasks: [
      t('a', '2026-11-20', 15, due: '2026-11-22'),
      t('b', '2026-11-21', 2),
      t('c', '2026-11-22', 23, due: '2026-11-22'),
    ]);
    final s = collectStats(personal: p, activeDays: const ['2026-11-25', '2026-11-26', '2026-11-27', '2026-11-20'], firstUse: '2026-11-01', bakalari: false, today: '2026-11-27');
    expect(s.tasksDone, 3);
    expect(s.taskStreak, 3);
    expect(s.tasksEarly, 1);
    expect(s.taskNight, 1);
    expect(s.taskLastMinute, 1);
    expect(s.activeDays, 4);
    expect(s.activeStreak, 3);
    expect(s.ageDays, 26);
  });

  test('odemčená trofej zůstane, i když se údaj zhorší; metatrofeje až po ostatních', () {
    final unlocked = <String, int>{};
    final s = Stats()..ones = 1;
    evaluate(s, unlocked, nowMs: 1000);
    expect(unlocked['first_one'], 1000);
    s.ones = 0;
    final items = evaluate(s, unlocked, nowMs: 2000);
    expect(items.firstWhere((i) => i.a.id == 'first_one').unlockedAt, 1000);
    expect(unlocked.containsKey('meta10'), false);
  });

  test('úrovně podle bodů', () {
    expect(levelOf(0).level.name, 'Začátečník');
    expect(levelOf(130).level.name, 'Pilný');
    expect(levelOf(5000).next, isNull);
    expect(achievements.map((a) => a.id).toSet().length, achievements.length, reason: 'id trofejí musí být jedinečná');
  });

  testWidgets('stránka Trofeje se vykreslí na počítači i na telefonu', (t) async {
    for (final size in [const Size(1280, 1000), const Size(390, 844)]) {
      SharedPreferences.setMockInitialValues({'active_days': ['2026-11-27'], 'first_use': '2026-11-27'});
      final prefs = await SharedPreferences.getInstance();
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      final c = ProviderContainer(overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        personalFileProvider.overrideWithValue(PersonalFile.memory()),
        notesFileProvider.overrideWithValue(NotesFile.memory()),
        bakalariSessionProvider.overrideWithValue(BakalariSession(BakalariClient())),
        cacheStoreProvider.overrideWithValue(CacheStore.memory()),
      ]);
      c.read(personalProvider.notifier).addEvent(date: '2026-12-01', title: 'Výlet');
      await t.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(theme: buildTheme(dark: false, accentId: 'mint'), home: const Scaffold(body: TrofejePage())),
      ));
      await t.pump(const Duration(milliseconds: 1000));
      expect(t.takeException(), isNull);
      expect(find.text('Začátečník'), findsOneWidget);
      expect(find.text('Vlastní termín'), findsOneWidget); // odemčeno vlastní událostí
      await t.pumpWidget(const SizedBox());
      c.dispose();
    }
    t.view.reset();
  });
}
