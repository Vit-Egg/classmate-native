import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'bakalari/models.dart';
import 'bakalari/providers.dart';

/// Předmět pro výběr v dialozích: název a dny v týdnu (1–5), kdy se podle stálého rozvrhu učí.
class SubjectOption {
  const SubjectOption(this.name, this.days);
  final String name;
  final List<int> days;
}

/// Předměty ze stálého rozvrhu z Bakalářů (v pořadí, jak jdou v týdnu). Bez Bakalářů je seznam prázdný.
final subjectOptionsProvider = Provider.autoDispose<List<SubjectOption>>((ref) {
  final tt = ref.watch(permanentTimetableProvider).value?.data;
  if (tt == null) return const [];
  final days = <String, Set<int>>{};
  final order = <String>[];
  final lessons = [...tt.lessons]..sort((a, b) => a.day != b.day ? a.day.compareTo(b.day) : a.hour.compareTo(b.hour));
  for (final Lesson l in lessons) {
    if (l.subjectId.isEmpty || l.change?.kind == ChangeKind.cancelled) continue;
    if (!days.containsKey(l.subject)) order.add(l.subject);
    (days[l.subject] ??= {}).add(l.day);
  }
  return [for (final n in order) SubjectOption(n, (days[n]!.toList()..sort()))];
});
