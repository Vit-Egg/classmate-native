import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/notes/notes_store.dart';
import '../data/personal/personal_store.dart';
import '../data/settings.dart';
import '../data/subjects.dart';
import '../theme/cm_icon.dart';
import '../theme/cm_theme.dart';
import 'nav.dart';

const _from = 'áčďéěíňóřšťúůýžäöüÁČĎÉĚÍŇÓŘŠŤÚŮÝŽ';
const _to = 'acdeeinorstuuyzaouACDEEINORSTUUYZ';

/// Text pro hledání: malá písmena bez diakritiky („Čeština“ najde i „cestina“).
String fold(String s) {
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = _from.indexOf(ch);
    b.write(i >= 0 ? _to[i] : ch);
  }
  return b.toString().toLowerCase();
}

class SearchHit {
  const SearchHit({required this.title, required this.kind, required this.path, required this.icon, this.sub = ''});
  final String title;
  final String kind;
  final String path;
  final String icon;
  final String sub;
}

/// Vše, co jde najít: stránky, poznámky, předměty, úkoly, testy a události. Nejlepší shody (začátek názvu) první.
List<SearchHit> searchAll(String query, {required List<NavItem> pages, required List<PNote> notes, required List<String> subjects, required PersonalData personal}) {
  final q = fold(query.trim());
  if (q.isEmpty) return [for (final p in pages) SearchHit(title: p.label, kind: 'Stránka', path: p.path, icon: p.icon)];
  final out = <(int, SearchHit)>[];
  int? score(String title, [String body = '']) {
    final t = fold(title);
    if (t.startsWith(q)) return 0;
    if (t.contains(' $q') || t.contains(q)) return 1;
    if (body.isNotEmpty && fold(body).contains(q)) return 2;
    return null;
  }

  String snippet(String text) {
    final f = fold(text);
    final i = f.indexOf(q);
    if (i < 0) return text.length > 90 ? '${text.substring(0, 90)}…' : text;
    final a = (i - 30).clamp(0, text.length), b = (i + q.length + 60).clamp(0, text.length);
    return '${a > 0 ? '…' : ''}${text.substring(a, b).replaceAll('\n', ' ')}${b < text.length ? '…' : ''}';
  }

  for (final p in pages) {
    final s = score(p.label);
    if (s != null) out.add((s, SearchHit(title: p.label, kind: 'Stránka', path: p.path, icon: p.icon)));
  }
  for (final n in notes.where((n) => n.deletedAt == null)) {
    final title = n.title.isEmpty ? 'Bez názvu' : n.title;
    final s = score(title, n.text);
    if (s != null) out.add((s + 1, SearchHit(title: title, kind: 'Poznámka', path: '/poznamky/${n.id}', icon: CmIcons.pen, sub: s >= 2 ? snippet(n.text) : (n.subject ?? ''))));
  }
  for (final name in subjects) {
    final s = score(name);
    if (s != null) out.add((s, SearchHit(title: name, kind: 'Předmět', path: '/predmety/${Uri.encodeComponent(name)}', icon: CmIcons.book)));
  }
  for (final t in personal.tasks) {
    final s = score(t.title, t.note);
    if (s != null) out.add((s + 1, SearchHit(title: t.title, kind: t.done ? 'Úkol (hotový)' : 'Úkol', path: '/ukoly', icon: CmIcons.check, sub: [?t.subject, ?t.due].join(' · '))));
  }
  for (final t in personal.tests) {
    final s = score(t.subject, t.topic);
    if (s != null) out.add((s + 1, SearchHit(title: t.subject, kind: t.oral ? 'Zkoušení' : 'Test', path: '/testy-a-zkouseni', icon: CmIcons.exam, sub: [t.date, t.topic].where((x) => x.isNotEmpty).join(' · '))));
  }
  for (final e in personal.events) {
    final s = score(e.title, e.note);
    if (s != null) out.add((s + 1, SearchHit(title: e.title, kind: 'Událost', path: '/kalendar', icon: CmIcons.caldays, sub: e.date)));
  }
  out.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final h in out.take(40)) h.$2];
}

/// Otevře hledání (tlačítko v menu nebo Ctrl+K).
Future<void> openSearch(BuildContext context) => showDialog<void>(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => const _SearchDialog(),
    );

class _SearchDialog extends ConsumerStatefulWidget {
  const _SearchDialog();

  @override
  ConsumerState<_SearchDialog> createState() => _SearchDialogState();
}

class _SearchDialogState extends ConsumerState<_SearchDialog> {
  final _q = TextEditingController();
  int _sel = 0;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _open(SearchHit h) {
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.go(h.path);
  }

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final settings = ref.watch(settingsProvider);
    final hits = searchAll(
      _q.text,
      pages: navItems.where((i) => settings.hasFeature(i.feature)).toList(),
      notes: ref.watch(notesProvider),
      subjects: [for (final s in ref.watch(subjectOptionsProvider)) s.name],
      personal: ref.watch(personalProvider),
    );
    if (_sel >= hits.length) _sel = hits.isEmpty ? 0 : hits.length - 1;

    return Align(
      alignment: const Alignment(0, -0.55),
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 620,
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7, maxWidth: MediaQuery.sizeOf(context).width - 32),
          decoration: BoxDecoration(color: cm.c.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: cm.c.borderStrong), boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 40, offset: Offset(0, 18))]),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
              child: Row(children: [
                CmIcon(CmIcons.search, size: 17, color: cm.c.muted),
                const SizedBox(width: 10),
                Expanded(
                  child: Focus(
                    onKeyEvent: (_, e) {
                      if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
                      if (e.logicalKey == LogicalKeyboardKey.arrowDown) {
                        setState(() => _sel = (_sel + 1).clamp(0, hits.isEmpty ? 0 : hits.length - 1));
                        return KeyEventResult.handled;
                      }
                      if (e.logicalKey == LogicalKeyboardKey.arrowUp) {
                        setState(() => _sel = (_sel - 1).clamp(0, hits.isEmpty ? 0 : hits.length - 1));
                        return KeyEventResult.handled;
                      }
                      if (e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter) {
                        if (hits.isNotEmpty) _open(hits[_sel]);
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    child: TextField(
                      controller: _q,
                      autofocus: true,
                      onChanged: (_) => setState(() => _sel = 0),
                      style: TextStyle(fontSize: 16, color: cm.c.text),
                      cursorColor: cm.c.accent,
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        hintText: 'Hledat stránky, poznámky, předměty, úkoly, testy…',
                        hintStyle: TextStyle(color: cm.c.muted),
                      ),
                    ),
                  ),
                ),
                Text('Esc', style: TextStyle(fontSize: 11.5, color: cm.c.muted)),
              ]),
            ),
            Divider(height: 1, color: cm.c.border),
            Flexible(
              child: hits.isEmpty
                  ? Padding(padding: const EdgeInsets.all(28), child: Text('Nic jsem nenašel.', style: TextStyle(color: cm.c.muted)))
                  : ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.all(6),
                      itemCount: hits.length,
                      itemBuilder: (context, i) {
                        final h = hits[i];
                        final on = i == _sel;
                        return MouseRegion(
                          onEnter: (_) => setState(() => _sel = i),
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            onTap: () => _open(h),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                              decoration: BoxDecoration(color: on ? cm.c.accentSoft : null, borderRadius: BorderRadius.circular(11)),
                              child: Row(children: [
                                CmIcon(h.icon, size: 16, color: on ? cm.c.accent : cm.c.muted),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text(h.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, color: cm.c.text)),
                                    if (h.sub.isNotEmpty) Text(h.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
                                  ]),
                                ),
                                const SizedBox(width: 10),
                                Text(h.kind, style: TextStyle(fontSize: 12, color: cm.c.muted)),
                              ]),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ]),
        ),
      ),
    );
  }
}
