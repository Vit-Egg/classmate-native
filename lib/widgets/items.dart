import 'package:flutter/material.dart';

import '../theme/cm_icon.dart';
import '../theme/cm_theme.dart';
import '../util/dates.dart';

/// .check – zaškrtávátko úkolu s animovanou fajfkou.
class CmCheck extends StatelessWidget {
  const CmCheck({super.key, required this.done, required this.onTap});
  final bool done;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return Tooltip(
      message: done ? 'Vrátit mezi otevřené' : 'Označit jako hotové',
      child: GestureDetector(
        onTap: onTap,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 24,
            height: 24,
            margin: const EdgeInsets.only(top: 1),
            decoration: BoxDecoration(
              color: done ? cm.c.accent : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: done ? cm.c.accent : cm.c.borderStrong, width: 2),
            ),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: done ? 1 : 0, end: done ? 1 : 0),
              duration: const Duration(milliseconds: 300),
              builder: (_, v, _) => CustomPaint(painter: _Tick(v, cm.c.accentInk)),
            ),
          ),
        ),
      ),
    );
  }
}

class _Tick extends CustomPainter {
  _Tick(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0) return;
    // m5 12 5 5 9-10 ve 24×24, vykreslené do 14×14 uprostřed
    final s = 14 / 24, o = Offset((size.width - 14) / 2, (size.height - 14) / 2);
    final path = Path()
      ..moveTo(o.dx + 5 * s, o.dy + 12 * s)
      ..lineTo(o.dx + 10 * s, o.dy + 17 * s)
      ..lineTo(o.dx + 19 * s, o.dy + 7 * s);
    final m = path.computeMetrics().first;
    canvas.drawPath(
      m.extractPath(0, m.length * t),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2 * s
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_Tick o) => o.t != t || o.color != color;
}

/// .date-badge – den a „Po · lis“.
class DateBadge extends StatelessWidget {
  const DateBadge(this.iso, {super.key});
  final String iso;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final d = parseIso(iso);
    return Container(
      width: 52,
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: BoxDecoration(color: cm.c.surface2, borderRadius: BorderRadius.circular(16)),
      child: Column(children: [
        Text('${d.day}', style: TextStyle(fontFamily: fontDisplay, fontSize: 18, height: 1.1, fontWeight: FontWeight.w700, color: cm.c.text)),
        Text('${dayName(d.weekday).substring(0, 2)} · ${monthShort(iso)}', style: TextStyle(fontSize: 11, height: 1.1, color: cm.c.muted)),
      ]),
    );
  }
}

/// .item – řádek se značkou vlevo, obsahem a akcemi vpravo.
class CmItem extends StatelessWidget {
  const CmItem({super.key, required this.leading, required this.title, this.meta = const [], this.body, this.actions = const [], this.done = false, this.dim = false});
  final Widget leading;
  final String title;
  final List<Widget> meta;
  final Widget? body;
  final List<Widget> actions;

  /// přeškrtnutý název (hotový úkol)
  final bool done;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: context.isMobile ? 14 : 20, vertical: context.isMobile ? 13 : 16),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        leading,
        const SizedBox(width: 14),
        Expanded(
          child: Opacity(
            opacity: done || dim ? 0.6 : 1,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: done ? cm.c.muted : cm.c.text,
                    decoration: done ? TextDecoration.lineThrough : null,
                    decorationColor: cm.c.muted,
                  )),
              if (meta.isNotEmpty) ...[
                const SizedBox(height: 4),
                Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: meta),
              ],
              if (body != null) ...[const SizedBox(height: 6), body!],
            ]),
          ),
        ),
        if (actions.isNotEmpty) Row(mainAxisSize: MainAxisSize.min, children: actions),
      ]),
    );
  }
}

/// .icon-btn
class CmIconButton extends StatefulWidget {
  const CmIconButton({super.key, required this.icon, required this.tooltip, required this.onTap, this.danger = false});
  final String icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool danger;

  @override
  State<CmIconButton> createState() => _CmIconButtonState();
}

class _CmIconButtonState extends State<CmIconButton> {
  bool hover = false;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => hover = true),
        onExit: (_) => setState(() => hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(color: hover ? cm.c.surface2 : Colors.transparent, borderRadius: BorderRadius.circular(8)),
            child: CmIcon(widget.icon, size: 16, color: hover && widget.danger ? cm.c.danger : cm.c.muted),
          ),
        ),
      ),
    );
  }
}

/// Text, který se po třech řádcích zkrátí a jde rozbalit (Clamp.tsx).
class CmClamp extends StatefulWidget {
  const CmClamp(this.text, {super.key});
  final String text;

  @override
  State<CmClamp> createState() => _CmClampState();
}

class _CmClampState extends State<CmClamp> {
  bool open = false;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final style = TextStyle(fontSize: 14, height: 1.5, color: cm.c.muted);
    return LayoutBuilder(builder: (context, c) {
      final tp = TextPainter(text: TextSpan(text: widget.text, style: style), maxLines: 3, textDirection: TextDirection.ltr)..layout(maxWidth: c.maxWidth);
      final long = tp.didExceedMaxLines;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SelectableText(widget.text, style: style, maxLines: open || !long ? null : 3),
        if (long)
          GestureDetector(
            onTap: () => setState(() => open = !open),
            child: Padding(padding: const EdgeInsets.only(top: 2), child: Text(open ? 'Méně' : 'Více', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: cm.c.accent))),
          ),
      ]);
    });
  }
}

/// .due – termín; zítra a dnes oranžově, po termínu červeně.
class DueLabel extends StatelessWidget {
  const DueLabel({super.key, required this.date, required this.done, this.extra});
  final String date;
  final bool done;
  final String? extra;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final today = todayIso();
    final days = diffDays(today, date);
    final color = done ? cm.c.muted : (days < 0 ? cm.c.danger : (days <= 1 ? cm.c.warn : cm.c.muted));
    return Text([('${fmtShort(date)} · ${relativeDay(date, today)}'), ?extra].join(' · '), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: color));
  }
}
