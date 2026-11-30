import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';

import '../../theme/cm_theme.dart';

/// Položka nabídky: buď struktura s poli ([kind] a předvyplněná pole [init]), nebo text/znak [text].
class MathItem {
  const MathItem(this.tip, this.preview, {this.kind, this.init = const [], this.text});
  final String tip;

  /// náhled v nabídce (LaTeX)
  final String preview;
  final String? kind;
  final List<String> init;
  final String? text;
}

final mathCategories = <(String, List<MathItem>)>[
  (
    'Základ',
    [
      MathItem('Zlomek', r'\frac{a}{b}', kind: 'frac'),
      MathItem('Mocnina', r'x^{n}', kind: 'pow'),
      MathItem('Na druhou', r'x^{2}', kind: 'pow', init: ['2']),
      MathItem('Na třetí', r'x^{3}', kind: 'pow', init: ['3']),
      MathItem('Index', r'x_{n}', kind: 'sub'),
      MathItem('Odmocnina', r'\sqrt{x}', kind: 'sqrt'),
      MathItem('Třetí odmocnina', r'\sqrt[3]{x}', kind: 'root', init: ['3']),
      MathItem('n-tá odmocnina', r'\sqrt[n]{x}', kind: 'root'),
      MathItem('Závorky', r'(x)', kind: 'paren'),
      MathItem('Hranaté závorky', r'[x]', kind: 'brack'),
      MathItem('Absolutní hodnota', r'|x|', kind: 'abs'),
      MathItem('Periodické číslo / pruh', r'\overline{x}', kind: 'over'),
    ],
  ),
  (
    'Operace',
    [
      MathItem('Krát (tečka)', r'\cdot', text: '·'),
      MathItem('Krát', r'\times', text: '×'),
      MathItem('Děleno', r'\div', text: '÷'),
      MathItem('Plus minus', r'\pm', text: '±'),
      MathItem('Minus plus', r'\mp', text: '∓'),
      MathItem('Nerovná se', r'\neq', text: '≠'),
      MathItem('Přibližně', r'\approx', text: '≈'),
      MathItem('Menší nebo rovno', r'\leq', text: '≤'),
      MathItem('Větší nebo rovno', r'\geq', text: '≥'),
      MathItem('Nekonečno', r'\infty', text: '∞'),
      MathItem('Procenta', r'\%', text: '%'),
      MathItem('Stupně', r'^{\circ}', text: '°'),
    ],
  ),
  (
    'Funkce',
    [
      MathItem('Sinus', r'\sin', text: 'sin '),
      MathItem('Kosinus', r'\cos', text: 'cos '),
      MathItem('Tangens', r'\operatorname{tg}', text: 'tg '),
      MathItem('Kotangens', r'\operatorname{cotg}', text: 'cotg '),
      MathItem('Přirozený logaritmus', r'\ln', text: 'ln '),
      MathItem('Logaritmus o základu', r'\log_{a}', kind: 'log'),
      MathItem('Limita', r'\lim_{x\to a}', kind: 'lim', init: ['x→']),
      MathItem('Součet', r'\sum_{i=1}^{n}', kind: 'sum', init: ['i=1', 'n']),
      MathItem('Součin', r'\prod_{i=1}^{n}', kind: 'prod', init: ['i=1', 'n']),
      MathItem('Integrál', r'\int_{a}^{b}', kind: 'int'),
      MathItem('Kombinační číslo', r'\binom{n}{k}', kind: 'binom'),
      MathItem('Faktoriál', r'n!', text: '!'),
    ],
  ),
  (
    'Řecká písmena',
    [
      for (final g in [
        ('alfa', r'\alpha', 'α'),
        ('beta', r'\beta', 'β'),
        ('gama', r'\gamma', 'γ'),
        ('delta', r'\delta', 'δ'),
        ('epsilon', r'\varepsilon', 'ε'),
        ('théta', r'\theta', 'θ'),
        ('lambda', r'\lambda', 'λ'),
        ('mí', r'\mu', 'μ'),
        ('pí', r'\pi', 'π'),
        ('ró', r'\rho', 'ρ'),
        ('sigma', r'\sigma', 'σ'),
        ('fí', r'\varphi', 'φ'),
        ('omega', r'\omega', 'ω'),
        ('Delta', r'\Delta', 'Δ'),
        ('Sigma', r'\Sigma', 'Σ'),
        ('Omega', r'\Omega', 'Ω'),
      ])
        MathItem(g.$1, g.$2, text: g.$3),
    ],
  ),
  (
    'Množiny a logika',
    [
      MathItem('Patří do', r'\in', text: '∈'),
      MathItem('Nepatří do', r'\notin', text: '∉'),
      MathItem('Podmnožina', r'\subset', text: '⊂'),
      MathItem('Sjednocení', r'\cup', text: '∪'),
      MathItem('Průnik', r'\cap', text: '∩'),
      MathItem('Prázdná množina', r'\emptyset', text: '∅'),
      MathItem('Reálná čísla', r'\mathbb{R}', text: 'ℝ'),
      MathItem('Přirozená čísla', r'\mathbb{N}', text: 'ℕ'),
      MathItem('Celá čísla', r'\mathbb{Z}', text: 'ℤ'),
      MathItem('Racionální čísla', r'\mathbb{Q}', text: 'ℚ'),
      MathItem('Šipka', r'\to', text: '→'),
      MathItem('Implikace', r'\Rightarrow', text: '⇒'),
      MathItem('Ekvivalence', r'\Leftrightarrow', text: '⇔'),
      MathItem('Pro všechna', r'\forall', text: '∀'),
      MathItem('Existuje', r'\exists', text: '∃'),
    ],
  ),
  (
    'Geometrie',
    [
      MathItem('Úhel', r'\angle', text: '∠'),
      MathItem('Stupně', r'^{\circ}', text: '°'),
      MathItem('Kolmice', r'\perp', text: '⊥'),
      MathItem('Rovnoběžky', r'\parallel', text: '∥'),
      MathItem('Trojúhelník', r'\triangle', text: '△'),
      MathItem('Shodnost', r'\cong', text: '≅'),
      MathItem('Podobnost', r'\sim', text: '∼'),
      MathItem('Úsečka', r'\overline{AB}', kind: 'over', init: ['AB']),
      MathItem('Vektor', r'\overrightarrow{AB}', kind: 'vec', init: ['AB']),
      MathItem('Pí', r'\pi', text: 'π'),
      MathItem('Odmocnina', r'\sqrt{x}', kind: 'sqrt'),
      MathItem('Na druhou', r'x^{2}', kind: 'pow', init: ['2']),
    ],
  ),
];

/// Matematický režim: kategorie jako rozbalovací nabídky; klepnutím na položku se vloží do vzorce.
class MathMenu extends StatefulWidget {
  const MathMenu({super.key, required this.onPick, required this.onNew});
  final ValueChanged<MathItem> onPick;
  final VoidCallback onNew;

  @override
  State<MathMenu> createState() => _MathMenuState();
}

class _MathMenuState extends State<MathMenu> {
  String? open;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final cat = mathCategories.where((c) => c.$1 == open).firstOrNull;
    Widget chip(String label, bool on, VoidCallback tap, {bool arrow = true}) => GestureDetector(
      onTap: tap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: on ? cm.c.accentSoft : cm.c.surface2,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: on ? cm.c.accent : cm.c.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: on ? cm.c.accent : cm.c.text)),
              if (arrow) Icon(on ? Icons.expand_less : Icons.expand_more, size: 16, color: on ? cm.c.accent : cm.c.muted),
            ],
          ),
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cm.c.surface.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cm.c.border),
        boxShadow: cm.shadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              chip('+ Nový vzorec', false, widget.onNew, arrow: false),
              for (final c in mathCategories) chip(c.$1, open == c.$1, () => setState(() => open = open == c.$1 ? null : c.$1)),
            ],
          ),
          if (cat != null) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [for (final it in cat.$2) _ItemButton(item: it, onTap: () => widget.onPick(it))],
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'Vzorec se vloží na místo kurzoru a do jeho polí (čitatel, jmenovatel, mocnina…) se rovnou píše. '
            'Šipkami se mezi poli přesouváš. Při psaní ve vzorci: ^ = mocnina, _ = index, / = zlomek, Enter = konec vzorce.',
            style: TextStyle(fontSize: 12, color: cm.c.muted, height: 1.4),
          ),
        ],
      ),
    );
  }
}

class _ItemButton extends StatefulWidget {
  const _ItemButton({required this.item, required this.onTap});
  final MathItem item;
  final VoidCallback onTap;

  @override
  State<_ItemButton> createState() => _ItemButtonState();
}

class _ItemButtonState extends State<_ItemButton> {
  bool hover = false;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return Tooltip(
      message: widget.item.tip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => hover = true),
        onExit: (_) => setState(() => hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            constraints: const BoxConstraints(minWidth: 46, minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: hover ? cm.c.accentSoft : cm.c.surface2,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: cm.c.border),
            ),
            child: Center(
              widthFactor: 1,
              child: Math.tex(
                widget.item.preview,
                mathStyle: MathStyle.text,
                textStyle: TextStyle(fontSize: 17, color: cm.c.text),
                onErrorFallback: (_) => Text(widget.item.tip, style: TextStyle(fontSize: 12, color: cm.c.muted)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
