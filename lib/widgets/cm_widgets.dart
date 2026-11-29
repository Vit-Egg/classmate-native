import 'package:flutter/material.dart';

import '../theme/cm_theme.dart';

/// .page-head: nadpis h1.title, pod ním .subtitle, vpravo akce.
class CmPageHead extends StatelessWidget {
  const CmPageHead({super.key, required this.title, this.subtitle, this.actions = const []});

  final String title;
  final String? subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return Padding(
      padding: const EdgeInsets.only(bottom: 26),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: cm.title(context.isMobile)),
            if (subtitle != null) ...[const SizedBox(height: 6), Text(subtitle!, style: cm.subtitle)],
          ]),
        ),
        ...actions,
      ]),
    );
  }
}

/// h2.section v .section-head
class CmSectionHead extends StatelessWidget {
  const CmSectionHead(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: Text(title, style: context.cm.section)),
          ?trailing,
        ]),
      );
}

/// .card (+ .card-pad)
class CmCard extends StatelessWidget {
  const CmCard({super.key, required this.child, this.padded = true});
  final Widget child;
  final bool padded;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return Container(
      padding: padded ? const EdgeInsets.symmetric(horizontal: 20, vertical: 18) : null,
      decoration: BoxDecoration(
        color: cm.c.surface,
        border: Border.all(color: cm.c.border),
        borderRadius: BorderRadius.circular(cmRadius),
        boxShadow: cm.shadow,
      ),
      child: child,
    );
  }
}

/// .btn (+ .primary): výška 38, plně zaoblené, při stisku zmenšení na 97 %.
class CmButton extends StatefulWidget {
  const CmButton({super.key, required this.label, required this.onPressed, this.primary = false, this.danger = false});
  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final bool danger;

  @override
  State<CmButton> createState() => _CmButtonState();
}

class _CmButtonState extends State<CmButton> {
  bool _hover = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final enabled = widget.onPressed != null;
    final bg = widget.primary ? cm.c.btn : (_hover ? cm.c.surface2 : cm.c.surface);
    final fg = widget.primary ? cm.c.btnInk : (widget.danger ? cm.c.danger : cm.c.text);
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapUp: enabled ? (_) => setState(() => _down = false) : null,
        onTapCancel: () => setState(() => _down = false),
        onTap: widget.onPressed,
        child: AnimatedScale(
          scale: _down ? 0.97 : 1,
          duration: const Duration(milliseconds: 120),
          child: AnimatedOpacity(
            opacity: !enabled ? 0.6 : (widget.primary && _hover ? 0.9 : 1),
            duration: const Duration(milliseconds: 150),
            child: Container(
              height: 38,
              padding: const EdgeInsets.symmetric(horizontal: 17),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: widget.primary ? Colors.transparent : cm.c.borderStrong),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(widget.label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: fg)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// label.field + .input: popisek 13/600 muted, pole výšky 50, surface-2, zaoblení 16, při fokusu rámeček v barvě akcentu.
class CmField extends StatelessWidget {
  const CmField({super.key, required this.controller, required this.label, this.hint, this.obscure = false, this.keyboardType, this.autofill, this.onSubmitted});
  final TextEditingController controller;
  final String label;
  final String? hint;
  final bool obscure;
  final TextInputType? keyboardType;
  final Iterable<String>? autofill;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    OutlineInputBorder border(Color c) => OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: c));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(left: 1, bottom: 7),
        child: Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: cm.c.muted)),
      ),
      SizedBox(
        height: 50,
        child: TextField(
          controller: controller,
          obscureText: obscure,
          keyboardType: keyboardType,
          autofillHints: autofill,
          onSubmitted: onSubmitted,
          style: TextStyle(fontSize: 15, color: cm.c.text),
          cursorColor: cm.c.accent,
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(color: cm.c.muted.withValues(alpha: 0.8)),
            filled: true,
            fillColor: cm.c.surface2,
            contentPadding: const EdgeInsets.symmetric(horizontal: 17, vertical: 15),
            enabledBorder: border(Colors.transparent),
            focusedBorder: border(cm.c.accent),
            border: border(Colors.transparent),
          ),
        ),
      ),
    ]);
  }
}

/// .seg – přepínač segmentů (na telefonu menší a posuvný do strany).
class CmSeg<T> extends StatelessWidget {
  const CmSeg({super.key, required this.value, required this.options, required this.onChanged, this.badge});

  /// null = žádný segment není vybraný
  final T? value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  /// odznak za popiskem (např. počet nepřečtených)
  final Widget? Function(T)? badge;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final mobile = context.isMobile;
    final seg = Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(color: cm.c.surface2, borderRadius: BorderRadius.circular(18), border: Border.all(color: cm.c.border)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final e in options.entries) ...[
          if (e.key != options.keys.first) const SizedBox(width: 2),
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => onChanged(e.key),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                height: 36,
                padding: EdgeInsets.symmetric(horizontal: mobile ? 13 : 17),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: e.key == value ? cm.c.surface : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: e.key == value ? [...cm.shadow, BoxShadow(color: cm.c.border, spreadRadius: 1)] : null,
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(e.value, style: TextStyle(fontSize: mobile ? 14 : 15, fontWeight: FontWeight.w600, color: e.key == value ? cm.c.text : cm.c.muted)),
                  ?badge?.call(e.key),
                ]),
              ),
            ),
          ),
        ],
      ]),
    );
    return mobile ? SingleChildScrollView(scrollDirection: Axis.horizontal, child: seg) : seg;
  }
}

/// SyncNotice: Bakaláři nejsou propojené / neodpovídají.
class SyncNotice extends StatelessWidget {
  const SyncNotice({super.key, required this.error, required this.hasData});
  final Object error;
  final bool hasData;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final text = error.toString().endsWith('disconnected')
        ? 'Bakaláři nejsou propojené nebo přihlášení vypršelo. Propoj je znovu v Nastavení.'
        : hasData
            ? 'Bakaláři teď neodpovídají, ukazuju naposledy načtená data.'
            : 'Bakaláři teď neodpovídají a zatím nemám žádná data. Zkus to za chvíli.';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(border: Border.all(color: cm.c.border), borderRadius: BorderRadius.circular(cmRadius)),
      child: Text(text, style: TextStyle(color: cm.c.warn)),
    );
  }
}

/// .empty – prázdný stav s linkami „sešitu“ v barvě akcentu.
class CmEmpty extends StatelessWidget {
  const CmEmpty(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return ClipRRect(
      borderRadius: BorderRadius.circular(cmRadius),
      child: CustomPaint(
        painter: _Lines(cm.c.accent.withValues(alpha: 0.08)),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 34),
          decoration: BoxDecoration(border: Border.all(color: cm.c.border), borderRadius: BorderRadius.circular(cmRadius)),
          child: Text(text, textAlign: TextAlign.center, style: TextStyle(color: cm.c.muted)),
        ),
      ),
    );
  }
}

class _Lines extends CustomPainter {
  _Lines(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    for (double y = 27; y < size.height; y += 28) {
      canvas.drawRect(Rect.fromLTWH(0, y, size.width, 1), p);
    }
  }

  @override
  bool shouldRepaint(_Lines old) => old.color != color;
}
