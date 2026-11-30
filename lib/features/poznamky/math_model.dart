/// Model editoru vzorců: řádek = střídající se textová pole a struktury (zlomek, mocnina, odmocnina…),
/// každá struktura má svoje pole (řádky). Převod do LaTeXu (ukládá se jako $$…$$, web ho vykreslí KaTeXem) a zpět.
library;

import 'package:flutter/widgets.dart';

abstract class MNode {}

/// Textové pole vzorce (s vlastním ovladačem a fokusem).
class MText extends MNode {
  MText([String text = '']) : ctl = TextEditingController(text: text);
  final TextEditingController ctl;
  final FocusNode focus = FocusNode();
  bool listening = false;
  String get text => ctl.text;

  /// uvolní se až po snímku – pole může být v tu chvíli ještě vykreslené
  void dispose() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ctl.dispose();
      focus.dispose();
    });
  }
}

class MStruct extends MNode {
  MStruct(this.kind, this.slots);
  final String kind;
  final List<MRow> slots;
}

class MRow {
  MRow([List<MNode>? items]) : items = items ?? [MText()];
  final List<MNode> items;
  bool get isEmpty => items.length == 1 && items.first is MText && (items.first as MText).text.isEmpty;
}

/// Počet polí struktur.
const structSlots = <String, int>{
  'frac': 2, // čitatel, jmenovatel
  'pow': 1,
  'sub': 1,
  'sqrt': 1,
  'root': 2, // odmocnitel, základ
  'paren': 1,
  'brack': 1,
  'abs': 1,
  'over': 1,
  'vec': 1,
  'sum': 2, // dolní, horní mez
  'prod': 2,
  'int': 2,
  'lim': 1,
  'log': 1,
  'binom': 2,
};

MStruct newStruct(String kind, [List<String> init = const []]) => MStruct(kind, [
  for (var i = 0; i < structSlots[kind]!; i++) MRow([MText(i < init.length ? init[i] : '')]),
]);

/// Znaky ↔ příkazy LaTeXu (aby web vzorec vykreslil stejně).
const symTex = <String, String>{
  '·': r'\cdot',
  '×': r'\times',
  '÷': r'\div',
  '±': r'\pm',
  '∓': r'\mp',
  '≠': r'\neq',
  '≈': r'\approx',
  '≤': r'\leq',
  '≥': r'\geq',
  '∞': r'\infty',
  'α': r'\alpha',
  'β': r'\beta',
  'γ': r'\gamma',
  'δ': r'\delta',
  'ε': r'\varepsilon',
  'θ': r'\theta',
  'λ': r'\lambda',
  'μ': r'\mu',
  'π': r'\pi',
  'ρ': r'\rho',
  'σ': r'\sigma',
  'φ': r'\varphi',
  'ω': r'\omega',
  'Δ': r'\Delta',
  'Σ': r'\Sigma',
  'Ω': r'\Omega',
  '∈': r'\in',
  '∉': r'\notin',
  '⊂': r'\subset',
  '∪': r'\cup',
  '∩': r'\cap',
  '∅': r'\emptyset',
  'ℝ': r'\mathbb{R}',
  'ℕ': r'\mathbb{N}',
  'ℤ': r'\mathbb{Z}',
  'ℚ': r'\mathbb{Q}',
  '→': r'\to',
  '⇒': r'\Rightarrow',
  '⇔': r'\Leftrightarrow',
  '∀': r'\forall',
  '∃': r'\exists',
  '∠': r'\angle',
  '⊥': r'\perp',
  '∥': r'\parallel',
  '△': r'\triangle',
  '≅': r'\cong',
  '∼': r'\sim',
  '∘': r'\circ',
  '°': r'^{\circ}',
  '%': r'\%',
  '{': r'\{',
  '}': r'\}',
  '#': r'\#',
  '&': r'\&',
};

const funcTex = <String, String>{
  'sin': r'\sin',
  'cos': r'\cos',
  'tan': r'\tan',
  'cot': r'\cot',
  'tg': r'\operatorname{tg}',
  'cotg': r'\operatorname{cotg}',
  'ln': r'\ln',
  'log': r'\log',
  'max': r'\max',
  'min': r'\min',
};

final _letter = RegExp(r'[A-Za-z]');

// ------------------------------------------------------------ do LaTeXu

String textTex(String t) {
  final b = StringBuffer();
  var i = 0;
  while (i < t.length) {
    // funkce (sin, cos, tg…) jako samostatné slovo
    String? fn;
    if (i == 0 || !_letter.hasMatch(t[i - 1])) {
      for (final w in funcTex.keys) {
        if (t.startsWith(w, i) && (i + w.length >= t.length || !_letter.hasMatch(t[i + w.length]))) {
          if (fn == null || w.length > fn.length) fn = w;
        }
      }
    }
    if (fn != null) {
      b.write('${funcTex[fn]} ');
      i += fn.length;
      continue;
    }
    final ch = t[i];
    if (ch == '\\') {
      // ručně napsaný příkaz LaTeXu se nechá být
      b.write(ch);
      i++;
      continue;
    }
    final s = symTex[ch];
    if (s != null) {
      b.write(s.startsWith(r'\') && !s.endsWith('}') ? '$s ' : s);
    } else {
      b.write(ch);
    }
    i++;
  }
  return b.toString();
}

String rowTex(MRow r) {
  final b = StringBuffer();
  for (final n in r.items) {
    if (n is MText) {
      b.write(textTex(n.text));
    } else {
      final s = n as MStruct;
      // mocnina/index bez základu potřebuje prázdnou skupinu
      if ((s.kind == 'pow' || s.kind == 'sub') && b.toString().trim().isEmpty) b.write('{}');
      b.write(structTex(s));
    }
  }
  return b.toString();
}

String structTex(MStruct s) {
  String a(int i) => rowTex(s.slots[i]);
  return switch (s.kind) {
    'frac' => '\\frac{${a(0)}}{${a(1)}}',
    'pow' => '^{${a(0)}}',
    'sub' => '_{${a(0)}}',
    'sqrt' => '\\sqrt{${a(0)}}',
    'root' => '\\sqrt[${a(0)}]{${a(1)}}',
    'paren' => '\\left(${a(0)}\\right)',
    'brack' => '\\left[${a(0)}\\right]',
    'abs' => '\\left|${a(0)}\\right|',
    'over' => '\\overline{${a(0)}}',
    'vec' => '\\overrightarrow{${a(0)}}',
    'sum' => '\\sum_{${a(0)}}^{${a(1)}}',
    'prod' => '\\prod_{${a(0)}}^{${a(1)}}',
    'int' => '\\int_{${a(0)}}^{${a(1)}}',
    'lim' => '\\lim_{${a(0)}}',
    'log' => '\\log_{${a(0)}}',
    'binom' => '\\binom{${a(0)}}{${a(1)}}',
    _ => '',
  };
}

// ------------------------------------------------------------ z LaTeXu

class _P {
  _P(this.s);
  final String s;
  int i = 0;
  bool get end => i >= s.length;
  String get c => s[i];
  void spaces() {
    while (!end && c == ' ') {
      i++;
    }
  }
}

final _texSym = {for (final e in symTex.entries) if (e.value.startsWith(r'\') && !e.value.contains('{')) e.value.substring(1): e.key};
final _texFunc = {for (final e in funcTex.entries) if (!e.value.contains('{')) e.value.substring(1): e.key};
const _bb = {'R': 'ℝ', 'N': 'ℕ', 'Z': 'ℤ', 'Q': 'ℚ', 'C': 'ℂ'};

MRow parseTex(String tex) {
  final r = _row(_P(tex), null);
  normalize(r);
  return r;
}

String rowPlain(MRow r) => r.items.map((n) => n is MText ? n.text : '').join();

MRow _row(_P p, String? stop) {
  final items = <MNode>[];
  void text(String t) {
    if (t.isEmpty) return;
    if (items.isNotEmpty && items.last is MText) {
      final l = items.last as MText;
      l.ctl.text = l.text + t;
    } else {
      items.add(MText(t));
    }
  }

  void addAll(MRow r) {
    for (final n in r.items) {
      n is MText ? text(n.text) : items.add(n);
    }
  }

  while (!p.end) {
    if (stop != null && p.s.startsWith(stop, p.i)) {
      p.i += stop.length;
      break;
    }
    final ch = p.c;
    if (ch == '{') {
      p.i++;
      addAll(_row(p, '}'));
      continue;
    }
    if (ch == '^' || ch == '_') {
      p.i++;
      final g = _group(p);
      if (ch == '^' && rowPlain(g) == '∘' && g.items.length == 1) {
        text('°');
      } else {
        items.add(MStruct(ch == '^' ? 'pow' : 'sub', [g]));
      }
      continue;
    }
    if (ch == '\\') {
      p.i++;
      if (p.end) break;
      var name = p.c;
      if (_letter.hasMatch(name)) {
        final st = p.i;
        while (!p.end && _letter.hasMatch(p.c)) {
          p.i++;
        }
        name = p.s.substring(st, p.i);
      } else {
        p.i++;
      }
      switch (name) {
        case 'frac' || 'dfrac' || 'tfrac':
          items.add(MStruct('frac', [_group(p), _group(p)]));
        case 'binom':
          items.add(MStruct('binom', [_group(p), _group(p)]));
        case 'sqrt':
          p.spaces();
          if (!p.end && p.c == '[') {
            p.i++;
            final idx = _row(p, ']');
            items.add(MStruct('root', [idx, _group(p)]));
          } else {
            items.add(MStruct('sqrt', [_group(p)]));
          }
        case 'left':
          final d = _delim(p);
          final body = _row(p, r'\right');
          _delim(p);
          items.add(MStruct(d == '[' ? 'brack' : (d == '|' ? 'abs' : 'paren'), [body]));
        case 'right':
          _delim(p);
        case 'overline' || 'bar':
          items.add(MStruct('over', [_group(p)]));
        case 'overrightarrow' || 'vec':
          items.add(MStruct('vec', [_group(p)]));
        case 'sum' || 'prod' || 'int':
          MRow? lo, hi;
          for (var k = 0; k < 2; k++) {
            p.spaces();
            if (!p.end && p.c == '_') {
              p.i++;
              lo = _group(p);
            } else if (!p.end && p.c == '^') {
              p.i++;
              hi = _group(p);
            }
          }
          items.add(MStruct(name, [lo ?? MRow(), hi ?? MRow()]));
        case 'lim' || 'log':
          p.spaces();
          if (!p.end && p.c == '_') {
            p.i++;
            items.add(MStruct(name, [_group(p)]));
          } else {
            text(name);
          }
        case 'operatorname' || 'text' || 'mathrm' || 'textrm':
          text(rowPlain(_group(p)));
        case 'mathbb':
          final g = rowPlain(_group(p));
          text(_bb[g] ?? g);
        case ',' || ';' || ':' || '!' || ' ' || 'quad' || 'qquad':
          text(' ');
        case '%' || '{' || '}' || '#' || '&' || r'$' || '_':
          text(name);
        default:
          final sym = _texSym[name] ?? _texFunc[name];
          text(sym ?? '\\$name');
      }
      continue;
    }
    text(ch);
    p.i++;
  }
  return MRow(items.isEmpty ? null : items);
}

MRow _group(_P p) {
  p.spaces();
  if (p.end) return MRow();
  if (p.c == '{') {
    p.i++;
    return _row(p, '}');
  }
  if (p.c == '\\') {
    final st = p.i;
    p.i++;
    if (!p.end && _letter.hasMatch(p.c)) {
      while (!p.end && _letter.hasMatch(p.c)) {
        p.i++;
      }
    } else if (!p.end) {
      p.i++;
    }
    return _row(_P(p.s.substring(st, p.i)), null);
  }
  final ch = p.c;
  p.i++;
  return MRow([MText(ch)]);
}

String _delim(_P p) {
  p.spaces();
  if (p.end) return '';
  if (p.s.startsWith(r'\{', p.i) || p.s.startsWith(r'\}', p.i)) {
    p.i += 2;
    return '{';
  }
  if (p.s.startsWith(r'\vert', p.i)) {
    p.i += 5;
    return '|';
  }
  final ch = p.c;
  p.i++;
  return ch;
}

/// Srovná řádek: textová pole se střídají se strukturami (na začátku, mezi a na konci je vždy textové pole).
void normalize(MRow r) {
  final out = <MNode>[];
  for (final n in r.items) {
    if (n is MText) {
      if (out.isNotEmpty && out.last is MText) {
        final l = out.last as MText;
        l.ctl.text = l.text + n.text;
        n.dispose();
      } else {
        out.add(n);
      }
    } else {
      for (final s in (n as MStruct).slots) {
        normalize(s);
      }
      if (out.isEmpty || out.last is! MText) out.add(MText());
      out.add(n);
    }
  }
  if (out.isEmpty || out.last is! MText) out.add(MText());
  r.items
    ..clear()
    ..addAll(out);
}

/// Projde textová pole zleva doprava (pořadí pro šipky).
void walkTexts(MRow r, void Function(MText t, MRow row, int idx) f) {
  for (var i = 0; i < r.items.length; i++) {
    final n = r.items[i];
    if (n is MText) {
      f(n, r, i);
    } else {
      for (final s in (n as MStruct).slots) {
        walkTexts(s, f);
      }
    }
  }
}

void disposeRow(MRow r) {
  for (final n in r.items) {
    if (n is MText) {
      n.dispose();
    } else {
      for (final s in (n as MStruct).slots) {
        disposeRow(s);
      }
    }
  }
}
