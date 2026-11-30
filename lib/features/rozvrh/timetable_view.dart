import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/bakalari/models.dart';
import '../../theme/cm_theme.dart';
import '../../theme/hues.dart';
import '../../util/dates.dart';
import '../../widgets/cm_widgets.dart';

/// Rozvrh jako na webu (components/Timetable.tsx + TimetableFx.tsx):
/// mřížka na šířku nebo na výšku, na telefonu záložky dnů, čára „teď“, probíhající hodina s tečkou,
/// najetí myší zvýrazní hodinu a stejný předmět, kliknutí otevře podrobnosti.
class TimetableView extends StatefulWidget {
  const TimetableView({super.key, required this.tt, required this.monday, required this.permanent, this.vertical = false});

  final Timetable tt;

  /// pondělí zobrazeného týdne (u stálého rozvrhu null)
  final String? monday;
  final bool permanent;
  final bool vertical;

  @override
  State<TimetableView> createState() => _TimetableViewState();
}

const _days = [1, 2, 3, 4, 5];

/// Samostudium: v Bakalářích učebna „SamS“.
bool isSelfStudy(String room) => RegExp(r'^\s*sams\s*$', caseSensitive: false).hasMatch(room);

/// Ve stálém rozvrhu: hodina v obou týdnech (sudém i lichém) platí vždy – bez štítku týdne.
List<Lesson> mergeCycles(List<Lesson> lessons) {
  final all = {for (final l in lessons) ...l.cycles};
  if (all.length < 2) return lessons;
  final out = <Lesson>[];
  final seen = <String, int>{};
  final cyc = <List<String>>[];
  for (final l in lessons) {
    final key = [l.day, l.hour, l.subjectId, l.room, l.teacher, ([...l.groups]..sort()).join(',')].join('|');
    final prev = seen[key];
    if (prev != null) {
      cyc[prev] = {...cyc[prev], ...l.cycles}.toList();
      continue;
    }
    seen[key] = out.length;
    out.add(l);
    cyc.add([...l.cycles]);
  }
  return [
    for (var i = 0; i < out.length; i++)
      Lesson(
        day: out[i].day,
        hour: out[i].hour,
        subject: out[i].subject,
        subjectId: out[i].subjectId,
        room: out[i].room,
        teacher: out[i].teacher,
        groups: out[i].groups,
        cycles: cyc[i].length >= all.length ? const [] : cyc[i],
        change: out[i].change,
        theme: out[i].theme,
        teacherName: out[i].teacherName,
        roomName: out[i].roomName,
        groupLabels: out[i].groupLabels,
      ),
  ];
}

class _TimetableViewState extends State<TimetableView> {
  Timer? _tick;
  int _now = nowMinutes();
  String _today = todayIso();

  /// najetí myší: klíč hodiny a její předmět
  String? _hoverKey;
  String? _hoverSubject;

  int _mobileDay = 0;

  late List<Lesson> _lessons;
  late List<TtHour> _hours;
  late Map<int, String> _allDay;

  @override
  void initState() {
    super.initState();
    _prepare();
    _mobileDay = _initialDay();
    _tick = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!mounted) return;
      setState(() {
        _now = nowMinutes();
        _today = todayIso();
      });
    });
  }

  @override
  void didUpdateWidget(TimetableView old) {
    super.didUpdateWidget(old);
    if (old.tt != widget.tt || old.permanent != widget.permanent) _prepare();
    if (old.monday != widget.monday) _mobileDay = _initialDay();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _prepare() {
    _lessons = widget.permanent ? mergeCycles(widget.tt.lessons) : widget.tt.lessons;
    final maxHour = _lessons.fold<int>(0, (m, l) => math.max(m, l.hour));
    _hours = widget.tt.hours.where((h) => h.hour >= 1 && h.hour <= math.max(maxHour, 1)).toList()..sort((a, b) => a.hour.compareTo(b.hour));
    // celodenní události (ředitelské volno, exkurze…) patří ke konkrétnímu týdnu, do stálého rozvrhu ne
    _allDay = widget.permanent ? {} : {for (final d in widget.tt.days) if (d.description != null) d.day: d.description!};
  }

  String? _dayDate(int d) => widget.monday == null ? null : addDays(widget.monday!, d - 1);
  int get _todayDow => DateTime.now().weekday;
  bool _isToday(int d) => widget.monday != null ? _dayDate(d) == _today : d == _todayDow;

  /// Zobrazený týden je ten aktuální (jen v něm se ukazuje „teď“).
  bool get _live => widget.monday == null || widget.monday == mondayOf(_today);

  int _initialDay() {
    final i = _days.indexWhere(_isToday);
    return i >= 0 ? i : 0;
  }

  List<Lesson> _cell(int d, int h) => _lessons.where((l) => l.day == d && l.hour == h).toList();

  TtHour? get _currentHour {
    for (final h in _hours) {
      if (_now >= toMinutes(h.begin) && _now < toMinutes(h.end)) return h;
    }
    return null;
  }

  /// Kde je čára „teď“: (hodina, podíl 0–1). O přestávce na dolní hraně hodiny, která právě skončila.
  (int, double)? get _nowLine {
    if (!_live) return null;
    final cur = _currentHour;
    if (cur != null) return (cur.hour, (_now - toMinutes(cur.begin)) / (toMinutes(cur.end) - toMinutes(cur.begin)));
    final prev = _hours.lastWhere((h) => toMinutes(h.end) <= _now, orElse: () => const TtHour(-1, '0:00', '0:00'));
    final hasNext = _hours.any((h) => toMinutes(h.begin) > _now);
    if (prev.hour >= 0 && hasNext) return (prev.hour, 1);
    return null;
  }

  // ------------------------------------------------------------ výšky (pevné, aby se dny daly vykreslit nezávisle a celodenní událost spojit)

  static const _lessonMin = 76.0;
  static const _lessonMulti = 62.0;
  static const _gap = 8.0;

  double _cellHeight(int d, int h) {
    final n = _cell(d, h).length;
    if (n <= 1) return _lessonMin;
    return n * _lessonMulti + (n - 1) * _gap;
  }

  double _rowHeight(int h) => _days.fold(_lessonMin, (m, d) => _allDay.containsKey(d) ? m : math.max(m, _cellHeight(d, h)));

  // ------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    if (_lessons.isEmpty && _allDay.isEmpty) return const CmEmpty('V tomhle rozvrhu zatím nic není.');
    if (context.isMobile) return _mobile(context);
    return widget.vertical ? _gridVertical(context) : _gridHorizontal(context);
  }

  Widget _gridHorizontal(BuildContext context) {
    final heights = [for (final h in _hours) _rowHeight(h.hour)];
    final total = heights.fold(0.0, (a, b) => a + b) + _gap * math.max(0, heights.length - 1);
    final line = _nowLine;

    Widget dayColumn(int d) {
      final children = <Widget>[_DayHead(day: d, date: _dayDate(d), today: _isToday(d)), const SizedBox(height: _gap)];
      if (_allDay.containsKey(d)) {
        children.add(SizedBox(height: total, child: _allDayCard(context, d)));
      } else {
        for (var i = 0; i < _hours.length; i++) {
          final h = _hours[i];
          children.add(SizedBox(
            height: heights[i],
            child: _cellWidget(context, d, h.hour, nowFrac: line != null && line.$1 == h.hour && d == _todayDow ? line.$2 : null),
          ));
          if (i < _hours.length - 1) children.add(const SizedBox(height: _gap));
        }
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
    }

    final side = Column(children: [
      const SizedBox(height: 58 + _gap),
      for (var i = 0; i < _hours.length; i++) ...[
        SizedBox(height: heights[i], child: _HourSide(hour: _hours[i])),
        if (i < _hours.length - 1) const SizedBox(height: _gap),
      ],
    ]);

    return LayoutBuilder(builder: (context, c) {
      final grid = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 56, child: side),
        for (final d in _days) ...[const SizedBox(width: _gap), Expanded(child: dayColumn(d))],
      ]);
      // .tt { min-width: 700px } + vodorovné posouvání
      if (c.maxWidth >= 700) return Padding(padding: const EdgeInsets.only(bottom: 18), child: grid);
      return SingleChildScrollView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.only(bottom: 18), child: SizedBox(width: 700, child: grid));
    });
  }

  Widget _gridVertical(BuildContext context) {
    final cols = math.max(_hours.length, 1);
    final line = _nowLine;
    double rowH(int d) => _allDay.containsKey(d) ? _lessonMin : _hours.fold(_lessonMin, (m, h) => math.max(m, _cellHeight(d, h.hour)));

    return LayoutBuilder(builder: (context, c) {
      // grid-template-columns: 90px repeat(n, minmax(84px, 1fr))
      final minWidth = 90.0 + cols * 86;
      final width = math.max(minWidth, c.maxWidth);
      final colW = (width - 90 - cols * _gap) / cols;

      Widget hourHead(TtHour h) => SizedBox(
            width: colW,
            child: Container(
              constraints: const BoxConstraints(minHeight: 58),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('${h.hour}', style: TextStyle(fontWeight: FontWeight.w700, height: 1.25, color: context.cm.c.text)),
                Text('${hhmm(h.begin)}–${hhmm(h.end)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: context.cm.c.muted, fontFeatures: const [FontFeature.tabularFigures()])),
              ]),
            ),
          );

      final rows = <Widget>[
        Row(children: [const SizedBox(width: 90), for (final h in _hours) ...[const SizedBox(width: _gap), hourHead(h)]]),
      ];
      for (final d in _days) {
        rows.add(const SizedBox(height: _gap));
        final head = SizedBox(width: 90, height: rowH(d), child: _DayHead(day: d, date: _dayDate(d), today: _isToday(d), left: true));
        if (_allDay.containsKey(d)) {
          rows.add(Row(children: [head, const SizedBox(width: _gap), Expanded(child: SizedBox(height: rowH(d), child: _allDayCard(context, d)))]));
        } else {
          rows.add(Row(children: [
            head,
            for (final h in _hours) ...[
              const SizedBox(width: _gap),
              SizedBox(
                width: colW,
                height: rowH(d),
                child: _cellWidget(context, d, h.hour, vertical: true, nowFrac: line != null && line.$1 == h.hour && d == _todayDow ? line.$2 : null),
              ),
            ],
          ]));
        }
      }
      final grid = SizedBox(width: width, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows));
      return SingleChildScrollView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.only(bottom: 18), child: grid);
    });
  }

  /// Telefon: záložky Po–Pá a seznam hodin vybraného dne (od první do poslední hodiny, mezery jako „volno“).
  Widget _mobile(BuildContext context) {
    final cm = context.cm;
    final d = _days[_mobileDay];
    final line = _nowLine;
    final hrs = _hours.where((h) => _cell(d, h.hour).isNotEmpty).toList();
    final list = <Widget>[];
    if (_allDay.containsKey(d)) {
      list.add(SizedBox(height: 64, child: _allDayCard(context, d)));
    } else if (hrs.isEmpty) {
      list.add(const CmEmpty('V tento den nic není.'));
    } else {
      for (final h in _hours.where((h) => h.hour >= hrs.first.hour && h.hour <= hrs.last.hour)) {
        final lessons = _cell(d, h.hour);
        final frac = line != null && line.$1 == h.hour && d == _todayDow ? line.$2 : null;
        list.add(Padding(
          padding: const EdgeInsets.only(bottom: _gap),
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(width: 52, child: _HourSide(hour: h, compact: true)),
              const SizedBox(width: 10),
              Expanded(
                child: _NowLineStack(
                  frac: frac,
                  now: _now,
                  child: lessons.isEmpty
                      ? _Dashed(
                          radius: 14,
                          color: cm.c.border,
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 40),
                            alignment: Alignment.center,
                            child: Text('volno', style: TextStyle(fontSize: 13, color: cm.c.muted)),
                          ),
                        )
                      : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          for (var i = 0; i < lessons.length; i++) ...[
                            if (i > 0) const SizedBox(height: _gap),
                            ConstrainedBox(constraints: BoxConstraints(minHeight: lessons.length > 1 ? _lessonMulti : _lessonMin), child: _lessonCard(context, lessons[i], '$d-${h.hour}-$i', single: lessons.length == 1, fixed: false)),
                          ],
                        ]),
                ),
              ),
            ]),
          ),
        ));
      }
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        for (var k = 0; k < _days.length; k++) ...[
          if (k > 0) const SizedBox(width: 6),
          Expanded(child: _MobileDayTab(day: _days[k], date: _dayDate(_days[k]), today: _isToday(_days[k]), selected: k == _mobileDay, onTap: () => setState(() => _mobileDay = k))),
        ],
      ]),
      const SizedBox(height: 14),
      ...list,
    ]);
  }

  Widget _cellWidget(BuildContext context, int d, int h, {bool vertical = false, double? nowFrac}) {
    final list = _cell(d, h);
    return _NowLineStack(
      frac: nowFrac,
      vertical: vertical,
      now: _now,
      child: list.isEmpty
          ? const SizedBox.expand()
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var i = 0; i < list.length; i++) ...[
                if (i > 0) const SizedBox(height: _gap),
                Expanded(child: _lessonCard(context, list[i], '$d-$h-$i', single: list.length == 1)),
              ],
            ]),
    );
  }

  Widget _lessonCard(BuildContext context, Lesson l, String key, {required bool single, bool fixed = true}) {
    final isNow = _live && l.change?.kind != ChangeKind.cancelled && l.day == _todayDow && _currentHour?.hour == l.hour;
    final state = _hoverKey == null
        ? _Fx.none
        : _hoverKey == key
            ? _Fx.self
            : (l.subjectId.isNotEmpty && l.subjectId == _hoverSubject ? _Fx.hit : _Fx.dim);
    return _LessonCard(
      lesson: l,
      permanent: widget.permanent,
      single: single,
      isNow: isNow,
      fx: state,
      onHover: (on) => setState(() {
        if (on) {
          _hoverKey = key;
          _hoverSubject = l.subjectId;
        } else if (_hoverKey == key) {
          _hoverKey = null;
          _hoverSubject = null;
        }
      }),
      onTap: () => _openDetail(context, l),
      fixed: fixed,
    );
  }

  Widget _allDayCard(BuildContext context, int d) {
    final cm = context.cm;
    return _Pressable(
      onTap: () => _openAllDay(context, d),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(color: mix(cm.c.accent, 0.14, cm.c.surface), borderRadius: BorderRadius.circular(16)),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_allDay[d]!, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, height: 1.22, color: cm.c.accent)),
          const SizedBox(height: 3),
          Text('Celý den', style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
        ]),
      ),
    );
  }

  // ------------------------------------------------------------ podrobnosti

  String _when(int day, {int? hour}) {
    final date = _dayDate(day);
    final h = hour == null ? null : _hours.where((x) => x.hour == hour).firstOrNull;
    return [
      '${dayName(day)}${date != null ? ' ${fmtShort(date)}' : ''}',
      if (hour != null) '$hour. hodina' else 'celý den',
      if (h != null) '${hhmm(h.begin)}–${hhmm(h.end)}',
    ].join(' · ');
  }

  void _openDetail(BuildContext context, Lesson l) {
    final cancelled = l.change?.kind == ChangeKind.cancelled;
    final self = !cancelled && isSelfStudy(l.room);
    _showDetail(
      context,
      title: l.subject,
      hue: context.cm.c.hue(hueFor(l.subject)),
      when: _when(l.day, hour: l.hour),
      change: l.change,
      selfStudy: self,
      rows: [
        if (!widget.permanent) ('Téma hodiny', l.theme),
        if (!cancelled && !self && l.room.isNotEmpty) ('Učebna', l.roomName != null && l.roomName != l.room ? '${l.room} (${l.roomName})' : l.room),
        if (!cancelled && (l.teacherName ?? l.teacher).isNotEmpty) ('Učitel', l.teacherName ?? l.teacher),
        if (l.groupLabels.isNotEmpty) ('Skupina', l.groupLabels.join(', ')),
        if (widget.permanent && l.cycles.isNotEmpty) ('Týden', l.cycles.join(', ')),
      ],
    );
  }

  void _openAllDay(BuildContext context, int d) {
    final lessons = _lessons.where((l) => l.day == d).toList()..sort((a, b) => a.hour.compareTo(b.hour));
    _showDetail(
      context,
      title: _allDay[d]!,
      hue: context.cm.c.hBlue,
      when: _when(d),
      rows: [
        if (lessons.isNotEmpty) ('Hodiny tento den', lessons.map((l) => '${l.hour}. ${l.change?.kind == ChangeKind.cancelled ? 'odpadá' : l.subject}').join(', ')),
      ],
    );
  }
}

void _showDetail(BuildContext context,
    {required String title, required Color hue, required String when, LessonChange? change, bool selfStudy = false, required List<(String, String?)> rows}) {
  showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (ctx) {
      final cm = ctx.cm;
      final mobile = ctx.isMobile;
      Widget box(Color bg, Color fg, String label, String? text) => Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: TextStyle(fontWeight: FontWeight.w700, color: fg)),
              if (text != null) ...[const SizedBox(height: 2), Text(text, style: TextStyle(fontSize: 14, color: cm.c.text))],
            ]),
          );
      return Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Container(
            padding: mobile ? const EdgeInsets.fromLTRB(18, 22, 18, 22) : const EdgeInsets.fromLTRB(36, 32, 36, 32),
            decoration: BoxDecoration(
              color: cm.c.surface,
              border: Border.all(color: cm.c.border),
              borderRadius: BorderRadius.circular(mobile ? 24 : 32),
              boxShadow: const [BoxShadow(color: Color(0x59000000), offset: Offset(0, 30), blurRadius: 80)],
            ),
            child: DefaultTextStyle(
              style: cm.body,
              child: SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Row(children: [
                    Container(width: 14, height: 14, decoration: BoxDecoration(color: hue, shape: BoxShape.circle)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(title,
                          style: TextStyle(fontFamily: fontDisplay, fontSize: mobile ? 26 : 30, fontWeight: FontWeight.w800, letterSpacing: -0.04 * 30, color: cm.c.text, height: 1.1)),
                    ),
                  ]),
                  const SizedBox(height: 6),
                  Text(when, style: TextStyle(color: cm.c.muted)),
                  const SizedBox(height: 16),
                  if (change != null)
                    change.kind == ChangeKind.cancelled
                        ? box(mix(cm.c.danger, 0.14, cm.c.surface), cm.c.danger, change.label, change.text)
                        : box(mix(cm.c.warn, 0.14, cm.c.surface), cm.c.warn, change.label, change.text),
                  if (selfStudy) box(cm.c.accentSoft, cm.c.accent, 'Samostudium', 'Ve škole být nemusíš. Chceš-li, můžeš se s učitelem spojit libovolným způsobem.'),
                  for (final r in rows)
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      decoration: BoxDecoration(border: Border(top: BorderSide(color: cm.c.border))),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        SizedBox(width: mobile ? 92 : 110, child: Text(r.$1, style: TextStyle(fontSize: 13.5, color: cm.c.muted))),
                        const SizedBox(width: 12),
                        Expanded(
                          child: r.$1 == 'Téma hodiny'
                              ? Text(r.$2 ?? 'Zatím není zapsané.',
                                  style: TextStyle(fontSize: r.$2 == null ? 15 : 17, fontWeight: r.$2 == null ? FontWeight.w400 : FontWeight.w600, color: r.$2 == null ? cm.c.muted : cm.c.text))
                              : Text(r.$2 ?? '', style: TextStyle(fontWeight: FontWeight.w600, color: cm.c.text)),
                        ),
                      ]),
                    ),
                  const SizedBox(height: 14),
                  Align(alignment: Alignment.centerRight, child: CmButton(label: 'Zavřít', onPressed: () => Navigator.of(ctx).pop())),
                ]),
              ),
            ),
          ),
        ),
      );
    },
  );
}

// ------------------------------------------------------------ části

enum _Fx { none, self, hit, dim }

class _LessonCard extends StatelessWidget {
  const _LessonCard({required this.lesson, required this.permanent, required this.single, required this.isNow, required this.fx, required this.onHover, required this.onTap, this.fixed = true});

  final Lesson lesson;
  final bool permanent;
  final bool single;
  final bool isNow;
  final _Fx fx;
  final ValueChanged<bool> onHover;
  final VoidCallback onTap;

  /// pevná výška buňky v mřížce (na telefonu se karta přizpůsobí obsahu)
  final bool fixed;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final l = lesson;
    final hue = cm.c.hue(hueFor(l.subject));
    final cancelled = l.change?.kind == ChangeKind.cancelled;
    final home = !cancelled && isSelfStudy(l.room);
    final meta = [if (!cancelled) (home ? 'Samostudium' : l.room), if (!cancelled) l.teacher].where((s) => s.isNotEmpty).join(' · ');
    final extra = [if (l.change != null) l.change!.label, if (permanent && l.cycles.isNotEmpty) l.cycles.join(', ')].join(' · ');

    final bg = cancelled ? Colors.transparent : (fx == _Fx.self ? mix(hue, 0.30, cm.c.surface) : mix(hue, 0.16, cm.c.surface));
    final shadows = <BoxShadow>[
      if (fx == _Fx.self) const BoxShadow(color: Color(0x47000000), offset: Offset(0, 10), blurRadius: 28),
      if (fx == _Fx.self) BoxShadow(color: mix(hue, 0.85, cm.c.text), spreadRadius: 2),
      if (fx == _Fx.hit) BoxShadow(color: hue.withValues(alpha: 0.55), spreadRadius: 1.5),
      if (isNow && fx == _Fx.none) BoxShadow(color: cm.c.accent, spreadRadius: 2),
    ];

    Widget card = AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16), boxShadow: shadows),
      alignment: fixed ? null : Alignment.centerLeft,
      child: _Fit(
          enabled: fixed,
          alignment: Alignment.centerLeft,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          l.subject,
          maxLines: single ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            height: 1.22,
            color: cancelled ? cm.c.muted : cm.c.text,
            decoration: cancelled ? TextDecoration.lineThrough : null,
            decorationColor: cm.c.muted,
          ),
        ),
        if (meta.isNotEmpty || extra.isNotEmpty) ...[
          const SizedBox(height: 3),
          Row(children: [
            if (meta.isNotEmpty) Flexible(child: Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: cm.c.muted))),
            if (meta.isNotEmpty && extra.isNotEmpty) const SizedBox(width: 6),
            if (extra.isNotEmpty) Text(extra, maxLines: 1, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: cancelled ? cm.c.danger : cm.c.warn)),
          ]),
        ],
      ])),
    );
    if (cancelled) card = _Dashed(radius: 16, color: cm.c.borderStrong, child: card);
    // passthrough: velikost dává karta (v mřížce vyplní buňku, na telefonu podle obsahu)
    if (isNow) card = Stack(clipBehavior: Clip.none, fit: StackFit.passthrough, children: [card, const Positioned(top: 10, right: 10, child: _PulseDot())]);

    // .lesson.self: translateY(-3px) scale(1.035); .hit: translateY(-2px); .dim: opacity 0.3
    final dy = fx == _Fx.self ? -3.0 : (fx == _Fx.hit ? -2.0 : 0.0);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => onHover(true),
      onExit: (_) => onHover(false),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          opacity: fx == _Fx.dim ? 0.3 : 1,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            transform: Matrix4.translationValues(0, dy, 0)..scaleByDouble(fx == _Fx.self ? 1.035 : 1, fx == _Fx.self ? 1.035 : 1, 1, 1),
            transformAlignment: Alignment.center,
            child: card,
          ),
        ),
      ),
    );
  }
}

class _DayHead extends StatelessWidget {
  const _DayHead({required this.day, required this.date, required this.today, this.left = false});
  final int day;
  final String? date;
  final bool today;
  final bool left;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final fg = today ? cm.c.accentInk : cm.c.text;
    return Container(
      constraints: const BoxConstraints(minHeight: 58),
      padding: EdgeInsets.fromLTRB(left ? 14 : 4, 12, 4, 12),
      decoration: BoxDecoration(color: today ? cm.c.accent : null, borderRadius: BorderRadius.circular(16)),
      alignment: left ? Alignment.centerLeft : Alignment.center,
      // na výšku (left) má hlavička pevnou výšku řádku, na šířku roste podle obsahu
      child: _Fit(
        enabled: left,
        alignment: left ? Alignment.centerLeft : Alignment.center,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: left ? CrossAxisAlignment.start : CrossAxisAlignment.center, children: [
          Text(dayName(day), style: TextStyle(fontWeight: FontWeight.w700, height: 1.25, color: fg)),
          if (date != null) Text(fmtShort(date!), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: today ? fg.withValues(alpha: 0.85) : cm.c.muted)),
        ]),
      ),
    );
  }
}

/// Obsah, který má v pevně vysoké buňce zůstat vycentrovaný; když se nevejde (velké písmo v systému), ořízne se, místo aby přetekl.
class _Fit extends StatelessWidget {
  const _Fit({required this.child, this.alignment = Alignment.center, this.enabled = true});
  final Widget child;
  final AlignmentGeometry alignment;
  final bool enabled;

  @override
  Widget build(BuildContext context) =>
      enabled ? ClipRect(child: OverflowBox(minHeight: 0, maxHeight: double.infinity, alignment: alignment, child: child)) : child;
}

class _HourSide extends StatelessWidget {
  const _HourSide({required this.hour, this.compact = false});
  final TtHour hour;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final small = TextStyle(fontSize: compact ? 11.5 : 12.5, color: cm.c.muted, height: compact ? 1.25 : 1.2, fontFeatures: const [FontFeature.tabularFigures()]);
    // při velkém písmu systému se sloupec raději zmenší, než aby přetekl
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(hhmm(hour.begin), style: small),
          SizedBox(height: compact ? 0 : 2),
          Text('${hour.hour}', style: TextStyle(fontFamily: fontDisplay, fontSize: compact ? 19 : 21, height: 1.1, fontWeight: FontWeight.w700, color: cm.c.text)),
          SizedBox(height: compact ? 0 : 2),
          Text(hhmm(hour.end), style: small),
        ]),
      ),
    );
  }
}

class _MobileDayTab extends StatelessWidget {
  const _MobileDayTab({required this.day, required this.date, required this.today, required this.selected, required this.onTap});
  final int day;
  final String? date;
  final bool today;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final bg = selected ? (today ? cm.c.accent : cm.c.surface3) : cm.c.surface;
    final fg = selected && today ? cm.c.accentInk : (today ? cm.c.accent : (selected ? cm.c.text : cm.c.muted));
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          boxShadow: selected && !today ? [BoxShadow(color: cm.c.borderStrong, spreadRadius: 1)] : null,
        ),
        child: Column(children: [
          Text(dayName(day).substring(0, 2), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: fg)),
          if (date != null) Text(fmtShort(date!), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: fg)),
        ]),
      ),
    );
  }
}

/// Čára „teď“ (.now-line): červená 2 px s tečkou a časem.
class _NowLineStack extends StatelessWidget {
  const _NowLineStack({required this.child, required this.frac, required this.now, this.vertical = false});
  final Widget child;
  final double? frac;
  final int now;
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    if (frac == null) return child;
    final cm = context.cm;
    final f = frac!.clamp(0.0, 1.0);
    final t = '${(now ~/ 60).toString().padLeft(2, '0')}:${(now % 60).toString().padLeft(2, '0')}';
    final label = Container(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(color: cm.c.surface, borderRadius: BorderRadius.circular(6)),
      child: Text(t, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: cm.c.danger, fontFeatures: const [FontFeature.tabularFigures()])),
    );
    // bez LayoutBuilderu: velikost určuje dítě (funguje i uvnitř IntrinsicHeight), čára a tečka se kreslí přes CustomPaint
    final color = cm.c.danger;
    return Stack(clipBehavior: Clip.none, children: [
      child,
      Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _NowLinePainter(f, vertical, color)))),
      Positioned.fill(
        child: IgnorePointer(
          child: Align(
            alignment: vertical ? Alignment(f * 2 - 1, -1) : Alignment(1, f * 2 - 1),
            child: Transform.translate(offset: vertical ? const Offset(26, 2) : const Offset(2, -12), child: label),
          ),
        ),
      ),
    ]);
  }
}

/// Pulzující tečka probíhající hodiny (animation: pulse 1.8s infinite).
class _PulseDot extends StatefulWidget {
  const _PulseDot();

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = context.cm.c.accent;
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) {
        final t = _c.value;
        return Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: accent,
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.5 * (1 - t)), spreadRadius: 8 * t)],
          ),
        );
      },
    );
  }
}

/// Přerušovaný rámeček (border: 1.5px dashed).
class _Dashed extends StatelessWidget {
  const _Dashed({required this.child, required this.color, required this.radius});
  final Widget child;
  final Color color;
  final double radius;

  @override
  Widget build(BuildContext context) => CustomPaint(foregroundPainter: _DashPainter(color, radius), child: child);
}

class _DashPainter extends CustomPainter {
  _DashPainter(this.color, this.radius);
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)).deflate(0.75));
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, math.min(d + 5, m.length)), p);
        d += 9;
      }
    }
  }

  @override
  bool shouldRepaint(_DashPainter o) => o.color != color || o.radius != radius;
}

class _Pressable extends StatelessWidget {
  const _Pressable({required this.child, required this.onTap});
  final Widget child;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MouseRegion(cursor: SystemMouseCursors.click, child: GestureDetector(onTap: onTap, child: child));
}

/// Čára „teď“ s tečkou na začátku (přes celou šířku nebo výšku buňky).
class _NowLinePainter extends CustomPainter {
  _NowLinePainter(this.f, this.vertical, this.color);
  final double f;
  final bool vertical;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    if (vertical) {
      final x = size.width * f;
      canvas.drawRect(Rect.fromLTWH(x - 1, -4, 2, size.height + 8), p);
      canvas.drawCircle(Offset(x, -3), 4, p);
    } else {
      final y = size.height * f;
      canvas.drawRect(Rect.fromLTWH(-4, y - 1, size.width + 8, 2), p);
      canvas.drawCircle(Offset(-3, y), 4, p);
    }
  }

  @override
  bool shouldRepaint(_NowLinePainter o) => o.f != f || o.vertical != vertical || o.color != color;
}
