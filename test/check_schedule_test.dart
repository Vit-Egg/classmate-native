import 'dart:math';

import 'package:classmate/app/notifier.dart';
import 'package:classmate/data/bakalari/models.dart';
import 'package:flutter_test/flutter_test.dart';

Lesson _l(int day, int hour) => Lesson(day: day, hour: hour, subject: 'M', subjectId: 'M', room: '', teacher: '', groups: const [], cycles: const []);

// pondělí 30. 11. 2026: hodiny 1–3 (8:00–8:45, 8:55–9:40, 10:00–10:45)
final tt = Timetable(
  hours: const [TtHour(1, '8:00', '8:45'), TtHour(2, '8:55', '9:40'), TtHour(3, '10:00', '10:45'), TtHour(4, '10:55', '11:40')],
  days: const [],
  lessons: [_l(1, 1), _l(1, 2), _l(1, 3), _l(2, 4)],
  subjects: const [],
  groups: const [],
);

void main() {
  test('přestávky = konce hodin kromě poslední', () {
    expect(breakStarts(tt, '2026-11-30'), [8 * 60 + 45, 9 * 60 + 40]);
    expect(breakStarts(tt, '2026-12-01'), isEmpty, reason: 'jen jedna hodina, žádná přestávka');
    expect(breakStarts(tt, '2026-12-05'), isEmpty, reason: 'sobota');
  });

  final breaks = breakStarts(tt, '2026-11-30');
  final rnd = Random(1);

  test('ve škole: 2 minuty před přestávkou (s rozptylem do 40 s)', () {
    final now = DateTime(2026, 11, 30, 8, 20);
    final next = nextCheckAt(now, now.subtract(const Duration(minutes: 10)), breaks, rnd);
    expect(next.isAfter(DateTime(2026, 11, 30, 8, 42, 59)), isTrue);
    expect(next.isBefore(DateTime(2026, 11, 30, 8, 43, 41)), isTrue);
  });

  test('mimo školu: za 30 minut (s rozptylem)', () {
    final now = DateTime(2026, 11, 30, 15, 0);
    final next = nextCheckAt(now, now, breaks, rnd);
    expect(next.difference(now).inMinutes, inInclusiveRange(30, 31));
  });

  test('kontrola těsně před přestávkou se nezdvojí (aspoň 5 minut odstup)', () {
    final last = DateTime(2026, 11, 30, 8, 41);
    final next = nextCheckAt(last, last, breaks, rnd);
    // přestávka v 8:45 je moc blízko poslední kontroly → běžná kontrola za 30 minut (9:11), pak před přestávkou v 9:40
    expect(next.hour, 9);
    expect(next.minute, inInclusiveRange(11, 12));
    final after = nextCheckAt(next, next, breaks, rnd);
    expect(after.hour, 9);
    expect(after.minute, 38);
  });

  test('o 30 minut dřív vyhraje běžný interval, když přestávka je daleko', () {
    final now = DateTime(2026, 11, 30, 6, 0);
    final next = nextCheckAt(now, now, breaks, rnd);
    expect(next.difference(now).inMinutes, inInclusiveRange(30, 31));
  });

  test('zvolený interval 5, 10 a 15 minut', () {
    final now = DateTime(2026, 11, 30, 15, 0);
    for (final m in [5, 10, 15]) {
      final next = nextCheckAt(now, now, breaks, rnd, interval: m);
      expect(next.difference(now).inSeconds, inInclusiveRange(m * 60, m * 60 + 90));
    }
  });

  test('s intervalem 10 minut se ve škole stejně počká na kontrolu před přestávkou', () {
    final now = DateTime(2026, 11, 30, 8, 35);
    final next = nextCheckAt(now, now, breaks, rnd, interval: 10);
    expect(next.hour, 8);
    expect(next.minute, 43);
  });
}
