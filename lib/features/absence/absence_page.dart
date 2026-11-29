import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/shell.dart';
import '../../data/bakalari/models.dart';
import '../../data/bakalari/providers.dart';
import '../../data/settings.dart';
import '../../theme/cm_theme.dart';
import '../../theme/hues.dart';
import '../../util/dates.dart';
import '../../widgets/cm_chart.dart';
import '../../widgets/cm_widgets.dart';
import '../znamky/marks_widgets.dart' show CmChip, CmRows;

/// „hodina / hodiny / hodin“
String plural(int n, String one, String few, String many) => n == 1 ? one : (n >= 2 && n <= 4 ? few : many);

/// "25 %", "7,5 %"
String pct(double r) {
  final v = r * 100;
  return '${v.toStringAsFixed(v < 10 && r > 0 ? 1 : 0).replaceAll('.', ',')} %';
}

/// Kolik hodin předmětu jde ještě zameškat, aby podíl zůstal pod hranicí (záporné = překročeno).
int hoursLeft(AbsenceSubject s, double threshold) => (threshold * s.lessons).ceil() - 1 - s.missed;

/// Vlastní hranice absence v % (0 = podle Bakalářů) – pamatuje se v zařízení (na webu pref „abs_limit“).
final absLimitProvider = NotifierProvider<_AbsLimit, int>(_AbsLimit.new);

class _AbsLimit extends Notifier<int> {
  @override
  int build() => ref.read(sharedPrefsProvider).getInt('abs_limit') ?? 0;
  void set(int v) {
    ref.read(sharedPrefsProvider).setInt('abs_limit', v);
    state = v;
  }
}

const _limitChoices = [10, 15, 20, 25, 30, 33, 40, 50, 60, 70, 75, 80, 90];
const _months = ['led', 'úno', 'bře', 'dub', 'kvě', 'čvn', 'čvc', 'srp', 'zář', 'říj', 'lis', 'pro'];

class AbsencePage extends ConsumerWidget {
  const AbsencePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cm = context.cm;
    final bk = ref.watch(bakalariStatusProvider);
    if (!bk.connected) {
      return CmPage(children: [
        const CmPageHead(title: 'Absence', subtitle: 'Zameškané hodiny a pozdní příchody'),
        CmCard(
          child: Row(children: [
            Expanded(child: Text('Absence se načítá z Bakalářů. Přihlas se k nim v Nastavení.', style: TextStyle(color: cm.c.text))),
            const SizedBox(width: 12),
            CmButton(label: 'Otevřít Nastavení', primary: true, onPressed: () => context.go('/nastaveni')),
          ]),
        ),
      ]);
    }

    final result = ref.watch(absenceProvider);
    final own = ref.watch(absLimitProvider);
    final r = result.value;
    final raw = r?.data;
    final threshold = raw == null ? 0.25 : (own > 0 ? own / 100 : raw.threshold);

    final children = <Widget>[
      CmPageHead(
        title: 'Absence',
        subtitle: 'Zameškané hodiny a pozdní příchody',
        actions: [
          if (raw != null)
            _LimitPicker(own: own, bakalari: (raw.threshold * 100).round(), onChanged: (v) => ref.read(absLimitProvider.notifier).set(v)),
        ],
      ),
      if (r?.error != null) Padding(padding: const EdgeInsets.only(bottom: 20), child: SyncNotice(error: r!.error!, hasData: raw != null)),
      if (result.isLoading && r == null) const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator())),
    ];

    if (raw != null) {
      final data = raw;
      final total = data.days.fold(
        (all: 0, missed: 0, excused: 0, unsolved: 0, late: 0),
        (a, d) => (all: a.all + d.hours, missed: a.missed + d.missed, excused: a.excused + d.excused, unsolved: a.unsolved + d.unsolved, late: a.late + d.late + d.soon),
      );
      final subjects = data.subjects.where((s) => s.missed > 0 || s.late > 0 || s.soon > 0 || s.school > 0).toList()
        ..sort((a, b) => (b.missed / (b.lessons == 0 ? 1 : b.lessons)).compareTo(a.missed / (a.lessons == 0 ? 1 : a.lessons)));

      // .stats.auto
      children.add(LayoutBuilder(builder: (context, c) {
        final cols = context.isMobile ? 2 : (c.maxWidth / 202).floor().clamp(1, 5);
        final w = (c.maxWidth - (cols - 1) * 12) / cols;
        Widget stat(int n, String label, {bool alert = false}) => SizedBox(
              width: w,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                decoration: BoxDecoration(color: cm.c.surface, border: Border.all(color: cm.c.border), borderRadius: BorderRadius.circular(20), boxShadow: cm.shadow),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('$n', style: TextStyle(fontFamily: fontDisplay, fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.03 * 24, height: 1.15, color: alert ? cm.c.danger : cm.c.text)),
                  const SizedBox(height: 3),
                  Text(label[0].toUpperCase() + label.substring(1), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.3, color: cm.c.muted)),
                ]),
              ),
            );
        return Wrap(spacing: 12, runSpacing: 12, children: [
          stat(total.all, 'zameškaných ${plural(total.all, 'hodina', 'hodiny', 'hodin')}'),
          stat(total.excused, 'omluveno'),
          if (total.missed > 0) stat(total.missed, 'neomluveno', alert: true),
          stat(total.unsolved, 'nevyřízeno', alert: total.unsolved > 0),
          stat(total.late, 'pozdních příchodů a odchodů'),
        ]);
      }));
      children.add(const SizedBox(height: 32));

      final missedDays = data.days.where((d) => d.hours > 0).toList();
      if (missedDays.isNotEmpty) {
        children.add(_Charts(days: missedDays));
        children.add(const SizedBox(height: 32));
      }

      final columns = <Widget>[];
      if (subjects.isNotEmpty) {
        columns.add(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const _GroupTitle('Podle předmětů'),
          CmRows(children: [for (final s in subjects) _SubjectRow(s: s, threshold: threshold)]),
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Text('Svislá čárka je hranice ${pct(threshold)} zameškaných hodin${own > 0 ? ' (nastavená tebou)' : ', od které hrozí neklasifikace'}.',
                style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
          ),
        ]));
      }
      columns.add(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const _GroupTitle('Po dnech'),
        if (data.days.isEmpty)
          const CmEmpty('Žádná absence. Tak to má být.')
        else ...[
          CmRows(children: [for (final d in data.days) _DayRow(d: d)]),
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Text('Důvod absence Bakaláři v tomto přehledu neposkytují, vidíš jen počty hodin a jestli jsou omluvené.', style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
          ),
        ],
      ]));
      children.add(_AutoCols(children: columns));
    }
    return CmPage(wide: true, children: children);
  }
}

/// .auto-cols – sloupce po min. 460 px, mezera 32 × 28.
class _AutoCols extends StatelessWidget {
  const _AutoCols({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final cols = (c.maxWidth / 488).floor().clamp(1, children.length);
        if (cols == 1) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 32), children[i]],
          ]);
        }
        final w = (c.maxWidth - (cols - 1) * 28) / cols;
        return Wrap(spacing: 28, runSpacing: 32, children: [for (final ch in children) SizedBox(width: w, child: ch)]);
      });
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
        child: Text(text, style: TextStyle(fontFamily: fontDisplay, fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: -0.02 * 17, color: context.cm.c.text)),
      );
}

class _SubjectRow extends StatelessWidget {
  const _SubjectRow({required this.s, required this.threshold});
  final AbsenceSubject s;
  final double threshold;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final ratio = s.lessons > 0 ? s.missed / s.lessons : 0.0;
    final level = ratio >= threshold ? cm.c.danger : (ratio >= threshold * 0.75 ? cm.c.warn : null);
    final left = hoursLeft(s, threshold);
    final leftText = left < 0
        ? 'Hranici ${pct(threshold)} už máš překročenou.'
        : left == 0
            ? 'Další hodina už by hranici překročila.'
            : 'Ještě můžeš zameškat $left ${plural(left, 'hodinu', 'hodiny', 'hodin')}, než dosáhneš hranice ${pct(threshold)}.';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(width: 9, height: 9, decoration: BoxDecoration(color: cm.c.hue(hueFor(s.name)), shape: BoxShape.circle)),
          const SizedBox(width: 10),
          Expanded(child: Text(s.name, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, color: cm.c.text))),
          const SizedBox(width: 10),
          Text.rich(
            TextSpan(style: TextStyle(fontSize: 13, color: cm.c.muted, fontFeatures: const [FontFeature.tabularFigures()]), children: [
              TextSpan(text: '${s.missed} z ${s.lessons} ${plural(s.lessons, 'hodiny', 'hodin', 'hodin')} · '),
              TextSpan(text: pct(ratio), style: TextStyle(fontWeight: FontWeight.w700, color: level ?? cm.c.text)),
            ]),
          ),
        ]),
        const SizedBox(height: 10),
        // .abs-bar: plný pruh = 120 % hranice, čárka = hranice
        LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth;
          return SizedBox(
            height: 8,
            child: Stack(clipBehavior: Clip.none, children: [
              Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(color: cm.c.surface2, borderRadius: BorderRadius.circular(8)))),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: (ratio / (threshold * 1.2)).clamp(0.0, 1.0)),
                duration: const Duration(milliseconds: 800),
                curve: const Cubic(0.2, 0.7, 0.2, 1),
                builder: (_, v, _) => Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: (w * v).clamp(4.0, w),
                  child: DecoratedBox(decoration: BoxDecoration(color: level ?? cm.c.accent, borderRadius: BorderRadius.circular(8))),
                ),
              ),
              Positioned(left: w / 1.2 - 1, top: -4, bottom: -4, width: 2, child: Tooltip(message: 'Hranice ${pct(threshold)}', child: ColoredBox(color: cm.c.muted.withValues(alpha: 0.6)))),
            ]),
          );
        }),
        if (s.lessons > 0) ...[
          const SizedBox(height: 8),
          Text(leftText, style: TextStyle(fontSize: 13, color: left < 0 ? cm.c.danger : (left <= 2 ? cm.c.warn : cm.c.muted))),
        ],
        if (s.late > 0 || s.soon > 0) ...[
          const SizedBox(height: 4),
          Text([if (s.late > 0) '${s.late}× pozdě', if (s.soon > 0) '${s.soon}× odchod'].join('   '), style: TextStyle(fontSize: 13, color: cm.c.muted)),
        ],
      ]),
    );
  }
}

class _DayRow extends StatelessWidget {
  const _DayRow({required this.d});
  final AbsenceDay d;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final date = parseIso(d.date);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: context.isMobile ? 14 : 20, vertical: context.isMobile ? 13 : 16),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // .date-badge
        Container(
          width: 52,
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(color: cm.c.surface2, borderRadius: BorderRadius.circular(16)),
          child: Column(children: [
            Text('${date.day}', style: TextStyle(fontFamily: fontDisplay, fontSize: 18, height: 1.1, fontWeight: FontWeight.w700, color: cm.c.text)),
            Text('${dayName(date.weekday).substring(0, 2)} · ${_months[date.month - 1]}', style: TextStyle(fontSize: 11, height: 1.1, color: cm.c.muted)),
          ]),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(d.hours > 0 ? 'Absence · ${d.hours} ${plural(d.hours, 'hodina', 'hodiny', 'hodin')}' : 'Absence', style: TextStyle(fontWeight: FontWeight.w600, color: cm.c.text)),
            const SizedBox(height: 4),
            Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('${fmtShort(d.date)} ${d.date.substring(0, 4)}', style: TextStyle(fontSize: 13, color: cm.c.muted)),
              if (d.excused > 0) CmChip('omluveno ${d.excused}'),
              if (d.unsolved > 0) _DangerChip('nevyřízeno ${d.unsolved}'),
              if (d.late > 0) CmChip('pozdě ${d.late}', plain: true),
              if (d.soon > 0) CmChip('odchod ${d.soon}', plain: true),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _DangerChip extends StatelessWidget {
  const _DangerChip(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
      decoration: BoxDecoration(color: mix(cm.c.danger, 0.18, cm.c.surface), borderRadius: BorderRadius.circular(11)),
      child: Text(text, style: TextStyle(fontSize: 12, height: 1.3, fontWeight: FontWeight.w600, color: cm.c.danger)),
    );
  }
}

class _LimitPicker extends StatelessWidget {
  const _LimitPicker({required this.own, required this.bakalari, required this.onChanged});
  final int own;
  final int bakalari;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: const EdgeInsets.only(left: 1, bottom: 6), child: Text('Hranice absence', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: cm.c.muted))),
      Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: cm.c.surface2, borderRadius: BorderRadius.circular(14)),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<int>(
            value: own,
            borderRadius: BorderRadius.circular(14),
            dropdownColor: cm.c.surface,
            style: TextStyle(fontSize: 14, color: cm.c.text, fontFamily: fontBody),
            items: [
              DropdownMenuItem(value: 0, child: Text('Podle Bakalářů ($bakalari %)')),
              for (final n in _limitChoices) DropdownMenuItem(value: n, child: Text('$n %')),
            ],
            onChanged: (v) => onChanged(v ?? 0),
          ),
        ),
      ),
    ]);
  }
}

/// Tři grafy: po měsících (omluveno / nevyřízeno / neomluveno), podle dne v týdnu a narůstající součet.
class _Charts extends StatelessWidget {
  const _Charts({required this.days});
  final List<AbsenceDay> days;

  String _hours(int n) => '$n ${plural(n, 'hodina', 'hodiny', 'hodin')}';

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    // po měsících od prvního do posledního (prázdné měsíce zůstanou)
    final byMonth = <String, ({int excused, int unsolved, int other})>{};
    for (final d in days) {
      final k = d.date.substring(0, 7);
      final m = byMonth[k] ?? (excused: 0, unsolved: 0, other: 0);
      byMonth[k] = (excused: m.excused + d.excused, unsolved: m.unsolved + d.unsolved, other: m.other + d.missed);
    }
    final keys = byMonth.keys.toList()..sort();
    final months = <ChartBar>[];
    var y = int.parse(keys.first.substring(0, 4)), mo = int.parse(keys.first.substring(5, 7));
    while (true) {
      final key = '$y-${mo.toString().padLeft(2, '0')}';
      if (key.compareTo(keys.last) > 0) break;
      final m = byMonth[key] ?? (excused: 0, unsolved: 0, other: 0);
      final total = m.excused + m.unsolved + m.other;
      months.add(ChartBar(
        label: _months[mo - 1],
        segments: [ChartSegment(m.excused, cm.c.accent), ChartSegment(m.unsolved, cm.c.warn), ChartSegment(m.other, cm.c.danger)],
        title: '${_months[mo - 1]} $y',
        lines: [_hours(total), if (m.excused > 0) 'omluveno ${m.excused}', if (m.unsolved > 0) 'nevyřízeno ${m.unsolved}', if (m.other > 0) 'neomluveno ${m.other}'],
      ));
      if (++mo > 12) {
        mo = 1;
        y++;
      }
    }

    // podle dne v týdnu
    final wd = List.filled(5, 0);
    for (final d in days) {
      final w = parseIso(d.date).weekday - 1;
      if (w < 5) wd[w] += d.hours;
    }
    final maxWd = wd.reduce((a, b) => a > b ? a : b);
    const week = ['Po', 'Út', 'St', 'Čt', 'Pá'];
    const weekIn = ['pondělí', 'úterý', 'středu', 'čtvrtek', 'pátek'];

    // narůstající součet
    final sorted = [...days]..sort((a, b) => a.date.compareTo(b.date));
    final t0 = parseIso(sorted.first.date), t1 = parseIso(sorted.last.date);
    final span = t1.difference(t0).inDays;
    var run = 0;
    final pts = [
      for (final d in sorted)
        () {
          run += d.hours;
          return ChartPoint(
            x: span == 0 ? 0.5 : parseIso(d.date).difference(t0).inDays / span,
            y: run,
            title: fmtShort(d.date),
            lines: ['celkem ${_hours(run)}', 'ten den +${d.hours}'],
          );
        }(),
    ];

    Widget card(String title, List<Widget> body) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _GroupTitle(title),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            decoration: BoxDecoration(color: cm.c.surface, border: Border.all(color: cm.c.border), borderRadius: BorderRadius.circular(cmRadius), boxShadow: cm.shadow),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body),
          ),
        ]);

    return _AutoCols(children: [
      card('Po měsících', [
        CmBarChart(bars: months),
        ChartLegend(items: [(cm.c.accent, 'omluveno'), (cm.c.warn, 'nevyřízeno'), (cm.c.danger, 'neomluveno')]),
      ]),
      card('Podle dne v týdnu', [
        CmBarChart(
          maxBarWidth: 54,
          barFraction: 0.6,
          bars: [
            for (var i = 0; i < 5; i++)
              ChartBar(label: week[i], segments: [ChartSegment(wd[i], wd[i] == maxWd ? cm.c.danger : cm.c.accent)], title: week[i], lines: [_hours(wd[i])]),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text('Nejvíc hodin chybíš v ${weekIn[wd.indexOf(maxWd)]}.', style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
        ),
      ]),
      card('Narůstající součet', [
        CmLineChart(points: pts, startLabel: fmtShort(sorted.first.date), endLabel: fmtShort(sorted.last.date), color: cm.c.accent),
      ]),
    ]);
  }
}
