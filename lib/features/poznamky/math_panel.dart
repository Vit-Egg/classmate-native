import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';

import '../../theme/cm_theme.dart';

/// Položka panelu: náhled vzorce a šablona LaTeXu. Znak „§“ označuje, kam se po vložení dá kurzor
/// (označený text se do toho místa vloží).
typedef MathItem = (String preview, String tpl);

const mathCaret = '§';

const mathGroups = <(String, List<MathItem>)>[
  (
    'Základ',
    [
      (r'\frac{a}{b}', r'\frac{§}{}'),
      (r'x^{n}', r'^{§}'),
      (r'x^{2}', r'^{2}§'),
      (r'x^{3}', r'^{3}§'),
      (r'x_{n}', r'_{§}'),
      (r'\sqrt{x}', r'\sqrt{§}'),
      (r'\sqrt[n]{x}', r'\sqrt[§]{}'),
      (r'\sqrt[3]{x}', r'\sqrt[3]{§}'),
      (r'(a)', r'\left(§\right)'),
      (r'[a]', r'\left[§\right]'),
      (r'|a|', r'\left|§\right|'),
      (r'\overline{a}', r'\overline{§}'),
    ],
  ),
  (
    'Operace a porovnání',
    [
      (r'\cdot', r'\cdot '),
      (r'\times', r'\times '),
      (r'\div', r'\div '),
      (r'\pm', r'\pm '),
      (r'\mp', r'\mp '),
      (r'\neq', r'\neq '),
      (r'\approx', r'\approx '),
      (r'\leq', r'\leq '),
      (r'\geq', r'\geq '),
      (r'<', r'< '),
      (r'>', r'> '),
      (r'\infty', r'\infty '),
      (r'\%', r'\% '),
      (r'\circ', r'^{\circ}'),
    ],
  ),
  (
    'Funkce a analýza',
    [
      (r'\sum_{i=1}^{n}', r'\sum_{i=1}^{§}'),
      (r'\prod', r'\prod_{i=1}^{§}'),
      (r'\int_{a}^{b}', r'\int_{§}^{}'),
      (r'\lim_{x\to a}', r'\lim_{x \to §}'),
      (r'\log_{a}', r'\log_{§}'),
      (r'\ln', r'\ln '),
      (r'\sin', r'\sin '),
      (r'\cos', r'\cos '),
      (r'\tan', r'\tan '),
      (r'f(x)', r'f(§)'),
      (r"f'(x)", r"f'(§)"),
      (r'\frac{dy}{dx}', r'\frac{d§}{dx}'),
      (r'\binom{n}{k}', r'\binom{§}{}'),
      (r'n!', r'!'),
    ],
  ),
  (
    'Řecká písmena',
    [
      (r'\alpha', r'\alpha '),
      (r'\beta', r'\beta '),
      (r'\gamma', r'\gamma '),
      (r'\delta', r'\delta '),
      (r'\varepsilon', r'\varepsilon '),
      (r'\theta', r'\theta '),
      (r'\lambda', r'\lambda '),
      (r'\mu', r'\mu '),
      (r'\pi', r'\pi '),
      (r'\rho', r'\rho '),
      (r'\sigma', r'\sigma '),
      (r'\varphi', r'\varphi '),
      (r'\omega', r'\omega '),
      (r'\Delta', r'\Delta '),
      (r'\Sigma', r'\Sigma '),
      (r'\Omega', r'\Omega '),
    ],
  ),
  (
    'Množiny a logika',
    [
      (r'\in', r'\in '),
      (r'\notin', r'\notin '),
      (r'\subset', r'\subset '),
      (r'\cup', r'\cup '),
      (r'\cap', r'\cap '),
      (r'\emptyset', r'\emptyset '),
      (r'\mathbb{R}', r'\mathbb{R}'),
      (r'\mathbb{N}', r'\mathbb{N}'),
      (r'\mathbb{Z}', r'\mathbb{Z}'),
      (r'\mathbb{Q}', r'\mathbb{Q}'),
      (r'\to', r'\to '),
      (r'\Rightarrow', r'\Rightarrow '),
      (r'\Leftrightarrow', r'\Leftrightarrow '),
      (r'\forall', r'\forall '),
      (r'\exists', r'\exists '),
    ],
  ),
  (
    'Geometrie',
    [
      (r'\angle', r'\angle '),
      (r'\perp', r'\perp '),
      (r'\parallel', r'\parallel '),
      (r'\triangle', r'\triangle '),
      (r'\overrightarrow{AB}', r'\overrightarrow{§}'),
      (r'\overline{AB}', r'\overline{§}'),
      (r'\cong', r'\cong '),
      (r'\sim', r'\sim '),
    ],
  ),
];

/// Panel matematického režimu: tlačítka s hotovými šablonami, nahoře náhled vzorce u kurzoru.
class MathPanel extends StatelessWidget {
  const MathPanel({super.key, required this.onInsert, required this.display, required this.onDisplay, required this.previewTex});

  final void Function(String tpl) onInsert;
  final bool display;
  final ValueChanged<bool> onDisplay;

  /// vzorec, ve kterém je kurzor (nebo null)
  final String? previewTex;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cm.c.surface.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cm.c.border),
        boxShadow: cm.shadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Matematika', style: TextStyle(fontFamily: fontDisplay, fontWeight: FontWeight.w800, fontSize: 15, color: cm.c.text)),
              const SizedBox(width: 12),
              GestureDetector(
                onTap: () => onDisplay(!display),
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(color: display ? cm.c.accentSoft : null, borderRadius: BorderRadius.circular(9), border: Border.all(color: cm.c.border)),
                    child: Text('Na samostatný řádek', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: display ? cm.c.accent : cm.c.muted)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Klepni na tlačítko a vloží se vzorec na místo kurzoru. Označený text se vloží do prvního pole. Ruční zápis: \$x^2\$.',
            style: TextStyle(fontSize: 12.5, color: cm.c.muted, height: 1.4),
          ),
          if (previewTex != null) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: cm.c.surface2, borderRadius: BorderRadius.circular(10)),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Math.tex(
                  previewTex!,
                  mathStyle: MathStyle.display,
                  textStyle: TextStyle(fontSize: 18, color: cm.c.text),
                  onErrorFallback: (_) => Text(previewTex!, style: TextStyle(color: cm.c.muted, fontFamily: 'monospace')),
                ),
              ),
            ),
          ],
          for (final g in mathGroups) ...[
            const SizedBox(height: 10),
            Text(g.$1, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: cm.c.muted)),
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [for (final it in g.$2) _MathButton(item: it, onTap: () => onInsert(it.$2))],
            ),
          ],
        ],
      ),
    );
  }
}

class _MathButton extends StatefulWidget {
  const _MathButton({required this.item, required this.onTap});
  final MathItem item;
  final VoidCallback onTap;

  @override
  State<_MathButton> createState() => _MathButtonState();
}

class _MathButtonState extends State<_MathButton> {
  bool hover = false;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => hover = true),
      onExit: (_) => setState(() => hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 42, minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: hover ? cm.c.accentSoft : cm.c.surface2,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: cm.c.border),
          ),
          child: Center(
            widthFactor: 1,
            child: Math.tex(
              widget.item.$1,
              mathStyle: MathStyle.text,
              textStyle: TextStyle(fontSize: 16, color: cm.c.text),
              onErrorFallback: (_) => Text(widget.item.$1, style: TextStyle(fontSize: 12, color: cm.c.muted)),
            ),
          ),
        ),
      ),
    );
  }
}
