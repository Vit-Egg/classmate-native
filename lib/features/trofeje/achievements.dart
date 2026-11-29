/// Trofeje – převod `lib/achievements-defs.ts` a `lib/achievements.ts` starého Classmate.
/// Počítá se jen z dat v zařízení (Bakaláři v offline kopii, osobní úkoly, testy, události, poznámky).
/// Trofeje za věci, které nativní aplikace bez třídy nemá (pokladna, služby, Todoist…), se zatím nenabízejí.
/// Odemčená trofej zůstává navždy (uloží se i s časem).
library;

import 'dart:math' as math;

import '../../data/bakalari/models.dart';
import '../../data/bakalari/normalize.dart' show weightedAverage;
import '../../data/personal/personal_store.dart';
import '../../theme/cm_icon.dart';
import '../../util/dates.dart';

class Stats {
  // známky
  int marks = 0, ones = 0, fives = 0, run1 = 0, run5 = 0, perfectSubjects = 0, goodSubjects = 0, comebacks = 0, onesInDay = 0, percent100 = 0;
  double? avg;
  // absence
  bool absLoaded = false;
  double absPct = 0, absMaxSubjectPct = 0;
  int absRun = 0, unexcused = 0, late = 0, soon = 0, absHours = 0, cleanDays = 0;
  // poznámky
  int notes = 0, words = 0, noteImages = 0, pinnedNotes = 0, nightNotes = 0, earlyNotes = 0, bigNote = 0;
  // úkoly, testy
  int tasksDone = 0, tasksCreated = 0, tasksEarly = 0, tasksDayMax = 0, taskStreak = 0, taskNight = 0, taskEarly = 0, taskSunday = 0, taskLastMinute = 0, testsCreated = 0;
  // aplikace
  int activeDays = 0, activeStreak = 0, ageDays = 0, bakalari = 0, events = 0;
  int unlocked = 0;
}

class Meter {
  const Meter(this.cur, this.goal, {this.frac, this.text});
  final num cur;
  final num goal;

  /// podíl splnění 0–1, když se liší od cur/goal
  final double? frac;

  /// text u ukazatele, třeba „Teď 1,34“
  final String? text;
}

enum Category { marks, attendance, homework, notes, classWorld, app, secret }

class CategoryInfo {
  const CategoryInfo(this.id, this.icon, this.label, this.hint);
  final Category id;
  final String icon;
  final String label;
  final String hint;
}

const categories = [
  CategoryInfo(Category.marks, CmIcons.star, 'Prospěch', 'známky, série jedniček a průměry'),
  CategoryInfo(Category.attendance, CmIcons.calendar, 'Docházka', 'absence, pozdní příchody a dny bez absence'),
  CategoryInfo(Category.homework, CmIcons.check, 'Domácí příprava', 'úkoly a testy'),
  CategoryInfo(Category.notes, CmIcons.pen, 'Sešity', 'poznámky'),
  CategoryInfo(Category.classWorld, CmIcons.users, 'Třída a svět kolem', 'kalendář a propojení'),
  CategoryInfo(Category.app, CmIcons.sun, 'Aplikace', 'pravidelnost'),
  CategoryInfo(Category.secret, CmIcons.lock, 'Tajné', 'ukážou se, až je získáš'),
];

class Achievement {
  const Achievement(this.id, this.cat, this.name, this.desc, this.tier, this.meter, {this.bad = false, this.secret = false, this.meta = false, this.flavor});
  final String id;
  final Category cat;
  final String name;
  final String desc;

  /// 1–5, body = stupeň × 10
  final int tier;
  final Meter Function(Stats) meter;

  /// kuriozita (absence, pětky) – ukazuje se neutrálně
  final bool bad;
  final bool secret;

  /// za počet ostatních trofejí
  final bool meta;
  final String? flavor;

  int get points => tier * 10;
}

const tierNames = ['', 'Lehká', 'Snadná', 'Střední', 'Těžká', 'Nejtěžší'];

class Level {
  const Level(this.from, this.name, this.line);
  final int from;
  final String name;
  final String line;
}

const levels = [
  Level(0, 'Začátečník', 'Všechno teprve začíná.'),
  Level(40, 'Zapisovatel', 'První zápisy jsou venku.'),
  Level(120, 'Pilný', 'Už ti to jde, jen tak dál.'),
  Level(250, 'Zkušený', 'Ve třídě už tě znají.'),
  Level(450, 'Matador', 'Tohle už je řemeslo.'),
  Level(700, 'Znalec', 'Když si nevědí rady, ptají se tebe.'),
  Level(1000, 'Mistr', 'Skoro nic tě nepřekvapí.'),
  Level(1400, 'Velmistr', 'Škola se ti ohýbá, ne naopak.'),
  Level(1900, 'Legenda', 'O tobě se bude ve škole vyprávět.'),
];

({int index, Level level, Level? next}) levelOf(int points) {
  var i = 0;
  for (var k = 0; k < levels.length; k++) {
    if (points >= levels[k].from) i = k;
  }
  return (index: i, level: levels[i], next: i + 1 < levels.length ? levels[i + 1] : null);
}

Meter _num(num cur, num goal) => Meter(cur, goal);
String _cs(double v) => v.toStringAsFixed(2).replaceAll('.', ',');

Meter _avgMeter(Stats s, int minMarks, double target) {
  if (s.avg == null || s.marks < minMarks) {
    return Meter(0, 1, frac: math.min(1, s.marks / minMarks) * 0.5, text: s.marks < minMarks ? 'Potřebuješ aspoň $minMarks známek (máš ${s.marks})' : null);
  }
  final ok = s.avg! <= target + 1e-9;
  return Meter(ok ? 1 : 0, 1, frac: ok ? 1 : (0.5 + 0.5 * (4 - s.avg!) / (4 - target)).clamp(0.0, 0.95), text: 'Teď ${_cs(s.avg!)}, cíl ${_cs(target)} a míň');
}

Achievement _a(String id, Category cat, String name, String desc, int tier, Meter Function(Stats) meter, {bool bad = false, bool secret = false, bool meta = false}) =>
    Achievement(id, cat, name, desc, tier, meter, bad: bad, secret: secret, meta: meta, flavor: _flavor[id]);

List<Achievement> _ladder(String base, Category cat, List<(int goal, String name, String desc, int tier)> steps, num Function(Stats) value, {bool bad = false}) =>
    [for (final st in steps) _a('${base}_${st.$1}', cat, st.$2, st.$3, st.$4, (s) => _num(value(s), st.$1), bad: bad)];

final List<Achievement> achievements = [
  // ───────── Prospěch
  _a('first_one', Category.marks, 'První jednička', 'Získej svou první jedničku.', 1, (s) => _num(s.ones, 1)),
  ..._ladder('ones', Category.marks, [
    (10, 'Jedničkář', 'Nasbírej 10 jedniček.', 2),
    (25, 'Sběratel jedniček', 'Nasbírej 25 jedniček.', 3),
    (50, 'Jedničkový magnát', 'Nasbírej 50 jedniček.', 4),
    (100, 'Jedničkový tsunami', 'Nasbírej 100 jedniček.', 5),
  ], (s) => s.ones),
  ..._ladder('run1', Category.marks, [
    (3, 'Hattrick', 'Dostaň 3 jedničky po sobě.', 2),
    (5, 'Jedničková série', 'Dostaň 5 jedniček po sobě.', 3),
    (10, 'Neporazitelný', 'Dostaň 10 jedniček po sobě.', 4),
    (20, 'Nedotknutelný', 'Dostaň 20 jedniček po sobě.', 5),
  ], (s) => s.run1),
  _a('one_day2', Category.marks, 'Dvojitá radost', 'Dostaň dvě jedničky v jednom dni.', 2, (s) => _num(s.onesInDay, 2)),
  _a('one_day3', Category.marks, 'Jedničkový den', 'Dostaň tři jedničky v jednom dni.', 3, (s) => _num(s.onesInDay, 3)),
  _a('avg_20', Category.marks, 'Průměr do dvojky', 'Měj celkový průměr 2,00 nebo lepší (aspoň 10 známek).', 2, (s) => _avgMeter(s, 10, 2)),
  _a('avg_15', Category.marks, 'Dobrý průměr', 'Měj celkový průměr 1,50 nebo lepší (aspoň 15 známek).', 3, (s) => _avgMeter(s, 15, 1.5)),
  _a('avg_12', Category.marks, 'Výborný průměr', 'Měj celkový průměr 1,20 nebo lepší (aspoň 20 známek).', 4, (s) => _avgMeter(s, 20, 1.2)),
  _a('avg_105', Category.marks, 'Skoro samé jedničky', 'Měj celkový průměr 1,05 nebo lepší (aspoň 20 známek).', 5, (s) => _avgMeter(s, 20, 1.05)),
  _a('perfect_subject', Category.marks, 'Dokonalý předmět', 'Měj z jednoho předmětu aspoň 3 známky a všechny jedničky.', 3, (s) => _num(s.perfectSubjects, 1)),
  _a('perfect_subject3', Category.marks, 'Trojitá koruna', 'Měj tři předměty, ze kterých máš samé jedničky (vždy aspoň 3 známky).', 4, (s) => _num(s.perfectSubjects, 3)),
  _a('good_subjects', Category.marks, 'Všestranný', 'Měj průměr 1,50 nebo lepší hned v pěti předmětech.', 3, (s) => _num(s.goodSubjects, 5)),
  _a('comeback', Category.marks, 'Rehabilitace', 'Po čtyřce nebo pětce z předmětu hned dostaň jedničku.', 2, (s) => _num(s.comebacks, 1)),
  _a('comeback3', Category.marks, 'Mistr návratů', 'Třikrát napravíš čtyřku nebo pětku: po ní dostaň ze stejného předmětu jedničku.', 3, (s) => _num(s.comebacks, 3)),
  _a('percent100', Category.marks, 'Stoprocentní', 'Získej 100 % u písemky nebo testu s procenty.', 3, (s) => _num(s.percent100, 1)),
  _a('percent100x5', Category.marks, 'Stovka za stovkou', 'Získej 100 % u pěti písemek.', 4, (s) => _num(s.percent100, 5)),
  ..._ladder('marks', Category.marks, [
    (25, 'Sbírka se rozrůstá', 'Měj v žákovské 25 známek.', 1),
    (75, 'Žákovská k prasknutí', 'Měj v žákovské 75 známek.', 2),
    (150, 'Archiv známek', 'Měj v žákovské 150 známek.', 3),
  ], (s) => s.marks),
  _a('first_five', Category.marks, 'První pětka', 'Získej svou první pětku.', 1, (s) => _num(s.fives, 1), bad: true),
  _a('fives5', Category.marks, 'Pětková pětka', 'Nasbírej 5 pětek.', 2, (s) => _num(s.fives, 5), bad: true),
  _a('run5_3', Category.marks, 'Černá série', 'Dostaň 3 pětky po sobě.', 3, (s) => _num(s.run5, 3), bad: true),

  // ───────── Docházka
  _a('abs_25', Category.attendance, 'Čtvrtina pryč', 'Zameškej aspoň 25 % všech hodin.', 3,
      (s) => Meter(s.absPct, 25, text: s.absLoaded ? 'Teď ${s.absPct.toStringAsFixed(1).replaceAll('.', ',')} %' : null),
      bad: true),
  _a('abs_subject', Category.attendance, 'Přetažená hranice', 'Zameškej v jednom předmětu aspoň 25 % hodin.', 3,
      (s) => Meter(s.absMaxSubjectPct, 25, text: s.absLoaded ? 'Nejhorší předmět ${s.absMaxSubjectPct.toStringAsFixed(1).replaceAll('.', ',')} %' : null),
      bad: true),
  _a('abs_run3', Category.attendance, 'Prodloužený víkend', 'Buď nepřítomný 3 dny po sobě.', 1, (s) => _num(s.absRun, 3), bad: true),
  _a('abs_run7', Category.attendance, 'Týdenní výlet', 'Buď nepřítomný 7 dní po sobě.', 2, (s) => _num(s.absRun, 7), bad: true),
  _a('abs_run14', Category.attendance, 'Dlouhá dovolená', 'Měj 14 dní po sobě absenci.', 4, (s) => _num(s.absRun, 14), bad: true),
  _a('abs_run30', Category.attendance, 'Expedice', 'Měj 30 dní po sobě absenci.', 5, (s) => _num(s.absRun, 30), bad: true),
  _a('unexcused1', Category.attendance, 'Neomluvená hodina', 'Měj aspoň jednu neomluvenou hodinu.', 1, (s) => _num(s.unexcused, 1), bad: true),
  _a('unexcused10', Category.attendance, 'Záhadný zmizelec', 'Měj 10 neomluvených hodin.', 3, (s) => _num(s.unexcused, 10), bad: true),
  ..._ladder('late', Category.attendance, [
    (5, 'Ranní spurt', 'Přijď pětkrát pozdě.', 1),
    (15, 'Maraton do třídy', 'Přijď patnáctkrát pozdě.', 2),
    (30, 'Zvonění? Jaké zvonění?', 'Přijď třicetkrát pozdě.', 3),
  ], (s) => s.late, bad: true),
  _a('soon5', Category.attendance, 'Rychlý únik', 'Odejdi pětkrát předčasně.', 2, (s) => _num(s.soon, 5), bad: true),
  _a('abs_hours100', Category.attendance, 'Sto hodin volna', 'Měj dohromady 100 zameškaných hodin.', 3, (s) => _num(s.absHours, 100), bad: true),
  _a('clean14', Category.attendance, 'Dvoutýdenní štít', 'Nezameškej 14 dní po sobě žádnou hodinu.', 2,
      (s) => Meter(s.absLoaded ? s.cleanDays : 0, 14, text: s.absLoaded ? 'Teď ${s.cleanDays} dní' : null)),
  _a('clean30', Category.attendance, 'Nezlomný', 'Nezameškej 30 dní po sobě žádnou hodinu.', 3, (s) => _num(s.absLoaded ? s.cleanDays : 0, 30)),
  _a('clean60', Category.attendance, 'Skála', 'Nezameškej 60 dní po sobě žádnou hodinu.', 4, (s) => _num(s.absLoaded ? s.cleanDays : 0, 60)),
  _a('clean100', Category.attendance, 'Sto dní na stráži', 'Nezameškej 100 dní po sobě žádnou hodinu.', 5, (s) => _num(s.absLoaded ? s.cleanDays : 0, 100)),

  // ───────── Domácí příprava
  _a('task1', Category.homework, 'První splněný úkol', 'Odškrtni svůj první úkol.', 1, (s) => _num(s.tasksDone, 1)),
  ..._ladder('tasks', Category.homework, [
    (10, 'Pilný žák', 'Splň 10 úkolů.', 1),
    (25, 'Úkolový dříč', 'Splň 25 úkolů.', 2),
    (50, 'Domácí úkoly bez milosti', 'Splň 50 úkolů.', 3),
    (100, 'Stovka dole', 'Splň 100 úkolů.', 4),
    (250, 'Úkolový terminátor', 'Splň 250 úkolů.', 5),
    (500, 'Pán úkolů', 'Splň 500 úkolů.', 5),
  ], (s) => s.tasksDone),
  _a('task_day5', Category.homework, 'Úklid seznamu', 'Splň 5 úkolů během jednoho dne.', 2, (s) => _num(s.tasksDayMax, 5)),
  _a('task_day10', Category.homework, 'Úkolový maraton', 'Splň 10 úkolů během jednoho dne.', 3, (s) => _num(s.tasksDayMax, 10)),
  ..._ladder('taskstreak', Category.homework, [
    (3, 'Rozjezd', 'Splň úkol 3 dny po sobě.', 1),
    (7, 'Týden bez resty', 'Splň úkol 7 dní po sobě.', 2),
    (14, 'Dva týdny bez resty', 'Splň úkol 14 dní po sobě.', 3),
    (30, 'Měsíc dochvilnosti', 'Splň úkol 30 dní po sobě.', 4),
  ], (s) => s.taskStreak),
  _a('task_early5', Category.homework, 'S předstihem', 'Splň 5 úkolů dřív, než je jejich termín.', 2, (s) => _num(s.tasksEarly, 5)),
  _a('task_early25', Category.homework, 'Čas je peníze', 'Splň 25 úkolů dřív, než je jejich termín.', 3, (s) => _num(s.tasksEarly, 25)),
  _a('task_created10', Category.homework, 'Třídní zapisovatel', 'Zadej 10 úkolů.', 2, (s) => _num(s.tasksCreated, 10)),
  _a('task_created50', Category.homework, 'Hlídač zadání', 'Zadej 50 úkolů.', 3, (s) => _num(s.tasksCreated, 50)),
  _a('test_created1', Category.homework, 'Informátor', 'Zadej první test nebo zkoušení.', 1, (s) => _num(s.testsCreated, 1)),
  _a('test_created10', Category.homework, 'Hlásná trouba', 'Zadej 10 testů nebo zkoušení.', 2, (s) => _num(s.testsCreated, 10)),

  // ───────── Sešity
  _a('note1', Category.notes, 'První zápis', 'Napiš svou první poznámku.', 1, (s) => _num(s.notes, 1)),
  ..._ladder('notes', Category.notes, [
    (10, 'Zapisovatel', 'Napiš 10 poznámek.', 1),
    (25, 'Pilný zapisovatel', 'Napiš 25 poznámek.', 2),
    (50, 'Sešit plný', 'Napiš 50 poznámek.', 3),
    (100, 'Stovkař', 'Napiš 100 poznámek.', 4),
    (250, 'Živá encyklopedie', 'Napiš 250 poznámek.', 5),
  ], (s) => s.notes),
  ..._ladder('words', Category.notes, [
    (1000, 'Slohová práce', 'Napiš dohromady 1 000 slov v poznámkách.', 1),
    (10000, 'Diplomová práce', 'Napiš dohromady 10 000 slov v poznámkách.', 3),
    (50000, 'Spisovatel', 'Napiš dohromady 50 000 slov v poznámkách.', 5),
  ], (s) => s.words),
  _a('image1', Category.notes, 'Obrázek vydá za tisíc slov', 'Vlož do poznámky obrázek.', 1, (s) => _num(s.noteImages, 1)),
  _a('image25', Category.notes, 'Ilustrátor', 'Vlož do poznámek 25 obrázků.', 3, (s) => _num(s.noteImages, 25)),
  _a('pin1', Category.notes, 'Připíchnuto', 'Připni si poznámku nahoru.', 1, (s) => _num(s.pinnedNotes, 1)),

  // ───────── Třída a svět kolem
  _a('event1', Category.classWorld, 'Vlastní termín', 'Přidej do kalendáře vlastní událost.', 1, (s) => _num(s.events, 1)),
  _a('event10', Category.classWorld, 'Pán diáře', 'Přidej do kalendáře 10 vlastních událostí.', 2, (s) => _num(s.events, 10)),

  // ───────── Aplikace
  ..._ladder('age', Category.app, [
    (7, 'První týden', 'Používej Classmate týden.', 1),
    (30, 'První měsíc', 'Používej Classmate měsíc.', 1),
    (180, 'Pololetí za námi', 'Používej Classmate půl roku.', 2),
    (365, 'Školní rok', 'Používej Classmate rok.', 3),
    (730, 'Dvouletka', 'Používej Classmate dva roky.', 4),
    (1095, 'Třetí ročník', 'Používej Classmate tři roky.', 5),
  ], (s) => s.ageDays),
  ..._ladder('active', Category.app, [
    (7, 'Pravidelný návštěvník', 'Otevři Classmate v 7 různých dnech.', 1),
    (30, 'Věrný žák', 'Otevři Classmate ve 30 různých dnech.', 2),
    (100, 'Stálý host', 'Otevři Classmate ve 100 různých dnech.', 3),
    (180, 'Bydlím tady', 'Otevři Classmate ve 180 různých dnech.', 4),
  ], (s) => s.activeDays),
  ..._ladder('streak', Category.app, [
    (3, 'Zažehnuto', 'Otevři Classmate 3 dny po sobě.', 1),
    (7, 'Rozjeté', 'Otevři Classmate 7 dní po sobě.', 2),
    (14, 'Neuhasitelný', 'Otevři Classmate 14 dní po sobě.', 3),
    (30, 'Zvyk je železná košile', 'Otevři Classmate 30 dní po sobě.', 4),
    (60, 'Perpetuum mobile', 'Otevři Classmate 60 dní po sobě.', 5),
  ], (s) => s.activeStreak),
  _a('bakalari', Category.app, 'Propojeno s Bakaláři', 'Propoj Classmate se svým účtem v Bakalářích.', 1, (s) => Meter(s.bakalari, 1)),

  // ───────── Tajné
  _a('night', Category.secret, 'Noční sova', 'Zapiš poznámku nebo splň úkol po půlnoci.', 2, (s) => _num(s.nightNotes + s.taskNight, 1), secret: true),
  _a('early', Category.secret, 'Ranní ptáče', 'Zapiš poznámku nebo splň úkol mezi pátou a sedmou ráno.', 2, (s) => _num(s.earlyNotes + s.taskEarly, 1), secret: true),
  _a('sunday', Category.secret, 'Nedělní večer', 'Splň úkol v neděli po 18. hodině.', 2, (s) => _num(s.taskSunday, 1), secret: true),
  _a('lastminute', Category.secret, 'Na poslední chvíli', 'Splň úkol v den jeho termínu po 22. hodině.', 2, (s) => _num(s.taskLastMinute, 1), secret: true),
  _a('answer42', Category.secret, 'Odpověď na všechno', 'Napiš 42 poznámek.', 2, (s) => _num(s.notes, 42), secret: true),
  _a('big_one', Category.secret, 'Elaborát', 'Napiš jednu poznámku delší než 3 000 slov.', 3, (s) => _num(s.bigNote, 1), secret: true),

  // ───────── Souhrnné
  _a('meta10', Category.app, 'Začíná sbírka', 'Získej 10 trofejí.', 2, (s) => _num(s.unlocked, 10), meta: true),
  _a('meta25', Category.app, 'Police se plní', 'Získej 25 trofejí.', 3, (s) => _num(s.unlocked, 25), meta: true),
  _a('meta50', Category.app, 'Vitrína', 'Získej 50 trofejí.', 4, (s) => _num(s.unlocked, 50), meta: true),
];

const _flavor = {
  'first_one': 'Začátek velké kariéry.',
  'ones_10': 'Do dvojciferného čísla to dotáhne každý, kdo to myslí vážně.',
  'ones_25': 'Tolik jedniček by dalo na vlastní nástěnku.',
  'ones_50': 'Učitelé už tě zdraví jménem.',
  'ones_100': 'Statistici se u tebe zastavují a kroutí hlavou.',
  'run1_3': 'Tři v řadě. Hattrick jako od Pelého.',
  'run1_5': 'Rozjetý vlak se těžko zastavuje.',
  'run1_10': 'Deset v řadě. Tohle už není náhoda.',
  'run1_20': 'Dvacet v řadě. Kdo ví, jestli to někdo předběhne.',
  'one_day3': 'Den, který se hned tak nezapomíná.',
  'perfect_subject': 'Tenhle předmět tě má rád.',
  'comeback': 'Pád, vstát, jednička.',
  'first_five': 'Teď už jsi opravdový žák.',
  'abs_run14': 'Doufáme, že aspoň u moře.',
  'abs_run30': 'Pohlednici nepošleš?',
  'unexcused1': 'Omluvenku si vyřiď včas.',
  'task1': 'První odškrtnutí je nejsladší.',
  'tasks_50': 'Úkoly se bojí, když jdeš kolem.',
  'tasks_100': 'Stovka. Zbytek je rutina.',
  'tasks_500': 'Tohle už je životní styl.',
  'task_day10': 'Deset za den. Seznam úkolů vyhlásil kapitulaci.',
  'taskstreak_30': 'Měsíc bez jediného dne bez splněného úkolu.',
  'note1': 'Z prázdného papíru se stal sešit.',
  'notes_100': 'Sto poznámek. To je malá knihovna.',
  'words_10000': 'Tolik slov by stačilo na krátkou povídku.',
  'words_50000': 'Padesát tisíc slov je skoro celý román.',
  'streak_7': 'Týden v kuse. Zvyk se rodí.',
  'streak_30': 'Měsíc bez vynechání. To je disciplína.',
  'streak_60': 'Dva měsíce. Další jsou už jen čísla.',
  'age_365': 'Rok společně. Díky, že jsi tu.',
  'night': 'Kdo spí, ten nehřeší. Ty ale pracuješ.',
  'early': 'Ranní ptáče dál doskáče.',
  'sunday': 'Neděle večer, pocit z pondělka.',
  'lastminute': 'Adrenalin je adrenalin.',
  'answer42': 'Odpověď na život, vesmír a vůbec.',
  'big_one': 'Tohle už je skoro diplomka.',
  'clean30': 'Měsíc bez zameškané hodiny. Respekt.',
  'clean100': 'Sto dní na stráži. Pevné nervy.',
  'meta50': 'Padesát trofejí. To chce vitrínu.',
};

/// Ikona k trofeji (iconOf v achievements-defs.ts).
String iconOf(Achievement a) {
  final id = a.id;
  if (a.secret) return id == 'night' ? CmIcons.moon : (id == 'early' ? CmIcons.sun : CmIcons.star);
  if (a.meta) return CmIcons.trophy;
  switch (a.cat) {
    case Category.marks:
      return RegExp('^(run|one_day)').hasMatch(id) ? CmIcons.pulse : CmIcons.star;
    case Category.attendance:
      return id.startsWith('clean') ? CmIcons.check : (RegExp('^(late|soon)').hasMatch(id) ? CmIcons.calendar : CmIcons.absence);
    case Category.homework:
      return id.startsWith('test_') ? CmIcons.exam : CmIcons.check;
    case Category.notes:
      return id.startsWith('image') ? CmIcons.file : CmIcons.pen;
    case Category.classWorld:
      return CmIcons.caldays;
    case Category.app:
      if (id.startsWith('streak')) return CmIcons.pulse;
      if (id == 'bakalari') return CmIcons.link;
      return CmIcons.sun;
    case Category.secret:
      return CmIcons.star;
  }
}

// ------------------------------------------------------------ výpočet

/// Nejdelší řada po sobě jdoucích dnů (seřazená data bez duplicit).
int longestRun(List<String> days, String Function(String) next) {
  var best = 0, run = 0;
  String prev = '';
  for (final d in days) {
    run = prev.isNotEmpty && next(prev) == d ? run + 1 : 1;
    prev = d;
    best = math.max(best, run);
  }
  return best;
}

String _nextSchoolDay(String d) {
  var n = addDays(d, 1);
  while (parseIso(n).weekday >= 6) {
    n = addDays(n, 1);
  }
  return n;
}

/// Počet slov a obrázků poznámky – dodá modul poznámek (zatím bez poznámek nuly).
class NoteFacts {
  const NoteFacts({required this.createdAt, required this.words, required this.images, required this.pinned});
  final int createdAt;
  final int words;
  final int images;
  final bool pinned;
}

Stats collectStats({
  MarksData? marks,
  AbsenceData? absence,
  required PersonalData personal,
  required List<String> activeDays,
  required String? firstUse,
  required bool bakalari,
  List<NoteFacts> notes = const [],
  String? today,
}) {
  final s = Stats();
  final now = today ?? todayIso();

  // známky
  if (marks != null) {
    final all = <({String subject, double value, String date, String id, double weight})>[];
    for (final sub in marks.subjects) {
      final own = sub.marks.where((m) => m.value != null).toList()..sort((a, b) => a.date != b.date ? a.date.compareTo(b.date) : a.id.compareTo(b.id));
      for (final m in own) {
        all.add((subject: sub.id, value: m.value!, date: m.date, id: m.id, weight: m.weight));
      }
      s.percent100 += sub.marks.where((m) => m.percent != null && m.percent! >= 100).length;
      if (own.length >= 3) {
        if (own.every((m) => m.value == 1)) s.perfectSubjects++;
        final a = weightedAverage(own);
        if (a != null && a <= 1.5 + 1e-9) s.goodSubjects++;
      }
      for (var i = 1; i < own.length; i++) {
        if (own[i].value == 1 && own[i - 1].value! >= 4) s.comebacks++;
      }
    }
    all.sort((a, b) => a.date != b.date ? a.date.compareTo(b.date) : a.id.compareTo(b.id));
    s.marks = all.length;
    s.ones = all.where((m) => m.value == 1).length;
    s.fives = all.where((m) => m.value >= 5).length;
    var sum = 0.0, w = 0.0;
    var r1 = 0, r5 = 0;
    final perDay = <String, int>{};
    for (final m in all) {
      sum += m.value * m.weight;
      w += m.weight;
      r1 = m.value == 1 ? r1 + 1 : 0;
      r5 = m.value >= 5 ? r5 + 1 : 0;
      s.run1 = math.max(s.run1, r1);
      s.run5 = math.max(s.run5, r5);
      if (m.value == 1) perDay[m.date] = (perDay[m.date] ?? 0) + 1;
    }
    s.avg = w > 0 ? sum / w : null;
    s.onesInDay = perDay.values.fold(0, math.max);
  }

  // absence
  if (absence != null) {
    s.absLoaded = true;
    final lessons = absence.subjects.fold(0, (n, x) => n + x.lessons);
    final missed = absence.subjects.fold(0, (n, x) => n + x.missed);
    s.absPct = lessons > 0 ? missed / lessons * 100 : 0;
    s.absMaxSubjectPct = absence.subjects.where((x) => x.lessons >= 8).map((x) => x.missed / x.lessons * 100).fold(0.0, math.max);
    final absent = <String>[];
    for (final d in absence.days) {
      s.absHours += d.hours;
      s.unexcused += d.missed;
      s.late += d.late;
      s.soon += d.soon;
      if (d.hours > 0) absent.add(d.date);
    }
    absent.sort();
    var start = '', prev = '';
    for (final d in absent) {
      if (!(prev.isNotEmpty && _nextSchoolDay(prev) == d)) start = d;
      prev = d;
      s.absRun = math.max(s.absRun, diffDays(start, d) + 1);
    }
    final y = int.parse(now.substring(0, 4));
    final yearStart = '${int.parse(now.substring(5, 7)) >= 9 ? y : y - 1}-09-01';
    final last = absent.isEmpty ? '' : absent.last;
    final since = last.compareTo(yearStart) > 0 ? last : yearStart;
    s.cleanDays = math.max(0, diffDays(since, now));
  }

  // úkoly a testy
  final done = personal.tasks.where((t) => t.done && t.doneAt != null).toList();
  s.tasksDone = personal.tasks.where((t) => t.done).length;
  s.tasksCreated = personal.tasks.length;
  s.testsCreated = personal.tests.length;
  final perDay = <String, int>{};
  for (final t in done) {
    final at = DateTime.fromMillisecondsSinceEpoch(t.doneAt!);
    final day = isoDate(at);
    perDay[day] = (perDay[day] ?? 0) + 1;
    if (t.due != null && day.compareTo(t.due!) < 0) s.tasksEarly++;
    if (at.hour < 4) s.taskNight++;
    if (at.hour >= 5 && at.hour < 7) s.taskEarly++;
    if (at.weekday == 7 && at.hour >= 18) s.taskSunday++;
    if (t.due == day && at.hour >= 22) s.taskLastMinute++;
  }
  s.tasksDayMax = perDay.values.fold(0, math.max);
  s.taskStreak = longestRun(perDay.keys.toList()..sort(), (d) => addDays(d, 1));

  // poznámky
  s.notes = notes.length;
  for (final n in notes) {
    s.words += n.words;
    s.noteImages += n.images;
    if (n.pinned) s.pinnedNotes++;
    if (n.words > 3000) s.bigNote++;
    final h = DateTime.fromMillisecondsSinceEpoch(n.createdAt).hour;
    if (h < 4) {
      s.nightNotes++;
    } else if (h >= 5 && h < 7) {
      s.earlyNotes++;
    }
  }

  // aplikace
  final days = activeDays.toSet().toList()..sort();
  s.activeDays = days.length;
  s.activeStreak = longestRun(days, (d) => addDays(d, 1));
  s.ageDays = firstUse == null ? 0 : math.max(0, diffDays(firstUse, now));
  s.bakalari = bakalari ? 1 : 0;
  s.events = personal.events.length;
  return s;
}

double fracOf(Meter m, bool unlocked) => unlocked ? 1 : (m.frac ?? (m.goal == 0 ? 0 : (m.cur / m.goal).clamp(0.0, 1.0)).toDouble());

bool isMet(Meter m) => m.cur >= m.goal;

/// Vyhodnotí trofeje; nové odemčené zapíše do [unlocked] (id → čas v ms). Metatrofeje se počítají až po ostatních.
List<({Achievement a, Meter meter, int? unlockedAt})> evaluate(Stats s, Map<String, int> unlocked, {int? nowMs}) {
  final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
  for (final a in achievements.where((a) => !a.meta)) {
    if (!unlocked.containsKey(a.id) && isMet(a.meter(s))) unlocked[a.id] = now;
  }
  s.unlocked = achievements.where((a) => !a.meta && unlocked.containsKey(a.id)).length;
  for (final a in achievements.where((a) => a.meta)) {
    if (!unlocked.containsKey(a.id) && isMet(a.meter(s))) unlocked[a.id] = now;
  }
  return [for (final a in achievements) (a: a, meter: a.meter(s), unlockedAt: unlocked[a.id])];
}
