/// Stav školního dne – převod `lib/schedule.ts`, `lib/nextday.ts` a pozdravů z `lib/dates.ts` starého Classmate.
library;

import '../../data/bakalari/models.dart';
import '../../util/dates.dart';
import '../rozvrh/timetable_view.dart' show isSelfStudy;

class Slot {
  const Slot({required this.hour, required this.begin, required this.end, required this.subject, required this.cancelled, this.room, this.teacher, this.change, this.selfStudy = false});
  final int hour;

  /// minuty od půlnoci
  final int begin;
  final int end;
  final String subject;
  final bool cancelled;
  final String? room;
  final String? teacher;
  final String? change;
  final bool selfStudy;
}

/// Hodiny jednoho dne. Při souběhu dvou hodin vyhrává ta, která neodpadá.
List<Slot> buildSlots(Timetable? tt, int dow) {
  if (tt == null) return const [];
  final hours = {for (final h in tt.hours) h.hour: h};
  final byHour = <int, Slot>{};
  for (final l in tt.lessons.where((x) => x.day == dow)) {
    final h = hours[l.hour];
    if (h == null) continue;
    final cancelled = l.change?.kind == ChangeKind.cancelled;
    if (byHour[l.hour] != null && !byHour[l.hour]!.cancelled) continue;
    byHour[l.hour] = Slot(
      hour: l.hour,
      begin: toMinutes(h.begin),
      end: toMinutes(h.end),
      subject: l.subject,
      cancelled: cancelled,
      room: l.room.isEmpty ? null : l.room,
      teacher: l.teacher.isEmpty ? null : l.teacher,
      change: l.change?.label,
      selfStudy: isSelfStudy(l.room) && !cancelled,
    );
  }
  return byHour.values.toList()..sort((a, b) => a.hour.compareTo(b.hour));
}

sealed class DayState {
  const DayState();
}

class DayNone extends DayState {
  const DayNone();
}

/// celý den je samostudium
class DayHome extends DayState {
  const DayHome();
}

class DayBefore extends DayState {
  const DayBefore(this.first, this.last, this.minutes, this.secs, this.home);
  final Slot first;
  final Slot last;
  final int minutes;
  final int secs;

  /// právě běžící samostudium před první hodinou, kdy je potřeba být ve škole
  final Slot? home;
}

class DayIn extends DayState {
  const DayIn(this.slot, this.last, this.left, this.secs, this.progress);
  final Slot slot;
  final Slot last;
  final int left;
  final int secs;
  final double progress;
}

class DayBreak extends DayState {
  const DayBreak(this.next, this.last, this.minutes, this.secs);
  final Slot next;
  final Slot last;
  final int minutes;
  final int secs;
}

class DayAfter extends DayState {
  const DayAfter(this.last);
  final Slot last;
}

/// Stav dne v čase [nowMin] (minuty od půlnoci, i s desetinami). Začátek a konec „ve škole“ se počítá bez samostudia.
DayState dayState(List<Slot> slots, double nowMin) {
  final active = slots.where((s) => !s.cancelled).toList();
  if (active.isEmpty) return const DayNone();
  final school = active.where((s) => !s.selfStudy).toList();
  if (school.isEmpty) return const DayHome();
  final first = school.first, last = school.last;
  final now = (nowMin * 60).round();
  int at(int m) => m * 60;
  int secsTo(int m) => at(m) - now;
  int minsTo(int m) => (secsTo(m) / 60).ceil();
  if (now < at(first.begin)) {
    final home = active.where((s) => s.selfStudy && now >= at(s.begin) && now < at(s.end)).firstOrNull;
    return DayBefore(first, last, minsTo(first.begin), secsTo(first.begin), home);
  }
  if (now >= at(last.end)) return DayAfter(last);
  final cur = active.where((s) => now >= at(s.begin) && now < at(s.end)).firstOrNull;
  if (cur != null) return DayIn(cur, last, minsTo(cur.end), secsTo(cur.end), (now - at(cur.begin)) / (at(cur.end) - at(cur.begin)));
  final next = active.firstWhere((s) => at(s.begin) > now);
  return DayBreak(next, last, minsTo(next.begin), secsTo(next.begin));
}

String fmtMin(int m) => '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

String plural(int n, String one, String few, String many) => n == 1 ? one : (n >= 2 && n <= 4 ? few : many);

String inMinutes(int n) => 'za $n ${plural(n, 'minutu', 'minuty', 'minut')}';
String inTime(int minutes, int secs) {
  if (secs < 60) {
    final s = secs < 1 ? 1 : secs;
    return 'za $s ${plural(s, 'vteřinu', 'vteřiny', 'vteřin')}';
  }
  return inMinutes(minutes);
}

/// Název předmětu uprostřed věty: „Německý jazyk“ → „německý jazyk“, zkratky (TV, ICT) zůstanou.
String midSentence(String name) {
  final first = name.split(RegExp(r'[\s,/]')).first;
  if (first.length < 2 || RegExp('[A-ZÁČĎÉĚÍŇÓŘŠŤÚŮÝŽ]').hasMatch(first.substring(1))) return name;
  return name[0].toLowerCase() + name.substring(1);
}

/// Věta pod pozdravem (DayLine).
String dayLineText(DayState s) => switch (s) {
      DayNone() => 'Dnes bez hodin.',
      DayHome() => 'Dnes máš jen samostudium, ve škole být nemusíš. Chceš-li, můžeš se s učitelem spojit.',
      DayBefore(:final first, :final last, :final home) => home != null
          ? 'Teď je samostudium, můžeš být doma. Do školy až na ${fmtMin(first.begin)} (${first.subject}), končíš v ${fmtMin(last.end)}.'
          : 'Začínáš v ${fmtMin(first.begin)} hodinou ${midSentence(first.subject)}, končíš v ${fmtMin(last.end)}.',
      DayIn(:final slot, :final last, :final left, :final secs) => slot.selfStudy
          ? 'Právě je samostudium (${slot.subject}), ve škole být nemusíš. Končí ${inTime(left, secs)}.'
          : 'Právě probíhá ${midSentence(slot.subject)}, zvonění ${inTime(left, secs)}. Končíš v ${fmtMin(last.end)}.',
      DayBreak(:final next, :final minutes, :final secs) => next.selfStudy
          ? 'Přestávka. Další je samostudium (${next.subject}) ${inTime(minutes, secs)}, můžeš být doma.'
          : 'Přestávka. Další je ${midSentence(next.subject)}${next.room != null ? ' v učebně ${next.room}' : ''} ${inTime(minutes, secs)}.',
      DayAfter() => 'Dnešek máš za sebou.',
    };

class NextSchoolDay {
  const NextSchoolDay(this.date, this.lessons, this.hours, this.begin);
  final String date;
  final List<Lesson> lessons;
  final Map<int, TtHour> hours;

  /// začátek první hodiny (H:MM)
  final String? begin;
}

/// Nejbližší pozdější den se skutečnou výukou z rozvrhu tohoto a příštího týdne.
NextSchoolDay? nextSchoolDay(String today, List<(String monday, Timetable? data)> weeks) {
  for (var i = 1; i <= 14; i++) {
    final date = addDays(today, i);
    final dow = parseIso(date).weekday;
    if (dow > 5) continue;
    final week = weeks.where((w) => date.compareTo(w.$1) >= 0 && date.compareTo(addDays(w.$1, 6)) <= 0).firstOrNull;
    final lessons = (week?.$2?.lessons ?? const <Lesson>[]).where((l) => l.day == dow).toList()..sort((a, b) => a.hour.compareTo(b.hour));
    final live = lessons.where((l) => l.change?.kind != ChangeKind.cancelled).toList();
    if (live.isEmpty) continue;
    final hours = {for (final h in week?.$2?.hours ?? const <TtHour>[]) h.hour: h};
    final first = live.where((l) => !isSelfStudy(l.room)).firstOrNull ?? live.first;
    return NextSchoolDay(date, lessons, hours, hours[first.hour]?.begin);
  }
  return null;
}

// ------------------------------------------------------------ pozdrav a oslovení

const _greet = (
  morning: ['Dobré ráno', 'Dobré ráno', 'Krásné ráno', 'Hezké ráno', 'Ranní ptáče, dobré ráno', 'Vítej v novém dni', 'Zdravím', 'Čau'],
  day: ['Dobrý den', 'Dobrý den', 'Ahoj', 'Zdravím', 'Čau', 'Nazdar', 'Hezký den', 'Vítej zpět', 'Hezké odpoledne'],
  evening: ['Dobrý večer', 'Dobrý večer', 'Krásný večer', 'Hezký večer', 'Ahoj', 'Vítej zpět', 'Zdravím', 'Čau'],
  night: ['Ještě vzhůru', 'Dobrou noc', 'Noční sova', 'Dobrý večer'],
);
const _weekday = {
  1: ['Hezké pondělí', 'Jdeme na to'],
  5: ['Šťastný pátek', 'Už jen kousek do víkendu'],
  6: ['Hezký víkend', 'Pěkná sobota'],
  7: ['Hezký víkend', 'Pěkná neděle'],
};

/// Pozdrav podle denní doby; výběr je stálý po dobu hodiny (stejný výpočet jako greeting() na webu).
String greeting(int hour, {int seed = 0, int? dow, String date = ''}) {
  final pool = hour >= 5 && hour < 10
      ? _greet.morning
      : hour >= 10 && hour < 18
          ? _greet.day
          : hour >= 18 && hour < 23
              ? _greet.evening
              : _greet.night;
  final all = hour >= 5 && hour < 23 ? [...pool, ...?_weekday[dow]] : pool;
  var h = (seed * 2654435761) & 0xFFFFFFFF;
  for (final c in '$date$hour'.codeUnits) {
    h = ((h ^ c) * 16777619) & 0xFFFFFFFF;
  }
  return all[h % all.length];
}

const _femaleUnchanged = {'ester', 'miriam', 'mirjam', 'ruth', 'carmen', 'ingrid', 'margit', 'dagmar', 'beatrix', 'ines', 'nikol', 'karin', 'sabin', 'isabel', 'abigail', 'lilian', 'vivian', 'vivien', 'jasmin', 'jennifer', 'rachel', 'ellen', 'helen', 'kim', 'ronja', 'mabel'};

/// Křestní jméno v 5. pádu: Šimon → Šimone, Lukáš → Lukáši, Honza → Honzo, Marek → Marku, Petr → Petře, Pavel → Pavle…
String vocative(String first) {
  final n = first.trim().split(RegExp(r'\s+')).first;
  if (n.length < 2) return n;
  final low = n.toLowerCase();
  String cut(int k) => n.substring(0, n.length - k);
  String lower(int k, String add) {
    final tail = n.substring(n.length - k);
    return cut(k) + (tail == tail.toUpperCase() && n.length > 3 ? add.toUpperCase() : add);
  }

  bool ends(String re) => RegExp('(?:$re)\$').hasMatch(low);
  if (_femaleUnchanged.contains(low)) return n;
  if (ends('ia')) return lower(1, 'e');
  if (ends('a')) return lower(1, 'o');
  if (ends('e|í|ý|y|o|u|ů|i')) return n;
  final ek = RegExp(r'([dtn])ěk$').firstMatch(low);
  if (ek != null) return lower(3, {'d': 'ďku', 't': 'ťku', 'n': 'ňku'}[ek.group(1)]!);
  if (ends('ěk')) return lower(2, 'ku');
  if (ends('ek')) return lower(2, 'ku');
  if (ends('ec')) return lower(2, 'če');
  if (ends('[aeiíu]el') || ends('cel')) return '${n}i';
  if (ends('el')) return lower(2, 'le');
  if (ends('[bcdfghjklmnpqrstvwxzščřžťďň]r')) return lower(1, 'ře');
  if (ends('ch|k|g|h')) return '${n}u';
  if (ends('[šžčřcjx]')) return '${n}i';
  if (ends('[ňďť]')) return '${n}i';
  if (ends('[bdfjlmnpqrstvwzs]') || !ends('[áéíóúůýěaeiouy]')) return '${n}e';
  return n;
}

/// Křestní jméno z Bakalářů: „Novák Jan, 1.B“ → „Jan“; bez přípony třídy je jméno v pořadí „Jan Novák“.
String firstNameFromBakalari(String raw) {
  // stejné pravidlo jako bakalariName() v roster.ts: s příponou třídy je pořadí „Příjmení Jméno“
  final text = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  final base = text.replaceAll(RegExp(r'\s*,\s*\d{1,2}\s*\.?\s*[A-Za-z]{0,2}\s*$'), '').trim();
  if (base == text) return text.split(' ').first;
  final w = base.split(' ');
  return w.length >= 2 ? w[1] : w.first;
}

/// „Pátek 27. listopadu“
const _monthsGen = ['ledna', 'února', 'března', 'dubna', 'května', 'června', 'července', 'srpna', 'září', 'října', 'listopadu', 'prosince'];
String fmtFull(String iso) => '${dayName(parseIso(iso).weekday)} ${int.parse(iso.substring(8, 10))}. ${_monthsGen[int.parse(iso.substring(5, 7)) - 1]}';
