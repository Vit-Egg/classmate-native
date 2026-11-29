import '../theme/cm_icon.dart';

/// Položky menu – stejné pořadí a skupiny jako Sidebar.tsx starého Classmate.
class NavItem {
  const NavItem(this.path, this.label, this.icon, {this.feature});

  final String path;
  final String label;
  final String icon;

  /// Volitelný modul (obědy, studium, třída…). null = vždy vidět.
  final String? feature;
}

const navItems = <NavItem>[
  NavItem('/dnes', 'Dnes', CmIcons.sun),
  NavItem('/rozvrh', 'Rozvrh', CmIcons.calendar),
  NavItem('/kalendar', 'Kalendář', CmIcons.caldays),
  NavItem('/ukoly', 'Úkoly', CmIcons.check),
  NavItem('/testy-a-zkouseni', 'Testy a zkoušení', CmIcons.exam),
  NavItem('/studium', 'Studium', CmIcons.cap, feature: 'study'),
  NavItem('/komunikace', 'Komunikace', CmIcons.mail),
  NavItem('/obedy', 'Obědy', CmIcons.utensils, feature: 'lunch'),
  NavItem('/predmety', 'Předměty', CmIcons.book),
  NavItem('/poznamky', 'Poznámky', CmIcons.pen),
  NavItem('/znamky', 'Známky', CmIcons.star),
  NavItem('/trofeje', 'Trofeje', CmIcons.trophy),
  NavItem('/absence', 'Absence', CmIcons.absence),
  // jen se třídou
  NavItem('/nastenka', 'Nástěnka', CmIcons.pin, feature: 'class'),
  NavItem('/pokladna', 'Pokladna', CmIcons.coin, feature: 'class'),
  NavItem('/sluzby', 'Služby', CmIcons.broom, feature: 'class'),
  NavItem('/spoluzaci', 'Spolužáci', CmIcons.users, feature: 'class'),
  NavItem('/nastaveni', 'Nastavení', CmIcons.settings),
];

class NavGroup {
  const NavGroup(this.id, this.label, this.paths, {this.icon = ''});
  final String id;
  final String label;
  final String icon;
  final List<String> paths;
}

/// Postranní menu: nahoře denní věci, zbytek pod „Další“ (výchozí sbalené).
const navGroups = <NavGroup>[
  NavGroup('main', '', ['/dnes', '/rozvrh', '/kalendar', '/ukoly', '/testy-a-zkouseni', '/znamky', '/poznamky', '/predmety', '/studium']),
  NavGroup('class', 'Třída', ['/nastenka', '/pokladna', '/sluzby', '/spoluzaci']),
  NavGroup('more', 'Další', ['/komunikace', '/absence', '/obedy', '/trofeje']),
];

/// Telefon, panel „Více“.
const moreGroups = <NavGroup>[
  NavGroup('learn', 'Učení', ['/znamky', '/poznamky', '/predmety', '/studium', '/kalendar'], icon: CmIcons.cap),
  NavGroup('class', 'Třída', ['/nastenka', '/pokladna', '/sluzby', '/spoluzaci'], icon: CmIcons.users),
  NavGroup('admin', 'Administrativa', ['/absence', '/komunikace'], icon: CmIcons.mail),
  NavGroup('tools', 'Nástroje', ['/obedy', '/trofeje', '/nastaveni'], icon: CmIcons.settings),
];

/// Na telefonu přímo ve spodní liště.
const primaryPaths = {'/dnes', '/rozvrh', '/ukoly', '/testy-a-zkouseni'};

NavItem? navItemFor(String path) {
  for (final i in navItems) {
    if (path.startsWith(i.path)) return i;
  }
  return null;
}
