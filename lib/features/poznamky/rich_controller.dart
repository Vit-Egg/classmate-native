import 'package:flutter/material.dart';

import '../../data/notes/note_doc.dart';

/// Styl jednoho znaku (sada značek + adresa odkazu). Instance se sdílejí, porovnává se obsah.
@immutable
class CharStyle {
  const CharStyle([this.marks = const {}, this.href]);
  final Set<String> marks;
  final String? href;
  static const plain = CharStyle();

  bool same(CharStyle o) => o.href == href && o.marks.length == marks.length && o.marks.containsAll(marks);
  CharStyle toggled(String m, {String? link}) {
    final next = {...marks};
    if (!next.remove(m)) next.add(m);
    return CharStyle(next, m == Mk.link ? (next.contains(Mk.link) ? link : null) : href);
  }
}

/// Textový ovladač s formátováním: drží styl ke každému znaku, při psaní ho posouvá
/// (nový text převezme styl znaku před kurzorem, nebo „čekající“ styl z panelu nástrojů).
class RichController extends TextEditingController {
  RichController({required List<Run> runs, required this.baseStyle}) : super(text: runs.map((r) => r.text).join()) {
    for (final r in runs) {
      final s = CharStyle({...r.marks}, r.href);
      _styles.addAll(List.filled(r.text.length, s));
    }
  }

  TextStyle Function(BuildContext) baseStyle;
  final List<CharStyle> _styles = [];

  /// styl pro další napsaný znak, když je kurzor bez výběru (Ctrl+B bez výběru apod.)
  CharStyle? pending;

  /// barvy pro zvýraznění a odkaz (nastaví editor podle motivu)
  Color highlight = const Color(0x8CF5C542);
  Color linkColor = const Color(0xFF0E7C56);
  Color codeBg = const Color(0x14000000);

  @override
  set value(TextEditingValue v) {
    final old = text;
    final now = v.text;
    if (old != now) _applyDiff(old, now, v.selection);
    super.value = v;
  }

  void _applyDiff(String old, String now, TextSelection sel) {
    var p = 0;
    final maxP = old.length < now.length ? old.length : now.length;
    while (p < maxP && old.codeUnitAt(p) == now.codeUnitAt(p)) {
      p++;
    }
    var s = 0;
    while (s < old.length - p && s < now.length - p && old.codeUnitAt(old.length - 1 - s) == now.codeUnitAt(now.length - 1 - s)) {
      s++;
    }
    final removedEnd = old.length - s;
    final inserted = now.length - s - p;
    final style = pending ?? (p > 0 && p - 1 < _styles.length ? _styles[p - 1] : (_styles.isNotEmpty && removedEnd < _styles.length ? _styles[removedEnd] : CharStyle.plain));
    // kód a odkaz se za koncem nenatahují (jako v tiptapu)
    final inherit = pending ?? CharStyle(style.marks.where((m) => m != Mk.code && m != Mk.link).toSet());
    _styles.replaceRange(p.clamp(0, _styles.length), removedEnd.clamp(0, _styles.length), List.filled(inserted, inherit));
    if (_styles.length != now.length) {
      // pojistka: délky se musí shodovat
      if (_styles.length > now.length) {
        _styles.removeRange(now.length, _styles.length);
      } else {
        _styles.addAll(List.filled(now.length - _styles.length, CharStyle.plain));
      }
    }
    if (inserted > 0) pending = null;
  }

  /// Úseky pro uložení.
  List<Run> get runs {
    final out = <Run>[];
    for (var i = 0; i < text.length; i++) {
      final st = i < _styles.length ? _styles[i] : CharStyle.plain;
      if (out.isNotEmpty && out.last.href == st.href && out.last.marks.length == st.marks.length && out.last.marks.containsAll(st.marks)) {
        out.last.text += text[i];
      } else {
        out.add(Run(text[i], {...st.marks}, st.href));
      }
    }
    return out;
  }

  /// Je značka zapnutá na výběru (nebo u kurzoru)?
  bool isActive(String mark) {
    if (pending != null && selection.isCollapsed) return pending!.marks.contains(mark);
    final sel = selection;
    if (!sel.isValid || _styles.isEmpty) return false;
    if (sel.isCollapsed) {
      final i = sel.start - 1;
      return i >= 0 && i < _styles.length && _styles[i].marks.contains(mark);
    }
    for (var i = sel.start; i < sel.end && i < _styles.length; i++) {
      if (!_styles[i].marks.contains(mark)) return false;
    }
    return true;
  }

  String? linkAt() {
    final i = selection.isCollapsed ? selection.start - 1 : selection.start;
    return i >= 0 && i < _styles.length ? _styles[i].href : null;
  }

  /// Přepne značku na výběru; bez výběru nastaví styl pro další psaní.
  void toggle(String mark, {String? href}) {
    final sel = selection;
    if (!sel.isValid) return;
    if (sel.isCollapsed) {
      final base = pending ?? (sel.start > 0 && sel.start - 1 < _styles.length ? _styles[sel.start - 1] : CharStyle.plain);
      pending = base.toggled(mark, link: href);
      notifyListeners();
      return;
    }
    final on = !isActive(mark) || (mark == Mk.link && href != null);
    for (var i = sel.start; i < sel.end && i < _styles.length; i++) {
      final m = {..._styles[i].marks};
      on ? m.add(mark) : m.remove(mark);
      _styles[i] = CharStyle(m, mark == Mk.link ? (on ? href : null) : _styles[i].href);
    }
    notifyListeners();
  }

  /// Nahradí celý obsah (rozdělení bloku, Markdown zkratka…).
  void setRuns(List<Run> runs, {int? caret}) {
    _styles
      ..clear()
      ..addAll([for (final r in runs) ...List.filled(r.text.length, CharStyle({...r.marks}, r.href))]);
    pending = null;
    super.value = TextEditingValue(text: runs.map((r) => r.text).join(), selection: TextSelection.collapsed(offset: caret ?? 0));
  }

  /// Úseky [od, do) – pro rozdělení bloku.
  List<Run> slice(int from, int to) {
    final all = runs;
    final out = <Run>[];
    var pos = 0;
    for (final r in all) {
      final a = pos, b = pos + r.text.length;
      pos = b;
      final s = from > a ? from : a, e = to < b ? to : b;
      if (s < e) out.add(Run(r.text.substring(s - a, e - a), {...r.marks}, r.href));
    }
    return out;
  }

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final base = baseStyle(context);
    final children = <TextSpan>[];
    final comp = value.composing;
    var i = 0;
    while (i < text.length) {
      final st = i < _styles.length ? _styles[i] : CharStyle.plain;
      var j = i + 1;
      while (j < text.length && (j < _styles.length ? _styles[j] : CharStyle.plain).same(st) && !(withComposing && comp.isValid && (j == comp.start || j == comp.end))) {
        j++;
      }
      var ts = styleFor(st, base);
      if (withComposing && comp.isValid && i >= comp.start && j <= comp.end) ts = ts.copyWith(decoration: TextDecoration.underline);
      children.add(TextSpan(text: text.substring(i, j), style: ts));
      i = j;
    }
    return TextSpan(style: base, children: children);
  }

  TextStyle styleFor(CharStyle st, TextStyle base) {
    var ts = base;
    final m = st.marks;
    if (m.contains(Mk.bold)) ts = ts.copyWith(fontWeight: FontWeight.w700);
    if (m.contains(Mk.italic)) ts = ts.copyWith(fontStyle: FontStyle.italic);
    final deco = <TextDecoration>[if (m.contains(Mk.strike)) TextDecoration.lineThrough, if (m.contains(Mk.link)) TextDecoration.underline];
    if (deco.isNotEmpty) ts = ts.copyWith(decoration: TextDecoration.combine(deco));
    if (m.contains(Mk.code)) ts = ts.copyWith(fontFamily: 'monospace', fontSize: (base.fontSize ?? 16) * 0.88, backgroundColor: codeBg);
    if (m.contains(Mk.highlight)) ts = ts.copyWith(backgroundColor: highlight);
    if (m.contains(Mk.link)) ts = ts.copyWith(color: linkColor);
    return ts;
  }
}
