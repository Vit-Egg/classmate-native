/// Datumy jako `lib/dates.ts` starého Classmate. Interně se pracuje s řetězci YYYY-MM-DD.
library;

const _days = ['Pondělí', 'Úterý', 'Středa', 'Čtvrtek', 'Pátek', 'Sobota', 'Neděle'];

String dayName(int dow) => _days[dow - 1];

/// "2026-11-23" → "23. 11."
String fmtShort(String iso) => '${int.parse(iso.substring(8, 10))}. ${int.parse(iso.substring(5, 7))}.';

/// "8:00" → "08:00"
String hhmm(String t) => t.length < 5 ? '0$t' : t;

int toMinutes(String t) {
  final p = t.split(':');
  return int.parse(p[0]) * 60 + int.parse(p[1]);
}

String isoDate(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime parseIso(String iso) => DateTime(int.parse(iso.substring(0, 4)), int.parse(iso.substring(5, 7)), int.parse(iso.substring(8, 10)));

/// Přičte dny (bez problémů se změnou času – počítá se v kalendářních dnech).
String addDays(String iso, int days) {
  final d = parseIso(iso);
  return isoDate(DateTime(d.year, d.month, d.day + days));
}

String mondayOf(String iso) {
  final d = parseIso(iso);
  return isoDate(DateTime(d.year, d.month, d.day - (d.weekday - 1)));
}

String todayIso() => isoDate(DateTime.now());

/// Počet dní od [a] do [b] (kalendářně).
int diffDays(String a, String b) => DateTime.utc(int.parse(b.substring(0, 4)), int.parse(b.substring(5, 7)), int.parse(b.substring(8, 10)))
    .difference(DateTime.utc(int.parse(a.substring(0, 4)), int.parse(a.substring(5, 7)), int.parse(a.substring(8, 10))))
    .inDays;

/// „dnes“, „zítra“, „včera“, „za 3 dny“, „za 6 dní“, „před 2 dny“ (relativeDay v dates.ts).
String relativeDay(String iso, String today) {
  final d = diffDays(today, iso);
  if (d == 0) return 'dnes';
  if (d == 1) return 'zítra';
  if (d == -1) return 'včera';
  if (d < 0) return 'před ${-d} dny';
  return 'za $d ${d < 5 ? 'dny' : 'dní'}';
}

const _monthShort = ['led', 'úno', 'bře', 'dub', 'kvě', 'čvn', 'čvc', 'srp', 'zář', 'říj', 'lis', 'pro'];
String monthShort(String iso) => _monthShort[int.parse(iso.substring(5, 7)) - 1];

/// Minuty od půlnoci teď.
int nowMinutes() {
  final n = DateTime.now();
  return n.hour * 60 + n.minute;
}
