import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/shell.dart';
import '../../data/notes/notes_store.dart';
import '../../theme/cm_icon.dart';
import '../../theme/cm_theme.dart';
import '../../theme/hues.dart';
import '../../util/dates.dart';
import '../../widgets/cm_widgets.dart';
import '../../widgets/items.dart';
import '../znamky/marks_widgets.dart' show CmChip, CmRows;

String _fold(String s) {
  const from = 'áčďéěíňóřšťúůýžÁČĎÉĚÍŇÓŘŠŤÚŮÝŽ', to = 'acdeeinorstuuyzACDEEINORSTUUYZ';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = from.indexOf(ch);
    b.write(i >= 0 ? to[i] : ch);
  }
  return b.toString().toLowerCase();
}

String _dateOf(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final iso = isoDate(d);
  return iso == todayIso() ? '${d.hour}:${d.minute.toString().padLeft(2, '0')}' : fmtShort(iso);
}

class PoznamkyPage extends ConsumerStatefulWidget {
  const PoznamkyPage({super.key});

  @override
  ConsumerState<PoznamkyPage> createState() => _PoznamkyPageState();
}

class _PoznamkyPageState extends ConsumerState<PoznamkyPage> {
  final q = TextEditingController();
  bool trash = false;

  @override
  void dispose() {
    q.dispose();
    super.dispose();
  }

  void _new() {
    final n = ref.read(notesProvider.notifier).create();
    context.go('/poznamky/${n.id}');
  }

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final all = ref.watch(notesProvider);
    final store = ref.read(notesProvider.notifier);

    if (trash) {
      final list = all.where((n) => n.deletedAt != null).toList()..sort((a, b) => b.deletedAt!.compareTo(a.deletedAt!));
      return CmPage(children: [
        CmPageHead(
          title: 'Koš poznámek',
          subtitle: 'Smazané poznámky se po 30 dnech smažou natrvalo, do té doby je jde obnovit.',
          actions: [CmButton(label: '← Poznámky', onPressed: () => setState(() => trash = false))],
        ),
        if (list.isEmpty)
          const CmEmpty('Koš je prázdný.')
        else
          CmRows(children: [
            for (final n in list)
              CmItem(
                leading: const SizedBox.shrink(),
                title: n.title.isEmpty ? 'Bez názvu' : n.title,
                meta: [Text('smazáno ${_dateOf(n.deletedAt!)} · zbývá ${30 - DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(n.deletedAt!)).inDays} dní', style: TextStyle(fontSize: 13, color: cm.c.muted))],
                actions: [
                  CmButton(label: 'Obnovit', primary: true, onPressed: () => store.restore(n.id)),
                  const SizedBox(width: 6),
                  CmButton(label: 'Smazat navždy', danger: true, onPressed: () => store.purge(n.id)),
                ],
              ),
          ]),
      ]);
    }

    final query = _fold(q.text.trim());
    final notes = all.where((n) => n.deletedAt == null && (query.isEmpty || _fold(n.title).contains(query) || _fold(n.text).contains(query))).toList()
      ..sort((a, b) => a.pinned != b.pinned ? (a.pinned ? -1 : 1) : b.updatedAt.compareTo(a.updatedAt));
    final inTrash = all.where((n) => n.deletedAt != null).length;

    Widget row(PNote n) {
      final snip = n.text.replaceAll('\n', ' ');
      return CmItem(
        leading: n.pinned ? CmIcon(CmIcons.pin, size: 16, color: cm.c.accent) : const SizedBox(width: 16),
        title: n.title.isEmpty ? 'Bez názvu' : n.title,
        meta: [
          if (n.subject != null) CmChip(n.subject!, hue: cm.c.hue(hueFor(n.subject!))),
          Text(_dateOf(n.updatedAt), style: TextStyle(fontSize: 13, color: cm.c.muted)),
        ],
        body: Text(snip.isEmpty ? 'Prázdná poznámka' : snip, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: cm.c.muted)),
        actions: [
          CmIconButton(icon: CmIcons.pin, tooltip: n.pinned ? 'Odepnout' : 'Připnout', onTap: () => store.togglePin(n.id)),
          CmIconButton(icon: CmIcons.trash, tooltip: 'Do koše', danger: true, onTap: () => store.trash(n.id)),
        ],
      );
    }

    return CmPage(wide: true, children: [
      CmPageHead(
        title: 'Poznámky',
        subtitle: 'Všechno ze školy na jednom místě.',
        actions: [CmButton(label: 'Nová poznámka', primary: true, onPressed: _new)],
      ),
      Row(children: [
        Expanded(
          child: SizedBox(
            height: 50,
            child: TextField(
              controller: q,
              onChanged: (_) => setState(() {}),
              style: TextStyle(fontSize: 15, color: cm.c.text),
              decoration: InputDecoration(
                hintText: 'Hledat v poznámkách…',
                filled: true,
                fillColor: cm.c.surface2,
                contentPadding: const EdgeInsets.symmetric(horizontal: 17, vertical: 15),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
              ),
            ),
          ),
        ),
        if (inTrash > 0) ...[const SizedBox(width: 12), CmButton(label: 'Koš ($inTrash)', onPressed: () => setState(() => trash = true))],
      ]),
      const SizedBox(height: 22),
      if (notes.isEmpty)
        CmEmpty(query.isEmpty ? 'Zatím žádné poznámky. Začni tlačítkem Nová poznámka.' : 'Nic takového jsem nenašel.')
      else
        CmRows(children: [
          for (final n in notes) GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => context.go('/poznamky/${n.id}'), child: MouseRegion(cursor: SystemMouseCursors.click, child: row(n))),
        ]),
    ]);
  }
}
