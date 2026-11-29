import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/settings.dart';
import '../theme/cm_theme.dart';
import 'fullscreen.dart';
import 'router.dart';

class ClassmateApp extends ConsumerWidget {
  const ClassmateApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    return MaterialApp.router(
      title: 'Classmate',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(dark: false, accentId: s.accent),
      darkTheme: buildTheme(dark: true, accentId: s.accent),
      themeMode: s.themeMode,
      themeAnimationDuration: const Duration(milliseconds: 150),
      locale: const Locale('cs'),
      supportedLocales: const [Locale('cs')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: router,
      builder: (context, child) => AppKeys(child: child ?? const SizedBox.shrink()),
    );
  }
}
