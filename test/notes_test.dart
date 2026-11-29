import 'package:classmate/data/notes/note_doc.dart';
import 'package:classmate/features/poznamky/rich_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ProseMirror JSON z webu → bloky → JSON (seznamy, úkoly, tabulka, značky)', () {
    final web = {
      'type': 'doc',
      'content': [
        {'type': 'heading', 'attrs': {'level': 2}, 'content': [{'type': 'text', 'text': 'Kapitola'}]},
        {
          'type': 'paragraph',
          'content': [
            {'type': 'text', 'text': 'Tučně', 'marks': [{'type': 'bold'}]},
            {'type': 'text', 'text': ' a odkaz', 'marks': [{'type': 'link', 'attrs': {'href': 'https://a.cz'}}]},
            {'type': 'hardBreak'},
            {'type': 'text', 'text': r'vzorec $x^2$'},
          ],
        },
        {
          'type': 'bulletList',
          'content': [
            {
              'type': 'listItem',
              'content': [
                {'type': 'paragraph', 'content': [{'type': 'text', 'text': 'A'}]},
                {'type': 'bulletList', 'content': [{'type': 'listItem', 'content': [{'type': 'paragraph', 'content': [{'type': 'text', 'text': 'A1'}]}]}]},
              ],
            },
            {'type': 'listItem', 'content': [{'type': 'paragraph', 'content': [{'type': 'text', 'text': 'B'}]}]},
          ],
        },
        {'type': 'taskList', 'content': [{'type': 'taskItem', 'attrs': {'checked': true}, 'content': [{'type': 'paragraph', 'content': [{'type': 'text', 'text': 'Hotovo'}]}]}]},
        {
          'type': 'table',
          'content': [
            {'type': 'tableRow', 'content': [{'type': 'tableHeader', 'content': [{'type': 'paragraph', 'content': [{'type': 'text', 'text': 'H'}]}]}]},
            {'type': 'tableRow', 'content': [{'type': 'tableCell', 'content': [{'type': 'paragraph', 'content': [{'type': 'text', 'text': 'c'}]}]}]},
          ],
        },
        {'type': 'horizontalRule'},
      ],
    };
    final blocks = blocksFromJson(web);
    expect(blocks.map((b) => b.type), [BType.heading, BType.paragraph, BType.bullet, BType.bullet, BType.bullet, BType.task, BType.table, BType.rule]);
    expect(blocks[1].text, 'Tučně a odkaz\nvzorec \$x^2\$');
    expect(blocks[1].runs.first.marks, {Mk.bold});
    expect(blocks[1].runs[1].href, 'https://a.cz');
    expect(blocks[3].indent, 1);
    expect(blocks[5].checked, true);
    expect(blocks[6].cells, [['H'], ['c']]);
    // a zpět: stejná struktura jako vstup
    final back = docToJson(blocks);
    final again = blocksFromJson(back);
    expect(again.map((b) => '${b.type}${b.indent}${b.text}'), blocks.map((b) => '${b.type}${b.indent}${b.text}'));
    expect((back['content'] as List)[2]['content'][0]['content'][1]['type'], 'bulletList');
    expect(wordCount(docText(blocks)), greaterThan(5));
    expect(mathRanges(r'a $x^2$ b $$\frac12$$').map((m) => m.display), [false, true]);
  });

  testWidgets('ovladač: psaní převezme značku, přepnutí na výběru, rozdělení', (t) async {
    final c = RichController(runs: [Run('ab', {Mk.bold}), Run('cd')], baseStyle: (_) => const TextStyle());
    c.value = const TextEditingValue(text: 'abXcd', selection: TextSelection.collapsed(offset: 3));
    expect(c.runs.first.text, 'abX');
    expect(c.runs.first.marks, {Mk.bold});
    c.selection = const TextSelection(baseOffset: 3, extentOffset: 5);
    c.toggle(Mk.italic);
    expect(c.runs.last.marks, {Mk.italic});
    expect(c.slice(1, 4).map((r) => r.text).join(), 'bXc');
  });
}
