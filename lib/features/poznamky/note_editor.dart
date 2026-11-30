import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart' show GoRouterHelper;

import '../../app/shell.dart';
import '../../data/notes/note_doc.dart';
import '../../data/notes/notes_store.dart';
import '../../data/subjects.dart';
import '../../theme/cm_theme.dart';
import '../../widgets/cm_widgets.dart';
import 'audio_widgets.dart';
import 'board_editor.dart';
import 'math_editor.dart';
import 'math_panel.dart';
import 'rich_controller.dart';

/// Nativní editor poznámky (NoteEditor.tsx): bloky s formátováním, Markdown zkratky, seznamy a úkoly,
/// citace, kód, čára, tabulky, obrázky, LaTeX ($…$ a $$…$$ se mimo kurzor vykreslí), zpět/znovu, automatické ukládání.
class NoteEditorPage extends ConsumerStatefulWidget {
  const NoteEditorPage({super.key, required this.id});
  final String id;

  @override
  ConsumerState<NoteEditorPage> createState() => _NoteEditorPageState();
}

class _NoteEditorPageState extends ConsumerState<NoteEditorPage> {
  late List<Block> blocks;
  final ctrls = <String, RichController>{};
  final focus = <String, FocusNode>{};

  /// stálý klíč pole pro každý blok: když se blok změní (odstavec → odrážka), pole si nechá kurzor i rozepsaný text
  final fieldKeys = <String, GlobalKey>{};

  /// poslední známý text bloku – pozná vložení víc řádků najednou (schránka)
  final lastText = <String, String>{};
  final title = TextEditingController();
  String? focused;
  Timer? _save, _snap;
  final undo = <List<Block>>[], redo = <List<Block>>[];
  bool loaded = false;

  /// Text, nebo tabule (kresby) – jako záložky na webu.
  bool boardMode = false;

  /// Matematický režim: panel se šablonami vzorců (zlomky, mocniny, odmocniny…)
  bool mathMode = false;

  /// editor vzorce, ve kterém byl naposledy kurzor, a jestli byl kurzor naposledy ve vzorci, nebo v textu
  MathFieldState? _activeMath;
  bool _lastInMath = false;
  final mathKeys = <String, GlobalKey<MathFieldState>>{};

  /// právě se nahrává zvuk
  bool recording = false;

  /// poslední blok, ve kterém byl kurzor (po klepnutí na panel pole ztratí fokus)
  String? _lastFocused;
  String? _pendingBoard;
  final _boardSave = Debouncer(const Duration(milliseconds: 600));

  /// dokument, který editor naposledy uložil – když se v úložišti objeví jiný (synchronizace), editor ho načte
  String? _lastDoc;

  /// úložiště se vezme hned na začátku: při zavření stránky (dispose) už se ref používat nesmí, a právě tehdy se ukládá poslední změna
  late final NotesStore _store = ref.read(notesProvider.notifier);

  @override
  void initState() {
    super.initState();
    final n = _store.byId(widget.id);
    blocks = n == null ? [Block(BType.paragraph)] : blocksFromJson(n.doc);
    title.text = n?.title ?? '';
    loaded = n != null;
    boardMode = n != null && n.board.isNotEmpty && blocksFromJson(n.doc).every((b) => !hasText(b.type) || b.text.isEmpty);
    _lastDoc = n == null ? null : jsonEncode(n.doc);
    undo.add(_snapshot());
  }

  @override
  void dispose() {
    _flush();
    _snap?.cancel();
    for (final c in ctrls.values) {
      c.dispose();
    }
    for (final f in focus.values) {
      f.dispose();
    }
    title.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ data

  RichController _ctrl(Block b) => ctrls.putIfAbsent(b.id, () {
    final c = RichController(runs: b.runs, baseStyle: (ctx) => _textStyle(ctx, b));
    c.addListener(() => _changed(b));
    return c;
  });

  FocusNode _focus(Block b) => focus.putIfAbsent(b.id, () {
    final f = FocusNode(onKeyEvent: (_, e) => _key(b, e));
    f.addListener(() {
      if (f.hasFocus) {
        _lastFocused = b.id;
        _lastInMath = false;
      }
      if (f.hasFocus && focused != b.id) setState(() => focused = b.id);
      if (!f.hasFocus && focused == b.id) setState(() => focused = null);
    });
    return f;
  });

  void _sync() {
    for (final b in blocks) {
      final c = ctrls[b.id];
      if (c != null && hasText(b.type)) b.runs = c.runs;
    }
  }

  List<Block> _snapshot() {
    _sync();
    return [for (final b in blocks) b.copy()];
  }

  void _changed(Block b) {
    if (!hasText(b.type)) return;
    final c = ctrls[b.id]!;
    final before = lastText[b.id] ?? '';
    lastText[b.id] = c.text;
    if (b.type != BType.code && _pastedLines(b, c, before)) return;
    if (b.type == BType.paragraph && _markdown(b, c)) return;
    _scheduleSave();
  }

  void _scheduleSave({bool snapshot = true}) {
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 600), _flush);
    if (snapshot) {
      _snap?.cancel();
      _snap = Timer(const Duration(milliseconds: 500), _pushUndo);
    }
  }

  void _pushUndo() {
    undo.add(_snapshot());
    if (undo.length > 100) undo.removeAt(0);
    redo.clear();
  }

  void _flushBoard() {
    final b = _pendingBoard;
    _pendingBoard = null;
    _boardSave.cancel();
    if (b != null) _store.saveBoard(widget.id, b);
  }

  void _flush() {
    _flushBoard();
    _save?.cancel();
    if (!loaded) return;
    _sync();
    final n = _store.byId(widget.id);
    if (n == null) return;
    final doc = docToJson(blocks);
    _lastDoc = jsonEncode(doc);
    if (_lastDoc == jsonEncode(n.doc) && title.text.trim() == n.title) return; // beze změny – nic se neukládá (a neposílá na server)
    _store.update(n.copyWith(title: title.text.trim(), doc: doc, text: docText(blocks)));
  }

  void _restore(List<Block> snap) {
    for (final c in ctrls.values) {
      c.dispose();
    }
    ctrls.clear();
    setState(() => blocks = [for (final b in snap) b.copy()]);
    _scheduleSave(snapshot: false);
  }

  void _undo() {
    _snap?.cancel();
    _pushUndoIfChanged();
    if (undo.length < 2) return;
    redo.add(undo.removeLast());
    _restore(undo.last);
  }

  void _redo() {
    if (redo.isEmpty) return;
    final s = redo.removeLast();
    undo.add(s);
    _restore(s);
  }

  void _pushUndoIfChanged() {
    final now = _snapshot();
    if (undo.isEmpty || docToJson(now).toString() != docToJson(undo.last).toString()) undo.add(now);
  }

  void _structural(VoidCallback fn) {
    _pushUndoIfChanged();
    setState(fn);
    _scheduleSave();
  }

  void _focusBlock(Block b, {int? at}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final f = focus[b.id];
      final c = ctrls[b.id];
      if (f == null) return;
      f.requestFocus();
      if (c != null) c.selection = TextSelection.collapsed(offset: (at ?? c.text.length).clamp(0, c.text.length));
    });
  }

  // ------------------------------------------------------------ klávesy a Markdown

  /// „# “, „- “, „1. “, „[] “, „> “, „```“, „---“ na začátku odstavce změní blok.
  bool _markdown(Block b, RichController c) {
    final t = c.text;
    (BType, int)? hit;
    final rules = <(String, BType, int)>[
      ('### ', BType.heading, 3),
      ('## ', BType.heading, 2),
      ('# ', BType.heading, 1),
      ('- ', BType.bullet, 0),
      ('* ', BType.bullet, 0),
      ('1. ', BType.ordered, 0),
      ('[] ', BType.task, 0),
      ('[ ] ', BType.task, 0),
      ('> ', BType.quote, 0),
      ('```', BType.code, 0),
    ];
    String? prefix;
    for (final r in rules) {
      if (t.startsWith(r.$1) && c.selection.baseOffset == r.$1.length) {
        hit = (r.$2, r.$3);
        prefix = r.$1;
        break;
      }
    }
    if (t == '---' && c.selection.baseOffset == 3) {
      _structural(() {
        final i = blocks.indexOf(b);
        b.type = BType.rule;
        b.runs = [];
        ctrls.remove(b.id)?.dispose();
        final p = Block(BType.paragraph);
        blocks.insert(i + 1, p);
        _focusBlock(p);
      });
      return true;
    }
    if (hit == null) return false;
    final pre = prefix!;
    SchedulerBinding.instance.scheduleFrame();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // text se bere až teď: mezitím mohl uživatel psát dál a ty znaky se nesmí ztratit
      if (b.type != BType.paragraph || !c.text.startsWith(pre)) return;
      final caret = (c.selection.baseOffset - pre.length).clamp(0, c.text.length - pre.length);
      final rest = c.slice(pre.length, c.text.length);
      _structural(() {
        b.type = hit!.$1;
        if (hit.$1 == BType.heading) b.level = hit.$2;
        c.setRuns(rest, caret: caret);
      });
    });
    return true;
  }

  static const _mdRules = <(String, BType, int)>[
    ('### ', BType.heading, 3),
    ('## ', BType.heading, 2),
    ('# ', BType.heading, 1),
    ('- ', BType.bullet, 0),
    ('* ', BType.bullet, 0),
    ('1. ', BType.ordered, 0),
    ('[] ', BType.task, 0),
    ('[ ] ', BType.task, 0),
    ('> ', BType.quote, 0),
  ];

  /// Vložený text s víc řádky se rozdělí na samostatné bloky (a Markdown na začátku řádků se použije),
  /// jinak by celé vložení zůstalo v jednom odstavci. Shift+Enter (jeden znak) se nedělí.
  bool _pastedLines(Block b, RichController c, String before) {
    final now = c.text;
    if (now.length - before.length < 2 || !now.contains('\n')) return false;
    var pre = 0;
    while (pre < before.length && pre < now.length && before[pre] == now[pre]) {
      pre++;
    }
    var suf = 0;
    while (suf < before.length - pre && before[before.length - 1 - suf] == now[now.length - 1 - suf]) {
      suf++;
    }
    final insEnd = now.length - suf;
    final cuts = [
      for (var i = pre; i < insEnd; i++)
        if (now[i] == '\n') i,
    ];
    if (cuts.isEmpty) return false;
    SchedulerBinding.instance.scheduleFrame();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!blocks.contains(b) || c.text != now) return;
      final pieces = <List<Run>>[];
      var from = 0;
      for (final cut in cuts) {
        pieces.add(c.slice(from, cut));
        from = cut + 1;
      }
      pieces.add(c.slice(from, now.length));
      final lastLen = now.length - from - suf;
      _structural(() {
        final i = blocks.indexOf(b);
        final keepType = isList(b.type) || b.type == BType.quote;
        final added = <Block>[];
        for (final runs in pieces.skip(1)) {
          final text = runs.map((r) => r.text).join();
          var type = keepType ? b.type : BType.paragraph;
          var level = 1;
          var body = runs;
          for (final r in _mdRules) {
            if (text.startsWith(r.$1)) {
              type = r.$2;
              level = r.$3 == 0 ? 1 : r.$3;
              final tmp = RichController(runs: runs, baseStyle: (_) => const TextStyle());
              body = tmp.slice(r.$1.length, text.length);
              tmp.dispose();
              break;
            }
          }
          added.add(Block(type, runs: body, level: level, indent: b.indent));
        }
        lastText[b.id] = pieces.first.map((r) => r.text).join();
        c.setRuns(pieces.first, caret: lastText[b.id]!.length);
        blocks.insertAll(i + 1, added);
        final last = added.last;
        _focusBlock(last, at: lastLen.clamp(0, last.text.length));
      });
    });
    return true;
  }

  KeyEventResult _key(Block b, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final c = ctrls[b.id];
    if (c == null) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final ctrl = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
    final sel = c.selection;
    final i = blocks.indexOf(b);

    if (ctrl) {
      final mark = {LogicalKeyboardKey.keyB: Mk.bold, LogicalKeyboardKey.keyI: Mk.italic, LogicalKeyboardKey.keyE: Mk.code, LogicalKeyboardKey.keyH: Mk.highlight}[k];
      if (mark != null) {
        c.toggle(mark);
        _scheduleSave();
        setState(() {});
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.keyZ) {
        shift ? _redo() : _undo();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.keyY) {
        _redo();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.keyK) {
        _link();
        return KeyEventResult.handled;
      }
    }

    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      if (shift || b.type == BType.code) return KeyEventResult.ignored; // nový řádek v bloku
      if (isList(b.type) && c.text.isEmpty) {
        _structural(() => b.indent > 0 ? b.indent-- : b.type = BType.paragraph);
        return KeyEventResult.handled;
      }
      final pos = sel.isValid ? sel.start : c.text.length;
      final after = c.slice(sel.isValid ? sel.end : pos, c.text.length);
      final before = c.slice(0, pos);
      _structural(() {
        c.setRuns(before, caret: pos);
        final nb = Block(isList(b.type) || b.type == BType.quote ? b.type : BType.paragraph, runs: after, indent: b.indent);
        blocks.insert(i + 1, nb);
        _focusBlock(nb, at: 0);
      });
      return KeyEventResult.handled;
    }

    if (k == LogicalKeyboardKey.backspace && sel.isValid && sel.isCollapsed && sel.start == 0) {
      if (b.type != BType.paragraph) {
        _structural(() {
          if (isList(b.type) && b.indent > 0) {
            b.indent--;
          } else {
            b.type = BType.paragraph;
          }
        });
        return KeyEventResult.handled;
      }
      if (i > 0 && hasText(blocks[i - 1].type)) {
        final prev = blocks[i - 1];
        final pc = _ctrl(prev);
        final at = pc.text.length;
        _structural(() {
          pc.setRuns([...pc.runs, ...c.runs], caret: at);
          blocks.removeAt(i);
          ctrls.remove(b.id)?.dispose();
          _focusBlock(prev, at: at);
        });
        return KeyEventResult.handled;
      }
      if (i > 0 && c.text.isEmpty) {
        _structural(() => blocks.removeAt(i - 1)); // smaže čáru, obrázek nebo tabulku nad prázdným řádkem
        return KeyEventResult.handled;
      }
    }

    if (k == LogicalKeyboardKey.tab && isList(b.type)) {
      _structural(() {
        if (shift) {
          if (b.indent > 0) b.indent--;
        } else if (i > 0 && isList(blocks[i - 1].type) && b.indent <= blocks[i - 1].indent) {
          b.indent++;
        }
      });
      return KeyEventResult.handled;
    }

    if (k == LogicalKeyboardKey.arrowUp && sel.isCollapsed && !c.text.substring(0, sel.start.clamp(0, c.text.length)).contains('\n')) {
      final prev = blocks.take(i).lastWhere((x) => hasText(x.type), orElse: () => b);
      if (prev != b) {
        _focusBlock(prev);
        return KeyEventResult.handled;
      }
    }
    if (k == LogicalKeyboardKey.arrowDown && sel.isCollapsed && !c.text.substring(sel.end.clamp(0, c.text.length)).contains('\n')) {
      final next = blocks.skip(i + 1).firstWhere((x) => hasText(x.type), orElse: () => b);
      if (next != b) {
        _focusBlock(next, at: 0);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  // ------------------------------------------------------------ panel nástrojů

  Block? get _cur => blocks.where((b) => b.id == focused).firstOrNull;

  void _mark(String m) {
    final b = _cur;
    if (b == null || !hasText(b.type)) return;
    ctrls[b.id]?.toggle(m);
    _scheduleSave();
    setState(() {});
  }

  void _setType(BType t, {int level = 1}) {
    final b = _cur;
    if (b == null || !hasText(b.type)) return;
    _structural(() {
      final same = b.type == t && (t != BType.heading || b.level == level);
      b.type = same ? BType.paragraph : t;
      b.level = level;
      if (!isList(b.type)) b.indent = 0;
    });
    _focusBlock(b);
  }

  void _insert(Block nb) {
    final cur = _cur;
    final i = cur == null ? blocks.length - 1 : blocks.indexOf(cur);
    _structural(() {
      blocks.insert(i + 1, nb);
      if (i + 2 >= blocks.length || !hasText(blocks[i + 2].type)) blocks.insert(i + 2, Block(BType.paragraph));
    });
  }

  Future<void> _image() async {
    final files = await FilePicker.pickFiles(type: FileType.image);
    final path = files.isEmpty ? null : files.single.path;
    if (path == null) return;
    final dir = ref.read(notesFileProvider).mediaDir();
    final ext = path.contains('.') ? path.substring(path.lastIndexOf('.')) : '.png';
    final dest = '${dir.path}${Platform.pathSeparator}${DateTime.now().microsecondsSinceEpoch}$ext';
    await File(path).copy(dest);
    _insert(Block(BType.image, src: dest));
  }

  /// Položka z matematické nabídky: vloží se do vzorce, ve kterém je kurzor; když je kurzor v textu,
  /// vznikne na jeho místě nový vzorec (text za kurzorem se přesune pod něj). [it] == null = jen nový prázdný vzorec.
  Future<void> _mathPick(MathItem? it) async {
    var f = _lastInMath && it != null ? _activeMath : null;
    if (f != null && (!f.mounted || !blocks.any((b) => mathKeys[b.id]?.currentState == f))) f = null;
    if (f == null) {
      final mb = _newMathBlock();
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      f = mathKeys[mb.id]?.currentState;
      if (f == null) return;
    }
    if (it == null) {
      f.focusEnd();
    } else if (it.kind != null) {
      f.insertStruct(it.kind!, it.init);
    } else {
      f.insertText(it.text ?? '');
    }
    _activeMath = f;
    _lastInMath = true;
  }

  /// Nový vzorec na místě kurzoru v textu.
  Block _newMathBlock() {
    final mb = Block(BType.math, src: '');
    final b = _cur ?? blocks.where((x) => x.id == _lastFocused && hasText(x.type)).firstOrNull;
    _structural(() {
      if (b == null || !blocks.contains(b)) {
        blocks.add(mb);
        blocks.add(Block(BType.paragraph));
        return;
      }
      final i = blocks.indexOf(b);
      final c = _ctrl(b);
      final text = c.text;
      final pos = c.selection.isValid ? c.selection.start.clamp(0, text.length) : text.length;
      if (text.trim().isEmpty && b.type == BType.paragraph) {
        // prázdný řádek se změní na vzorec
        blocks[i] = mb;
        ctrls.remove(b.id)?.dispose();
      } else if (pos == 0) {
        blocks.insert(i, mb);
        return;
      } else {
        final after = c.slice(pos, text.length);
        c.setRuns(c.slice(0, pos), caret: pos);
        blocks.insert(i + 1, mb);
        if (after.isNotEmpty) {
          blocks.insert(i + 2, Block(isList(b.type) || b.type == BType.quote ? b.type : BType.paragraph, runs: after, indent: b.indent));
          return;
        }
      }
      final j = blocks.indexOf(mb);
      if (j + 1 >= blocks.length || !hasText(blocks[j + 1].type)) blocks.insert(j + 1, Block(BType.paragraph));
    });
    return mb;
  }

  /// Enter ve vzorci: kurzor jde na řádek pod ním.
  void _afterMath(Block b) {
    final i = blocks.indexOf(b);
    if (i < 0) return;
    if (i + 1 < blocks.length && hasText(blocks[i + 1].type)) {
      _focusBlock(blocks[i + 1], at: 0);
    } else {
      final p = Block(BType.paragraph);
      _structural(() => blocks.insert(i + 1, p));
      _focusBlock(p);
    }
  }

  void _audioDone(String file, Duration len) {
    setState(() => recording = false);
    _insert(Block(BType.audio, src: file, alt: '🎙 Nahrávka ${fmtDur(len)}'));
  }

  Future<void> _link() async {
    final b = _cur;
    final c = b == null ? null : ctrls[b.id];
    if (c == null) return;
    final sel = c.selection;
    final field = TextEditingController(text: c.linkAt() ?? '');
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Odkaz'),
        content: TextField(
          controller: field,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'https://…'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, ''), child: const Text('Odebrat')),
          TextButton(onPressed: () => Navigator.pop(ctx, field.text), child: const Text('Uložit')),
        ],
      ),
    );
    if (url == null) return;
    c.selection = sel;
    var u = url.trim();
    if (u.isNotEmpty && !RegExp(r'^(https?:|mailto:|tel:)', caseSensitive: false).hasMatch(u)) u = u.contains('@') ? 'mailto:$u' : 'https://$u';
    if (u.isEmpty) {
      if (c.isActive(Mk.link)) c.toggle(Mk.link);
    } else {
      c.toggle(Mk.link, href: u);
    }
    _scheduleSave();
    setState(() {});
  }

  // ------------------------------------------------------------ vzhled

  TextStyle _textStyle(BuildContext ctx, Block b) {
    final cm = ctx.cm;
    final base = TextStyle(fontFamily: fontBody, fontSize: 16.5, height: 1.65, color: cm.c.text);
    return switch (b.type) {
      BType.heading => base.copyWith(
        fontFamily: fontDisplay,
        fontWeight: FontWeight.w800,
        height: 1.2,
        fontSize: [30.0, 23.0, 18.5][b.level - 1],
        letterSpacing: -0.03 * [30.0, 23.0, 18.5][b.level - 1],
      ),
      BType.quote => base.copyWith(color: cm.c.muted),
      BType.code => base.copyWith(fontFamily: 'monospace', fontSize: 14, height: 1.5),
      BType.task when b.checked => base.copyWith(color: cm.c.muted, decoration: TextDecoration.lineThrough),
      _ => base,
    };
  }

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final note = ref.watch(notesProvider).where((n) => n.id == widget.id).firstOrNull;
    if (note == null) {
      return CmPage(
        children: [
          const CmPageHead(title: 'Poznámka'),
          const CmEmpty('Tahle poznámka neexistuje.'),
          CmButton(label: '← Poznámky', onPressed: () => context.go('/poznamky')),
        ],
      );
    }
    // poznámka se změnila jinde (synchronizace s třídou) a tady se zrovna nepíše → načte se nová verze
    final docNow = jsonEncode(note.doc);
    if (_lastDoc != null && docNow != _lastDoc && !(_save?.isActive ?? false) && focused == null) {
      _lastDoc = docNow;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        for (final c in ctrls.values) {
          c.dispose();
        }
        ctrls.clear();
        setState(() {
          blocks = blocksFromJson(note.doc);
          if (title.text.trim() != note.title) title.text = note.title;
        });
      });
    }
    final subjects = ref.watch(subjectOptionsProvider);
    final cur = _cur;
    final c = cur == null ? null : ctrls[cur.id];
    for (final x in ctrls.values) {
      x
        ..highlight = const Color(0xFFF5C542).withValues(alpha: 0.55)
        ..linkColor = cm.c.accent
        ..codeBg = cm.c.surface2;
    }

    // číslování seřazených seznamů
    final numbers = <String, int>{};
    final counters = <int, int>{};
    for (final b in blocks) {
      if (b.type == BType.ordered) {
        counters.removeWhere((lvl, _) => lvl > b.indent);
        counters[b.indent] = (counters[b.indent] ?? 0) + 1;
        numbers[b.id] = counters[b.indent]!;
      } else if (!isList(b.type) || b.indent == 0 && b.type != BType.ordered) {
        if (!isList(b.type)) counters.clear();
      }
    }

    Widget tb(String label, String tip, VoidCallback? onTap, {bool on = false}) => Tooltip(
      message: tip,
      child: GestureDetector(
        onTap: onTap,
        child: MouseRegion(
          cursor: onTap == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
          child: Container(
            constraints: const BoxConstraints(minWidth: 32),
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 7),
            decoration: BoxDecoration(color: on ? cm.c.accentSoft : null, borderRadius: BorderRadius.circular(9)),
            // Center s widthFactor 1: tlačítko je široké jen podle textu (ve Wrap by se jinak roztáhlo přes celý řádek)
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: onTap == null ? cm.c.muted.withValues(alpha: 0.4) : (on ? cm.c.accent : cm.c.text)),
              ),
            ),
          ),
        ),
      ),
    );
    Widget sep() => Container(width: 1, height: 18, margin: const EdgeInsets.symmetric(horizontal: 5), color: cm.c.borderStrong);
    final txt = cur != null && hasText(cur.type);

    final toolbar = Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: cm.c.surface.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cm.c.border),
        boxShadow: cm.shadow,
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 2,
        runSpacing: 2,
        children: [
          tb('B', 'Tučně (Ctrl+B)', txt ? () => _mark(Mk.bold) : null, on: c?.isActive(Mk.bold) ?? false),
          tb('I', 'Kurzíva (Ctrl+I)', txt ? () => _mark(Mk.italic) : null, on: c?.isActive(Mk.italic) ?? false),
          tb('S', 'Přeškrtnout', txt ? () => _mark(Mk.strike) : null, on: c?.isActive(Mk.strike) ?? false),
          tb('</>', 'Kód (Ctrl+E)', txt ? () => _mark(Mk.code) : null, on: c?.isActive(Mk.code) ?? false),
          tb('▮', 'Zvýraznit (Ctrl+H)', txt ? () => _mark(Mk.highlight) : null, on: c?.isActive(Mk.highlight) ?? false),
          tb('🔗', 'Odkaz (Ctrl+K)', txt ? _link : null, on: c?.isActive(Mk.link) ?? false),
          sep(),
          for (final l in [1, 2, 3]) tb('H$l', 'Nadpis $l', txt ? () => _setType(BType.heading, level: l) : null, on: cur?.type == BType.heading && cur?.level == l),
          tb('•', 'Odrážky', txt ? () => _setType(BType.bullet) : null, on: cur?.type == BType.bullet),
          tb('1.', 'Číslovaný seznam', txt ? () => _setType(BType.ordered) : null, on: cur?.type == BType.ordered),
          tb('☑', 'Úkoly', txt ? () => _setType(BType.task) : null, on: cur?.type == BType.task),
          tb('❝', 'Citace', txt ? () => _setType(BType.quote) : null, on: cur?.type == BType.quote),
          tb('{ }', 'Blok kódu', txt ? () => _setType(BType.code) : null, on: cur?.type == BType.code),
          sep(),
          tb('―', 'Vodorovná čára', () => _insert(Block(BType.rule))),
          tb(
            '▦',
            'Tabulka',
            () => _insert(
              Block(
                BType.table,
                cells: [
                  ['', '', ''],
                  ['', '', ''],
                  ['', '', ''],
                ],
              ),
            ),
          ),
          tb('🖼', 'Obrázek', _image),
          tb('🎙', 'Nahrát zvuk', recording ? null : () => setState(() => recording = true), on: recording),
          sep(),
          tb('↶', 'Zpět (Ctrl+Z)', _undo),
          tb('↷', 'Znovu (Ctrl+Y)', _redo),
        ],
      ),
    );

    final header = Row(
      children: [
        GestureDetector(
          onTap: () => context.go('/poznamky'),
          child: Text('← Poznámky', style: TextStyle(fontSize: 13, color: cm.c.muted)),
        ),
        const SizedBox(width: 16),
        CmSeg<String>(
          value: boardMode ? 'board' : (mathMode ? 'math' : 'text'),
          options: const {'text': 'Text', 'math': 'Matematika', 'board': 'Tabule'},
          onChanged: (v) {
            _flush();
            setState(() {
              boardMode = v == 'board';
              mathMode = v == 'math';
            });
          },
        ),
        const Spacer(),
        if (subjects.isNotEmpty)
          DropdownButtonHideUnderline(
            child: DropdownButton<String?>(
              value: subjects.any((s) => s.name == note.subject) ? note.subject : null,
              hint: Text('Předmět', style: TextStyle(fontSize: 13, color: cm.c.muted)),
              style: TextStyle(fontSize: 13, color: cm.c.text, fontFamily: fontBody),
              dropdownColor: cm.c.surface,
              items: [
                const DropdownMenuItem(value: null, child: Text('Bez předmětu')),
                for (final s in subjects) DropdownMenuItem(value: s.name, child: Text(s.name)),
              ],
              onChanged: (v) => ref.read(notesProvider.notifier).update(note.copyWith(subject: () => v)),
            ),
          ),
        const SizedBox(width: 8),
        CmButton(label: note.pinned ? 'Odepnout' : 'Připnout', onPressed: () => ref.read(notesProvider.notifier).togglePin(note.id)),
      ],
    );

    if (boardMode) {
      // tabule zabírá celou výšku stránky (bez posouvání, aby se kreslení nehádalo se svislým posunem)
      final mobile = context.isMobile;
      final side = mobile ? 16.0 : (MediaQuery.sizeOf(context).width * 0.034).clamp(20.0, 64.0);
      return Padding(
        padding: EdgeInsets.fromLTRB(side, mobile ? 20 : 32, side, mobile ? 90 : 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: 14),
            Expanded(
              child: BoardEditor(
                raw: _pendingBoard ?? note.board,
                onChanged: (raw) {
                  _pendingBoard = raw;
                  _boardSave(_flushBoard);
                },
              ),
            ),
          ],
        ),
      );
    }

    return CmPage(
      children: [
        header,
        const SizedBox(height: 14),
        TextField(
          controller: title,
          onChanged: (_) => _scheduleSave(snapshot: false),
          style: TextStyle(fontFamily: fontDisplay, fontWeight: FontWeight.w800, fontSize: context.isMobile ? 32 : 40, letterSpacing: -0.045 * 40, height: 1.1, color: cm.c.text),
          cursorColor: cm.c.accent,
          maxLines: null,
          decoration: InputDecoration(
            border: InputBorder.none,
            isCollapsed: true,
            hintText: 'Bez názvu',
            hintStyle: TextStyle(color: cm.c.muted.withValues(alpha: 0.55)),
          ),
        ),
        const SizedBox(height: 16),
        toolbar,
        if (recording) ...[
          const SizedBox(height: 10),
          RecorderBar(dir: ref.read(notesFileProvider).mediaDir(), onDone: _audioDone, onCancel: () => setState(() => recording = false)),
        ],
        if (mathMode) ...[
          const SizedBox(height: 10),
          MathMenu(onPick: _mathPick, onNew: () => _mathPick(null)),
        ],
        const SizedBox(height: 14),
        for (final b in blocks)
          Padding(
            padding: EdgeInsets.only(top: b.type == BType.heading ? 14 : 4, bottom: 4),
            child: _block(context, b, numbers[b.id]),
          ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (blocks.isEmpty || !hasText(blocks.last.type) || blocks.last.text.isNotEmpty) {
              _structural(() => blocks.add(Block(BType.paragraph)));
            }
            _focusBlock(blocks.last);
          },
          child: const SizedBox(height: 160, width: double.infinity),
        ),
      ],
    );
  }

  Widget _block(BuildContext context, Block b, int? number) {
    final cm = context.cm;
    switch (b.type) {
      case BType.rule:
        return _Removable(
          onRemove: () => _structural(() => blocks.remove(b)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Divider(color: cm.c.borderStrong, height: 1),
          ),
        );
      case BType.image:
        final src = b.src ?? '';
        final img = src.startsWith('http')
            ? Image.network(src)
            : Image.file(
                File(src),
                errorBuilder: (_, _, _) => Text('Obrázek chybí', style: TextStyle(color: cm.c.muted)),
              );
        return _Removable(
          onRemove: () => _structural(() => blocks.remove(b)),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: ConstrainedBox(constraints: const BoxConstraints(maxHeight: 520), child: img),
          ),
        );
      case BType.audio:
        return _Removable(
          onRemove: () => _structural(() => blocks.remove(b)),
          child: AudioTile(
            file: File('${ref.read(notesFileProvider).mediaDir().path}${Platform.pathSeparator}${b.src ?? ''}'),
            label: b.alt ?? '🎙 Nahrávka',
            onRemove: () => _structural(() => blocks.remove(b)),
          ),
        );
      case BType.math:
        return MathField(
          key: mathKeys.putIfAbsent(b.id, GlobalKey<MathFieldState>.new),
          tex: b.src ?? '',
          onChanged: (t) {
            b.src = t;
            _scheduleSave();
          },
          onFocus: (st) {
            _activeMath = st;
            _lastInMath = true;
          },
          onEnter: () => _afterMath(b),
          onRemove: () {
            final i = blocks.indexOf(b);
            _structural(() => blocks.remove(b));
            final prev = blocks.take(i).lastWhere((x) => hasText(x.type), orElse: () => blocks.first);
            if (hasText(prev.type)) _focusBlock(prev);
          },
        );
      case BType.table:
        return _TableEditor(block: b, onChanged: () => _scheduleSave(), onStructure: (fn) => _structural(fn), onRemove: () => _structural(() => blocks.remove(b)));
      default:
        break;
    }
    final c = _ctrl(b);
    final f = _focus(b);
    final hasMath = b.type != BType.code && mathRanges(c.text).isNotEmpty;
    final style = _textStyle(context, b);
    Widget field = (hasMath && focused != b.id)
        ? GestureDetector(
            onTap: () => _focusBlock(b),
            child: MouseRegion(
              cursor: SystemMouseCursors.text,
              child: _MathView(controller: c, style: style),
            ),
          )
        : TextField(
            key: fieldKeys.putIfAbsent(b.id, GlobalKey.new),
            controller: c,
            focusNode: f,
            maxLines: null,
            style: style,
            cursorColor: cm.c.accent,
            decoration: InputDecoration(
              border: InputBorder.none,
              isCollapsed: true,
              hintText: blocks.length == 1 && b.type == BType.paragraph ? 'Začni psát… Funguje i Markdown: # nadpis, - seznam, [] úkol, ``` kód.' : null,
              hintStyle: TextStyle(color: cm.c.muted.withValues(alpha: 0.6)),
            ),
          );

    Widget? lead;
    if (b.type == BType.bullet) lead = Text(['•', '◦', '▪'][b.indent % 3], style: style);
    if (b.type == BType.ordered) lead = Text('${number ?? 1}.', style: style);
    if (b.type == BType.task) {
      lead = Padding(
        padding: const EdgeInsets.only(top: 4),
        // Align: rodičovský SizedBox(width: 26) je pevný a jinak by čtvereček roztáhl
        child: Align(
          alignment: Alignment.topLeft,
          widthFactor: 1,
          heightFactor: 1,
          child: GestureDetector(
            onTap: () => _structural(() => b.checked = !b.checked),
            child: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: b.checked ? cm.c.accent : null,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: b.checked ? cm.c.accent : cm.c.borderStrong, width: 2),
              ),
              child: b.checked ? Icon(Icons.check, size: 12, color: cm.c.accentInk) : null,
            ),
          ),
        ),
      );
    }
    if (b.type == BType.code) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: cm.c.surface,
          border: Border.all(color: cm.c.border),
          borderRadius: BorderRadius.circular(14),
        ),
        child: field,
      );
    }
    if (b.type == BType.quote) {
      return Container(
        padding: const EdgeInsets.only(left: 16),
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: cm.c.accent, width: 3)),
        ),
        child: field,
      );
    }
    if (lead != null) {
      return Padding(
        padding: EdgeInsets.only(left: 22.0 * b.indent),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 26, child: lead),
            Expanded(child: field),
          ],
        ),
      );
    }
    return field;
  }
}

/// Blok s LaTeXem mimo kurzor: text se značkami a vzorce vykreslené jako na webu (KaTeX).
class _MathView extends StatelessWidget {
  const _MathView({required this.controller, required this.style});
  final RichController controller;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final text = controller.text;
    final spans = <InlineSpan>[];
    var pos = 0;
    void plain(int from, int to) {
      if (from >= to) return;
      final sub = controller.buildTextSpan(context: context, withComposing: false);
      // projde úseky a vezme jen část [from, to)
      var p = 0;
      for (final ch in sub.children ?? const <InlineSpan>[]) {
        final t = (ch as TextSpan).text ?? '';
        final a = p, e = p + t.length;
        p = e;
        final s = from > a ? from : a, en = to < e ? to : e;
        if (s < en) spans.add(TextSpan(text: t.substring(s - a, en - a), style: ch.style));
      }
    }

    for (final m in mathRanges(text)) {
      plain(pos, m.start);
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 2, vertical: m.display ? 6 : 0),
            child: Math.tex(
              m.tex,
              mathStyle: m.display ? MathStyle.display : MathStyle.text,
              textStyle: style,
              onErrorFallback: (_) => Text(text.substring(m.start, m.end), style: style),
            ),
          ),
        ),
      );
      pos = m.end;
    }
    plain(pos, text.length);
    return SizedBox(
      width: double.infinity,
      child: Text.rich(TextSpan(style: style, children: spans)),
    );
  }
}

/// Čára nebo obrázek: po najetí / klepnutí tlačítko Odebrat.
class _Removable extends StatefulWidget {
  const _Removable({required this.child, required this.onRemove});
  final Widget child;
  final VoidCallback onRemove;

  @override
  State<_Removable> createState() => _RemovableState();
}

class _RemovableState extends State<_Removable> {
  bool show = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => show = true),
    onExit: (_) => setState(() => show = false),
    child: GestureDetector(
      onTap: () => setState(() => show = !show),
      child: Stack(
        children: [
          widget.child,
          if (show)
            Positioned(
              top: 4,
              right: 4,
              child: CmButton(label: 'Odebrat', danger: true, onPressed: widget.onRemove),
            ),
        ],
      ),
    ),
  );
}

/// Tabulka: buňky jako textová pole, nad ní ovládání řádků a sloupců.
class _TableEditor extends StatefulWidget {
  const _TableEditor({required this.block, required this.onChanged, required this.onStructure, required this.onRemove});
  final Block block;
  final VoidCallback onChanged;
  final void Function(VoidCallback) onStructure;
  final VoidCallback onRemove;

  @override
  State<_TableEditor> createState() => _TableEditorState();
}

class _TableEditorState extends State<_TableEditor> {
  final _c = <String, TextEditingController>{};
  int? fr, fc;

  TextEditingController ctl(int r, int c) => _c.putIfAbsent('$r:$c:${widget.block.cells.length}x${widget.block.cells.first.length}', () => TextEditingController(text: widget.block.cells[r][c]));

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final b = widget.block;
    final cols = b.cells.isEmpty ? 0 : b.cells.first.length;
    void struct(VoidCallback fn) => widget.onStructure(() {
      fn();
      for (final c in _c.values) {
        c.dispose();
      }
      _c.clear();
    });
    Widget btn(String l, VoidCallback f) => Padding(
      padding: const EdgeInsets.only(right: 4),
      child: CmButton(label: l, onPressed: f),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (fr != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Wrap(
              runSpacing: 4,
              children: [
                btn('+ řádek', () => struct(() => b.cells.insert(fr! + 1, List.filled(cols, '')))),
                btn('+ sloupec', () => struct(() => [for (final r in b.cells) r.insert(fc! + 1, '')])),
                if (b.cells.length > 1) btn('− řádek', () => struct(() => b.cells.removeAt(fr!))),
                if (cols > 1) btn('− sloupec', () => struct(() => [for (final r in b.cells) r.removeAt(fc!)])),
                btn(b.headerRow ? 'Bez záhlaví' : 'Záhlaví', () => struct(() => b.headerRow = !b.headerRow)),
                btn('Smazat tabulku', widget.onRemove),
              ],
            ),
          ),
        Table(
          border: TableBorder.all(color: cm.c.borderStrong, borderRadius: BorderRadius.circular(10)),
          children: [
            for (var r = 0; r < b.cells.length; r++)
              TableRow(
                decoration: BoxDecoration(color: r == 0 && b.headerRow ? cm.c.surface2 : null),
                children: [
                  for (var c = 0; c < cols; c++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      child: Focus(
                        onFocusChange: (on) => setState(() {
                          if (on) {
                            fr = r;
                            fc = c;
                          }
                        }),
                        child: TextField(
                          controller: ctl(r, c),
                          maxLines: null,
                          style: TextStyle(fontSize: 15.5, fontWeight: r == 0 && b.headerRow ? FontWeight.w700 : FontWeight.w400, color: cm.c.text),
                          decoration: const InputDecoration(border: InputBorder.none, isCollapsed: true),
                          onChanged: (v) {
                            b.cells[r][c] = v;
                            widget.onChanged();
                          },
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}
