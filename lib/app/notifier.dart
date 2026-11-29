import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/bakalari/models.dart';
import '../data/bakalari/providers.dart';
import '../data/bakalari/repository.dart';
import '../data/settings.dart';
import '../util/dates.dart';
import 'home_widget.dart';

/// Co se oznamuje (lze vypnout v Nastavení).
class NotifyPrefs {
  const NotifyPrefs({this.marks = true, this.komens = true, this.changes = true, this.interval = 30, this.beforeBreaks = true});
  final bool marks;
  final bool komens;
  final bool changes;

  /// jak často se ptát Bakalářů (minuty): 5, 10, 15 nebo 30
  final int interval;

  /// ve škole navíc 2 minuty před každou přestávkou
  final bool beforeBreaks;
}

const checkIntervals = [5, 10, 15, 30];

final notifyPrefsProvider = NotifierProvider<_NotifyPrefs, NotifyPrefs>(_NotifyPrefs.new);

class _NotifyPrefs extends Notifier<NotifyPrefs> {
  SharedPreferences get _p => ref.read(sharedPrefsProvider);

  @override
  NotifyPrefs build() {
    final p = ref.read(sharedPrefsProvider);
    final iv = p.getInt('notify_interval') ?? 30;
    return NotifyPrefs(
      marks: p.getBool('notify_marks') ?? true,
      komens: p.getBool('notify_komens') ?? true,
      changes: p.getBool('notify_changes') ?? true,
      interval: checkIntervals.contains(iv) ? iv : 30,
      beforeBreaks: p.getBool('notify_breaks') ?? true,
    );
  }

  void set({bool? marks, bool? komens, bool? changes, int? interval, bool? beforeBreaks}) {
    if (marks != null) _p.setBool('notify_marks', marks);
    if (komens != null) _p.setBool('notify_komens', komens);
    if (changes != null) _p.setBool('notify_changes', changes);
    if (interval != null) _p.setInt('notify_interval', interval);
    if (beforeBreaks != null) _p.setBool('notify_breaks', beforeBreaks);
    state = NotifyPrefs(
      marks: marks ?? state.marks,
      komens: komens ?? state.komens,
      changes: changes ?? state.changes,
      interval: interval ?? state.interval,
      beforeBreaks: beforeBreaks ?? state.beforeBreaks,
    );
    // nový interval platí hned (další kontrola se přeplánuje)
    if (interval != null || beforeBreaks != null) ref.read(notifierProvider).reschedule();
  }
}

/// Nové položky oproti tomu, co už bylo viděno. Při úplně prvním běhu se jen zapíše výchozí stav (žádná záplava oznámení).
({List<T> fresh, Set<String> seen}) diffSeen<T>(List<T> items, String Function(T) key, Set<String>? seenBefore) {
  final keys = {for (final i in items) key(i)};
  if (seenBefore == null) return (fresh: <T>[], seen: keys);
  return (fresh: [for (final i in items) if (!seenBefore.contains(key(i))) i], seen: {...seenBefore, ...keys});
}

/// Klíč změny v rozvrhu: den, hodina a druh (stejná změna se oznámí jen jednou).
String changeKey(String date, Lesson l) => '$date|${l.hour}|${l.change?.kind.name}|${l.subject}';

/// Začátky přestávek v daný den (minuty od půlnoci): konec každé hodiny kromě poslední.
List<int> breakStarts(Timetable tt, String date) {
  final weekday = DateTime.parse(date).weekday;
  final ends = <int>{};
  final hours = {for (final h in tt.hours) h.hour: h};
  for (final l in tt.lessons.where((l) => l.day == weekday)) {
    final m = _minutes(hours[l.hour]?.end);
    if (m != null) ends.add(m);
  }
  final sorted = ends.toList()..sort();
  if (sorted.isNotEmpty) sorted.removeLast(); // po poslední hodině už přestávka není
  return sorted;
}

int? _minutes(String? hhmm) {
  final p = (hhmm ?? '').split(':');
  if (p.length != 2) return null;
  final h = int.tryParse(p[0]), m = int.tryParse(p[1]);
  return h == null || m == null ? null : h * 60 + m;
}

/// Kdy se Bakalářů zeptat příště: každých [interval] minut (výchozí 30), a ve škole navíc 2 minuty před začátkem každé přestávky
/// (ať o přestávce přijde čerstvá známka nebo suplování). Náhodný posun o pár desítek sekund rozloží dotazy všech
/// aplikací v čase, takže se školní server neptá všechno ve stejnou sekundu. Mezi automatickými kontrolami je vždy aspoň 5 minut.
DateTime nextCheckAt(DateTime now, DateTime lastCheck, List<int> breaks, Random rnd, {int interval = 30}) {
  var next = lastCheck.add(Duration(minutes: interval, seconds: rnd.nextInt(interval >= 15 ? 90 : 40)));
  final midnight = DateTime(now.year, now.month, now.day);
  for (final b in breaks) {
    final at = midnight.add(Duration(minutes: b - 2, seconds: rnd.nextInt(40)));
    if (at.isAfter(now) && at.difference(lastCheck) >= const Duration(minutes: 5)) {
      // přestávka má přednost; běžná kontrola těsně před ní se vynechá, ať se neptá dvakrát po sobě
      if (at.isBefore(next.add(Duration(minutes: min(10, interval ~/ 2))))) next = at;
      break;
    }
  }
  if (!next.isAfter(now)) next = now.add(Duration(seconds: 30 + rnd.nextInt(60)));
  return next;
}

/// Oznámení o nových známkách, zprávách v Komens a změnách rozvrhu na dnes a zítra.
/// Běží, když je aplikace spuštěná (i schovaná v liště / na pozadí). Kdy se ptá, určuje [nextCheckAt].
class BakalariWatcher {
  BakalariWatcher(this.ref);
  final Ref ref;
  final _plugin = FlutterLocalNotificationsPlugin();
  Timer? _timer;
  bool _ready = false;
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);
  bool _running = false;
  final _rnd = Random();
  int _id = 0;

  Future<void> start() async {
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          windows: WindowsInitializationSettings(appName: 'Classmate', appUserModelId: 'cz.classmate.app', guid: '8c2f4e61-3b7a-4c1d-9e55-6a0d2b9f7c13'),
        ),
      );
      if (Platform.isAndroid) {
        await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
      }
      _ready = true;
    } catch (_) {
      _ready = false; // bez oznámení aplikace normálně funguje dál
    }
    // první kontrola chvíli po spuštění, pak podle rozvrhu
    _timer = Timer(Duration(seconds: 20 + _rnd.nextInt(20)), _tick);
  }

  void dispose() => _timer?.cancel();

  Future<void> _tick() async {
    await check(manual: false);
    await _scheduleNext();
  }

  Future<void> _scheduleNext() async {
    _timer?.cancel();
    var breaks = const <int>[];
    try {
      final today = todayIso();
      // stačí uložený rozvrh (kontrola ho právě obnovila)
      await for (final r in ref.read(bakalariRepoProvider).week(mondayOf(today))) {
        if (r.data != null) {
          breaks = breakStarts(r.data!, today);
          break;
        }
      }
    } catch (_) {}
    final p = ref.read(notifyPrefsProvider);
    final now = DateTime.now();
    final at = nextCheckAt(now, _last, p.beforeBreaks ? breaks : const [], _rnd, interval: p.interval);
    _timer = Timer(at.difference(now), _tick);
  }

  /// Po změně intervalu v Nastavení (když zrovna neběží kontrola).
  void reschedule() {
    if (_timer == null || _running) return;
    _scheduleNext();
  }

  Future<void> _show(String title, String body) async {
    if (!_ready) return;
    await _plugin.show(
      id: _id++ % 1000,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails('bakalari', 'Bakaláři', channelDescription: 'Nové známky, zprávy a změny v rozvrhu', importance: Importance.high, priority: Priority.high),
        windows: WindowsNotificationDetails(),
      ),
    );
  }

  Set<String>? _seen(String key) => ref.read(sharedPrefsProvider).getStringList(key)?.toSet();
  void _save(String key, Set<String> s) => ref.read(sharedPrefsProvider).setStringList(key, s.toList());

  /// Jedna kontrola: stáhne čerstvá data (obnoví i offline kopii) a oznámí novinky.
  /// Ruční kontrola (tlačítko) jde nejvýš jednou za minutu, aby se školní server nezahlcoval.
  Future<void> check({bool manual = true}) async {
    if (_running) return;
    if (manual && DateTime.now().difference(_last) < const Duration(minutes: 1)) return;
    _running = true;
    _last = DateTime.now();
    try {
      await _check();
    } finally {
      _running = false;
      ref.read(homeWidgetProvider).schedule(); // čerstvý rozvrh i do widgetu na ploše
    }
  }

  Future<void> _check() async {
    if (!ref.read(bakalariStatusProvider).connected) return;
    final prefs = ref.read(notifyPrefsProvider);
    final repo = ref.read(bakalariRepoProvider);

    Future<T?> last<T>(Stream<BkResult<T>> s) async {
      T? out;
      await for (final r in s) {
        if (r.data != null) out = r.data;
      }
      return out;
    }

    if (prefs.marks) {
      final m = await last(repo.marks(force: true));
      if (m != null) {
        final all = m.subjects.expand((s) => s.marks).toList();
        final d = diffSeen(all, (x) => x.id, _seen('seen_marks'));
        _save('seen_marks', d.seen);
        if (d.fresh.length == 1) {
          final x = d.fresh.first;
          await _show('Nová známka: ${x.subject} ${x.text}', [x.caption, 'váha ${x.weight == x.weight.roundToDouble() ? x.weight.toInt() : x.weight}'].where((s) => s.isNotEmpty).join(' · '));
        } else if (d.fresh.length > 1) {
          await _show('${d.fresh.length} nové známky', d.fresh.take(4).map((x) => '${x.subject} ${x.text}').join(', '));
        }
      }
    }

    if (prefs.komens) {
      for (final box in [KomensBox.received, KomensBox.noticeboard]) {
        final list = await last(repo.komens(box, force: true));
        if (list == null) continue;
        final unread = list.where((x) => !x.read).toList();
        final d = diffSeen(unread, (x) => x.id, _seen('seen_komens_${box.name}'));
        _save('seen_komens_${box.name}', {...d.seen.where((k) => list.any((x) => x.id == k))}..addAll(unread.map((x) => x.id)));
        for (final x in d.fresh.take(3)) {
          await _show('${box == KomensBox.noticeboard ? 'Nástěnka' : 'Komens'}: ${x.title}', [x.sender, if (x.text.isNotEmpty) x.text.substring(0, x.text.length.clamp(0, 160))].join(' · '));
        }
      }
    }

    if (prefs.changes) {
      final today = todayIso();
      final tomorrow = addDays(today, 1);
      final changes = <(String, Lesson)>[];
      for (final monday in {mondayOf(today), mondayOf(tomorrow)}) {
        final tt = await last(repo.week(monday, force: true));
        for (final l in tt?.lessons ?? const <Lesson>[]) {
          final date = addDays(monday, l.day - 1);
          if ((date == today || date == tomorrow) && l.change != null) changes.add((date, l));
        }
      }
      final d = diffSeen(changes, (c) => changeKey(c.$1, c.$2), _seen('seen_changes'));
      // staré klíče (minulé dny) se zahodí, ať seznam neroste
      _save('seen_changes', d.seen.where((k) => k.compareTo(today) >= 0).toSet());
      for (final (date, l) in d.fresh.take(4)) {
        await _show('${date == today ? 'Dnes' : 'Zítra'}: ${l.change!.label}', '${l.hour}. hodina · ${l.subject}${l.change!.text != null ? ' · ${l.change!.text}' : ''}');
      }
    }
  }
}

final notifierProvider = Provider<BakalariWatcher>((ref) {
  final n = BakalariWatcher(ref);
  ref.onDispose(n.dispose);
  return n;
});
