import 'package:flutter/material.dart';

import '../../data/bakalari/models.dart';
import '../../theme/cm_theme.dart';
import '../../theme/hues.dart';
import '../../util/dates.dart';

/// Barvy známek 1–5 (.mark.g1 … .g5 a --gd1 … --gd5 v globals.css).
const _gradeBase = [Color(0xFF2FBF82), Color(0xFF8FCF3A), Color(0xFFE8C23A), Color(0xFFEE8A3A), Color(0xFFE85A4A)];
const _gradeInkLight = [Color(0xFF157A50), Color(0xFF4F7D10), Color(0xFF8A6A00), Color(0xFFB4520D), Color(0xFFC0392B)];
const _gradeInkDark = [Color(0xFF4AE0A0), Color(0xFFA5E05A), Color(0xFFECC94B), Color(0xFFF59A55), Color(0xFFF27D6B)];
const _gradeMix = [0.20, 0.20, 0.22, 0.22, 0.22];
const gradeN = Color(0xFF8A8F98);

/// 1.5 → 2 (jako Math.round(v + 0.01) na webu), null → null
int? gradeOf(double? v) => v == null ? null : (v + 0.01).round().clamp(1, 5);

Color gradeColor(int g) => _gradeBase[g - 1];

/// "1,50"
String cs2(double v) => v.toStringAsFixed(2).replaceAll('.', ',');

/// Políčko se známkou (.mark): 48×48, zaoblení 14, barva podle známky.
class MarkTile extends StatelessWidget {
  const MarkTile({super.key, required this.text, required this.grade, this.size = 48, this.isNew = false, this.selected = false});

  /// zobrazený text („1-“, „N“, „18/20“…)
  final String text;
  final int? grade;
  final double size;
  final bool isNew;
  final bool selected;

  factory MarkTile.of(Mark m, {double size = 48}) => MarkTile(text: m.text.isEmpty ? '–' : m.text, grade: gradeOf(m.value), size: size, isNew: m.isNew);

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final g = grade;
    final bg = g == null ? cm.c.surface2 : mix(_gradeBase[g - 1], _gradeMix[g - 1], cm.c.surface);
    final fg = g == null ? cm.c.muted : (cm.dark ? _gradeInkDark : _gradeInkLight)[g - 1];
    final radius = size >= 48 ? 14.0 : (size >= 34 ? 10.0 : size / 2);
    final fontSize = size >= 48 ? (text.length > 3 ? 15.0 : 21.0) : (size >= 34 ? 15.0 : 13.0);
    return Stack(clipBehavior: Clip.none, children: [
      AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        width: size,
        height: size,
        transform: Matrix4.translationValues(0, selected ? -2 : 0, 0),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(radius),
          border: selected ? Border.all(color: fg, width: 2) : null,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Text(text, style: TextStyle(fontFamily: fontDisplay, fontWeight: FontWeight.w800, fontSize: fontSize, color: fg)),
          ),
        ),
      ),
      if (isNew)
        Positioned(
          top: -4,
          right: -4,
          child: Container(
            width: 11,
            height: 11,
            decoration: BoxDecoration(color: cm.c.accent, shape: BoxShape.circle, border: Border.all(color: cm.c.surface, width: 3)),
          ),
        ),
    ]);
  }
}

/// .chip – štítek v barvě předmětu (nebo .chip.plain)
class CmChip extends StatelessWidget {
  const CmChip(this.text, {super.key, this.hue, this.plain = false});
  final String text;
  final Color? hue;
  final bool plain;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final h = hue ?? cm.c.hGray;
    return Container(
      constraints: const BoxConstraints(minHeight: 22),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
      decoration: BoxDecoration(color: plain ? cm.c.surface2 : mix(h, 0.18, cm.c.surface), borderRadius: BorderRadius.circular(11)),
      child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, height: 1.3, fontWeight: FontWeight.w600, color: plain ? cm.c.muted : mix(h, 0.70, cm.c.text))),
    );
  }
}

/// Řádek se známkou (.mark-row).
class MarkRow extends StatelessWidget {
  const MarkRow({super.key, required this.mark, this.showSubject = false});
  final Mark mark;
  final bool showSubject;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final m = mark;
    final when = m.date.isEmpty ? '' : '${dayName(parseIso(m.date).weekday).substring(0, 2)} ${fmtShort(m.date)}';
    final meta = TextStyle(fontSize: 12.5, color: cm.c.muted);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: context.isMobile ? 12 : 14, vertical: 10),
      child: Row(children: [
        MarkTile.of(m),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(m.caption, style: TextStyle(fontWeight: FontWeight.w600, color: cm.c.text)),
            const SizedBox(height: 3),
            Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (showSubject) CmChip(m.subject, hue: cm.c.hue(hueFor(m.subject))),
              if (when.isNotEmpty) Text(when, style: meta),
              Text('váha ${m.weight == m.weight.roundToDouble() ? m.weight.toInt() : m.weight}', style: meta),
              if (m.theme.isNotEmpty && m.theme != m.caption) Text(m.theme, style: meta),
            ]),
          ]),
        ),
      ]),
    );
  }
}

/// .card.rows – karta s řádky oddělenými čarou.
class CmRows extends StatelessWidget {
  const CmRows({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final line = mix(cm.c.border, 0.7, Colors.transparent);
    return Container(
      decoration: BoxDecoration(color: cm.c.surface, border: Border.all(color: cm.c.border), borderRadius: BorderRadius.circular(cmRadius), boxShadow: cm.shadow),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < children.length; i++)
          Container(decoration: i == 0 ? null : BoxDecoration(border: Border(top: BorderSide(color: line))), child: children[i]),
      ]),
    );
  }
}

/// .gd-strip – proužek s poměrem známek 1–5 a N.
class GradeStrip extends StatelessWidget {
  const GradeStrip({super.key, required this.marks});
  final List<Mark> marks;

  @override
  Widget build(BuildContext context) {
    final counts = List.filled(6, 0);
    for (final m in marks) {
      if (m.value == null && m.percent != null) continue; // procenta a body se do rozdělení nepočítají
      final g = gradeOf(m.value);
      counts[g == null ? 5 : g - 1]++;
    }
    final total = counts.fold(0, (a, b) => a + b);
    if (total == 0) return const SizedBox.shrink();
    final title = [for (var i = 0; i < 6; i++) if (counts[i] > 0) '${counts[i]}× ${i == 5 ? 'N' : i + 1}'].join(' · ');
    return Tooltip(
      message: title,
      child: Container(
        width: 74,
        height: 8,
        decoration: BoxDecoration(color: context.cm.c.surface2, borderRadius: BorderRadius.circular(999)),
        clipBehavior: Clip.antiAlias,
        child: Row(children: [
          for (var i = 0; i < 6; i++)
            if (counts[i] > 0) ...[
              Expanded(
                flex: counts[i],
                child: Container(
                  constraints: const BoxConstraints(minWidth: 4),
                  decoration: BoxDecoration(color: i == 5 ? gradeN : _gradeBase[i], borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(width: 2),
            ],
        ]),
      ),
    );
  }
}
