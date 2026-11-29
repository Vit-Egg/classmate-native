import 'dart:async';
import 'dart:io';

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
  const NotifyPrefs({this.marks = true, this.komens = true, this.changes = true});
  final bool marks;
  final bool komens;
  final bool changes;
}

final notifyPrefsProvider = NotifierProvider<_NotifyPrefs, NotifyPrefs>(_NotifyPrefs.new);

class _NotifyPrefs extends Notifier<NotifyPrefs> {
  SharedPreferences get _p => ref.read(sharedPrefsProvider);

  @override
  NotifyPrefs build() {
    final p = ref.read(sharedPrefsProvider);
    return NotifyPrefs(marks: p.getBool('notify_marks') ?? true, komens: p.getBool('notify_komens') ?? true, changes: p.getBool('notify_changes') ?? true);
  }

  void set({bool? marks, bool? komens, bool? changes}) {
    if (marks != null) _p.setBool('notify_marks', marks);
    if (komens != null) _p.setBool('notify_komens', komens);
    if (changes != null) _p.setBool('notify_changes', changes);
    state = NotifyPrefs(marks: marks ?? state.marks, komens: komens ?? state.komens, changes: changes ?? state.changes);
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

/// Oznámení o nových známkách, zprávách v Komens a změnách rozvrhu na dnes a zítra.
/// Běží, když je aplikace spuštěná (i schovaná v liště / na pozadí): každých 10 minut se zeptá Bakalářů.
class BakalariWatcher {
  BakalariWatcher(this.ref);
  final Ref ref;
  final _plugin = FlutterLocalNotificationsPlugin();
  Timer? _timer;
  bool _ready = false;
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
    _timer = Timer.periodic(const Duration(minutes: 10), (_) => check());
    Future.delayed(const Duration(seconds: 20), check);
  }

  void dispose() => _timer?.cancel();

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
  Future<void> check() async {
    try {
      await _check();
    } finally {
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
