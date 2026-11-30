import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../features/absence/absence_page.dart';
import '../features/dnes/dnes_page.dart';
import '../features/kalendar/kalendar_page.dart';
import '../features/komunikace/komunikace_page.dart';
import '../features/nastaveni/settings_page.dart';
import '../features/obedy/obedy_page.dart';
import '../features/poznamky/note_editor.dart';
import '../features/poznamky/poznamky_page.dart';
import '../features/predmety/predmety_page.dart';
import '../features/rozvrh/rozvrh_page.dart';
import '../features/znamky/znamky_page.dart';
import '../features/stub_page.dart';
import '../features/testy/testy_page.dart';
import '../features/studium/studium_page.dart';
import '../features/trida/class_pages.dart';
import '../features/trofeje/trofeje_page.dart';
import '../features/ukoly/ukoly_page.dart';
import 'nav.dart';
import 'shell.dart';

/// Přechod stránek jako na webu: stará stránka zmizí hned (žádné překrývání) a obsah nové „vyplave“
/// (keyframes rise: 8 px, 0.5 s, cubic-bezier(0.2, 0.7, 0.2, 1)) – animuje se uvnitř nové stránky, ne přes tu starou.
NoTransitionPage<void> _rise(GoRouterState state, Widget child) => NoTransitionPage<void>(key: state.pageKey, child: Rise(child: child));

class Rise extends StatefulWidget {
  const Rise({super.key, required this.child});
  final Widget child;

  @override
  State<Rise> createState() => _RiseState();
}

class _RiseState extends State<Rise> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 500))..forward();
  late final _a = CurvedAnimation(parent: _c, curve: const Cubic(0.2, 0.7, 0.2, 1));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
        // neprůhledné pozadí: pod novou stránkou nikdy neprosvítá ta předchozí
        color: Theme.of(context).scaffoldBackgroundColor,
        child: FadeTransition(
          opacity: _a,
          child: AnimatedBuilder(
            animation: _a,
            builder: (_, c) => Transform.translate(offset: Offset(0, 8 * (1 - _a.value)), child: c),
            child: widget.child,
          ),
        ),
      );
}

final router = GoRouter(
  initialLocation: '/dnes',
  routes: [
    ShellRoute(
      builder: (context, state, child) => AppShell(location: state.uri.path, child: child),
      routes: [
        for (final item in navItems)
          GoRoute(
            path: item.path,
            pageBuilder: (context, state) => _rise(
              state,
              switch (item.path) {
                '/dnes' => const DnesPage(),
                '/nastaveni' => const SettingsPage(),
                '/rozvrh' => const RozvrhPage(),
                '/znamky' => const ZnamkyPage(),
                '/absence' => const AbsencePage(),
                '/komunikace' => const KomunikacePage(),
                '/ukoly' => const UkolyPage(),
                '/testy-a-zkouseni' => const TestyPage(),
                '/predmety' => const PredmetyPage(),
                '/obedy' => const ObedyPage(),
                '/nastenka' => const NastenkaPage(),
                '/pokladna' => const PokladnaPage(),
                '/sluzby' => const SluzbyPage(),
                '/spoluzaci' => const SpoluzaciPage(),
                '/kalendar' => const KalendarPage(),
                '/trofeje' => const TrofejePage(),
                '/poznamky' => const PoznamkyPage(),
                '/studium' => const StudiumPage(),
                _ => StubPage(item: item),
              },
            ),
            routes: [
              if (item.path == '/poznamky')
                GoRoute(
                  path: ':id',
                  pageBuilder: (context, state) => _rise(state, NoteEditorPage(key: ValueKey(state.pathParameters['id']), id: state.pathParameters['id'] ?? '')),
                ),
              if (item.path == '/studium')
                GoRoute(
                  path: ':key',
                  pageBuilder: (context, state) => _rise(state, StudySetPage(key: ValueKey(state.pathParameters['key']), testKey: state.pathParameters['key'] ?? '')),
                ),
              if (item.path == '/predmety')
                GoRoute(
                  path: ':name',
                  pageBuilder: (context, state) => _rise(state, PredmetPage(name: state.pathParameters['name'] ?? '')),
                ),
            ],
          ),
      ],
    ),
  ],
);
