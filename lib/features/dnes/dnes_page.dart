import 'dart:async';
import 'dart:math' as math;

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
import '../../widgets/items.dart';
import '../../data/strava/strava.dart' show stravaAccountProvider;
import '../absence/absence_page.dart' show absLimitProvider;
import '../obedy/obedy_page.dart' show LunchToday;
import '../rozvrh/timetable_view.dart' show isSelfStudy;
import '../ukoly/item_dialogs.dart';
import '../znamky/marks_widgets.dart' show CmChip, CmRows;
import 'day_schedule.dart';

// ------------------------------------------------------------ rozložení (lib/today.ts)

enum WCol { l, r, h }

const todayWidgets = <String, String>{
  'r': 'Osa dne a věta pod pozdravem',
  's': 'Dnešní rozvrh',
  'o': 'Oběd',
  't': 'Nejbližší testy a zkoušení',
  'k': 'Úkoly',
  'y': 'Zítřejší rozvrh',
  'z': 'Poslední známky',
  'a': 'Absence',
  'q': 'Komens',
  'b': 'Rychlé akce',
};

const _defaultLayout = <(String, WCol)>[
  ('r', WCol.l),
  ('s', WCol.l),
  ('o', WCol.l),
  ('t', WCol.r),
  ('k', WCol.r),
  ('y', WCol.h),
  ('z', WCol.h),
  ('a', WCol.h),
  ('q', WCol.h),
  ('b', WCol.h),
];

/// Přečte „sl,tr,kr,yh…“; neznámé a chybějící panely se doplní výchozími (nový panel se nikdy neztratí).
List<(String, WCol)> parseLayout(String? raw) {
  final out = <(String, WCol)>[];
  final seen = <String>{};
  for (final t in (raw ?? '').split(',')) {
    if (t.length != 2) continue;
    final id = t[0];
    final col = switch (t[1]) { 'l' => WCol.l, 'r' => WCol.r, 'h' => WCol.h, _ => null };
    if (todayWidgets.containsKey(id) && col != null && seen.add(id)) out.add((id, col));
  }
  for (final d in _defaultLayout) {
    if (!seen.contains(d.$1)) out.add(d);
  }
  return out;
}

String serializeLayout(List<(String, WCol)> l) => l.map((x) => '${x.$1}${x.$2.name}').join(',');

final todayLayoutProvider = NotifierProvider<_TodayLayout, List<(String, WCol)>>(_TodayLayout.new);

class _TodayLayout extends Notifier<List<(String, WCol)>> {
  @override
  List<(String, WCol)> build() => parseLayout(ref.read(sharedPrefsProvider).getString('today_layout'));
  void set(List<(String, WCol)> l) {
    ref.read(sharedPrefsProvider).setString('today_layout', serializeLayout(l));
    state = l;
  }
}

/// Po skončení výuky se místo dnešního rozvrhu ukáže zítřejší (jde vypnout).
final afterTomorrowProvider = NotifierProvider<_AfterTomorrow, bool>(_AfterTomorrow.new);

class _AfterTomorrow extends Notifier<bool> {
  @override
  bool build() => ref.read(sharedPrefsProvider).getBool('after_tomorrow') ?? true;
  void set(bool v) {
    ref.read(sharedPrefsProvider).setBool('after_tomorrow', v);
    state = v;
  }
}

/// Čas, který tiká (každou vteřinu); přes půlnoc se změní i datum.
final clockProvider = StreamProvider.autoDispose<DateTime>((ref) async* {
  yield DateTime.now();
  yield* Stream.periodic(const Duration(seconds: 1), (_) => DateTime.now());
});

double minutesOf(DateTime t) => t.hour * 60 + t.minute + t.second / 60;

// ------------------------------------------------------------ stránka

class DnesPage extends ConsumerWidget {
  const DnesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cm = context.cm;
    final now = ref.watch(clockProvider).value ?? DateTime.now();
    final today = isoDate(now);
    final dow = now.weekday;
    final bk = ref.watch(bakalariStatusProvider);
    final layout = ref.watch(todayLayoutProvider);
    bool on(String id) => layout.firstWhere((x) => x.$1 == id).$2 != WCol.h;

    final thisMonday = mondayOf(today), nextMonday = addDays(thisMonday, 7);
    final week = bk.connected ? ref.watch(weekTimetableProvider(thisMonday)).value : null;
    final tt = week?.data;
    final lessons = (tt?.lessons ?? const <Lesson>[]).where((l) => l.day == dow).toList()..sort((a, b) => a.hour.compareTo(b.hour));
    final slots = buildSlots(tt, dow);
    final allDay = tt?.days.where((d) => d.day == dow).firstOrNull?.description;
    final free = dow > 5 || (tt != null && lessons.isEmpty);
    final afterSchool = !free && ref.watch(afterTomorrowProvider) && dayState(slots, minutesOf(now)) is DayAfter;
    final needNext = bk.connected && (free || afterSchool || on('y') || dow >= 5);
    final nextTt = needNext ? ref.watch(weekTimetableProvider(nextMonday)).value?.data : null;

    final personal = ref.watch(personalProvider);
    final tasks = personal.tasks.where((t) => !t.done && (t.due == null || t.due!.compareTo(addDays(today, -7)) >= 0)).toList()
      ..sort((a, b) => (a.due ?? '9999').compareTo(b.due ?? '9999'));
    final tests = personal.tests.where((t) => t.date.compareTo(today) >= 0 && t.date.compareTo(addDays(today, 21)) <= 0).toList()..sort((a, b) => a.date.compareTo(b.date));

    // jméno z Bakalářů
    final name = bk.user == null ? '' : firstNameFromBakalari(bk.user!.fullName);

    Widget section(String title, String? href, Widget body, {String link = 'Vše →'}) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          CmSectionHead(
            title,
            trailing: href == null ? null : _Link(link, onTap: () => context.go(href)),
          ),
          body,
        ]);

    // --- dnešní rozvrh / volno
    Widget schedule;
    if (!bk.connected) {
      schedule = section(
        'Dnešní rozvrh',
        null,
        CmCard(
          child: Row(children: [
            Expanded(child: Text('Rozvrh se načítá z Bakalářů. Přihlas se k nim v Nastavení.', style: TextStyle(color: cm.c.text))),
            const SizedBox(width: 12),
            CmButton(label: 'Otevřít Nastavení', primary: true, onPressed: () => context.go('/nastaveni')),
          ]),
        ),
      );
    } else if (free) {
      final next = nextSchoolDay(today, [(thisMonday, tt), (nextMonday, nextTt)]);
      schedule = section('Volno', '/rozvrh', _FreeDay(now: now, next: next, allDay: allDay, dow: dow, tests: tests, tasks: tasks), link: 'Rozvrh →');
    } else if (afterSchool) {
      schedule = _tomorrow(context, today, dow, tt, nextTt, section);
    } else {
      schedule = section(
        'Dnešní rozvrh',
        '/rozvrh',
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (allDay != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: _AllDay(allDay)),
          if (lessons.isNotEmpty)
            CmRows(children: [for (final l in lessons) _LessonRow(l: l, hour: tt!.hours.where((h) => h.hour == l.hour).firstOrNull, now: minutesOf(now), live: true, onTap: () => context.go('/rozvrh'))])
          else
            CmEmpty(week == null ? 'Načítám rozvrh…' : 'Rozvrh se nepodařilo načíst.'),
        ]),
      );
    }

    final testsEl = section(
      'Nejbližší testy a zkoušení',
      '/testy-a-zkouseni',
      tests.isEmpty
          ? const CmEmpty('Žádné testy ani zkoušení na obzoru.')
          : CmRows(children: [
              for (final t in tests.take(4))
                CmItem(
                  leading: DateBadge(t.date),
                  title: t.subject,
                  meta: [
                    CmChip(t.oral ? 'Zkoušení' : 'Test'),
                    if (t.makeup) const CmChip('Náhradní termín', plain: true),
                    Text('${fmtShort(t.date)} · ${relativeDay(t.date, today)}', style: TextStyle(fontSize: 13, color: cm.c.muted)),
                  ],
                  body: t.topic.isEmpty ? null : CmClamp(t.topic),
                ),
            ]),
    );

    final tasksEl = section(
      'Úkoly',
      '/ukoly',
      tasks.isEmpty
          ? const CmEmpty('Žádné úkoly. Užij si volno!')
          : CmRows(children: [
              for (final t in tasks.take(5))
                CmItem(
                  leading: CmCheck(done: t.done, onTap: () => ref.read(personalProvider.notifier).toggleTask(t.id)),
                  title: t.title,
                  meta: [
                    if (t.subject != null && t.subject!.isNotEmpty) CmChip(t.subject!, hue: cm.c.hue(hueFor(t.subject!))),
                    if (t.due != null) _Due(date: t.due!, today: today),
                  ],
                ),
            ]),
    );

    Widget? marksEl;
    if (on('z') && bk.connected) {
      final list = (ref.watch(marksProvider).value?.data?.subjects ?? const <MarksSubject>[]).expand((s) => s.marks).toList()..sort((a, b) => b.date.compareTo(a.date));
      marksEl = section(
        'Poslední známky',
        '/znamky',
        list.isEmpty
            ? const CmEmpty('Zatím žádné známky.')
            : CmRows(children: [
                for (final m in list.take(5))
                  CmItem(
                    leading: Container(
                      width: 52,
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: cm.c.surface2, borderRadius: BorderRadius.circular(16)),
                      child: Text(m.text, style: TextStyle(fontFamily: fontDisplay, fontSize: 18, fontWeight: FontWeight.w700, color: cm.c.text)),
                    ),
                    title: m.subject,
                    meta: [Text([m.caption, 'váha ${m.weight == m.weight.roundToDouble() ? m.weight.toInt() : m.weight}', if (m.date.isNotEmpty) fmtShort(m.date)].join(' · '), style: TextStyle(fontSize: 13, color: cm.c.muted))],
                  ),
              ]),
      );
    }

    Widget? absenceEl;
    if (on('a') && bk.connected) {
      final d = ref.watch(absenceProvider).value?.data;
      if (d != null) {
        final own = ref.watch(absLimitProvider);
        final limit = own > 0 ? own : (d.threshold * 100).round();
        final hoursTotal = d.days.fold(0, (a, x) => a + x.hours);
        final lessonsN = d.subjects.fold(0, (a, s) => a + s.lessons);
        final ratio = lessonsN == 0 ? 0.0 : d.subjects.fold(0, (a, s) => a + s.missed) / lessonsN;
        Widget stat(String big, String label, {bool alert = false}) => Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                decoration: BoxDecoration(color: cm.c.surface, border: Border.all(color: cm.c.border), borderRadius: BorderRadius.circular(20)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(big, style: TextStyle(fontFamily: fontDisplay, fontSize: 24, fontWeight: FontWeight.w800, color: alert ? cm.c.danger : cm.c.text)),
                  Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: cm.c.muted)),
                ]),
              ),
            );
        absenceEl = section(
          'Absence',
          '/absence',
          Row(children: [
            stat('$hoursTotal', 'Zameškaných ${plural(hoursTotal, 'hodina', 'hodiny', 'hodin')}'),
            const SizedBox(width: 12),
            stat('${((ratio * 1000).round() / 10).toString().replaceAll('.', ',')} %', 'Limit $limit %', alert: ratio * 100 >= limit),
          ]),
        );
      }
    }

    Widget? komensEl;
    if (on('q') && bk.connected) {
      final list = (ref.watch(komensProvider(KomensBox.received)).value?.data ?? const <KomensMessage>[]).where((m) => !m.read).take(4).toList();
      komensEl = section(
        'Komens',
        '/komunikace',
        list.isEmpty
            ? const CmEmpty('Žádné nepřečtené zprávy.')
            : CmRows(children: [for (final m in list) CmItem(leading: const SizedBox.shrink(), title: m.title, meta: [Text(m.sender, style: TextStyle(fontSize: 13, color: cm.c.muted))])]),
      );
    }

    final quickEl = on('b')
        ? section(
            'Rychlé akce',
            null,
            CmCard(
              child: Wrap(spacing: 10, runSpacing: 10, children: [
                CmButton(label: 'Nový úkol', onPressed: () => showTaskDialog(context)),
                CmButton(label: 'Nový test nebo zkoušení', onPressed: () => showTestDialog(context)),
                CmButton(label: 'Rozvrh', onPressed: () => context.go('/rozvrh')),
                CmButton(label: 'Známky', onPressed: () => context.go('/znamky')),
              ]),
            ),
          )
        : null;

    final lunchOn = ref.watch(settingsProvider).lunch && ref.watch(stravaAccountProvider).value != null;
    final widgets = <String, Widget?>{
      's': schedule,
      'o': lunchOn ? section('Oběd', '/obedy', const LunchToday()) : null,
      't': testsEl,
      'k': tasksEl,
      'y': afterSchool || !bk.connected ? null : _tomorrow(context, today, dow, tt, nextTt, section),
      'z': marksEl,
      'a': absenceEl,
      'q': komensEl,
      'b': quickEl,
    };
    List<Widget> col(WCol c) => [
          for (final x in layout)
            if (x.$2 == c && widgets[x.$1] != null) widgets[x.$1]!,
        ];
    final left = col(WCol.l), right = col(WCol.r);
    final showRuler = on('r');

    Widget stack(List<Widget> ws) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < ws.length; i++) ...[if (i > 0) const SizedBox(height: 32), ws[i]],
        ]);

    return CmPage(wide: true, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Text(fmtFull(today), style: TextStyle(fontSize: 14, color: cm.c.muted))),
        _Link('Upravit stránku', onTap: () => _customize(context, ref)),
      ]),
      const SizedBox(height: 8),
      _Hero(greeting: greeting(now.hour, dow: dow, date: today), name: name.isEmpty ? '' : vocative(name)),
      if (showRuler && slots.isNotEmpty && !free) ...[
        const SizedBox(height: 12),
        Text(dayLineText(dayState(slots, minutesOf(now))), style: TextStyle(fontSize: 15.5, color: cm.c.muted)),
        _DayRuler(slots: slots, now: minutesOf(now)),
      ],
      const SizedBox(height: 30),
      if (week?.error != null) Padding(padding: const EdgeInsets.only(bottom: 20), child: SyncNotice(error: week!.error!, hasData: tt != null)),
      // .grid-2 – dva sloupce 1.2fr / 1fr, pod 860 px jeden
      if (!context.isMobile && left.isNotEmpty && right.isNotEmpty)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 12, child: stack(left)),
          const SizedBox(width: 28),
          Expanded(flex: 10, child: stack(right)),
        ])
      else
        stack([...left, ...right]),
    ]);
  }

  Widget _tomorrow(BuildContext context, String today, int dow, Timetable? tt, Timetable? nextTt, Widget Function(String, String?, Widget, {String link}) section) {
    final monday = dow >= 5; // v pátek a o víkendu je „další den“ pondělí
    final src = monday ? nextTt : tt;
    final day = monday ? 1 : dow + 1;
    final ls = (src?.lessons ?? const <Lesson>[]).where((l) => l.day == day).toList()..sort((a, b) => a.hour.compareTo(b.hour));
    return section(
      monday ? 'Rozvrh na pondělí' : 'Zítřejší rozvrh',
      '/rozvrh',
      ls.isEmpty
          ? CmEmpty(src == null ? 'Rozvrh se nepodařilo načíst.' : 'Bez hodin.')
          : CmRows(children: [for (final l in ls) _LessonRow(l: l, hour: src!.hours.where((h) => h.hour == l.hour).firstOrNull, now: 0, live: false, onTap: () => context.go('/rozvrh'))]),
    );
  }

  void _customize(BuildContext context, WidgetRef ref) => showDialog<void>(
        context: context,
        barrierColor: Colors.black.withValues(alpha: 0.35),
        builder: (_) => const _Customize(),
      );
}

// ------------------------------------------------------------ části

class _Link extends StatefulWidget {
  const _Link(this.text, {required this.onTap});
  final String text;
  final VoidCallback onTap;

  @override
  State<_Link> createState() => _LinkState();
}

class _LinkState extends State<_Link> {
  bool hover = false;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => hover = true),
      onExit: (_) => setState(() => hover = false),
      child: GestureDetector(onTap: widget.onTap, child: Text(widget.text, style: TextStyle(fontSize: 13, color: hover ? cm.c.text : cm.c.muted))),
    );
  }
}

/// h1.title.hero s „čárou fixou“ pod jménem (animace draw 0.9 s).
class _Hero extends StatelessWidget {
  const _Hero({required this.greeting, required this.name});
  final String greeting;
  final String name;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final size = context.isMobile ? 34.0 : 46.0;
    final style = TextStyle(fontFamily: fontDisplay, fontWeight: FontWeight.w800, fontSize: size, letterSpacing: -0.045 * size, height: 1.05, color: cm.c.text);
    if (name.isEmpty) return Text(greeting, style: style);
    return Text.rich(TextSpan(style: style, children: [
      TextSpan(text: '$greeting, '),
      WidgetSpan(
        alignment: PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        child: Stack(clipBehavior: Clip.none, children: [
          Text(name, style: style),
          Positioned(
            left: 0,
            right: 0,
            bottom: -9,
            height: 12,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 1400),
              curve: const Interval(0.36, 1, curve: Cubic(0.5, 0, 0.2, 1)),
              builder: (_, t, _) => CustomPaint(painter: _Scribble(t, cm.c.accent)),
            ),
          ),
        ]),
      ),
    ]));
  }
}

class _Scribble extends CustomPainter {
  _Scribble(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // M2 9 C 28 2, 58 13, 92 6 S 152 3, 198 8 ve viewBoxu 200 × 14, roztažené na šířku jména (+4 %)
    final w = size.width * 1.04, x0 = -size.width * 0.02, sx = w / 200, sy = size.height / 14;
    Offset p(double x, double y) => Offset(x0 + x * sx, y * sy);
    final path = Path()
      ..moveTo(p(2, 9).dx, p(2, 9).dy)
      ..cubicTo(p(28, 2).dx, p(28, 2).dy, p(58, 13).dx, p(58, 13).dy, p(92, 6).dx, p(92, 6).dy)
      ..cubicTo(p(126, -1).dx, p(126, -1).dy, p(152, 3).dx, p(152, 3).dy, p(198, 8).dx, p(198, 8).dy);
    final m = path.computeMetrics().first;
    canvas.drawPath(
      m.extractPath(0, m.length * t),
      Paint()
        ..color = color.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_Scribble o) => o.t != t || o.color != color;
}

/// Osa školního dne (.ruler): bloky hodin podle skutečné délky, čárka „teď“, po najetí podrobnosti.
class _DayRuler extends StatefulWidget {
  const _DayRuler({required this.slots, required this.now});
  final List<Slot> slots;
  final double now;

  @override
  State<_DayRuler> createState() => _DayRulerState();
}

class _DayRulerState extends State<_DayRuler> {
  int? hover;

  /// bublina s hodinou se kreslí ve vrstvě nad celou stránkou (jinak ji překryje obsah pod časovou osou)
  final _link = LayerLink();
  final _pop = OverlayPortalController();

  void _setHover(int? h) {
    setState(() => hover = h);
    h == null ? _pop.hide() : _pop.show();
  }

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final slots = widget.slots, now = widget.now;
    final start = slots.first.begin, end = slots.last.end;
    double pct(num m) => (m - start) / (end - start);
    final shown = slots.where((s) => s.hour == hover).firstOrNull;

    String status(Slot s) {
      if (s.cancelled) return 'Hodina odpadá';
      if (now >= s.end) return 'Už proběhla';
      if (now >= s.begin) {
        final sec = ((s.end - now) * 60).round();
        return 'Právě probíhá · zbývá ${sec < 60 ? '${math.max(1, sec)} s' : '${(sec / 60).ceil()} min'}';
      }
      final sec = ((s.begin - now) * 60).round();
      final left = (sec / 60).ceil();
      return left > 90 ? 'Začíná v ${fmtMin(s.begin)}' : (sec < 60 ? 'Začíná za ${math.max(1, sec)} s' : 'Začíná za $left min');
    }

    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: context.isMobile ? double.infinity : 920),
        child: LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth;
          final marker = now >= start && now <= end ? pct(now) * w : null;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              height: 12,
              child: Stack(clipBehavior: Clip.none, children: [
                Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(color: cm.c.surface2, borderRadius: BorderRadius.circular(8)))),
                for (final s in slots)
                  Positioned(
                    left: pct(s.begin) * w,
                    width: (pct(s.end) - pct(s.begin)) * w,
                    top: 0,
                    bottom: 0,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      onEnter: (_) => _setHover(s.hour),
                      onExit: (_) => _setHover(null),
                      child: GestureDetector(
                        onTap: () => hover == s.hour ? GoRouter.of(context).go('/rozvrh') : _setHover(s.hour),
                        child: _Seg(s: s, now: now, hot: hover == s.hour),
                      ),
                    ),
                  ),
                if (marker != null)
                  AnimatedPositioned(
                    duration: const Duration(seconds: 1),
                    left: marker - 1.5,
                    top: -5,
                    bottom: -5,
                    width: 3,
                    child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(color: cm.c.text, borderRadius: BorderRadius.circular(3)))),
                  ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: CompositedTransformTarget(
                      link: _link,
                      child: OverlayPortal(
                        controller: _pop,
                        overlayChildBuilder: (_) => shown == null
                            ? const SizedBox.shrink()
                            : CompositedTransformFollower(
                                link: _link,
                                showWhenUnlinked: false,
                                offset: Offset((((pct(shown.begin) + pct(shown.end)) / 2).clamp(0.18, 0.82) * w - 115).clamp(0.0, math.max(0.0, w - 230)), 24),
                                child: Align(alignment: Alignment.topLeft, child: IgnorePointer(child: _RulerPop(s: shown, state: status(shown)))),
                              ),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 10),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text(fmtMin(start), style: TextStyle(fontSize: 12, color: cm.c.muted, fontFeatures: const [FontFeature.tabularFigures()])),
              Text(fmtMin(end), style: TextStyle(fontSize: 12, color: cm.c.muted, fontFeatures: const [FontFeature.tabularFigures()])),
            ]),
          ]);
        }),
      ),
    );
  }
}

class _Seg extends StatelessWidget {
  const _Seg({required this.s, required this.now, required this.hot});
  final Slot s;
  final double now;
  final bool hot;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final live = !s.cancelled && now >= s.begin && now < s.end;
    final past = !s.cancelled && now >= s.end;
    final base = mix(cm.c.accent, 0.34, cm.c.surface2);
    Color bg = past ? mix(cm.c.text, 0.20, cm.c.surface2) : base;
    if (hot) bg = Color.lerp(bg, Colors.white, 0.15)!;
    final p = live ? (now - s.begin) / (s.end - s.begin) : 0.0;
    return Container(
      decoration: BoxDecoration(
        color: s.cancelled ? Colors.transparent : (live ? null : bg),
        gradient: live ? LinearGradient(colors: [cm.c.accent, cm.c.accent, base, base], stops: [0, p, p, 1]) : null,
        borderRadius: BorderRadius.circular(5),
        border: s.cancelled ? Border.all(color: cm.c.borderStrong, width: 1.5) : Border.all(color: cm.c.bg),
        boxShadow: [
          if (live) BoxShadow(color: cm.c.accent, spreadRadius: 2),
        ],
      ),
      foregroundDecoration: s.change != null && !s.cancelled ? BoxDecoration(border: Border(bottom: BorderSide(color: cm.c.warn, width: 3))) : null,
    );
  }
}

class _RulerPop extends StatelessWidget {
  const _RulerPop({required this.s, required this.state});
  final Slot s;
  final String state;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final tone = s.cancelled ? cm.c.danger : (state.startsWith('Právě') ? cm.c.accent : cm.c.muted);
    return Container(
      width: 230,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: cm.c.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cm.c.borderStrong),
        boxShadow: const [BoxShadow(color: Color(0x47000000), blurRadius: 40, offset: Offset(0, 16))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Text('${s.hour}. hodina', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: cm.c.text)),
          const Spacer(),
          Text('${fmtMin(s.begin)}–${fmtMin(s.end)}', style: TextStyle(fontSize: 12, color: cm.c.muted)),
        ]),
        const SizedBox(height: 6),
        Text(s.subject,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: s.cancelled ? cm.c.muted : cm.c.text, decoration: s.cancelled ? TextDecoration.lineThrough : null)),
        if (s.selfStudy) Text('Samostudium: můžeš být doma', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: cm.c.accent)),
        if (!s.cancelled && (s.room != null || s.teacher != null))
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text([if (s.room != null && !s.selfStudy) 'Učebna ${s.room}', ?s.teacher].join(' · '), style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
          ),
        if (s.change != null && !s.cancelled) Text(s.change!, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: cm.c.warn)),
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.only(top: 8),
          width: double.infinity,
          decoration: BoxDecoration(border: Border(top: BorderSide(color: cm.c.border))),
          child: Text(state, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: tone)),
        ),
        Padding(padding: const EdgeInsets.only(top: 8), child: Text('Klikni pro otevření v rozvrhu →', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: cm.c.accent))),
      ]),
    );
  }
}

/// .lesson-row – barevný proužek, čas, předmět, učebna a změny; právě probíhající má podbarvení a čáru „teď“.
class _LessonRow extends StatelessWidget {
  const _LessonRow({required this.l, required this.hour, required this.now, required this.live, required this.onTap});
  final Lesson l;
  final TtHour? hour;
  final double now;
  final bool live;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final mobile = context.isMobile;
    final h = hour;
    final cancelled = l.change?.kind == ChangeKind.cancelled;
    final home = !cancelled && isSelfStudy(l.room);
    final begin = h == null ? 0 : toMinutes(h.begin), end = h == null ? 0 : toMinutes(h.end);
    final isNow = live && h != null && !cancelled && now >= begin && now < end;
    final isPast = live && h != null && now >= end;
    final hue = cm.c.hue(hueFor(l.subject));
    final where = [if (!cancelled && !home && l.room.isNotEmpty) l.room, if (!cancelled && l.teacher.isNotEmpty) l.teacher].join(' · ');

    Widget row = Container(
      color: isNow ? cm.c.accent.withValues(alpha: 0.08) : null,
      padding: EdgeInsets.symmetric(horizontal: mobile ? 12 : 16, vertical: mobile ? 11 : 12),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            width: 4,
            constraints: const BoxConstraints(minHeight: 40),
            decoration: BoxDecoration(color: home ? null : hue, borderRadius: BorderRadius.circular(4)),
            child: home ? CustomPaint(painter: _Dashes(hue)) : null,
          ),
          SizedBox(width: mobile ? 11 : 14),
          SizedBox(
            width: mobile ? 92 : 112,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${l.hour}. hodina', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: cm.c.text)),
              if (h != null) Text('${hhmm(h.begin)}–${hhmm(h.end)}', style: TextStyle(fontSize: 12.5, color: cm.c.muted, fontFeatures: const [FontFeature.tabularFigures()])),
            ]),
          ),
          SizedBox(width: mobile ? 11 : 14),
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.subject,
                  style: TextStyle(
                    fontSize: 15.5,
                    letterSpacing: -0.155,
                    fontWeight: FontWeight.w600,
                    fontStyle: home ? FontStyle.italic : null,
                    color: cancelled ? cm.c.muted : cm.c.text,
                    decoration: cancelled ? TextDecoration.lineThrough : null,
                    decorationColor: cm.c.muted,
                  )),
              if (home || where.isNotEmpty || l.change != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    if (home) Text('Samostudium', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: cm.c.accent)),
                    if (where.isNotEmpty) Text(where, style: TextStyle(fontSize: 13, color: cm.c.muted)),
                    if (l.change != null) Text(l.change!.label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: cancelled ? cm.c.danger : cm.c.warn)),
                  ]),
                ),
            ]),
          ),
        ]),
      ),
    );
    if (isNow) {
      final frac = (now - begin) / (end - begin);
      row = Stack(children: [
        row,
        Positioned.fill(
          child: IgnorePointer(
            child: LayoutBuilder(builder: (context, c) {
              return Stack(clipBehavior: Clip.none, children: [
                Positioned(left: 0, right: 0, top: c.maxHeight * frac - 1, height: 2, child: ColoredBox(color: cm.c.danger)),
              ]);
            }),
          ),
        ),
      ]);
    }
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(onTap: onTap, child: Opacity(opacity: isPast ? 0.5 : 1, child: row)),
    );
  }
}

class _Dashes extends CustomPainter {
  _Dashes(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    for (double y = 0; y < size.height; y += 9) {
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, y, size.width, math.min(5, size.height - y)), const Radius.circular(2)), p);
    }
  }

  @override
  bool shouldRepaint(_Dashes o) => o.color != color;
}

class _AllDay extends StatelessWidget {
  const _AllDay(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(color: mix(cm.c.accent, 0.14, cm.c.surface), borderRadius: BorderRadius.circular(16)),
      child: Text(text, style: TextStyle(fontWeight: FontWeight.w700, color: cm.c.accent)),
    );
  }
}

class _Due extends StatelessWidget {
  const _Due({required this.date, required this.today});
  final String date;
  final String today;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final d = diffDays(today, date);
    return Text(relativeDay(date, today), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: d < 0 ? cm.c.danger : (d <= 1 ? cm.c.warn : cm.c.muted)));
  }
}

/// Volný den: odpočet do první hodiny příští výuky a souhrn.
class _FreeDay extends StatelessWidget {
  const _FreeDay({required this.now, required this.next, required this.allDay, required this.dow, required this.tests, required this.tasks});
  final DateTime now;
  final NextSchoolDay? next;
  final String? allDay;
  final int dow;
  final List<PTest> tests;
  final List<PTask> tasks;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final today = isoDate(now);
    final reason = dow > 5 ? (dow == 6 ? 'sobota' : 'neděle') : (allDay ?? 'den bez výuky');
    final n = next;
    final nowMin = now.hour * 60 + now.minute;
    final until = n == null ? 0 : diffDays(today, n.date) * 1440 - nowMin + (n.begin != null ? toMinutes(n.begin!) : 480);
    final count = until >= 1440 ? '${until ~/ 1440} ${plural(until ~/ 1440, 'den', 'dny', 'dní')} ${(until % 1440) ~/ 60} h' : '${until ~/ 60} h ${until % 60} min';
    final live = n?.lessons.where((l) => l.change?.kind != ChangeKind.cancelled).length ?? 0;
    final testsWeek = tests.where((t) => diffDays(today, t.date) <= 7).length;
    final tasksStart = n == null ? 0 : tasks.where((t) => t.due != null && t.due!.compareTo(addDays(n.date, 1)) <= 0).length;

    Widget stat(int v, String label) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: cm.c.surface2, borderRadius: BorderRadius.circular(16)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$v', style: TextStyle(fontFamily: fontDisplay, fontWeight: FontWeight.w800, fontSize: 22, letterSpacing: -0.03 * 22, color: cm.c.text)),
              Text(label, style: TextStyle(fontSize: 12.5, height: 1.3, color: cm.c.muted)),
            ]),
          ),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
        decoration: BoxDecoration(color: cm.c.surface, border: Border.all(color: cm.c.border), borderRadius: BorderRadius.circular(cmRadius), boxShadow: cm.shadow),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            CmChip(reason),
            if (allDay != null && dow <= 5) ...[const SizedBox(width: 10), Text('celodenní událost', style: TextStyle(fontSize: 12.5, color: cm.c.muted))],
          ]),
          const SizedBox(height: 16),
          Text(n == null ? 'Zatím klid' : count,
              style: TextStyle(fontFamily: fontDisplay, fontWeight: FontWeight.w800, fontSize: 34, letterSpacing: -0.04 * 34, height: 1.1, color: cm.c.text, fontFeatures: const [FontFeature.tabularFigures()])),
          const SizedBox(height: 5),
          Text(
            n == null
                ? 'V rozvrhu na příští týdny nejsou žádné hodiny.'
                : 'do první hodiny · ${dayName(parseIso(n.date).weekday).toLowerCase()} ${fmtShort(n.date)}${n.begin != null ? ' v ${hhmm(n.begin!)}' : ''}',
            style: TextStyle(fontSize: 14, color: cm.c.muted),
          ),
          if (n != null) ...[
            const SizedBox(height: 16),
            Row(children: [
              stat(live, '${plural(live, 'hodina', 'hodiny', 'hodin')} v ten den'),
              const SizedBox(width: 10),
              stat(testsWeek, '${plural(testsWeek, 'test nebo zkoušení', 'testy nebo zkoušení', 'testů nebo zkoušení')} do týdne'),
              const SizedBox(width: 10),
              stat(tasksStart, '${plural(tasksStart, 'úkol', 'úkoly', 'úkolů')} na začátek'),
            ]),
          ],
        ]),
      ),
      if (n != null) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
          child: Text('Příští výuka: ${dayName(parseIso(n.date).weekday).toLowerCase()} ${fmtShort(n.date)}', style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
        ),
        CmRows(children: [for (final l in n.lessons) _LessonRow(l: l, hour: n.hours[l.hour], now: 0, live: false, onTap: () => GoRouter.of(context).go('/rozvrh'))]),
      ],
    ]);
  }
}

/// „Upravit stránku“: co se na Dnes ukazuje a ve kterém sloupci.
class _Customize extends ConsumerWidget {
  const _Customize();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cm = context.cm;
    final layout = ref.watch(todayLayoutProvider);
    final after = ref.watch(afterTomorrowProvider);
    void setCol(String id, WCol c) => ref.read(todayLayoutProvider.notifier).set([for (final x in layout) x.$1 == id ? (id, c) : x]);
    void move(int i, int d) {
      final l = [...layout];
      final j = i + d;
      if (j < 0 || j >= l.length) return;
      final t = l[i];
      l[i] = l[j];
      l[j] = t;
      ref.read(todayLayoutProvider.notifier).set(l);
    }

    return CmModal(
      title: 'Upravit stránku Dnes',
      actions: [
        CmButton(label: 'Výchozí', onPressed: () => ref.read(todayLayoutProvider.notifier).set(parseLayout(null))),
        CmButton(label: 'Hotovo', primary: true, onPressed: () => Navigator.of(context).pop()),
      ],
      children: [
        for (var i = 0; i < layout.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Column(children: [
                GestureDetector(onTap: () => move(i, -1), child: Icon(Icons.keyboard_arrow_up, size: 18, color: cm.c.muted)),
                GestureDetector(onTap: () => move(i, 1), child: Icon(Icons.keyboard_arrow_down, size: 18, color: cm.c.muted)),
              ]),
              const SizedBox(width: 8),
              Expanded(child: Text(todayWidgets[layout[i].$1]!, style: TextStyle(fontSize: 14, color: layout[i].$2 == WCol.h ? cm.c.muted : cm.c.text))),
              CmSeg<WCol>(
                value: layout[i].$2,
                options: layout[i].$1 == 'r' ? const {WCol.l: 'Ukázat', WCol.h: 'Skrýt'} : const {WCol.l: 'Vlevo', WCol.r: 'Vpravo', WCol.h: 'Skrýt'},
                onChanged: (c) => setCol(layout[i].$1, c),
              ),
            ]),
          ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: Text('Po škole ukázat zítřejší rozvrh místo dnešního', style: TextStyle(fontSize: 14, color: cm.c.text)),
          ),
          Switch(value: after, onChanged: (v) => ref.read(afterTomorrowProvider.notifier).set(v), activeTrackColor: cm.c.accent, activeThumbColor: cm.c.accentInk),
        ]),
      ],
    );
  }
}
