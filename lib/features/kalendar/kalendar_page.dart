import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/shell.dart';
import '../../data/bakalari/models.dart';
import '../../data/bakalari/providers.dart';
import '../../data/personal/personal_store.dart';
import '../../data/settings.dart';
import '../../theme/cm_theme.dart';
import '../../theme/hues.dart';
import '../../util/dates.dart';
import '../../widgets/cm_widgets.dart';
import '../rozvrh/timetable_view.dart' show isSelfStudy;
import '../ukoly/item_dialogs.dart';

/// Druhy položek kalendáře (lib/calendar.ts).
enum CalKind { test, task, change, event, other, mark, absence }

const calKindLabels = {
  CalKind.test: 'Testy a zkoušení',
  CalKind.task: 'Úkoly',
  CalKind.change: 'Změny v rozvrhu',
  CalKind.event: 'Události a svátky',
  CalKind.other: 'Ostatní',
  CalKind.mark: 'Známky',
  CalKind.absence: 'Absence',
};
const _kindShort = {
  CalKind.test: 'Test a zkoušení',
  CalKind.task: 'Úkol',
  CalKind.change: 'Změna',
  CalKind.event: 'Událost',
  CalKind.other: 'Ostatní',
  CalKind.mark: 'Známka',
  CalKind.absence: 'Absence',
};
const _order = {CalKind.event: 0, CalKind.test: 1, CalKind.change: 2, CalKind.other: 3, CalKind.task: 4, CalKind.absence: 5, CalKind.mark: 6};

Color kindColor(CmColors c, bool dark, CalKind k) => switch (k) {
      CalKind.test => c.danger,
      CalKind.task => c.accent,
      CalKind.change => c.warn,
      CalKind.event => c.hBlue,
      CalKind.mark => c.hGreen,
      CalKind.absence => c.hPurple,
      CalKind.other => dark ? const Color(0xFF3AA8A8) : const Color(0xFF2A8F8F),
    };

class CalEvent {
  const CalEvent({required this.date, required this.kind, required this.title, this.sub, this.time, this.href, this.done = false, this.cancelled = false, this.past = false, this.event});
  final String date;
  final CalKind kind;
  final String title;
  final String? sub;
  final String? time;
  final String? href;
  final bool done;
  final bool cancelled;
  final bool past;

  /// vlastní událost (jde upravit přímo v kalendáři)
  final PEvent? event;
}

/// Skryté druhy – pamatuje se, co je skryté (nové druhy jsou ve výchozím stavu vidět).
final calHiddenProvider = NotifierProvider<_CalHidden, Set<CalKind>>(_CalHidden.new);

class _CalHidden extends Notifier<Set<CalKind>> {
  @override
  Set<CalKind> build() => (ref.read(sharedPrefsProvider).getStringList('cal_hide') ?? const []).map((n) => CalKind.values.where((k) => k.name == n).firstOrNull).whereType<CalKind>().toSet();
  void toggle(CalKind k) {
    final next = {...state};
    if (!next.remove(k)) next.add(k);
    ref.read(sharedPrefsProvider).setStringList('cal_hide', [for (final x in next) x.name]);
    state = next;
  }
}

final calListViewProvider = NotifierProvider<_CalView, bool>(_CalView.new);

class _CalView extends Notifier<bool> {
  @override
  bool build() => ref.read(sharedPrefsProvider).getString('cal_view') == 'a';
  void set(bool list) {
    ref.read(sharedPrefsProvider).setString('cal_view', list ? 'a' : 'm');
    state = list;
  }
}

/// Všechno s datem v rozsahu [from, to] z osobních dat a Bakalářů.
List<CalEvent> calendarEvents(WidgetRef ref, String from, String to, Set<CalKind> kinds) {
  final today = todayIso();
  final out = <CalEvent>[];
  bool inRange(String d) => d.compareTo(from) >= 0 && d.compareTo(to) <= 0;
  final p = ref.watch(personalProvider);
  if (kinds.contains(CalKind.test)) {
    for (final t in p.tests.where((t) => inRange(t.date))) {
      out.add(CalEvent(
        date: t.date,
        kind: CalKind.test,
        title: '${t.oral ? 'Zkoušení' : 'Test'}: ${t.subject}',
        sub: [if (t.makeup) 'Náhradní termín', if (t.topic.isNotEmpty) t.topic].join(' · '),
        href: '/testy-a-zkouseni',
        past: t.date.compareTo(today) < 0,
      ));
    }
  }
  if (kinds.contains(CalKind.task)) {
    for (final t in p.tasks.where((t) => t.due != null && inRange(t.due!))) {
      out.add(CalEvent(date: t.due!, kind: CalKind.task, title: t.title, sub: t.subject, href: '/ukoly', done: t.done, past: t.due!.compareTo(today) < 0));
    }
  }
  if (kinds.contains(CalKind.other)) {
    for (final e in p.events.where((e) => inRange(e.date))) {
      out.add(CalEvent(
        date: e.date,
        kind: CalKind.other,
        title: e.title,
        sub: e.note.isEmpty ? null : e.note,
        time: e.start == null ? null : (e.end == null ? e.start : '${e.start}–${e.end}'),
        event: e,
      ));
    }
  }
  final bk = ref.watch(bakalariStatusProvider).connected;
  if (bk && (kinds.contains(CalKind.change) || kinds.contains(CalKind.event))) {
    final perm = kinds.contains(CalKind.change) ? ref.watch(permanentTimetableProvider).value?.data : null;
    var weeks = 0;
    for (var m = mondayOf(from); m.compareTo(to) <= 0 && weeks < 8; m = addDays(m, 7)) {
      if (m.compareTo(addDays(today, -70)) < 0 || m.compareTo(addDays(today, 150)) > 0) continue;
      weeks++;
      final tt = ref.watch(weekTimetableProvider(m)).value?.data;
      if (tt == null) continue;
      final hours = {for (final h in tt.hours) h.hour: h};
      if (kinds.contains(CalKind.event)) {
        for (final d in tt.days) {
          final date = d.date ?? addDays(m, d.day - 1);
          if (d.description != null && inRange(date)) out.add(CalEvent(date: date, kind: CalKind.event, title: d.description!, href: '/rozvrh'));
        }
      }
      if (kinds.contains(CalKind.change)) {
        for (final l in tt.lessons) {
          final ch = l.change;
          if (ch == null) continue;
          final date = addDays(m, l.day - 1);
          if (!inRange(date)) continue;
          final original = perm?.lessons.where((x) => x.day == l.day && x.hour == l.hour).firstOrNull?.subject;
          final subject = ch.kind == ChangeKind.cancelled ? (original ?? 'Hodina') : l.subject;
          final title = switch (ch.kind) {
            ChangeKind.cancelled => 'Odpadá: $subject',
            ChangeKind.substitution => 'Suplování: $subject',
            ChangeKind.room => isSelfStudy(l.room) ? 'Samostudium: $subject' : 'Změna učebny: $subject',
            ChangeKind.other => 'Změna: $subject',
          };
          final h = hours[l.hour];
          out.add(CalEvent(
            date: date,
            kind: CalKind.change,
            title: title,
            sub: [
              '${l.hour}. hodina',
              if (ch.kind == ChangeKind.room || ch.kind == ChangeKind.substitution) [if (l.room.isNotEmpty) isSelfStudy(l.room) ? 'Samostudium' : l.room, l.teacherName ?? l.teacher].where((x) => x.isNotEmpty).join(' · '),
              ?ch.text,
            ].where((x) => x.isNotEmpty).join(' · '),
            time: h == null ? null : '${h.begin}–${h.end}',
            href: '/rozvrh',
            cancelled: ch.kind == ChangeKind.cancelled,
          ));
        }
      }
    }
  }
  if (bk && kinds.contains(CalKind.mark)) {
    for (final s in ref.watch(marksProvider).value?.data?.subjects ?? const <MarksSubject>[]) {
      for (final m in s.marks.where((m) => inRange(m.date))) {
        out.add(CalEvent(date: m.date, kind: CalKind.mark, title: '${s.name}: ${m.text}', sub: '${m.caption} · váha ${m.weight == m.weight.roundToDouble() ? m.weight.toInt() : m.weight}', href: '/znamky'));
      }
    }
  }
  if (bk && kinds.contains(CalKind.absence)) {
    for (final d in (ref.watch(absenceProvider).value?.data?.days ?? const <AbsenceDay>[]).where((d) => inRange(d.date))) {
      out.add(CalEvent(
        date: d.date,
        kind: CalKind.absence,
        title: d.hours > 0 ? 'Absence · ${d.hours} hod.' : 'Absence',
        sub: [if (d.excused > 0) 'omluveno ${d.excused}', if (d.unsolved > 0) 'nevyřízeno ${d.unsolved}', if (d.late > 0) 'pozdě ${d.late}', if (d.soon > 0) 'odchod ${d.soon}'].join(' · '),
        href: '/absence',
      ));
    }
  }
  out.sort((a, b) {
    final d = a.date.compareTo(b.date);
    if (d != 0) return d;
    final o = _order[a.kind]!.compareTo(_order[b.kind]!);
    if (o != 0) return o;
    final t = (a.time ?? '').compareTo(b.time ?? '');
    return t != 0 ? t : a.title.compareTo(b.title);
  });
  return out;
}

const _months = ['Leden', 'Únor', 'Březen', 'Duben', 'Květen', 'Červen', 'Červenec', 'Srpen', 'Září', 'Říjen', 'Listopad', 'Prosinec'];
const _monthsGen = ['ledna', 'února', 'března', 'dubna', 'května', 'června', 'července', 'srpna', 'září', 'října', 'listopadu', 'prosince'];
const _wd = ['Po', 'Út', 'St', 'Čt', 'Pá', 'So', 'Ne'];

/// „Pondělí 30. listopadu 2026“
String longDate(String iso, {bool year = true}) {
  final d = parseIso(iso);
  return '${dayName(d.weekday)} ${d.day}. ${_monthsGen[d.month - 1]}${year ? ' ${d.year}' : ''}';
}

/// „dnes“, „pozítří“, „za 3 týdny“, „za 2 měs.“ (relative v CalendarView.tsx)
String calRelative(String iso, String today) {
  final n = diffDays(today, iso);
  if (n == 0) return 'dnes';
  if (n == 1) return 'zítra';
  if (n == 2) return 'pozítří';
  if (n < 0) return n == -1 ? 'včera' : 'před ${-n} dny';
  if (n < 14) return 'za $n ${n < 5 ? 'dny' : 'dní'}';
  final w = (n / 7).round();
  return n < 60 ? 'za $w ${w < 5 ? 'týdny' : 'týdnů'}' : 'za ${(n / 30).round()} měs.';
}

class KalendarPage extends ConsumerStatefulWidget {
  const KalendarPage({super.key});

  @override
  ConsumerState<KalendarPage> createState() => _KalendarPageState();
}

class _KalendarPageState extends ConsumerState<KalendarPage> {
  late String month = todayIso().substring(0, 7);

  String _shift(int n) {
    final y = int.parse(month.substring(0, 4)), m = int.parse(month.substring(5, 7));
    final d = DateTime(y, m - 1 + n + 1, 1);
    return '${d.year}-${d.month.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final today = todayIso();
    final list = ref.watch(calListViewProvider);
    final hidden = ref.watch(calHiddenProvider);
    final active = CalKind.values.where((k) => !hidden.contains(k)).toSet();

    final y = int.parse(month.substring(0, 4)), mo = int.parse(month.substring(5, 7));
    final first = '$month-01';
    final last = isoDate(DateTime(y, mo + 1, 0));
    final gridFrom = mondayOf(first), gridTo = addDays(mondayOf(last), 6);
    final weeks = (diffDays(gridFrom, gridTo) + 1) ~/ 7;
    final from = list ? today : gridFrom, to = list ? addDays(today, 59) : gridTo;
    final events = calendarEvents(ref, from, to, active);
    final by = <String, List<CalEvent>>{};
    for (final e in events) {
      (by[e.date] ??= []).add(e);
    }

    return CmPage(wide: true, children: [
      const CmPageHead(title: 'Kalendář', subtitle: 'Testy a zkoušení, úkoly, změny v rozvrhu, svátky a další termíny na jednom místě'),
      Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (!list)
            Row(mainAxisSize: MainAxisSize.min, children: [
              CmButton(label: '←', onPressed: () => setState(() => month = _shift(-1))),
              SizedBox(
                width: context.isMobile ? 150 : 170,
                child: Text('${_months[mo - 1]} $y',
                    textAlign: TextAlign.center, style: TextStyle(fontFamily: fontDisplay, fontSize: context.isMobile ? 19 : 22, letterSpacing: -0.03 * 22, fontWeight: FontWeight.w700, color: cm.c.text)),
              ),
              CmButton(label: '→', onPressed: () => setState(() => month = _shift(1))),
              if (month != today.substring(0, 7)) ...[const SizedBox(width: 8), CmButton(label: 'Dnes', onPressed: () => setState(() => month = today.substring(0, 7)))],
            ])
          else
            Text('Příštích 60 dní', style: TextStyle(fontFamily: fontDisplay, fontSize: 22, fontWeight: FontWeight.w700, color: cm.c.text)),
          CmSeg<bool>(value: list, options: const {false: 'Měsíc', true: 'Seznam'}, onChanged: (v) => ref.read(calListViewProvider.notifier).set(v)),
        ]),
      ),
      // .layers
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final k in CalKind.values) ...[
            if (k != CalKind.values.first) const SizedBox(width: 8),
            _Layer(kind: k, on: active.contains(k), onTap: () => ref.read(calHiddenProvider.notifier).toggle(k)),
          ],
        ]),
      ),
      const SizedBox(height: 18),
      if (list)
        by.isEmpty
            ? const CmEmpty('V následujících týdnech tě nic nečeká.')
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final d in (by.keys.toList()..sort())) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                      Text(longDate(d, year: false),
                          style: TextStyle(fontFamily: fontDisplay, fontSize: 17, fontWeight: FontWeight.w700, color: d == today ? cm.c.accent : cm.c.text)),
                      const SizedBox(width: 10),
                      Text(calRelative(d, today), style: TextStyle(fontSize: 13, color: cm.c.muted)),
                    ]),
                  ),
                  _ItemsCard(items: by[d]!, date: d),
                  const SizedBox(height: 32),
                ],
              ])
      else ...[
        _MonthGrid(gridFrom: gridFrom, weeks: weeks, month: month, today: today, by: by),
        if (!context.isMobile)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text('Klikni na den pro podrobnosti. Změny v rozvrhu a svátky se berou z Bakalářů asi 10 týdnů zpět a 5 měsíců dopředu.', style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
          ),
      ],
    ]);
  }
}

class _Layer extends StatelessWidget {
  const _Layer({required this.kind, required this.on, required this.onTap});
  final CalKind kind;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final k = kindColor(cm.c, cm.dark, kind);
    return GestureDetector(
      onTap: onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: on ? mix(k, 0.12, cm.c.surface) : cm.c.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: on ? mix(k, 0.55, cm.c.border) : cm.c.border),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 9, height: 9, decoration: BoxDecoration(color: k.withValues(alpha: on ? 1 : 0.45), shape: BoxShape.circle)),
            const SizedBox(width: 8),
            Text(calKindLabels[kind]!, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: on ? cm.c.text : cm.c.muted)),
          ]),
        ),
      ),
    );
  }
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({required this.gridFrom, required this.weeks, required this.month, required this.today, required this.by});
  final String gridFrom;
  final int weeks;
  final String month;
  final String today;
  final Map<String, List<CalEvent>> by;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final mobile = context.isMobile;
    final gap = mobile ? 3.0 : 6.0;
    return Column(children: [
      Row(children: [
        for (var i = 0; i < 7; i++) ...[
          if (i > 0) SizedBox(width: gap),
          Expanded(child: Padding(padding: const EdgeInsets.fromLTRB(0, 4, 0, 6), child: Text(_wd[i], textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: cm.c.muted)))),
        ],
      ]),
      for (var w = 0; w < weeks; w++) ...[
        if (w > 0) SizedBox(height: gap),
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < 7; i++) ...[
              if (i > 0) SizedBox(width: gap),
              Expanded(child: _Cell(date: addDays(gridFrom, w * 7 + i), month: month, today: today, items: by[addDays(gridFrom, w * 7 + i)] ?? const [])),
            ],
          ]),
        ),
      ],
    ]);
  }
}

class _Cell extends StatefulWidget {
  const _Cell({required this.date, required this.month, required this.today, required this.items});
  final String date;
  final String month;
  final String today;
  final List<CalEvent> items;

  @override
  State<_Cell> createState() => _CellState();
}

class _CellState extends State<_Cell> {
  bool hover = false;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final mobile = context.isMobile;
    final d = widget.date;
    final isToday = d == widget.today;
    final other = d.substring(0, 7) != widget.month;
    final weekend = parseIso(d).weekday > 5;
    final kinds = widget.items.map((e) => e.kind).toSet().toList();
    return Opacity(
      opacity: other ? 0.45 : 1,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => hover = true),
        onExit: (_) => setState(() => hover = false),
        child: GestureDetector(
          onTap: () => showDayDialog(context, d),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            constraints: BoxConstraints(minHeight: mobile ? 58 : 104),
            transform: Matrix4.translationValues(0, hover && !mobile ? -1 : 0, 0),
            padding: mobile ? const EdgeInsets.fromLTRB(4, 5, 4, 5) : const EdgeInsets.fromLTRB(8, 8, 8, 6),
            decoration: BoxDecoration(
              color: weekend ? mix(cm.c.surface, 0.55, cm.c.bg) : cm.c.surface,
              borderRadius: BorderRadius.circular(mobile ? 10 : 14),
              border: Border.all(color: isToday ? cm.c.accent : (hover ? cm.c.borderStrong : cm.c.border), width: isToday ? 2 : 1),
            ),
            child: Column(crossAxisAlignment: mobile ? CrossAxisAlignment.center : CrossAxisAlignment.start, children: [
              Text('${parseIso(d).day}', style: TextStyle(fontWeight: FontWeight.w700, fontSize: mobile ? 14 : 13.5, color: isToday ? cm.c.accent : cm.c.text)),
              const SizedBox(height: 5),
              if (mobile)
                Wrap(spacing: 3, runSpacing: 3, alignment: WrapAlignment.center, children: [
                  for (final k in kinds.take(5)) Container(width: 6, height: 6, decoration: BoxDecoration(color: kindColor(cm.c, cm.dark, k), shape: BoxShape.circle)),
                ])
              else ...[
                for (final e in widget.items.take(3)) Padding(padding: const EdgeInsets.only(bottom: 3), child: _Pill(e: e)),
                if (widget.items.length > 3) Padding(padding: const EdgeInsets.only(left: 4), child: Text('+${widget.items.length - 3}', style: TextStyle(fontSize: 11, color: cm.c.muted))),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.e});
  final CalEvent e;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final k = kindColor(cm.c, cm.dark, e.kind);
    return Opacity(
      opacity: e.done ? 0.55 : (e.past ? 0.6 : 1),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(6, 2, 6, 2),
        decoration: BoxDecoration(
          color: mix(k, 0.16, cm.c.surface),
          borderRadius: BorderRadius.circular(6),
          border: Border(left: BorderSide(color: k, width: 3)),
        ),
        child: Text(e.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.25,
              fontWeight: FontWeight.w600,
              color: mix(k, 0.7, cm.c.text),
              decoration: e.done || e.cancelled ? TextDecoration.lineThrough : null,
            )),
      ),
    );
  }
}

class _ItemsCard extends StatelessWidget {
  const _ItemsCard({required this.items, required this.date});
  final List<CalEvent> items;
  final String date;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return Container(
      decoration: BoxDecoration(color: cm.c.surface, border: Border.all(color: cm.c.border), borderRadius: BorderRadius.circular(cmRadius), boxShadow: cm.shadow),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [for (var i = 0; i < items.length; i++) _Item(e: items[i], first: i == 0, date: date)]),
    );
  }
}

class _Item extends StatefulWidget {
  const _Item({required this.e, required this.first, required this.date, this.inDialog = false});
  final CalEvent e;
  final bool first;
  final String date;
  final bool inDialog;

  @override
  State<_Item> createState() => _ItemState();
}

class _ItemState extends State<_Item> {
  bool hover = false;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final e = widget.e;
    final k = kindColor(cm.c, cm.dark, e.kind);
    final sub = [?e.time, if (e.sub != null && e.sub!.isNotEmpty) e.sub!].join(' · ');
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => hover = true),
      onExit: (_) => setState(() => hover = false),
      child: GestureDetector(
        onTap: () {
          if (e.event != null) {
            if (widget.inDialog) Navigator.of(context).pop();
            showEventDialog(context, date: e.date, edit: e.event);
          } else if (e.href != null) {
            if (widget.inDialog) Navigator.of(context).pop();
            GoRouter.of(context).go(e.href!);
          }
        },
        child: Opacity(
          opacity: e.past ? 0.6 : 1,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: widget.inDialog ? 0 : 16, vertical: 11),
            decoration: BoxDecoration(
              color: hover && !widget.inDialog ? cm.c.text.withValues(alpha: 0.035) : null,
              border: widget.first && !widget.inDialog ? null : Border(top: BorderSide(color: widget.inDialog ? cm.c.border : mix(cm.c.border, 0.7, Colors.transparent))),
            ),
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(width: 4, constraints: const BoxConstraints(minHeight: 30), decoration: BoxDecoration(color: k, borderRadius: BorderRadius.circular(4))),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(e.title,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: e.done ? cm.c.muted : cm.c.text,
                          decoration: e.done || e.cancelled ? TextDecoration.lineThrough : null,
                        )),
                    if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 13, color: cm.c.muted)),
                  ]),
                ),
                const SizedBox(width: 12),
                Center(child: Text(_kindShort[e.kind]!, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: k))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Dialog dne: co v něm je a přidání testu, úkolu nebo vlastní události.
Future<void> showDayDialog(BuildContext context, String date) => showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      builder: (_) => _DayDialog(date: date),
    );

class _DayDialog extends ConsumerWidget {
  const _DayDialog({required this.date});
  final String date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cm = context.cm;
    final hidden = ref.watch(calHiddenProvider);
    final items = calendarEvents(ref, date, date, CalKind.values.where((k) => !hidden.contains(k)).toSet());
    return CmModal(
      title: longDate(date),
      actions: const [],
      children: [
        if (items.isEmpty)
          Padding(padding: const EdgeInsets.only(bottom: 14, top: 8), child: Text('V tento den nic nemáš.', style: TextStyle(color: cm.c.muted)))
        else
          for (final e in items) _Item(e: e, first: false, date: date, inDialog: true),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          CmButton(
            label: '+ Test nebo zkoušení',
            onPressed: () {
              Navigator.of(context).pop();
              showTestDialog(context, defaultDate: date);
            },
          ),
          CmButton(
            label: '+ Úkol',
            onPressed: () {
              Navigator.of(context).pop();
              showTaskDialog(context, defaultDue: date);
            },
          ),
          CmButton(
            label: '+ Událost',
            onPressed: () {
              Navigator.of(context).pop();
              showEventDialog(context, date: date);
            },
          ),
          CmButton(label: 'Zavřít', onPressed: () => Navigator.of(context).pop()),
        ]),
      ],
    );
  }
}

/// Nová nebo upravovaná vlastní událost.
Future<void> showEventDialog(BuildContext context, {required String date, PEvent? edit}) => showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      builder: (_) => _EventDialog(date: date, edit: edit),
    );

class _EventDialog extends ConsumerStatefulWidget {
  const _EventDialog({required this.date, this.edit});
  final String date;
  final PEvent? edit;

  @override
  ConsumerState<_EventDialog> createState() => _EventDialogState();
}

class _EventDialogState extends ConsumerState<_EventDialog> {
  late final title = TextEditingController(text: widget.edit?.title ?? '');
  late final note = TextEditingController(text: widget.edit?.note ?? '');
  late final start = TextEditingController(text: widget.edit?.start ?? '');
  late final end = TextEditingController(text: widget.edit?.end ?? '');
  late String date = widget.edit?.date ?? widget.date;
  String? error;

  @override
  void dispose() {
    title.dispose();
    note.dispose();
    start.dispose();
    end.dispose();
    super.dispose();
  }

  String? _time(String s) {
    final t = s.trim();
    if (t.isEmpty) return null;
    final m = RegExp(r'^(\d{1,2})[:.](\d{2})$').firstMatch(t);
    if (m == null || int.parse(m[1]!) > 23 || int.parse(m[2]!) > 59) throw const FormatException();
    return '${m[1]!.padLeft(2, '0')}:${m[2]}';
  }

  void _save() {
    if (title.text.trim().isEmpty) {
      setState(() => error = 'Napiš název události.');
      return;
    }
    String? s, e;
    try {
      s = _time(start.text);
      e = _time(end.text);
    } on FormatException {
      setState(() => error = 'Čas napiš jako 14:30.');
      return;
    }
    final store = ref.read(personalProvider.notifier);
    final ed = widget.edit;
    if (ed == null) {
      store.addEvent(date: date, title: title.text, start: s, end: e, note: note.text);
    } else {
      store.updateEvent(PEvent(id: ed.id, date: date, title: title.text.trim(), start: s, end: e, note: note.text.trim(), createdAt: ed.createdAt, updatedAt: DateTime.now().millisecondsSinceEpoch, remoteId: ed.remoteId, syncedAt: ed.syncedAt));
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return CmModal(
      title: widget.edit == null ? 'Nová událost' : 'Upravit událost',
      actions: [
        if (widget.edit != null)
          CmButton(
            label: 'Smazat',
            danger: true,
            onPressed: () {
              ref.read(personalProvider.notifier).deleteEvent(widget.edit!.id);
              Navigator.of(context).pop();
            },
          ),
        CmButton(label: 'Zpět', onPressed: () => Navigator.of(context).pop()),
        CmButton(label: 'Uložit', primary: true, onPressed: _save),
      ],
      children: [
        CmField(controller: title, label: 'Název', hint: 'např. Zubař, trénink, rodinná oslava'),
        const SizedBox(height: 14),
        DateField(label: 'Datum', value: date, onChanged: (v) => setState(() => date = v ?? date)),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: CmField(controller: start, label: 'Od', hint: '14:00')),
          const SizedBox(width: 12),
          Expanded(child: CmField(controller: end, label: 'Do', hint: '15:30')),
        ]),
        const SizedBox(height: 14),
        CmField(controller: note, label: 'Poznámka'),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('Čas je volitelný, bez něj je to událost na celý den.', style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
        ),
        if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: TextStyle(fontSize: 13, color: cm.c.danger))),
      ],
    );
  }
}
