import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'app/home_widget.dart';
import 'app/updater.dart';
import 'app/notifier.dart';
import 'data/bakalari/client.dart';
import 'data/bakalari/providers.dart';
import 'data/bakalari/session.dart';
import 'data/cache_store.dart';
import 'data/classroom/class_client.dart';
import 'data/notes/notes_store.dart';
import 'data/personal/personal_store.dart';
import 'data/settings.dart';
import 'data/study/study.dart';
import 'data/sync/sync_controller.dart';
import 'features/trofeje/trofeje_page.dart' show recordActiveDay;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // všechno lokální se načte paralelně ještě před prvním snímkem (žádné probliknutí motivu ani prázdné stránky)
  final session = BakalariSession(BakalariClient());
  final classClient = ClassClient();
  final (prefs, cache, _, personal, notes, _, study) = await (SharedPreferences.getInstance(), CacheStore.open(), session.load(), PersonalFile.open(), NotesFile.open(), classClient.load(), StudyFile.open()).wait;
  await prefs.setBool('classConnected', classClient.connected); // menu třídy jen při skutečném připojení
  recordActiveDay(prefs); // trofeje za pravidelnost
  final container = ProviderContainer(overrides: [
    sharedPrefsProvider.overrideWithValue(prefs),
    personalFileProvider.overrideWithValue(personal),
    notesFileProvider.overrideWithValue(notes),
    studyFileProvider.overrideWithValue(study),
    classClientProvider.overrideWithValue(classClient),
    cacheStoreProvider.overrideWithValue(cache),
    bakalariSessionProvider.overrideWithValue(session),
  ]);
  runApp(UncontrolledProviderScope(container: container, child: const ClassmateApp()));
  // oznámení (nové známky, Komens, suplování) – kontrola každých 10 minut, dokud aplikace běží
  container.read(notifierProvider).start();
  // osobní úkoly, testy a události přes server třídy (když je připojená a volba zapnutá)
  container.read(personalSyncProvider.notifier).schedule(delay: const Duration(seconds: 2));
  // widget na ploše Androidu (rozvrh dneška); potom se obnovuje při každé kontrole Bakalářů a změně úkolů
  container.read(homeWidgetProvider).schedule();
  // nové verze z GitHub Releases (lišta nahoře v aplikaci)
  container.read(updaterProvider.notifier).start();
}
