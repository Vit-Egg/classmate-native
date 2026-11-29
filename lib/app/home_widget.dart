import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/bakalari/models.dart';
import '../data/bakalari/providers.dart';
import '../data/classroom/class_client.dart';
import '../data/personal/personal_store.dart';
import '../data/settings.dart';
import '../util/dates.dart';

/// Widget „Classmate – Dnes“ na ploše Androidu. Aplikace mu připraví dnešek a zítřek (rozvrh, úkoly, testy)
/// do SharedPreferences; widget si podle data a času sám vybere den a zvýrazní příští hodinu,
/// takže je správně i když aplikace zrovna neběží.
class HomeWidget {
  HomeWidget(this.ref);
  final Ref ref;
  static const _ch = MethodChannel('classmate/widget');
  Timer? _debounce;

  void schedule() {
    if (!Platform.isAndroid) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 2), refresh);
  }

  Future<void> refresh() async {
    if (!Platform.isAndroid) return;
    try {
      final days = await buildWidgetDays(ref);
      await ref.read(sharedPrefsProvider).setString('widget_days', jsonEncode(days));
      await _ch.invokeMethod('update');
    } catch (_) {
      // widget není nutný pro běh aplikace
    }
  }
}

final homeWidgetProvider = Provider<HomeWidget>((ref) {
  final w = HomeWidget(ref);
  ref.listen(personalProvider, (_, _) => w.schedule());
  return w;
});

const _dayNames = ['pondělí', 'úterý', 'středa', 'čtvrtek', 'pátek', 'sobota', 'neděle'];

/// Dnešek a dva další dny ve tvaru pro widget.
Future<List<Map<String, dynamic>>> buildWidgetDays(Ref ref) async {
  final today = todayIso();
  final dates = [today, addDays(today, 1), addDays(today, 2)];
  final repo = ref.read(bakalariRepoProvider);
  final connected = ref.read(bakalariStatusProvider).connected;
  final weeks = <String, Timetable?>{};
  Future<Timetable?> week(String monday) async {
    if (weeks.containsKey(monday)) return weeks[monday];
    Timetable? tt;
    if (connected) {
      // stačí uložená kopie (čerstvou stahuje aplikace jinde); když žádná není, počká se na server
      await for (final r in repo.week(monday)) {
        if (r.data != null) {
          tt = r.data;
          break;
        }
      }
    }
    return weeks[monday] = tt;
  }

  final personal = ref.read(personalProvider);
  final cache = ref.read(cacheStoreProvider);
  final classTasks = listOf((await cache.read('class:_tasks?status=open'))?.json, 'tasks');
  final classTests = listOf((await cache.read('class:_tests'))?.json, 'tests');

  final out = <Map<String, dynamic>>[];
  for (final date in dates) {
    final d = DateTime.parse(date);
    final tt = await week(mondayOf(date));
    final hours = {for (final h in tt?.hours ?? const <TtHour>[]) h.hour: h};
    final dayInfo = tt?.days.where((x) => x.date == date).firstOrNull;
    final lessons = [
      for (final l in (tt?.lessons ?? const <Lesson>[]).where((l) => l.day == d.weekday).toList()..sort((a, b) => a.hour.compareTo(b.hour)))
        {
          'b': hours[l.hour]?.begin ?? '',
          'e': hours[l.hour]?.end ?? '',
          't': '${l.hour}. ${l.subject.isEmpty ? (l.change?.label ?? '') : l.subject}${l.room.isNotEmpty ? '  ${l.room}' : ''}',
          if (l.change?.kind == ChangeKind.cancelled) 'x': true,
          if (l.change != null && l.change!.kind != ChangeKind.cancelled) 'c': l.change!.label,
        },
    ];

    // úkoly s termínem do týdne a testy na ten den a dva další
    final items = <String>[];
    final soon = addDays(date, 7);
    for (final t in personal.tests.where((t) => t.date == date)) {
      items.add('${t.oral ? 'Zkoušení' : 'Test'}: ${t.subject}${t.topic.isNotEmpty ? ' – ${t.topic}' : ''}');
    }
    for (final t in classTests.where((t) => t['date'] == date && t['private'] != true)) {
      items.add('${t['oral'] == true ? 'Zkoušení' : 'Test'}: ${t['subject']}${(t['topic'] ?? '').toString().isNotEmpty ? ' – ${t['topic']}' : ''}');
    }
    final tasks = <(String, String)>[
      for (final t in personal.tasks.where((t) => !t.done && t.due != null && t.due!.compareTo(date) >= 0 && t.due!.compareTo(soon) <= 0)) (t.due!, t.title),
      for (final t in classTasks.where((t) => t['done'] != true && t['private'] != true && t['due'] is String && (t['due'] as String).compareTo(date) >= 0 && (t['due'] as String).compareTo(soon) <= 0))
        (t['due'] as String, '${t['title']}'),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    for (final (due, title) in tasks.take(6)) {
      items.add('${due == date ? 'dnes' : relativeShort(due, date)}: $title');
    }

    out.add({
      'date': date,
      'title': '${_dayNames[d.weekday - 1][0].toUpperCase()}${_dayNames[d.weekday - 1].substring(1)} ${d.day}. ${d.month}.',
      if (dayInfo?.description != null && dayInfo!.description!.isNotEmpty) 'note': dayInfo.description,
      'lessons': lessons,
      'items': items,
      if (!connected) 'hint': 'Přihlas se k Bakalářům v aplikaci.',
    });
  }
  return out;
}

String relativeShort(String due, String from) {
  final diff = DateTime.parse(due).difference(DateTime.parse(from)).inDays;
  if (diff == 1) return 'zítra';
  final d = DateTime.parse(due);
  return '${_dayNames[d.weekday - 1].substring(0, 2)} ${d.day}. ${d.month}.';
}
