import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/cm_theme.dart';

/// Malé grafy jako na webu (AbsenceCharts.tsx): mřížka s čárkovanými linkami, popisky osy, sloupce nebo čára,
/// po najetí (nebo klepnutí) bublina s údaji. Rozměry odpovídají SVG viewBoxu 520 × 210 a mění se s šířkou.
const double _vw = 520, _vh = 210;
const _pad = (l: 30.0, r: 10.0, t: 12.0, b: 28.0);

/// Osa y s hezkými čísly (nejvýš ~4 čárky).
({int top, List<int> ticks}) niceScale(int max) {
  final step = max <= 4 ? 1 : max <= 10 ? 2 : max <= 20 ? 5 : max <= 50 ? 10 : 20;
  final top = math.max(step, (max / step).ceil() * step);
  return (top: top, ticks: [for (var v = 0; v <= top; v += step) v]);
}

class ChartSegment {
  const ChartSegment(this.value, this.color);
  final num value;
  final Color color;
}

class ChartBar {
  const ChartBar({required this.label, required this.segments, required this.title, required this.lines});
  final String label;
  final List<ChartSegment> segments;
  final String title;
  final List<String> lines;
  num get total => segments.fold<num>(0, (a, s) => a + s.value);
}

class ChartPoint {
  const ChartPoint({required this.x, required this.y, required this.title, required this.lines});

  /// 0–1 vodorovně
  final double x;
  final num y;
  final String title;
  final List<String> lines;
}

/// Sloupcový graf (i skládaný).
class CmBarChart extends StatefulWidget {
  const CmBarChart({super.key, required this.bars, this.maxBarWidth = 46, this.barFraction = 0.64});
  final List<ChartBar> bars;
  final double maxBarWidth;
  final double barFraction;

  @override
  State<CmBarChart> createState() => _CmBarChartState();
}

class _CmBarChartState extends State<CmBarChart> {
  int? hover;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final scale = niceScale(widget.bars.fold<int>(0, (m, b) => math.max(m, b.total.ceil())));
    return LayoutBuilder(builder: (context, c) {
      final k = c.maxWidth / _vw;
      final plotW = _vw - _pad.l - _pad.r;
      final slot = plotW / widget.bars.length;
      int? indexAt(Offset p) {
        final x = p.dx / k - _pad.l;
        if (x < 0 || x > plotW) return null;
        return (x / slot).floor().clamp(0, widget.bars.length - 1);
      }

      final h = hover;
      final bar = h == null ? null : widget.bars[h];
      final bw = math.min(widget.maxBarWidth, slot * widget.barFraction);
      final tipX = h == null ? 0.0 : (_pad.l + slot * h + slot / 2) * k;
      final tipY = bar == null ? 0.0 : _yOf(bar.total.toDouble(), scale.top) * k;
      return MouseRegion(
        onHover: (e) => setState(() => hover = indexAt(e.localPosition)),
        onExit: (_) => setState(() => hover = null),
        child: GestureDetector(
          onTapDown: (d) => setState(() => hover = indexAt(d.localPosition)),
          child: SizedBox(
            width: c.maxWidth,
            height: _vh * k,
            child: Stack(clipBehavior: Clip.none, children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _BarPainter(bars: widget.bars, scale: scale, k: k, bw: bw, hover: hover, grid: cm.c.borderStrong, axis: cm.c.muted, font: fontBody),
                ),
              ),
              if (bar != null) _Tip(x: tipX, y: tipY, title: bar.title, lines: bar.lines, width: c.maxWidth),
            ]),
          ),
        ),
      );
    });
  }
}

double _yOf(double v, int top) => _pad.t + (1 - v / top) * (_vh - _pad.t - _pad.b);

void _grid(Canvas canvas, double k, ({int top, List<int> ticks}) scale, Color grid, Color axis, String font) {
  final p = Paint()
    ..color = grid
    ..strokeWidth = 1;
  for (final t in scale.ticks) {
    final y = _yOf(t.toDouble(), scale.top) * k;
    // stroke-dasharray: 2 4
    for (var x = _pad.l * k; x < (_vw - _pad.r) * k; x += 6) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + 2, (_vw - _pad.r) * k), y), p);
    }
    _text(canvas, '$t', Offset((_pad.l - 8) * k, y), axis, font, align: TextAlign.right);
  }
}

void _text(Canvas canvas, String s, Offset at, Color color, String font, {TextAlign align = TextAlign.center, bool baseline = false}) {
  final tp = TextPainter(
    text: TextSpan(text: s, style: TextStyle(fontSize: 12, color: color, fontFamily: font)),
    textDirection: TextDirection.ltr,
  )..layout();
  final dx = switch (align) { TextAlign.right => at.dx - tp.width, TextAlign.left => at.dx, _ => at.dx - tp.width / 2 };
  tp.paint(canvas, Offset(dx, baseline ? at.dy - tp.height : at.dy - tp.height / 2));
}

class _BarPainter extends CustomPainter {
  _BarPainter({required this.bars, required this.scale, required this.k, required this.bw, required this.hover, required this.grid, required this.axis, required this.font});
  final List<ChartBar> bars;
  final ({int top, List<int> ticks}) scale;
  final double k;
  final double bw;
  final int? hover;
  final Color grid;
  final Color axis;
  final String font;

  @override
  void paint(Canvas canvas, Size size) {
    _grid(canvas, k, scale, grid, axis, font);
    final plotW = _vw - _pad.l - _pad.r;
    final slot = plotW / bars.length;
    for (var i = 0; i < bars.length; i++) {
      final x = _pad.l + slot * i + (slot - bw) / 2;
      var acc = 0.0;
      for (final s in bars[i].segments) {
        if (s.value <= 0) continue;
        final y1 = _yOf(acc + s.value, scale.top);
        final h = math.max(_yOf(acc, scale.top) - y1, 1.0);
        acc += s.value;
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(x * k, y1 * k, bw * k, h * k), Radius.circular(3 * k)),
          Paint()..color = s.color.withValues(alpha: hover == i ? 0.8 : 1),
        );
      }
      _text(canvas, bars[i].label, Offset((x + bw / 2) * k, (_vh - 8) * k), axis, font, baseline: true);
    }
  }

  @override
  bool shouldRepaint(_BarPainter o) => o.bars != bars || o.hover != hover || o.k != k || o.grid != grid;
}

/// Čárový graf (narůstající součet) s tečkami.
class CmLineChart extends StatefulWidget {
  const CmLineChart({super.key, required this.points, required this.startLabel, required this.endLabel, required this.color});
  final List<ChartPoint> points;
  final String startLabel;
  final String endLabel;
  final Color color;

  @override
  State<CmLineChart> createState() => _CmLineChartState();
}

class _CmLineChartState extends State<CmLineChart> {
  int? hover;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final scale = niceScale(widget.points.fold<int>(0, (m, p) => math.max(m, p.y.ceil())));
    final plotW = _vw - _pad.l - _pad.r;
    return LayoutBuilder(builder: (context, c) {
      final k = c.maxWidth / _vw;
      int? nearest(Offset p) {
        if (widget.points.isEmpty) return null;
        var best = 0;
        var d = double.infinity;
        for (var i = 0; i < widget.points.length; i++) {
          final dx = (_pad.l + widget.points[i].x * plotW) * k - p.dx;
          if (dx.abs() < d) {
            d = dx.abs();
            best = i;
          }
        }
        return d < 24 ? best : null;
      }

      final h = hover;
      final pt = h == null ? null : widget.points[h];
      return MouseRegion(
        onHover: (e) => setState(() => hover = nearest(e.localPosition)),
        onExit: (_) => setState(() => hover = null),
        child: GestureDetector(
          onTapDown: (d) => setState(() => hover = nearest(d.localPosition)),
          child: SizedBox(
            width: c.maxWidth,
            height: _vh * k,
            child: Stack(clipBehavior: Clip.none, children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _LinePainter(
                    points: widget.points,
                    scale: scale,
                    k: k,
                    hover: hover,
                    color: widget.color,
                    surface: cm.c.surface,
                    grid: cm.c.borderStrong,
                    axis: cm.c.muted,
                    start: widget.startLabel,
                    end: widget.endLabel,
                  ),
                ),
              ),
              if (pt != null) _Tip(x: (_pad.l + pt.x * plotW) * k, y: _yOf(pt.y.toDouble(), scale.top) * k, title: pt.title, lines: pt.lines, width: c.maxWidth),
            ]),
          ),
        ),
      );
    });
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.points,
    required this.scale,
    required this.k,
    required this.hover,
    required this.color,
    required this.surface,
    required this.grid,
    required this.axis,
    required this.start,
    required this.end,
  });
  final List<ChartPoint> points;
  final ({int top, List<int> ticks}) scale;
  final double k;
  final int? hover;
  final Color color;
  final Color surface;
  final Color grid;
  final Color axis;
  final String start;
  final String end;

  @override
  void paint(Canvas canvas, Size size) {
    _grid(canvas, k, scale, grid, axis, fontBody);
    final plotW = _vw - _pad.l - _pad.r;
    _text(canvas, start, Offset(_pad.l * k, (_vh - 8) * k), axis, fontBody, align: TextAlign.left, baseline: true);
    _text(canvas, end, Offset((_vw - _pad.r) * k, (_vh - 8) * k), axis, fontBody, align: TextAlign.right, baseline: true);
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final o = Offset((_pad.l + points[i].x * plotW) * k, _yOf(points[i].y.toDouble(), scale.top) * k);
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    for (var i = 0; i < points.length; i++) {
      final o = Offset((_pad.l + points[i].x * plotW) * k, _yOf(points[i].y.toDouble(), scale.top) * k);
      final r = hover == i ? 7.0 : 5.0;
      canvas.drawCircle(o, r, Paint()..color = color);
      canvas.drawCircle(o, r, Paint()
        ..color = surface
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5);
    }
  }

  @override
  bool shouldRepaint(_LinePainter o) => o.points != points || o.hover != hover || o.k != k || o.color != color;
}

/// .chart-tip – bublina nad bodem (pod ním, když je bod moc nahoře).
class _Tip extends StatelessWidget {
  const _Tip({required this.x, required this.y, required this.title, required this.lines, required this.width});
  final double x;
  final double y;
  final String title;
  final List<String> lines;
  final double width;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    const w = 150.0;
    final below = y < 75;
    final left = (x - w / 2).clamp(0.0, math.max(0.0, width - w)).toDouble();
    return Positioned(
      left: left,
      top: below ? y + 12 : y - 10,
      child: IgnorePointer(
        child: FractionalTranslation(
          translation: below ? Offset.zero : const Offset(0, -1),
          child: Container(
              width: w,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: cm.c.text,
                borderRadius: BorderRadius.circular(10),
                boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 4))],
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(title, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: cm.c.surface)),
                for (final l in lines) Text(l, style: TextStyle(fontSize: 12, color: cm.c.surface.withValues(alpha: 0.85))),
              ]),
            ),
        ),
      ),
    );
  }
}

/// Legenda pod grafem (.chart-legend): barevný čtvereček a popisek.
class ChartLegend extends StatelessWidget {
  const ChartLegend({super.key, required this.items});
  final List<(Color, String)> items;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(spacing: 14, runSpacing: 6, children: [
        for (final (c, l) in items)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 6),
            Text(l, style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
          ]),
      ]),
    );
  }
}
