import 'package:flutter/material.dart';

import '../../data/bakalari/models.dart';
import '../../theme/cm_theme.dart';
import '../../theme/hues.dart';
import '../../widgets/cm_widgets.dart';
import 'marks_widgets.dart';

/// Předvídač průměru (MarkPredictor.tsx): vybereš předmět, přidáš smyšlené známky a vidíš nový průměr
/// a kolik čeho potřebuješ na cílový průměr. Nic se neukládá.
class MarkPredictor extends StatefulWidget {
  const MarkPredictor({super.key, required this.subjects});
  final List<MarksSubject> subjects;

  @override
  State<MarkPredictor> createState() => _MarkPredictorState();
}

typedef _M = ({double value, double weight});

const _targets = [1.5, 2.0, 2.5, 3.0, 3.5];
const _weights = [1, 2, 3, 4, 5, 6, 8, 10];
const _word = {
  1: ['jednička', 'jedničky', 'jedniček'],
  2: ['dvojka', 'dvojky', 'dvojek'],
  3: ['trojka', 'trojky', 'trojek'],
  4: ['čtyřka', 'čtyřky', 'čtyřek'],
};

/// Kolik známek [g] s vahou [w] je potřeba, aby vážený průměr klesl na [target] (nebo níž).
int needed({required double sum, required double weights, required int g, required double w, required double target}) =>
    ((sum - target * weights) / (w * (target - g)) - 1e-9).ceil();

class _MarkPredictorState extends State<MarkPredictor> {
  int idx = 0;
  final fake = <_M>[];
  int grade = 1;
  bool minus = false;
  int weight = 1;
  double target = 2;

  List<MarksSubject> get subjects => widget.subjects.where((s) => s.marks.any((m) => m.value != null)).toList();

  void pick(int i) => setState(() {
        idx = i;
        fake.clear();
        final last = subjects[i].marks.where((m) => m.value != null).lastOrNull;
        if (last != null) weight = last.weight.round().clamp(1, 10);
      });

  @override
  Widget build(BuildContext context) {
    final list = subjects;
    if (list.isEmpty) return const CmEmpty('Zatím tu nejsou známky, se kterými by šlo počítat.');
    if (idx >= list.length) idx = 0;
    final cm = context.cm;
    final subj = list[idx];
    final hue = cm.c.hue(hueFor(subj.name));

    var s = 0.0, w = 0.0;
    for (final m in subj.marks) {
      if (m.value == null) continue;
      s += m.value! * m.weight;
      w += m.weight;
    }
    final now = w > 0 ? s / w : null;
    for (final f in fake) {
      s += f.value * f.weight;
      w += f.weight;
    }
    final next = w > 0 ? s / w : null;
    final value = grade + (minus && grade < 5 ? 0.5 : 0.0);
    final reached = next != null && next <= target + 1e-9;
    final needs = [
      for (final g in [1, 2, 3, 4])
        if (g < target) (g: g, n: needed(sum: s, weights: w, g: g, w: weight.toDouble(), target: target)),
    ].where((x) => x.n >= 1 && x.n <= 30).toList();
    final diff = now != null && next != null ? next - now : 0.0;
    final better = diff < -1e-9, worse = diff > 1e-9;
    final good = cm.dark ? const Color(0xFF4AE0A0) : const Color(0xFF157A50);

    Widget small(String t) => Text(t.toUpperCase(), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 0.05 * 11.5, color: cm.c.muted));
    Widget num(String label, double? v, {Color? color, String? delta}) => SizedBox(
          width: 120,
          child: Column(children: [
            small(label),
            const SizedBox(height: 2),
            Text(v == null ? '–' : cs2(v),
                style: TextStyle(fontFamily: fontDisplay, fontSize: 34, height: 1.1, fontWeight: FontWeight.w800, color: color ?? cm.c.text, fontFeatures: const [FontFeature.tabularFigures()])),
            if (delta != null) Text(delta, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: color)),
          ]),
        );
    Widget pill(String t, bool on, VoidCallback tap) => GestureDetector(
          onTap: tap,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              constraints: const BoxConstraints(minWidth: 32),
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 9),
              decoration: BoxDecoration(
                color: on ? cm.c.accentSoft : cm.c.surface2,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: on ? cm.c.accent : Colors.transparent),
              ),
              child: Center(widthFactor: 1, child: Text(t, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: on ? cm.c.text : cm.c.muted, fontFeatures: const [FontFeature.tabularFigures()]))),
            ),
          ),
        );
    double pos(double v) => ((v - 1) / 4).clamp(0.0, 1.0);

    return Container(
      decoration: BoxDecoration(color: cm.c.surface, border: Border.all(color: cm.c.border), borderRadius: BorderRadius.circular(cmRadius), boxShadow: cm.shadow),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Předvídač průměru', style: TextStyle(fontFamily: fontDisplay, fontSize: 17, fontWeight: FontWeight.w700, color: cm.c.text)),
            const SizedBox(height: 2),
            Text('Vyzkoušej, jak by se průměr změnil s další známkou', style: TextStyle(fontSize: 13, color: cm.c.muted)),
          ]),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: cm.c.border))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // předmět
            Row(children: [
              Container(width: 10, height: 10, decoration: BoxDecoration(color: hue, shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Text('Předmět', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: cm.c.muted)),
              const SizedBox(width: 12),
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Container(
                    height: 50,
                    padding: const EdgeInsets.symmetric(horizontal: 17),
                    decoration: BoxDecoration(color: cm.c.surface2, borderRadius: BorderRadius.circular(16)),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        value: idx,
                        isExpanded: true,
                        borderRadius: BorderRadius.circular(16),
                        dropdownColor: cm.c.surface,
                        style: TextStyle(fontSize: 15, color: cm.c.text, fontFamily: fontBody),
                        items: [for (var i = 0; i < list.length; i++) DropdownMenuItem(value: i, child: Text(list[i].name, overflow: TextOverflow.ellipsis))],
                        onChanged: (i) => i == null ? null : pick(i),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 20),
            // výsledek
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
              decoration: BoxDecoration(color: cm.c.surface2, borderRadius: BorderRadius.circular(18)),
              child: Column(children: [
                Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 22, runSpacing: 8, children: [
                  num('Teď', now),
                  Text('→', style: TextStyle(fontSize: 22, color: cm.c.muted)),
                  num('S přidanými', next,
                      color: better ? good : (worse ? cm.c.danger : null), delta: better || worse ? '${better ? '▼' : '▲'} ${cs2(diff.abs())}' : null),
                ]),
                const SizedBox(height: 14),
                LayoutBuilder(builder: (context, c) {
                  final wdt = c.maxWidth;
                  Widget dot(double v, {bool ghost = false}) => AnimatedPositioned(
                        duration: const Duration(milliseconds: 350),
                        curve: const Cubic(.3, .8, .3, 1),
                        left: pos(v) * wdt - 9,
                        top: -5,
                        child: Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: ghost ? Colors.transparent : cm.c.text,
                            border: Border.all(color: ghost ? cm.c.text.withValues(alpha: 0.6) : cm.c.surface2, width: ghost ? 2 : 3),
                            boxShadow: ghost ? null : const [BoxShadow(color: Color(0x4D000000), blurRadius: 4, offset: Offset(0, 1))],
                          ),
                        ),
                      );
                  return Column(children: [
                    SizedBox(
                      height: 8,
                      child: Stack(clipBehavior: Clip.none, children: [
                        Positioned.fill(
                          child: Opacity(
                            opacity: 0.9,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                gradient: const LinearGradient(colors: [Color(0xFF4CC38A), Color(0xFFA7D948), Color(0xFFE8C33C), Color(0xFFE6894A), Color(0xFFE25D4C)]),
                              ),
                            ),
                          ),
                        ),
                        Positioned(left: pos(target) * wdt - 1, top: -5, bottom: -5, width: 2, child: ColoredBox(color: cm.c.text.withValues(alpha: 0.55))),
                        if (now != null) dot(now, ghost: true),
                        if (next != null) dot(next),
                      ]),
                    ),
                    const SizedBox(height: 6),
                    Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      for (final n in [1, 2, 3, 4, 5]) Text('$n', style: TextStyle(fontSize: 11.5, color: cm.c.muted)),
                    ]),
                  ]);
                }),
              ]),
            ),
            const SizedBox(height: 20),
            // přidání známky
            Wrap(spacing: 18, runSpacing: 14, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                for (final g in [1, 2, 3, 4, 5]) ...[
                  GestureDetector(
                    onTap: () => setState(() => grade = g),
                    child: MouseRegion(cursor: SystemMouseCursors.click, child: MarkTile(text: '$g', grade: g, selected: g == grade)),
                  ),
                  const SizedBox(width: 8),
                ],
                Tooltip(
                  message: 'Známka s mínusem',
                  child: GestureDetector(
                    onTap: grade == 5 ? null : () => setState(() => minus = !minus),
                    child: Opacity(
                      opacity: grade == 5 ? 0.35 : 1,
                      child: Container(
                        width: 36,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: minus && grade < 5 ? cm.c.accentSoft : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: minus && grade < 5 ? cm.c.accent : cm.c.borderStrong),
                        ),
                        child: Text('−', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: minus && grade < 5 ? cm.c.text : cm.c.muted)),
                      ),
                    ),
                  ),
                ),
              ]),
              Wrap(spacing: 4, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Padding(padding: const EdgeInsets.only(right: 6), child: Text('Váha', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: cm.c.muted))),
                for (final x in _weights) pill('$x', x == weight, () => setState(() => weight = x)),
              ]),
              CmButton(label: 'Přidat známku', primary: true, onPressed: () => setState(() => fake.add((value: value, weight: weight.toDouble())))),
            ]),
            if (fake.isNotEmpty) ...[
              const SizedBox(height: 20),
              Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                for (var i = 0; i < fake.length; i++)
                  Tooltip(
                    message: 'Odebrat',
                    child: GestureDetector(
                      onTap: () => setState(() => fake.removeAt(i)),
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: Column(children: [
                          MarkTile(text: fake[i].value == fake[i].value.roundToDouble() ? '${fake[i].value.toInt()}' : '${fake[i].value.floor()}−', grade: gradeOf(fake[i].value), size: 40),
                          const SizedBox(height: 2),
                          Text('váha ${fake[i].weight.toInt()} ✕', style: TextStyle(fontSize: 11.5, color: cm.c.muted)),
                        ]),
                      ),
                    ),
                  ),
                CmButton(label: 'Vymazat', onPressed: () => setState(fake.clear)),
              ]),
            ],
            const SizedBox(height: 20),
            // cíl
            Wrap(spacing: 4, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Padding(padding: const EdgeInsets.only(right: 6), child: Text('Chci mít průměr nejvýš', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: cm.c.muted))),
              for (final t in _targets) pill(t.toString().replaceAll('.0', '').replaceAll('.', ','), t == target, () => setState(() => target = t)),
            ]),
            const SizedBox(height: 10),
            if (now != null)
              Text.rich(
                TextSpan(
                  style: TextStyle(color: reached ? good : cm.c.text),
                  children: reached
                      ? [const TextSpan(text: '✓ Tenhle průměr už máš.')]
                      : needs.isEmpty
                          ? [TextSpan(text: 'S váhou $weight by to nešlo ani s mnoha jedničkami.')]
                          : [
                              const TextSpan(text: 'Stačí '),
                              for (var i = 0; i < needs.length; i++) ...[
                                if (i > 0) const TextSpan(text: ' nebo '),
                                TextSpan(
                                  text: '${needs[i].n}× ${_word[needs[i].g]![needs[i].n == 1 ? 0 : needs[i].n < 5 ? 1 : 2]}',
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ],
                              TextSpan(text: ' s váhou $weight.'),
                            ],
                ),
              ),
            const SizedBox(height: 10),
            Text('Odhad z vypsaných známek a jejich vah; výpočet v Bakalářích se může lehce lišit.', style: TextStyle(fontSize: 13, color: cm.c.muted)),
          ]),
        ),
      ]),
    );
  }
}
