import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/shell.dart';
import '../../data/bakalari/models.dart';
import '../../data/bakalari/providers.dart';
import '../../data/personal/personal_store.dart';
import '../../theme/cm_theme.dart';
import '../../theme/hues.dart';
import '../../util/dates.dart';
import '../../widgets/cm_widgets.dart';
import '../../widgets/items.dart';
import '../dnes/day_schedule.dart' show plural;
import '../rozvrh/timetable_view.dart' show isSelfStudy, mergeCycles;
import '../znamky/marks_widgets.dart';
import '../znamky/znamky_page.dart' show subjectAverage;

/// Souhrn jednoho předmětu ze stálého rozvrhu, známek a osobních testů a úkolů.
class SubjectInfo {
  SubjectInfo(this.name);
  final String name;
  final teachers = <String>{};
  final rooms = <String>{};
  final slots = <({int day, int hour, String? begin, String? end, String room})>[];
  double? average;
  MarksSubject? marks;
  AbsenceSubject? absence;
  int get selfStudy => slots.where((s) => isSelfStudy(s.room)).length;
}

final subjectsInfoProvider = Provider.autoDispose<List<SubjectInfo>>((ref) {
  final tt = ref.watch(permanentTimetableProvider).value?.data;
  final marks = ref.watch(marksProvider).value?.data;
  final absence = ref.watch(absenceProvider).value?.data;
  final out = <String, SubjectInfo>{};
  if (tt != null) {
    final hours = {for (final h in tt.hours) h.hour: h};
    final lessons = [...mergeCycles(tt.lessons)]..sort((a, b) => a.day != b.day ? a.day.compareTo(b.day) : a.hour.compareTo(b.hour));
    for (final l in lessons) {
      if (l.subjectId.isEmpty) continue;
      final s = out[l.subject] ??= SubjectInfo(l.subject);
      if ((l.teacherName ?? l.teacher).isNotEmpty) s.teachers.add(l.teacherName ?? l.teacher);
      if (l.room.isNotEmpty && !isSelfStudy(l.room)) s.rooms.add(l.room);
      if (!s.slots.any((x) => x.day == l.day && x.hour == l.hour)) {
        s.slots.add((day: l.day, hour: l.hour, begin: hours[l.hour]?.begin, end: hours[l.hour]?.end, room: l.room));
      }
    }
  }
  for (final m in marks?.subjects ?? const <MarksSubject>[]) {
    final s = out[m.name] ??= SubjectInfo(m.name);
    s.marks = m;
    s.average = subjectAverage(m);
  }
  for (final a in absence?.subjects ?? const <AbsenceSubject>[]) {
    out[a.name]?.absence = a;
  }
  return out.values.toList();
});

class PredmetyPage extends ConsumerWidget {
  const PredmetyPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cm = context.cm;
    final items = ref.watch(subjectsInfoProvider);
    final personal = ref.watch(personalProvider);
    final today = todayIso();

    return CmPage(wide: true, children: [
      const CmPageHead(title: 'Předměty', subtitle: 'Všechno k jednotlivým předmětům na jednom místě'),
      if (items.isEmpty)
        const CmEmpty('Zatím tu nejsou žádné předměty. Objeví se po načtení rozvrhu z Bakalářů.')
      else
        LayoutBuilder(builder: (context, c) {
          final cols = context.isMobile ? 1 : (c.maxWidth / 294).floor().clamp(1, 6);
          final w = (c.maxWidth - (cols - 1) * 14) / cols;
          return Wrap(spacing: 14, runSpacing: 14, children: [
            for (final s in items)
              SizedBox(
                width: w,
                child: _SubjectCard(
                  s: s,
                  nextTest: (personal.tests.where((t) => t.subject == s.name && t.date.compareTo(today) >= 0).toList()..sort((a, b) => a.date.compareTo(b.date))).firstOrNull,
                  openTasks: personal.tasks.where((t) => t.subject == s.name && !t.done).length,
                  today: today,
                  cm: cm,
                ),
              ),
          ]);
        }),
    ]);
  }
}

class _SubjectCard extends StatefulWidget {
  const _SubjectCard({required this.s, required this.nextTest, required this.openTasks, required this.today, required this.cm});
  final SubjectInfo s;
  final PTest? nextTest;
  final int openTasks;
  final String today;
  final CmTheme cm;

  @override
  State<_SubjectCard> createState() => _SubjectCardState();
}

class _SubjectCardState extends State<_SubjectCard> {
  bool hover = false;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final s = widget.s;
    final hue = cm.c.hue(hueFor(s.name));
    final n = s.slots.length;
    final sub = [s.teachers.join(', '), if (n > 0) '$n ${plural(n, 'hodina', 'hodiny', 'hodin')} týdně'].where((x) => x.isNotEmpty).join(' · ');
    final t = widget.nextTest;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => hover = true),
      onExit: (_) => setState(() => hover = false),
      child: GestureDetector(
        onTap: () => context.go('/predmety/${Uri.encodeComponent(s.name)}'),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          transform: Matrix4.translationValues(0, hover ? -2 : 0, 0),
          decoration: BoxDecoration(
            color: cm.c.surface,
            borderRadius: BorderRadius.circular(cmRadius),
            border: Border.all(color: hover ? mix(hue, 0.55, cm.c.border) : cm.c.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(width: 4, color: hue),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 18, 20, 18),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Container(width: 10, height: 10, decoration: BoxDecoration(color: hue, shape: BoxShape.circle)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(s.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontFamily: fontDisplay, fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.03 * 19, color: cm.c.text)),
                      ),
                      if (s.average != null)
                        Tooltip(
                          message: 'Vážený průměr známek',
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(color: mix(hue, 0.16, cm.c.surface2), borderRadius: BorderRadius.circular(999)),
                            child: Text(cs2(s.average!), style: TextStyle(fontFamily: fontDisplay, fontWeight: FontWeight.w800, fontSize: 15, color: cm.c.text)),
                          ),
                        ),
                    ]),
                    const SizedBox(height: 8),
                    Text(sub.isEmpty ? 'Zatím bez rozvrhu' : sub, style: TextStyle(fontSize: 13.5, color: cm.c.muted)),
                    const SizedBox(height: 12),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      if (t != null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                          decoration: BoxDecoration(color: mix(hue, 0.18, cm.c.surface), borderRadius: BorderRadius.circular(11)),
                          child: Text('${t.oral ? 'Zkoušení' : 'Test'} ${fmtShort(t.date)} · ${relativeDay(t.date, widget.today)}',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: cm.c.danger)),
                        ),
                      if (widget.openTasks > 0) CmChip('${widget.openTasks} ${plural(widget.openTasks, 'úkol', 'úkoly', 'úkolů')}', hue: hue),
                    ]),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ detail

class PredmetPage extends ConsumerWidget {
  const PredmetPage({super.key, required this.name});
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cm = context.cm;
    final today = todayIso();
    final s = ref.watch(subjectsInfoProvider).where((x) => x.name == name).firstOrNull ?? SubjectInfo(name);
    final hue = cm.c.hue(hueFor(name));
    final personal = ref.watch(personalProvider);
    final tests = personal.tests.where((t) => t.subject == name && t.date.compareTo(today) >= 0).toList()..sort((a, b) => a.date.compareTo(b.date));
    final tasks = personal.tasks.where((t) => t.subject == name && !t.done).toList()..sort((a, b) => (a.due ?? '9999').compareTo(b.due ?? '9999'));
    final marks = [...?s.marks?.marks]..sort((a, b) => b.date.compareTo(a.date));
    final absPct = s.absence != null && s.absence!.lessons > 0 ? (s.absence!.missed / s.absence!.lessons * 100).round() : null;

    // témata hodin z tohoto a dvou předchozích týdnů
    final thisMonday = mondayOf(today);
    final themes = <({String date, int hour, String theme})>[];
    for (final m in [thisMonday, addDays(thisMonday, -7), addDays(thisMonday, -14)]) {
      final tt = ref.watch(weekTimetableProvider(m)).value?.data;
      for (final l in tt?.lessons ?? const <Lesson>[]) {
        if (l.subject != name || l.theme == null || l.theme!.isEmpty) continue;
        final date = addDays(m, l.day - 1);
        if (date.compareTo(today) > 0) continue;
        themes.add((date: date, hour: l.hour, theme: l.theme!));
      }
    }
    themes.sort((a, b) => b.date != a.date ? b.date.compareTo(a.date) : b.hour.compareTo(a.hour));

    final sub = [
      s.teachers.join(', '),
      if (s.rooms.isNotEmpty) 'učebna ${s.rooms.join(', ')}',
      if (s.selfStudy > 0) s.selfStudy == s.slots.length ? 'samostudium (můžeš být doma)' : 'z toho ${s.selfStudy}× samostudium',
      if (s.slots.isNotEmpty) '${s.slots.length}× týdně',
    ].where((x) => x.isNotEmpty).join(' · ');

    Widget section(String title, Widget body, {String? link, String? href}) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          CmSectionHead(title, trailing: href == null ? null : GestureDetector(onTap: () => context.go(href), child: Text(link!, style: TextStyle(fontSize: 13, color: cm.c.muted)))),
          body,
        ]);
    Widget stat(String label, String value) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: BoxDecoration(color: cm.c.surface, border: Border.all(color: cm.c.border), borderRadius: BorderRadius.circular(20)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: cm.c.muted)),
            const SizedBox(height: 4),
            Text(value, style: TextStyle(fontFamily: fontDisplay, fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.03 * 22, color: cm.c.text)),
          ]),
        );

    final left = <Widget>[
      section(
        'Rozvrh',
        s.slots.isEmpty
            ? const CmEmpty('Předmět není ve stálém rozvrhu.')
            : CmRows(children: [
                for (final x in s.slots)
                  CmItem(
                    leading: Container(
                      width: 52,
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      decoration: BoxDecoration(color: cm.c.surface2, borderRadius: BorderRadius.circular(16)),
                      child: Column(children: [
                        Text(dayName(x.day).substring(0, 2), style: TextStyle(fontFamily: fontDisplay, fontSize: 18, height: 1.1, fontWeight: FontWeight.w700, color: cm.c.text)),
                        Text('${x.hour}.', style: TextStyle(fontSize: 11, color: cm.c.muted)),
                      ]),
                    ),
                    title: '${dayName(x.day)}, ${x.hour}. hodina',
                    meta: [
                      if (x.begin != null && x.end != null) Text('${hhmm(x.begin!)}–${hhmm(x.end!)}', style: TextStyle(fontSize: 13, color: cm.c.muted)),
                      if (x.room.isNotEmpty) Text(isSelfStudy(x.room) ? 'Samostudium' : x.room, style: TextStyle(fontSize: 13, color: cm.c.muted)),
                    ],
                  ),
              ]),
        link: 'Stálý rozvrh →',
        href: '/rozvrh',
      ),
      section(
        'Co jsme probírali',
        themes.isEmpty
            ? const CmEmpty('Z posledních týdnů tu nejsou zapsaná žádná témata hodin.')
            : CmRows(children: [
                for (final t in themes)
                  CmItem(
                    leading: const SizedBox.shrink(),
                    title: t.theme,
                    meta: [Text('${dayName(parseIso(t.date).weekday).substring(0, 2)} ${fmtShort(t.date)} · ${t.hour}. hodina', style: TextStyle(fontSize: 13, color: cm.c.muted))],
                  ),
              ]),
      ),
      section(
        'Známky',
        marks.isEmpty ? const CmEmpty('Zatím žádné známky.') : CmRows(children: [for (final m in marks.take(8)) MarkRow(mark: m)]),
        link: 'Všechny známky →',
        href: '/znamky',
      ),
    ];
    final right = <Widget>[
      section(
        'Testy a zkoušení',
        tests.isEmpty
            ? const CmEmpty('Žádný test ani zkoušení se nechystá.')
            : CmRows(children: [
                for (final t in tests)
                  CmItem(
                    leading: DateBadge(t.date),
                    title: t.topic.isNotEmpty ? t.topic : (t.oral ? 'Zkoušení' : 'Test'),
                    meta: [
                      CmChip(t.oral ? 'Zkoušení' : 'Test', hue: hue),
                      if (t.makeup) const CmChip('Náhradní termín', plain: true),
                      Text('${fmtShort(t.date)} · ${relativeDay(t.date, today)}', style: TextStyle(fontSize: 13, color: cm.c.muted)),
                    ],
                  ),
              ]),
        link: 'Vše →',
        href: '/testy-a-zkouseni',
      ),
      section(
        'Úkoly',
        tasks.isEmpty
            ? const CmEmpty('Žádné otevřené úkoly.')
            : CmRows(children: [
                for (final t in tasks)
                  CmItem(
                    leading: CmCheck(done: t.done, onTap: () => ref.read(personalProvider.notifier).toggleTask(t.id)),
                    title: t.title,
                    meta: [if (t.due != null) DueLabel(date: t.due!, done: t.done)],
                  ),
              ]),
        link: 'Vše →',
        href: '/ukoly',
      ),
    ];

    Widget stack(List<Widget> ws) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < ws.length; i++) ...[if (i > 0) const SizedBox(height: 32), ws[i]],
        ]);

    return CmPage(wide: true, children: [
      Align(
        alignment: Alignment.centerLeft,
        child: GestureDetector(onTap: () => context.go('/predmety'), child: Text('← Předměty', style: TextStyle(fontSize: 13, color: cm.c.muted))),
      ),
      const SizedBox(height: 14),
      Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: hue, shape: BoxShape.circle)),
        const SizedBox(width: 12),
        Expanded(child: Text(name, style: cm.title(context.isMobile))),
      ]),
      const SizedBox(height: 6),
      Text(sub.isEmpty ? 'Zatím bez rozvrhu' : sub, style: cm.subtitle),
      const SizedBox(height: 26),
      LayoutBuilder(builder: (context, c) {
        final cols = context.isMobile ? 2 : 4;
        final w = (c.maxWidth - (cols - 1) * 12) / cols;
        return Wrap(spacing: 12, runSpacing: 12, children: [
          SizedBox(width: w, child: stat('Průměr', s.average != null ? cs2(s.average!) : '–')),
          SizedBox(width: w, child: stat('Další test nebo zkoušení', tests.isNotEmpty ? relativeDay(tests.first.date, today) : 'žádný')),
          SizedBox(width: w, child: stat('Úkoly', '${tasks.length}')),
          SizedBox(width: w, child: stat('Absence', absPct != null ? '$absPct %' : '–')),
        ]);
      }),
      const SizedBox(height: 32),
      if (context.isMobile)
        stack([...left, ...right])
      else
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 12, child: stack(left)),
          const SizedBox(width: 28),
          Expanded(flex: 10, child: stack(right)),
        ]),
    ]);
  }
}
