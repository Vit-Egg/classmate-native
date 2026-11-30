/// Dokument poznámky pro nativní editor a převod z/do ProseMirror JSON (stejné schéma jako tiptap na webu:
/// StarterKit, Highlight, TaskList, TaskItem vnořené, TableKit, NoteImage – viz lib/note-schema.ts).
/// Editor pracuje s plochým seznamem bloků (seznamy mají odsazení), JSON se z nich skládá zpět do stromu.
library;

import 'dart:math';

/// Značky v textu (názvy jako v tiptapu).
abstract final class Mk {
  static const bold = 'bold', italic = 'italic', strike = 'strike', code = 'code', highlight = 'highlight', link = 'link';
  static const all = [bold, italic, strike, code, highlight, link];
}

/// Úsek textu se značkami; [href] jen u odkazu.
class Run {
  Run(this.text, [Set<String>? marks, this.href]) : marks = marks ?? <String>{};
  String text;
  final Set<String> marks;
  String? href;

  bool sameStyle(Run o) => o.href == href && o.marks.length == marks.length && o.marks.containsAll(marks);
}

enum BType { paragraph, heading, bullet, ordered, task, quote, code, rule, image, table, audio, math }

bool isList(BType t) => t == BType.bullet || t == BType.ordered || t == BType.task;
bool hasText(BType t) => t != BType.rule && t != BType.image && t != BType.table && t != BType.audio && t != BType.math;

/// Samostatný vzorec: odstavec, který je celý $$…$$ (web ho vykreslí KaTeXem).
final _displayMath = RegExp(r'^\s*\$\$([\s\S]*?)\$\$\s*$');

/// Nahrávka se v dokumentu ukládá jako odstavec s odkazem „cmaudio:soubor“ (web ho zobrazí jako obyčejný odkaz, nic se neztratí).
const audioScheme = 'cmaudio:';

final _rnd = Random();
String _bid() => '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${_rnd.nextInt(1 << 20).toRadixString(36)}';

class Block {
  Block(this.type, {List<Run>? runs, this.level = 1, this.indent = 0, this.checked = false, this.src, this.alt, List<List<String>>? cells, this.headerRow = true, String? id})
      : runs = runs ?? [],
        cells = cells ?? [],
        id = id ?? _bid();

  final String id;
  BType type;

  /// úroveň nadpisu 1–3
  int level;

  /// odsazení položky seznamu (0 = nejvyšší úroveň)
  int indent;

  /// zaškrtnutý úkol
  bool checked;
  List<Run> runs;
  String? src;
  String? alt;

  /// tabulka: řádky × buňky (prostý text)
  List<List<String>> cells;
  bool headerRow;

  String get text => runs.map((r) => r.text).join();

  Block copy() => Block(type,
      id: id,
      runs: [for (final r in runs) Run(r.text, {...r.marks}, r.href)],
      level: level,
      indent: indent,
      checked: checked,
      src: src,
      alt: alt,
      cells: [for (final row in cells) [...row]],
      headerRow: headerRow);
}

/// Sloučí sousední úseky se stejnými značkami a vyhodí prázdné.
List<Run> normalizeRuns(List<Run> runs) {
  final out = <Run>[];
  for (final r in runs) {
    if (r.text.isEmpty) continue;
    if (out.isNotEmpty && out.last.sameStyle(r)) {
      out.last.text += r.text;
    } else {
      out.add(Run(r.text, {...r.marks}, r.href));
    }
  }
  return out;
}

// ------------------------------------------------------------ ProseMirror JSON → bloky

typedef J = Map<String, dynamic>;

List<J> _content(dynamic n) => n is Map && n['content'] is List ? (n['content'] as List).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList() : const [];

List<Run> _inline(J node) {
  final out = <Run>[];
  for (final c in _content(node)) {
    switch (c['type']) {
      case 'text':
        final marks = <String>{};
        String? href;
        for (final m in (c['marks'] as List? ?? const []).whereType<Map>()) {
          final t = m['type'] as String?;
          if (t == null || !Mk.all.contains(t)) continue;
          marks.add(t);
          if (t == Mk.link) href = (m['attrs'] is Map ? m['attrs']['href'] : null) as String?;
        }
        out.add(Run(c['text'] as String? ?? '', marks, href));
      case 'hardBreak':
        out.add(Run('\n'));
      case 'image':
        break; // obrázek uvnitř odstavce: přeskočí se (NoteImage je na webu blok)
      default:
        out.addAll(_inline(c));
    }
  }
  return normalizeRuns(out);
}

String _plain(J node) => _inline(node).map((r) => r.text).join();

List<Block> blocksFromJson(dynamic doc) {
  final out = <Block>[];
  void walk(J n, {int indent = 0}) {
    switch (n['type']) {
      case 'paragraph':
        final runs = _inline(n);
        if (runs.length == 1 && runs.first.marks.contains(Mk.link) && (runs.first.href ?? '').startsWith(audioScheme)) {
          out.add(Block(BType.audio, src: runs.first.href!.substring(audioScheme.length), alt: runs.first.text));
        } else {
          final plain = runs.map((r) => r.text).join();
          final m = _displayMath.firstMatch(plain);
          if (m != null && !m.group(1)!.contains(r'$$') && runs.every((r) => !r.marks.contains(Mk.link))) {
            out.add(Block(BType.math, src: m.group(1)!.trim()));
          } else {
            out.add(Block(BType.paragraph, runs: runs));
          }
        }
      case 'heading':
        final lvl = (n['attrs'] is Map ? n['attrs']['level'] : 1) as num? ?? 1;
        out.add(Block(BType.heading, runs: _inline(n), level: lvl.toInt().clamp(1, 3)));
      case 'bulletList' || 'orderedList' || 'taskList':
        final t = n['type'] == 'bulletList' ? BType.bullet : (n['type'] == 'orderedList' ? BType.ordered : BType.task);
        for (final item in _content(n)) {
          final checked = item['attrs'] is Map && item['attrs']['checked'] == true;
          var first = true;
          for (final c in _content(item)) {
            if (c['type'] == 'paragraph' && first) {
              out.add(Block(t, runs: _inline(c), indent: indent, checked: checked));
              first = false;
            } else if (c['type'] == 'bulletList' || c['type'] == 'orderedList' || c['type'] == 'taskList') {
              if (first) {
                out.add(Block(t, indent: indent, checked: checked));
                first = false;
              }
              walk(c, indent: indent + 1);
            } else {
              out.add(Block(t, runs: _inline(c), indent: indent, checked: checked));
              first = false;
            }
          }
          if (first) out.add(Block(t, indent: indent, checked: checked));
        }
      case 'blockquote':
        for (final c in _content(n)) {
          out.add(Block(BType.quote, runs: _inline(c)));
        }
      case 'codeBlock':
        out.add(Block(BType.code, runs: [Run(_plain(n))]));
      case 'horizontalRule':
        out.add(Block(BType.rule));
      case 'image':
        final a = n['attrs'] is Map ? (n['attrs'] as Map) : const {};
        out.add(Block(BType.image, src: a['src'] as String?, alt: a['alt'] as String?));
      case 'table':
        final rows = <List<String>>[];
        var header = false;
        for (final r in _content(n)) {
          final cells = _content(r);
          if (rows.isEmpty) header = cells.isNotEmpty && cells.every((c) => c['type'] == 'tableHeader');
          rows.add([for (final c in cells) _content(c).map(_plain).join('\n')]);
        }
        final w = rows.fold(0, (m, r) => max(m, r.length));
        out.add(Block(BType.table, cells: [for (final r in rows) [...r, ...List.filled(w - r.length, '')]], headerRow: header));
      default:
        if (_content(n).isNotEmpty) out.add(Block(BType.paragraph, runs: _inline(n)));
    }
  }

  if (doc is Map) {
    for (final n in _content(doc)) {
      walk(n);
    }
  }
  if (out.isEmpty) out.add(Block(BType.paragraph));
  return out;
}

// ------------------------------------------------------------ bloky → ProseMirror JSON

List<J> _runsJson(List<Run> runs) {
  final out = <J>[];
  for (final r in normalizeRuns(runs)) {
    final parts = r.text.split('\n');
    for (var i = 0; i < parts.length; i++) {
      if (i > 0) out.add({'type': 'hardBreak'});
      if (parts[i].isEmpty) continue;
      final marks = [
        for (final m in Mk.all)
          if (r.marks.contains(m)) m == Mk.link ? {'type': 'link', 'attrs': {'href': r.href ?? '', 'target': '_blank', 'rel': 'noopener noreferrer nofollow'}} : {'type': m},
      ];
      out.add({'type': 'text', 'text': parts[i], if (marks.isNotEmpty) 'marks': marks});
    }
  }
  return out;
}

J _para(List<Run> runs) {
  final c = _runsJson(runs);
  return {'type': 'paragraph', if (c.isNotEmpty) 'content': c};
}

J docToJson(List<Block> blocks) {
  final content = <J>[];
  var i = 0;

  // seznam od pozice i s odsazením `indent` (stejný druh), vrátí uzel a posune i
  J list(int indent, BType t) {
    final items = <J>[];
    while (i < blocks.length && isList(blocks[i].type) && blocks[i].indent == indent && blocks[i].type == t) {
      final b = blocks[i++];
      final itemContent = <J>[_para(b.runs)];
      while (i < blocks.length && isList(blocks[i].type) && blocks[i].indent > indent) {
        itemContent.add(list(blocks[i].indent, blocks[i].type));
      }
      items.add({
        'type': t == BType.task ? 'taskItem' : 'listItem',
        if (t == BType.task) 'attrs': {'checked': b.checked},
        'content': itemContent,
      });
    }
    return {'type': t == BType.bullet ? 'bulletList' : (t == BType.ordered ? 'orderedList' : 'taskList'), if (t == BType.ordered) 'attrs': {'start': 1}, 'content': items};
  }

  while (i < blocks.length) {
    final b = blocks[i];
    if (isList(b.type)) {
      // osiřelé odsazení na začátku seznamu se srovná na 0
      b.indent = 0;
      content.add(list(0, b.type));
      continue;
    }
    i++;
    switch (b.type) {
      case BType.paragraph:
        content.add(_para(b.runs));
      case BType.heading:
        final c = _runsJson(b.runs);
        content.add({'type': 'heading', 'attrs': {'level': b.level}, if (c.isNotEmpty) 'content': c});
      case BType.quote:
        final quote = <J>[_para(b.runs)];
        while (i < blocks.length && blocks[i].type == BType.quote) {
          quote.add(_para(blocks[i++].runs));
        }
        content.add({'type': 'blockquote', 'content': quote});
      case BType.code:
        content.add({'type': 'codeBlock', 'attrs': {'language': null}, if (b.text.isNotEmpty) 'content': [{'type': 'text', 'text': b.text}]});
      case BType.rule:
        content.add({'type': 'horizontalRule'});
      case BType.image:
        content.add({'type': 'image', 'attrs': {'src': b.src, 'alt': b.alt, 'title': null}});
      case BType.math:
        content.add(_para([Run('\$\$${b.src ?? ''}\$\$')]));
      case BType.audio:
        content.add(_para([Run(b.alt ?? '🎙 Nahrávka', {Mk.link}, '$audioScheme${b.src ?? ''}')]));
      case BType.table:
        content.add({
          'type': 'table',
          'content': [
            for (var r = 0; r < b.cells.length; r++)
              {
                'type': 'tableRow',
                'content': [
                  for (final cell in b.cells[r])
                    {
                      'type': r == 0 && b.headerRow ? 'tableHeader' : 'tableCell',
                      'attrs': {'colspan': 1, 'rowspan': 1, 'colwidth': null},
                      'content': [_para([Run(cell)])],
                    },
                ],
              },
          ],
        });
      default:
        content.add(_para(b.runs));
    }
  }
  return {'type': 'doc', 'content': content.isEmpty ? [{'type': 'paragraph'}] : content};
}

/// Prostý text (hledání, náhled, počet slov).
String docText(List<Block> blocks) => blocks
    .map((b) => switch (b.type) {
          BType.table => b.cells.map((r) => r.join(' ')).join('\n'),
          BType.rule || BType.image || BType.audio => '',
          BType.math => b.src ?? '',
          _ => b.text,
        })
    .where((s) => s.isNotEmpty)
    .join('\n');

int wordCount(String text) => RegExp(r'[\p{L}\p{N}]+', unicode: true).allMatches(text).length;

/// Úseky textu s LaTeXem: $$…$$ (samostatný) a $…$ (v řádku), jako LatexSuite na webu.
List<({int start, int end, String tex, bool display})> mathRanges(String s) {
  final out = <({int start, int end, String tex, bool display})>[];
  final re = RegExp(r'\$\$([^$]+?)\$\$|\$([^$\n]+?)\$');
  for (final m in re.allMatches(s)) {
    final display = m.group(1) != null;
    out.add((start: m.start, end: m.end, tex: (m.group(1) ?? m.group(2))!.trim(), display: display));
  }
  return out;
}
