import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/cm_theme.dart';
import 'math_model.dart';

/// Editor vzorce: vykreslený vzorec, do jehož polí (čitatel, jmenovatel, exponent, odmocnina…) se přímo píše.
/// Šipky přeskakují mezi poli, Backspace na začátku pole maže strukturu, ^ udělá mocninu, _ index, / zlomek.
class MathField extends StatefulWidget {
  const MathField({super.key, required this.tex, required this.onChanged, this.onFocus, this.onEnter, this.onRemove, this.fontSize = 22});

  final String tex;
  final ValueChanged<String> onChanged;
  final ValueChanged<MathFieldState>? onFocus;
  final VoidCallback? onEnter;

  /// Backspace v prázdném vzorci
  final VoidCallback? onRemove;
  final double fontSize;

  @override
  State<MathField> createState() => MathFieldState();
}

class MathFieldState extends State<MathField> {
  late MRow root = parseTex(widget.tex);
  String? _emitted;

  /// poslední pole s kurzorem (po klepnutí do menu kurzor ztratí fokus, ale vkládá se sem)
  MText? _active;

  @override
  void didUpdateWidget(MathField old) {
    super.didUpdateWidget(old);
    if (widget.tex != old.tex && widget.tex != _emitted) {
      disposeRow(root);
      root = parseTex(widget.tex);
      _active = null;
    }
  }

  @override
  void dispose() {
    disposeRow(root);
    super.dispose();
  }

  void _changed() {
    _emitted = rowTex(root);
    widget.onChanged(_emitted!);
  }

  List<MText> get _segs {
    final l = <MText>[];
    walkTexts(root, (t, _, _) => l.add(t));
    return l;
  }

  ({MRow row, int idx})? _loc(MText t) {
    ({MRow row, int idx})? out;
    walkTexts(root, (x, r, i) {
      if (identical(x, t)) out = (row: r, idx: i);
    });
    return out;
  }

  /// Kdo vlastní řádek (struktura, řádek s ní a její pozice).
  ({MStruct st, MRow row, int idx})? _owner(MRow slot) {
    ({MStruct st, MRow row, int idx})? out;
    void walk(MRow r) {
      for (var i = 0; i < r.items.length; i++) {
        final n = r.items[i];
        if (n is MStruct) {
          for (final s in n.slots) {
            if (identical(s, slot)) out = (st: n, row: r, idx: i);
            walk(s);
          }
        }
      }
    }

    walk(root);
    return out;
  }

  void _focusSeg(MText t, int at) {
    if (mounted) setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      t.focus.requestFocus();
      t.ctl.selection = TextSelection.collapsed(offset: at.clamp(0, t.text.length));
    });
  }

  void focusEnd() {
    final s = _segs;
    _focusSeg(s.last, s.last.text.length);
  }

  MText get _target {
    final a = _active;
    if (a != null && _loc(a) != null) return a;
    return _segs.last;
  }

  /// Vloží strukturu na místo kurzoru; označený text se dá do prvního pole (u mocniny a indexu zůstane jako základ).
  void insertStruct(String kind, [List<String> init = const []]) {
    final t = _target;
    final loc = _loc(t)!;
    final text = t.text;
    final sel = t.ctl.selection;
    var a = sel.isValid ? sel.start.clamp(0, text.length) : text.length;
    final b = sel.isValid ? sel.end.clamp(0, text.length) : text.length;
    if (kind == 'pow' || kind == 'sub') a = b;
    final picked = text.substring(a, b);
    final st = newStruct(kind, init);
    if (picked.isNotEmpty) {
      final first = st.slots.map((r) => r.items.first as MText).where((x) => x.text.isEmpty).firstOrNull;
      first?.ctl.text = picked;
    }
    t.ctl.text = text.substring(0, a);
    final after = MText(text.substring(b));
    loc.row.items.insertAll(loc.idx + 1, [st, after]);
    normalize(root);
    _changed();
    final empty = st.slots.map((r) => r.items.first as MText).where((x) => x.text.isEmpty).firstOrNull;
    _active = empty ?? after;
    _focusSeg(_active!, 0);
  }

  /// Vloží znak nebo text (π, ≤, sin…) na místo kurzoru.
  void insertText(String s) {
    final t = _target;
    final text = t.text;
    final sel = t.ctl.selection;
    final a = sel.isValid ? sel.start.clamp(0, text.length) : text.length;
    final b = sel.isValid ? sel.end.clamp(0, text.length) : text.length;
    t.ctl.text = text.replaceRange(a, b, s);
    _changed();
    _active = t;
    _focusSeg(t, a + s.length);
  }

  // ------------------------------------------------------------ psaní a klávesy

  void _onText(MText t) {
    final v = t.text;
    for (final trig in const ['^', '_', '/']) {
      final i = v.indexOf(trig);
      if (i < 0) continue;
      final loc = _loc(t);
      if (loc == null) break;
      var before = v.substring(0, i);
      final after = MText(v.substring(i + 1));
      MStruct st;
      MText focus;
      if (trig == '/') {
        // čitatel = slovo nebo číslo těsně před lomítkem
        final m = RegExp(r'[\p{L}\p{N}.,]+$', unicode: true).firstMatch(before);
        final num = m?.group(0) ?? '';
        before = before.substring(0, before.length - num.length);
        st = newStruct('frac', [num]);
        focus = (st.slots[num.isEmpty ? 0 : 1].items.first as MText);
      } else {
        st = newStruct(trig == '^' ? 'pow' : 'sub');
        focus = st.slots.first.items.first as MText;
      }
      t.ctl.text = before;
      loc.row.items.insertAll(loc.idx + 1, [st, after]);
      normalize(root);
      _changed();
      _active = focus;
      _focusSeg(focus, 0);
      return;
    }
    _changed();
    setState(() {}); // šířka pole podle textu
  }

  KeyEventResult _key(MText t, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      widget.onEnter?.call();
      return KeyEventResult.handled;
    }
    final sel = t.ctl.selection;
    if (!sel.isValid || !sel.isCollapsed) return KeyEventResult.ignored;
    final segs = _segs;
    final i = segs.indexOf(t);
    if (k == LogicalKeyboardKey.arrowLeft && sel.start == 0 && i > 0) {
      _focusSeg(segs[i - 1], segs[i - 1].text.length);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowRight && sel.start == t.text.length && i >= 0 && i < segs.length - 1) {
      _focusSeg(segs[i + 1], 0);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.backspace && sel.start == 0) {
      final loc = _loc(t);
      if (loc == null) return KeyEventResult.ignored;
      if (loc.idx > 0) {
        // před kurzorem je struktura → smaže se
        final prev = loc.row.items[loc.idx - 2] as MText;
        final at = prev.text.length;
        final st = loc.row.items.removeAt(loc.idx - 1) as MStruct;
        for (final s in st.slots) {
          disposeRow(s);
        }
        normalize(root);
        _changed();
        _active = prev;
        _focusSeg(prev, at);
        return KeyEventResult.handled;
      }
      final own = _owner(loc.row);
      if (own != null) {
        final prev = own.row.items[own.idx - 1] as MText;
        if (own.st.slots.every((s) => s.isEmpty)) {
          // prázdná struktura zmizí
          final at = prev.text.length;
          own.row.items.removeAt(own.idx);
          for (final s in own.st.slots) {
            disposeRow(s);
          }
          normalize(root);
          _changed();
          _active = prev;
          _focusSeg(prev, at);
        } else if (i > 0) {
          _focusSeg(segs[i - 1], segs[i - 1].text.length);
        }
        return KeyEventResult.handled;
      }
      if (root.isEmpty) {
        widget.onRemove?.call();
        return KeyEventResult.handled;
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ------------------------------------------------------------ vzhled

  TextStyle _style(double fs, Color c) => TextStyle(
    fontSize: fs,
    height: 1.2,
    color: c,
    fontFamily: 'Cambria Math',
    fontFamilyFallback: const ['Cambria', 'Times New Roman', 'Noto Serif', 'serif'],
  );

  Widget _seg(MText t, double fs, {required bool placeholder, required bool lone}) {
    final cm = context.cm;
    if (!t.listening) {
      t.listening = true;
      t.focus.addListener(() {
        if (t.focus.hasFocus) {
          _active = t;
          widget.onFocus?.call(this);
        }
        if (mounted) setState(() {});
      });
    }
    t.focus.onKeyEvent = (_, e) => _key(t, e);
    final style = _style(fs, cm.c.text);
    final tp = TextPainter(text: TextSpan(text: t.text, style: style), textDirection: TextDirection.ltr, textScaler: MediaQuery.textScalerOf(context))..layout();
    final focused = t.focus.hasFocus;
    double w;
    if (placeholder) {
      w = math.max(tp.width + 3, fs * 0.62);
    } else if (t.text.isEmpty) {
      w = focused ? 5 : (lone ? fs * 0.6 : 3);
    } else {
      w = tp.width + 3;
    }
    final field = SizedBox(
      width: w,
      child: TextField(
        controller: t.ctl,
        focusNode: t.focus,
        style: style,
        cursorColor: cm.c.accent,
        cursorWidth: 1.6,
        maxLines: 1,
        autocorrect: false,
        enableSuggestions: false,
        onTapOutside: (_) {},
        onChanged: (_) => _onText(t),
        decoration: const InputDecoration(border: InputBorder.none, isCollapsed: true, contentPadding: EdgeInsets.zero),
      ),
    );
    if (!placeholder) return field;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 1, vertical: 1),
      decoration: BoxDecoration(
        color: focused ? cm.c.accentSoft : cm.c.surface2,
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: focused ? cm.c.accent : cm.c.borderStrong, width: 1),
      ),
      child: field,
    );
  }

  Widget _row(MRow r, double fs, {bool slot = true}) {
    final empty = r.isEmpty;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        for (final n in r.items)
          if (n is MText) _seg(n, fs, placeholder: slot && empty, lone: r.items.length == 1) else _struct(n as MStruct, fs),
      ],
    );
  }

  Widget _struct(MStruct s, double fs) {
    final c = context.cm.c.text;
    final small = math.max(fs * 0.66, 11.0);
    Widget slot(int i, double f) => _row(s.slots[i], f);
    Text sym(String t, double f) => Text(t, style: _style(f, c));
    final line = math.max(1.2, fs * 0.055);
    switch (s.kind) {
      case 'frac':
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: IntrinsicWidth(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(child: slot(0, fs * 0.88)),
                Container(height: line, color: c, margin: EdgeInsets.symmetric(vertical: fs * 0.08)),
                Center(child: slot(1, fs * 0.88)),
              ],
            ),
          ),
        );
      case 'pow':
        return Padding(padding: EdgeInsets.only(bottom: fs * 0.8, left: 1), child: slot(0, small));
      case 'sub':
        return Padding(padding: EdgeInsets.only(top: fs * 0.6, left: 1), child: slot(0, small));
      case 'sqrt':
        return _radical(slot(0, fs), fs, c);
      case 'root':
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(padding: EdgeInsets.only(bottom: fs * 0.7), child: slot(0, math.max(fs * 0.55, 10))),
            _radical(slot(1, fs), fs, c),
          ],
        );
      case 'paren' || 'brack' || 'abs':
        return _delims(s.kind, slot(0, fs), fs, c);
      case 'binom':
        return _delims(
          'paren',
          Column(mainAxisSize: MainAxisSize.min, children: [slot(0, fs * 0.88), SizedBox(height: fs * 0.15), slot(1, fs * 0.88)]),
          fs,
          c,
        );
      case 'over' || 'vec':
        return IntrinsicWidth(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: fs * 0.3, child: CustomPaint(painter: _OverPainter(c, arrow: s.kind == 'vec', w: line))),
              Center(child: slot(0, fs)),
            ],
          ),
        );
      case 'sum' || 'prod' || 'int':
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              slot(1, small),
              Text({'sum': '∑', 'prod': '∏', 'int': '∫'}[s.kind]!, style: _style(fs * 1.5, c).copyWith(height: 1.0)),
              slot(0, small),
            ],
          ),
        );
      case 'lim':
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Column(mainAxisSize: MainAxisSize.min, children: [sym('lim', fs), slot(0, small)]),
        );
      case 'log':
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            sym('log', fs),
            Padding(padding: EdgeInsets.only(top: fs * 0.6), child: slot(0, small)),
          ],
        );
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _radical(Widget child, double fs, Color c) {
    final w = math.max(1.2, fs * 0.055);
    return IntrinsicHeight(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: fs * 0.55, child: CustomPaint(painter: _RadicalPainter(c, w))),
          Container(
            padding: EdgeInsets.only(top: fs * 0.12, left: 2, right: 2),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: c, width: w))),
            child: child,
          ),
        ],
      ),
    );
  }

  Widget _delims(String kind, Widget child, double fs, Color c) {
    final w = math.max(1.2, fs * 0.055);
    Widget side(bool left) => SizedBox(width: fs * 0.32, child: CustomPaint(painter: _DelimPainter(kind, left, c, w)));
    return IntrinsicHeight(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          side(true),
          Padding(padding: EdgeInsets.symmetric(vertical: fs * 0.06), child: Center(child: child)),
          side(false),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final any = _segs.any((t) => t.focus.hasFocus);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: focusEnd,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: any ? cm.c.surface : cm.c.surface.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: any ? cm.c.accent.withValues(alpha: 0.6) : cm.c.border),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: _row(root, widget.fontSize),
        ),
      ),
    );
  }
}

class _RadicalPainter extends CustomPainter {
  _RadicalPainter(this.c, this.w);
  final Color c;
  final double w;

  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeJoin = StrokeJoin.round;
    final path = Path()
      ..moveTo(0, s.height * 0.62)
      ..lineTo(s.width * 0.22, s.height * 0.55)
      ..lineTo(s.width * 0.5, s.height - w)
      ..lineTo(s.width, w / 2);
    canvas.drawPath(path, p);
  }

  @override
  bool shouldRepaint(_RadicalPainter o) => o.c != c || o.w != w;
}

class _DelimPainter extends CustomPainter {
  _DelimPainter(this.kind, this.left, this.c, this.w);
  final String kind;
  final bool left;
  final Color c;
  final double w;

  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round;
    final h = s.height, x0 = left ? s.width * 0.8 : s.width * 0.2, x1 = left ? s.width * 0.25 : s.width * 0.75;
    switch (kind) {
      case 'paren':
        canvas.drawPath(
          Path()
            ..moveTo(x0, w)
            ..quadraticBezierTo(x1 - (x0 - x1) * 0.6, h / 2, x0, h - w),
          p,
        );
      case 'brack':
        canvas.drawPath(
          Path()
            ..moveTo(x0, w)
            ..lineTo(x1, w)
            ..lineTo(x1, h - w)
            ..lineTo(x0, h - w),
          p,
        );
      default:
        canvas.drawLine(Offset(s.width / 2, w), Offset(s.width / 2, h - w), p);
    }
  }

  @override
  bool shouldRepaint(_DelimPainter o) => o.kind != kind || o.c != c;
}

class _OverPainter extends CustomPainter {
  _OverPainter(this.c, {required this.arrow, required this.w});
  final Color c;
  final bool arrow;
  final double w;

  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round;
    final y = s.height * 0.6;
    canvas.drawLine(Offset(0, y), Offset(s.width, y), p);
    if (arrow) {
      canvas.drawLine(Offset(s.width, y), Offset(s.width - s.height * 0.6, y - s.height * 0.45), p);
      canvas.drawLine(Offset(s.width, y), Offset(s.width - s.height * 0.6, y + s.height * 0.35), p);
    }
  }

  @override
  bool shouldRepaint(_OverPainter o) => o.c != c || o.arrow != arrow;
}
