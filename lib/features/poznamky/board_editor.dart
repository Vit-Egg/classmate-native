import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../data/notes/board_scene.dart';
import '../../theme/cm_theme.dart';

/// Nástroje tabule.
enum BTool { select, hand, pen, eraser, rectangle, ellipse, diamond, arrow, line, text }

/// Barvy jako v nabídce Excalidraw (tah).
const boardColors = ['#1e1e1e', '#e03131', '#2f9e44', '#1971c2', '#f08c00', '#9c36b5'];
const _widths = [1.0, 2.0, 4.0];

Color parseHex(String? s, {Color fallback = const Color(0xFF1E1E1E)}) {
  if (s == null || s == 'transparent' || !s.startsWith('#')) return fallback;
  var h = s.substring(1);
  if (h.length == 3) h = h.split('').map((c) => '$c$c').join();
  if (h.length == 6) h = 'ff$h';
  final v = int.tryParse(h, radix: 16);
  return v == null ? fallback : Color(v);
}

/// Tmavý režim jako na webu (Excalidraw: invert(93%) hue-rotate(180deg)) – kresba vypadá stejně jako v prohlížeči.
const _darkFilter = ColorFilter.matrix([
  0.4936, -1.2298, -0.1238, 0, 237, //
  -0.3664, -0.3698, -0.1238, 0, 237,
  -0.3664, -1.2298, 0.7362, 0, 237,
  0, 0, 0, 1, 0,
]);

/// Editor tabulí poznámky. [raw] je uložený tvar (viz board_scene.dart), [onChanged] dostane nový při každé změně.
class BoardEditor extends StatefulWidget {
  const BoardEditor({super.key, required this.raw, required this.onChanged, this.readOnly = false});
  final String raw;
  final ValueChanged<String> onChanged;
  final bool readOnly;

  @override
  State<BoardEditor> createState() => BoardEditorState();
}

class BoardEditorState extends State<BoardEditor> {
  late List<BoardPage> pages = parseBoards(widget.raw);
  int current = 0;
  BTool tool = BTool.pen;
  String color = boardColors.first;
  double width = 2;

  // pohled: obrazovka = scéna * zoom + pan
  Offset pan = const Offset(40, 40);
  double zoom = 1;

  final _undo = <List<Map<String, dynamic>>>[];
  final _redo = <List<Map<String, dynamic>>>[];

  // rozdělaná akce
  List<(double, double)>? _stroke;
  Map<String, dynamic>? _preview;
  Offset? _start;
  bool _panning = false;
  Offset _panStart = Offset.zero;
  double _zoomStart = 1;
  Offset _focalStart = Offset.zero;
  bool _erased = false;

  // výběr, přesun a změna velikosti
  String? _selId;
  String? _drag; // 'move' nebo 'resize'
  int _corner = 0;
  Map<String, dynamic>? _orig;
  bool _dragged = false;
  final _canvasFocus = FocusNode();

  // živá úprava textu přímo na tabuli
  String? _editId;
  bool _editNew = false;
  final _editCtl = TextEditingController();
  final _editFocus = FocusNode();

  // kurzor gumy (střed kruhu ve scéně)
  (double, double)? _eraserAt;

  double get _eraserR => (8 + width * 4) / zoom;

  @override
  void dispose() {
    _canvasFocus.dispose();
    _editFocus.dispose();
    _editCtl.dispose();
    super.dispose();
  }

  Map<String, dynamic>? get _sel => _selId == null ? null : page.live.where((e) => e['id'] == _selId).firstOrNull;

  BoardPage get page => pages[current];

  @override
  void didUpdateWidget(BoardEditor old) {
    super.didUpdateWidget(old);
    // nová verze zvenku (synchronizace) – jen když se tu zrovna nekreslí
    if (widget.raw != old.raw && widget.raw != _lastEmitted && _stroke == null && _preview == null && _editId == null && _drag == null) {
      setState(() {
        pages = parseBoards(widget.raw);
        current = current.clamp(0, pages.length - 1);
      });
    }
  }

  String? _lastEmitted;
  void _emit() {
    _lastEmitted = serializeBoards(pages);
    widget.onChanged(_lastEmitted!);
  }

  void _snapshot() {
    _undo.add([for (final e in page.elements) Map.of(e)]);
    if (_undo.length > 100) _undo.removeAt(0);
    _redo.clear();
  }

  void undo() {
    if (_undo.isEmpty) return;
    setState(() {
      _redo.add(page.elements);
      page.elements = _undo.removeLast();
    });
    _emit();
  }

  void redo() {
    if (_redo.isEmpty) return;
    setState(() {
      _undo.add(page.elements);
      page.elements = _redo.removeLast();
    });
    _emit();
  }

  (double, double) _scene(Offset p) => ((p.dx - pan.dx) / zoom, (p.dy - pan.dy) / zoom);

  // ------------------------------------------------------------ gesta

  void _onStart(ScaleStartDetails d) {
    _panning = widget.readOnly || tool == BTool.hand || d.pointerCount > 1 || d.kind == PointerDeviceKind.trackpad;
    if (_panning) {
      _panStart = pan;
      _zoomStart = zoom;
      _focalStart = d.localFocalPoint;
      return;
    }
    final s = _scene(d.localFocalPoint);
    _start = d.localFocalPoint;
    if (_editId != null) _finishEdit();
    switch (tool) {
      case BTool.select:
        _selectStart(d.localFocalPoint, s);
      case BTool.pen:
        _snapshot();
        _stroke = [s];
      case BTool.eraser:
        _snapshot();
        _erased = false;
        _eraserAt = s;
        _erase(s);
      case BTool.rectangle || BTool.ellipse || BTool.diamond || BTool.arrow || BTool.line:
        _snapshot();
      default:
        break;
    }
  }

  void _onUpdate(ScaleUpdateDetails d) {
    if (_panning || d.pointerCount > 1) {
      if (!_panning) {
        // druhý prst během kreslení: kresba se zahodí a přejde se na posun
        _cancel();
        _panning = true;
        _panStart = pan;
        _zoomStart = zoom;
        _focalStart = d.localFocalPoint;
      }
      setState(() {
        final z = (_zoomStart * d.scale).clamp(0.1, 8.0);
        // bod pod prsty zůstává pod prsty
        final sceneAtStart = (_focalStart - _panStart) / _zoomStart;
        pan = d.localFocalPoint - sceneAtStart * z;
        zoom = z;
      });
      return;
    }
    final s = _scene(d.localFocalPoint);
    switch (tool) {
      case BTool.select:
        _selectUpdate(s);
      case BTool.pen:
        final last = _stroke?.last;
        if (_stroke != null && (last == null || (last.$1 - s.$1).abs() + (last.$2 - s.$2).abs() > 0.8 / zoom)) setState(() => _stroke!.add(s));
      case BTool.eraser:
        _eraserAt = s;
        _erase(s);
      case BTool.rectangle || BTool.ellipse || BTool.diamond:
        final a = _scene(_start!);
        setState(() => _preview = newShape(tool.name, a.$1, a.$2, s.$1, s.$2, color, width));
      case BTool.arrow || BTool.line:
        final a = _scene(_start!);
        setState(() => _preview = newLinear(tool.name, a.$1, a.$2, s.$1, s.$2, color, width));
      default:
        break;
    }
  }

  void _onEnd(ScaleEndDetails d) {
    if (_panning) {
      _panning = false;
      return;
    }
    var changed = false;
    if (tool == BTool.select) {
      final moved = _drag != null && _dragged;
      if (_drag != null && !moved && _undo.isNotEmpty) _undo.removeLast();
      setState(() {
        _drag = null;
        _orig = null;
        _start = null;
      });
      if (moved) _emit();
      return;
    }
    if (tool == BTool.pen && _stroke != null) {
      final pts = _stroke!.length == 1 ? [_stroke!.first, (_stroke!.first.$1 + 0.5, _stroke!.first.$2 + 0.5)] : _stroke!;
      page.elements.add(newFreedraw(pts, color, width));
      changed = true;
    } else if (_preview != null) {
      final (_, _, w, h) = elementRect(_preview!);
      if (w + h > 3) {
        page.elements.add(_preview!);
        _selId = _preview!['id'] as String?; // po nakreslení se tvar rovnou vybere: jde přesunout i změnit velikost
        tool = BTool.select;
        changed = true;
      }
    } else if (tool == BTool.eraser) {
      changed = _erased;
    }
    if (!changed && _undo.isNotEmpty && tool != BTool.text) _undo.removeLast(); // nic se nestalo, krok zpět není potřeba
    setState(() {
      _stroke = null;
      _preview = null;
      _start = null;
    });
    if (changed) _emit();
  }

  void _cancel() {
    if (_stroke != null || _preview != null) {
      if (_undo.isNotEmpty) page.elements = _undo.removeLast();
    }
    _stroke = null;
    _preview = null;
  }

  /// Guma maže oblast (kruh), ne celou čáru: z tahu se vyřízne jen zasažený kus.
  void _erase((double, double) s) {
    final r = _eraserR;
    final add = <Map<String, dynamic>>[];
    final remove = <Map<String, dynamic>>[];
    for (final e in page.elements) {
      if (e['isDeleted'] == true || e['locked'] == true) continue;
      final t = e['type'];
      if (t == 'freedraw' || t == 'line' || t == 'arrow') {
        final res = eraseFromPolyline(e, s.$1, s.$2, r);
        if (res == null) continue;
        remove.add(e);
        add.addAll(res);
      } else if (hitElement(e, s.$1, s.$2, r * 0.7)) {
        remove.add(e); // tvary a texty nejdou řezat – zmizí celé
      }
    }
    if (remove.isEmpty) {
      setState(() {}); // jen přesun kurzoru gumy
      return;
    }
    setState(() {
      page.elements.removeWhere(remove.contains);
      page.elements.addAll(add);
      _erased = true;
      if (remove.any((e) => e['id'] == _selId)) _selId = null;
    });
  }

  void _onTapUp(TapUpDetails d) {
    if (widget.readOnly) return;
    _canvasFocus.requestFocus();
    final s = _scene(d.localPosition);
    if (_editId != null) _finishEdit();
    if (tool == BTool.text) {
      final hit = _hitText(s);
      if (hit != null) {
        _beginEdit(hit, isNew: false);
      } else {
        _snapshot();
        final e = newText(s.$1, s.$2 - 12, '', color, width == 1 ? 18 : (width == 2 ? 24 : 34));
        page.elements.add(e);
        _beginEdit(e, isNew: true);
      }
    } else if (tool == BTool.select) {
      final hit = _hitAny(s);
      if (hit != null && hit['id'] == _selId && hit['type'] == 'text') {
        _beginEdit(hit, isNew: false); // druhé klepnutí na vybraný text = úprava
      } else {
        setState(() => _selId = hit?['id'] as String?);
      }
    }
  }

  Map<String, dynamic>? _hitText((double, double) s) {
    for (final e in page.live.toList().reversed) {
      if (e['type'] != 'text') continue;
      final (x, y, w, h) = elementRect(e);
      final t = 6 / zoom;
      if (s.$1 >= x - t && s.$1 <= x + w + t && s.$2 >= y - t && s.$2 <= y + h + t) return e;
    }
    return null;
  }

  /// Nejvyšší prvek pod bodem (pro výběr).
  Map<String, dynamic>? _hitAny((double, double) s) {
    for (final e in page.live.toList().reversed) {
      if (e['locked'] == true) continue;
      final t = e['type'];
      if (t == 'freedraw' || t == 'line' || t == 'arrow') {
        if (hitElement(e, s.$1, s.$2, 8 / zoom + (((e['strokeWidth'] as num?)?.toDouble() ?? 1) * 1.5))) return e;
      } else {
        final (x, y, w, h) = elementRect(e);
        final tol = 6 / zoom;
        if (s.$1 >= x - tol && s.$1 <= x + w + tol && s.$2 >= y - tol && s.$2 <= y + h + tol) return e;
      }
    }
    return null;
  }

  // ------------------------------------------------------------ výběr: přesun a změna velikosti

  /// Rohy výběru na obrazovce: 0 vlevo nahoře, 1 vpravo nahoře, 2 vlevo dole, 3 vpravo dole.
  List<Offset> _handles(Map<String, dynamic> e) {
    Offset o(double sx, double sy) => Offset(sx * zoom + pan.dx, sy * zoom + pan.dy);
    if (_isLinear(e)) {
      final pts = elementPoints(e);
      return [o(pts.first.$1, pts.first.$2), o(pts.last.$1, pts.last.$2)]; // čára a šipka: úchyty na koncích
    }
    final (x, y, w, h) = elementRect(e);
    return [o(x, y), o(x + w, y), o(x, y + h), o(x + w, y + h)];
  }

  bool _isLinear(Map<String, dynamic> e) => (e['type'] == 'line' || e['type'] == 'arrow') && elementPoints(e).length >= 2;

  void _selectStart(Offset screen, (double, double) s) {
    final cur = _sel;
    if (cur != null) {
      final hs = _handles(cur);
      for (var i = 0; i < hs.length; i++) {
        if ((hs[i] - screen).distance < 18) {
          _snapshot();
          _drag = 'resize';
          _corner = i;
          _orig = jsonDecode(jsonEncode(cur)) as Map<String, dynamic>;
          _dragged = false;
          return;
        }
      }
    }
    final hit = _hitAny(s);
    if (hit == null) {
      // tah po prázdném místě posouvá pohled
      setState(() => _selId = null);
      _panning = true;
      _panStart = pan;
      _zoomStart = zoom;
      _focalStart = screen;
      return;
    }
    setState(() => _selId = hit['id'] as String?);
    _snapshot();
    _drag = 'move';
    _orig = jsonDecode(jsonEncode(hit)) as Map<String, dynamic>;
    _dragged = false;
  }

  void _selectUpdate((double, double) s) {
    final e = _sel, o = _orig;
    if (e == null || o == null || _drag == null) return;
    final a = _scene(_start!);
    _dragged = true;
    setState(() {
      if (_drag == 'move') {
        e['x'] = (o['x'] as num).toDouble() + s.$1 - a.$1;
        e['y'] = (o['y'] as num).toDouble() + s.$2 - a.$2;
      } else {
        _resize(e, o, s);
      }
      e['version'] = ((e['version'] as num?)?.toInt() ?? 1) + 1;
      e['updated'] = DateTime.now().millisecondsSinceEpoch;
    });
    _emit();
  }

  void _resize(Map<String, dynamic> e, Map<String, dynamic> o, (double, double) p) {
    if (_isLinear(o)) {
      // tažení konce čáry nebo šipky: druhý konec zůstává
      final abs = elementPoints(o);
      abs[_corner == 0 ? 0 : abs.length - 1] = p;
      var a = double.infinity, b = double.infinity, c = -double.infinity, d = -double.infinity;
      for (final q in abs) {
        a = min(a, q.$1);
        b = min(b, q.$2);
        c = max(c, q.$1);
        d = max(d, q.$2);
      }
      e['x'] = abs.first.$1;
      e['y'] = abs.first.$2;
      e['points'] = [
        for (final q in abs) [q.$1 - abs.first.$1, q.$2 - abs.first.$2],
      ];
      e['width'] = c - a;
      e['height'] = d - b;
      return;
    }
    final (ox, oy, ow0, oh0) = elementRect(o);
    final ow = max(ow0, 1.0), oh = max(oh0, 1.0);
    // protější roh zůstává na místě
    final left = _corner == 0 || _corner == 2, top = _corner == 0 || _corner == 1;
    final ax = left ? ox + ow0 : ox;
    final ay = top ? oy + oh0 : oy;
    if (e['type'] == 'text') {
      final sc = max((p.$1 - ax).abs() / ow, (p.$2 - ay).abs() / oh);
      final fs = (((o['fontSize'] as num?)?.toDouble() ?? 20) * sc).clamp(8.0, 400.0);
      e['fontSize'] = fs;
      final m = measureText('${e['text']}', fs, fontBody, (e['lineHeight'] as num?)?.toDouble() ?? 1.25);
      e['width'] = m.width;
      e['height'] = m.height;
      e['x'] = left ? ax - m.width : ax;
      e['y'] = top ? ay - m.height : ay;
      return;
    }
    final nx1 = min(p.$1, ax), nx2 = max(p.$1, ax), ny1 = min(p.$2, ay), ny2 = max(p.$2, ay);
    final nw = max(nx2 - nx1, 6.0), nh = max(ny2 - ny1, 6.0);
    final pts = o['points'];
    if (pts is List && pts.isNotEmpty) {
      final ox0 = (o['x'] as num).toDouble(), oy0 = (o['y'] as num).toDouble();
      final abs = [
        for (final q in pts) ((ox0 + (q[0] as num).toDouble() - ox) / ow * nw + nx1, (oy0 + (q[1] as num).toDouble() - oy) / oh * nh + ny1),
      ];
      e['x'] = abs.first.$1;
      e['y'] = abs.first.$2;
      e['points'] = [
        for (final q in abs) [q.$1 - abs.first.$1, q.$2 - abs.first.$2],
      ];
    } else {
      e['x'] = nx1;
      e['y'] = ny1;
    }
    e['width'] = nw;
    e['height'] = nh;
  }

  // ------------------------------------------------------------ živá úprava textu

  void _beginEdit(Map<String, dynamic> e, {required bool isNew}) {
    if (!isNew) _snapshot();
    _editId = e['id'] as String;
    _editNew = isNew;
    _selId = e['id'] as String;
    _editCtl.text = '${e['text'] ?? ''}';
    _editCtl.selection = TextSelection.collapsed(offset: _editCtl.text.length);
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) => _editFocus.requestFocus());
  }

  void _editChanged(String v) {
    final e = page.elements.where((x) => x['id'] == _editId).firstOrNull;
    if (e == null) return;
    final fs = (e['fontSize'] as num?)?.toDouble() ?? 20;
    final m = measureText(v, fs, fontBody, (e['lineHeight'] as num?)?.toDouble() ?? 1.25);
    setState(() {
      e['text'] = v;
      e['originalText'] = v;
      e['width'] = m.width;
      e['height'] = m.height;
      e['version'] = ((e['version'] as num?)?.toInt() ?? 1) + 1;
      e['updated'] = DateTime.now().millisecondsSinceEpoch;
    });
    _emit();
  }

  void _finishEdit() {
    final id = _editId;
    if (id == null) return;
    final e = page.elements.where((x) => x['id'] == id).firstOrNull;
    _editId = null;
    if (e != null && '${e['text']}'.trim().isEmpty) {
      page.elements.remove(e); // prázdný text se zahodí
      _selId = null;
      if (_editNew && _undo.isNotEmpty) _undo.removeLast();
      _emit();
    } else if (e != null) {
      e['text'] = '${e['text']}'.trimRight();
      e['originalText'] = e['text'];
      final m = measureText('${e['text']}', (e['fontSize'] as num?)?.toDouble() ?? 20, fontBody, (e['lineHeight'] as num?)?.toDouble() ?? 1.25);
      e['width'] = m.width;
      e['height'] = m.height;
      _emit();
    }
    if (mounted) setState(() {});
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent ev) {
    if (ev is! KeyDownEvent || _editId != null || widget.readOnly) return KeyEventResult.ignored;
    final k = ev.logicalKey;
    final sel = _sel;
    if ((k == LogicalKeyboardKey.delete || k == LogicalKeyboardKey.backspace) && sel != null) {
      _snapshot();
      setState(() {
        page.elements.remove(sel);
        _selId = null;
      });
      _emit();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape) {
      setState(() => _selId = null);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _onWheel(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    setState(() {
      final ctrl = HardwareKeyboard.instance.isControlPressed;
      if (ctrl || HardwareKeyboard.instance.isMetaPressed) {
        final z = (zoom * (e.scrollDelta.dy > 0 ? 0.9 : 1.1)).clamp(0.1, 8.0);
        final scenePt = (e.localPosition - pan) / zoom;
        pan = e.localPosition - scenePt * z;
        zoom = z;
      } else {
        pan -= HardwareKeyboard.instance.isShiftPressed ? Offset(e.scrollDelta.dy, 0) : e.scrollDelta;
      }
    });
  }

  void fitAll(Size size) {
    final live = page.live.toList();
    if (live.isEmpty) {
      setState(() {
        pan = const Offset(40, 40);
        zoom = 1;
      });
      return;
    }
    var a = double.infinity, b = double.infinity, c = -double.infinity, d = -double.infinity;
    for (final e in live) {
      final (x, y, w, h) = elementRect(e);
      a = min(a, x);
      b = min(b, y);
      c = max(c, x + w);
      d = max(d, y + h);
    }
    final z = min(2.0, min((size.width - 60) / max(c - a, 1), (size.height - 60) / max(d - b, 1))).clamp(0.1, 8.0);
    setState(() {
      zoom = z;
      pan = Offset((size.width - (c - a) * z) / 2 - a * z, (size.height - (d - b) * z) / 2 - b * z);
    });
  }

  // ------------------------------------------------------------ tabule (stránky)

  Future<void> _addPage() async {
    if (pages.length >= maxBoards) return;
    setState(() {
      pages.add(newBoardPage('$defaultBoardName ${pages.length + 1}'));
      current = pages.length - 1;
      _undo.clear();
      _redo.clear();
    });
    _emit();
  }

  Future<void> _renamePage(int i) async {
    final name = await _ask(context, 'Název tabule', pages[i].name, allowDelete: pages.length > 1);
    if (name == null) return;
    setState(() {
      if (name == _deleteMark) {
        pages.removeAt(i);
        current = current.clamp(0, pages.length - 1);
      } else if (name.trim().isNotEmpty) {
        pages[i].name = name.trim().substring(0, min(60, name.trim().length));
      }
    });
    _emit();
  }

  // ------------------------------------------------------------ vzhled

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final bg = parseHex(page.background, fallback: Colors.white);
    final canvas = LayoutBuilder(
      builder: (context, box) {
        final editing = _editId == null ? null : page.elements.where((x) => x['id'] == _editId).firstOrNull;
        final sel = widget.readOnly || _editId != null ? null : _sel;
        return ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Focus(
            focusNode: _canvasFocus,
            onKeyEvent: _onKey,
            child: Stack(children: [
          Listener(
            onPointerSignal: _onWheel,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onScaleStart: _onStart,
              onScaleUpdate: _onUpdate,
              onScaleEnd: _onEnd,
              onTapUp: _onTapUp,
              onDoubleTap: tool == BTool.hand || widget.readOnly ? () => fitAll(box.biggest) : null,
              child: MouseRegion(
                onHover: tool == BTool.eraser ? (ev) => setState(() => _eraserAt = _scene(ev.localPosition)) : null,
                onExit: (_) => tool == BTool.eraser && _eraserAt != null ? setState(() => _eraserAt = null) : null,
                cursor: widget.readOnly || tool == BTool.hand ? SystemMouseCursors.grab : (tool == BTool.text ? SystemMouseCursors.text : (tool == BTool.select ? SystemMouseCursors.basic : (tool == BTool.eraser ? SystemMouseCursors.none : SystemMouseCursors.precise))),
                child: ColorFiltered(
                  colorFilter: cm.dark ? _darkFilter : const ColorFilter.mode(Colors.transparent, BlendMode.dst),
                  child: CustomPaint(
                    size: box.biggest,
                    painter: BoardPainter(
                      elements: page.live.toList(),
                      stroke: _stroke,
                      strokeColor: color,
                      strokeWidth: width,
                      preview: _preview,
                      pan: pan,
                      zoom: zoom,
                      background: bg,
                      font: fontBody,
                      hideId: _editId,
                      selected: sel == null ? null : elementRect(sel),
                      selectedEnds: sel != null && _isLinear(sel) ? [elementPoints(sel).first, elementPoints(sel).last] : null,
                      eraser: tool == BTool.eraser ? _eraserAt : null,
                      eraserRadius: _eraserR,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (editing != null) _editor(context, editing, cm.dark),
          ]),
          ),
        );
      },
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // tabule v poznámce
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (var i = 0; i < pages.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: GestureDetector(
                    onTap: () => setState(() {
                      if (current != i) {
                        current = i;
                        _undo.clear();
                        _redo.clear();
                      }
                    }),
                    onDoubleTap: widget.readOnly ? null : () => _renamePage(i),
                    onLongPress: widget.readOnly ? null : () => _renamePage(i),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: i == current ? cm.c.accent.withValues(alpha: 0.16) : cm.c.surface,
                        border: Border.all(color: i == current ? cm.c.accent : cm.c.border),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        pages[i].name,
                        style: TextStyle(fontSize: 13, fontWeight: i == current ? FontWeight.w600 : FontWeight.w400, color: cm.c.text),
                      ),
                    ),
                  ),
                ),
              if (!widget.readOnly && pages.length < maxBoards)
                Tooltip(
                  message: 'Přidat tabuli (dvojklik na název = přejmenovat)',
                  child: IconButton(
                    onPressed: _addPage,
                    icon: Icon(Icons.add, size: 18, color: cm.c.muted),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (!widget.readOnly) _toolbar(context),
        if (!widget.readOnly) const SizedBox(height: 10),
        Expanded(
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: cm.c.border),
              borderRadius: BorderRadius.circular(15),
            ),
            child: canvas,
          ),
        ),
      ],
    );
  }

  /// Pole pro psaní přímo na tabuli: stejné písmo a velikost jako vykreslený text, takže se při psaní nic neposouvá.
  Widget _editor(BuildContext context, Map<String, dynamic> e, bool dark) {
    final fs = (e['fontSize'] as num?)?.toDouble() ?? 20;
    final x = (e['x'] as num).toDouble() * zoom + pan.dx, y = (e['y'] as num).toDouble() * zoom + pan.dy;
    var c = parseHex(e['strokeColor'] as String?);
    if (dark && '${e['strokeColor']}'.toLowerCase() == '#1e1e1e') c = const Color(0xFFE8E8E8);
    final w = ((e['width'] as num?)?.toDouble() ?? 0) * zoom + 40;
    return Positioned(
      left: x,
      top: y,
      width: max(w, 60),
      child: Focus(
        onKeyEvent: (_, ev) {
          if (ev is KeyDownEvent && ev.logicalKey == LogicalKeyboardKey.escape) {
            _finishEdit();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: TextField(
          controller: _editCtl,
          focusNode: _editFocus,
          onChanged: _editChanged,
          onTapOutside: (_) => _finishEdit(),
          maxLines: null,
          cursorColor: c,
          style: TextStyle(color: c, fontSize: fs * zoom, height: (e['lineHeight'] as num?)?.toDouble() ?? 1.25, fontFamily: fontBody),
          decoration: const InputDecoration(border: InputBorder.none, isCollapsed: true, contentPadding: EdgeInsets.zero),
        ),
      ),
    );
  }

  Widget _toolbar(BuildContext context) {
    final cm = context.cm;
    Widget toolBtn(BTool t, IconData icon, String tip) => _TBtn(icon: icon, tip: tip, active: tool == t, onTap: () => setState(() => tool = t));
    Widget sep() => Container(width: 1, height: 22, margin: const EdgeInsets.symmetric(horizontal: 6), color: cm.c.border);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: cm.c.surface,
        border: Border.all(color: cm.c.border),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 2,
        runSpacing: 4,
        children: [
          toolBtn(BTool.select, Icons.near_me_outlined, 'Výběr: přesuň čáru, tvar nebo text, táhni za rohy (u čáry za konce) a změň velikost. Delete = smazat'),
          toolBtn(BTool.hand, Icons.pan_tool_outlined, 'Posun (dvojklik = celá kresba)'),
          toolBtn(BTool.pen, Icons.edit_outlined, 'Pero'),
          toolBtn(BTool.eraser, Icons.cleaning_services_outlined, 'Guma (maže oblast; velikost podle tloušťky čáry)'),
          toolBtn(BTool.rectangle, Icons.crop_square, 'Obdélník'),
          toolBtn(BTool.ellipse, Icons.circle_outlined, 'Elipsa'),
          toolBtn(BTool.diamond, Icons.change_history, 'Kosočtverec'),
          toolBtn(BTool.arrow, Icons.north_east, 'Šipka'),
          toolBtn(BTool.line, Icons.horizontal_rule, 'Čára'),
          toolBtn(BTool.text, Icons.text_fields, 'Text (klikni do tabule a piš)'),
          sep(),
          for (final c in boardColors)
            Tooltip(
              message: 'Barva',
              child: GestureDetector(
                onTap: () => setState(() {
                  color = c;
                  if (tool == BTool.eraser || tool == BTool.hand) tool = BTool.pen;
                }),
                child: Container(
                  width: 26,
                  height: 26,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: color == c ? cm.c.text : Colors.transparent, width: 2),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(shape: BoxShape.circle, color: cm.dark && c == '#1e1e1e' ? const Color(0xFFE8E8E8) : parseHex(c)),
                  ),
                ),
              ),
            ),
          sep(),
          for (final w in _widths)
            _TBtn(
              tip: w == 1 ? 'Tenká' : (w == 2 ? 'Střední' : 'Silná'),
              active: width == w,
              onTap: () => setState(() => width = w),
              child: Container(
                width: 16,
                height: w * 1.6 + 1,
                decoration: BoxDecoration(color: cm.c.text, borderRadius: BorderRadius.circular(4)),
              ),
            ),
          sep(),
          _TBtn(icon: Icons.undo, tip: 'Zpět', onTap: _undo.isEmpty ? null : undo),
          _TBtn(icon: Icons.redo, tip: 'Znovu', onTap: _redo.isEmpty ? null : redo),
          _TBtn(
            icon: Icons.delete_sweep_outlined,
            tip: 'Smazat celou tabuli',
            onTap: page.isEmpty
                ? null
                : () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Smazat celou tabuli?'),
                        content: const Text('Kresbu jde hned potom vrátit tlačítkem Zpět.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Ne')),
                          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Smazat')),
                        ],
                      ),
                    );
                    if (ok != true) return;
                    _snapshot();
                    setState(() {
                      for (final e in page.elements) {
                        e['isDeleted'] = true;
                      }
                    });
                    _emit();
                  },
          ),
        ],
      ),
    );
  }
}

const _deleteMark = '\u0000smazat';

Future<String?> _ask(BuildContext context, String title, String initial, {bool multiline = false, bool allowDelete = false}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 380,
        child: TextField(controller: c, autofocus: true, maxLines: multiline ? 5 : 1, minLines: 1, onSubmitted: multiline ? null : (v) => Navigator.pop(ctx, v)),
      ),
      actions: [
        if (allowDelete) TextButton(onPressed: () => Navigator.pop(ctx, _deleteMark), child: const Text('Smazat tabuli')),
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Zrušit')),
        TextButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('OK')),
      ],
    ),
  );
}

class _TBtn extends StatelessWidget {
  const _TBtn({this.icon, this.child, required this.tip, this.active = false, required this.onTap});
  final IconData? icon;
  final Widget? child;
  final String tip;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return Tooltip(
      message: tip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(color: active ? cm.c.accent.withValues(alpha: 0.18) : null, borderRadius: BorderRadius.circular(8)),
          child: Center(child: child ?? Icon(icon, size: 18, color: onTap == null ? cm.c.muted.withValues(alpha: 0.4) : (active ? cm.c.accent : cm.c.text))),
        ),
      ),
    );
  }
}

/// Vykreslí prvky Excalidraw (tah, tvary, šipky, text; obrázky jako zástupný rámeček).
class BoardPainter extends CustomPainter {
  BoardPainter({
    required this.elements,
    this.stroke,
    required this.strokeColor,
    required this.strokeWidth,
    this.preview,
    required this.pan,
    required this.zoom,
    required this.background,
    required this.font,
    this.hideId,
    this.selected,
    this.selectedEnds,
    this.eraser,
    this.eraserRadius = 10,
  });

  final String? hideId;
  final (double, double, double, double)? selected;
  final List<(double, double)>? selectedEnds;
  final (double, double)? eraser;
  final double eraserRadius;

  final List<Map<String, dynamic>> elements;
  final List<(double, double)>? stroke;
  final String strokeColor;
  final double strokeWidth;
  final Map<String, dynamic>? preview;
  final Offset pan;
  final double zoom;
  final Color background;
  final String font;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = background);
    canvas.save();
    canvas.translate(pan.dx, pan.dy);
    canvas.scale(zoom);
    for (final e in elements) {
      if (e['id'] == hideId) continue;
      _element(canvas, e);
    }
    if (preview != null) _element(canvas, preview!);
    if (stroke != null && stroke!.isNotEmpty) _freehand(canvas, stroke!, parseHex(strokeColor), strokeWidth, 100);
    if (eraser != null) {
      final c = Offset(eraser!.$1, eraser!.$2);
      canvas.drawCircle(c, eraserRadius, Paint()..color = const Color(0x22000000));
      canvas.drawCircle(
        c,
        eraserRadius,
        Paint()
          ..color = const Color(0x88000000)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1 / zoom,
      );
    }
    canvas.restore();
    if (selectedEnds != null) {
      const blue = Color(0xFF4C8DFF);
      for (final q in selectedEnds!) {
        final c = Offset(q.$1 * zoom + pan.dx, q.$2 * zoom + pan.dy);
        canvas.drawCircle(c, 7, Paint()..color = Colors.white);
        canvas.drawCircle(
          c,
          7,
          Paint()
            ..color = blue
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
      }
    } else if (selected != null) {
      final (x, y, w, h) = selected!;
      final r = Rect.fromLTWH(x * zoom + pan.dx, y * zoom + pan.dy, w * zoom, h * zoom).inflate(5);
      const blue = Color(0xFF4C8DFF);
      canvas.drawRect(
        r,
        Paint()
          ..color = blue
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
      for (final c in [r.topLeft, r.topRight, r.bottomLeft, r.bottomRight]) {
        canvas.drawRect(Rect.fromCenter(center: c, width: 11, height: 11), Paint()..color = Colors.white);
        canvas.drawRect(
          Rect.fromCenter(center: c, width: 11, height: 11),
          Paint()
            ..color = blue
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
      }
    }
  }

  static Paint _stroke(Color c, double w, int opacity) => Paint()
    ..color = c.withValues(alpha: c.a * opacity / 100)
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..isAntiAlias = true;

  void _freehand(Canvas canvas, List<(double, double)> pts, Color c, double w, int opacity) {
    final p = _stroke(c, w * 2.2 + 0.6, opacity);
    if (pts.length == 1) {
      canvas.drawCircle(Offset(pts.first.$1, pts.first.$2), p.strokeWidth / 2, p..style = PaintingStyle.fill);
      return;
    }
    final path = Path()..moveTo(pts.first.$1, pts.first.$2);
    for (var i = 1; i < pts.length - 1; i++) {
      final mx = (pts[i].$1 + pts[i + 1].$1) / 2, my = (pts[i].$2 + pts[i + 1].$2) / 2;
      path.quadraticBezierTo(pts[i].$1, pts[i].$2, mx, my);
    }
    path.lineTo(pts.last.$1, pts.last.$2);
    canvas.drawPath(path, p);
  }

  void _element(Canvas canvas, Map<String, dynamic> e) {
    final type = e['type'];
    final c = parseHex(e['strokeColor'] as String?);
    final sw = (e['strokeWidth'] as num?)?.toDouble() ?? 1;
    final op = (e['opacity'] as num?)?.toInt() ?? 100;
    final x = (e['x'] as num?)?.toDouble() ?? 0, y = (e['y'] as num?)?.toDouble() ?? 0;
    final w = (e['width'] as num?)?.toDouble() ?? 0, h = (e['height'] as num?)?.toDouble() ?? 0;
    final angle = (e['angle'] as num?)?.toDouble() ?? 0;
    final bgRaw = e['backgroundColor'] as String?;
    final fill = bgRaw == null || bgRaw == 'transparent' ? null : (Paint()..color = parseHex(bgRaw).withValues(alpha: (e['fillStyle'] == 'solid' ? 1.0 : 0.35) * op / 100));
    final dashed = e['strokeStyle'] == 'dashed' || e['strokeStyle'] == 'dotted';

    canvas.save();
    if (angle != 0) {
      canvas.translate(x + w / 2, y + h / 2);
      canvas.rotate(angle);
      canvas.translate(-(x + w / 2), -(y + h / 2));
    }
    switch (type) {
      case 'freedraw':
        _freehand(canvas, elementPoints(e), c, sw, op);
      case 'rectangle':
        final r = RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(e['roundness'] != null ? min(32, min(w, h) * 0.25) : 0));
        if (fill != null) canvas.drawRRect(r, fill);
        _maybeDashed(canvas, Path()..addRRect(r), _stroke(c, sw, op), dashed);
      case 'ellipse':
        final r = Rect.fromLTWH(x, y, w, h);
        if (fill != null) canvas.drawOval(r, fill);
        _maybeDashed(canvas, Path()..addOval(r), _stroke(c, sw, op), dashed);
      case 'diamond':
        final path = Path()
          ..moveTo(x + w / 2, y)
          ..lineTo(x + w, y + h / 2)
          ..lineTo(x + w / 2, y + h)
          ..lineTo(x, y + h / 2)
          ..close();
        if (fill != null) canvas.drawPath(path, fill);
        _maybeDashed(canvas, path, _stroke(c, sw, op), dashed);
      case 'line' || 'arrow':
        final pts = elementPoints(e);
        if (pts.length >= 2) {
          final path = Path()..moveTo(pts.first.$1, pts.first.$2);
          for (final p in pts.skip(1)) {
            path.lineTo(p.$1, p.$2);
          }
          if (type == 'line' && fill != null && pts.length > 2) canvas.drawPath(path, fill);
          final paint = _stroke(c, sw, op);
          _maybeDashed(canvas, path, paint, dashed);
          if (e['endArrowhead'] != null) _arrowHead(canvas, pts[pts.length - 2], pts.last, paint);
          if (e['startArrowhead'] != null) _arrowHead(canvas, pts[1], pts.first, paint);
        }
      case 'text':
        final fs = (e['fontSize'] as num?)?.toDouble() ?? 20;
        final tp = TextPainter(
          text: TextSpan(
            text: '${e['text'] ?? ''}',
            style: TextStyle(
              color: c.withValues(alpha: op / 100),
              fontSize: fs,
              height: (e['lineHeight'] as num?)?.toDouble() ?? 1.25,
              fontFamily: font,
            ),
          ),
          textDirection: TextDirection.ltr,
          textAlign: switch (e['textAlign']) {
            'center' => TextAlign.center,
            'right' => TextAlign.right,
            _ => TextAlign.left,
          },
        )..layout(minWidth: w > 0 ? w : 0, maxWidth: max(w, 4000));
        tp.paint(canvas, Offset(x, y));
      case 'image':
        final r = Rect.fromLTWH(x, y, w, h);
        canvas.drawRect(r, Paint()..color = const Color(0x14000000));
        canvas.drawRect(r, _stroke(const Color(0x55000000), 1, 100));
        final tp = TextPainter(
          text: TextSpan(
            text: 'obrázek',
            style: TextStyle(color: const Color(0x99000000), fontSize: 14, fontFamily: font),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x + (w - tp.width) / 2, y + (h - tp.height) / 2));
      case 'frame' || 'magicframe':
        canvas.drawRect(Rect.fromLTWH(x, y, w, h), _stroke(const Color(0xFFBBBBBB), 1, 100));
      default:
        break;
    }
    canvas.restore();
  }

  void _arrowHead(Canvas canvas, (double, double) from, (double, double) to, Paint p) {
    final a = atan2(to.$2 - from.$2, to.$1 - from.$1);
    final len = 12 + p.strokeWidth * 2.5;
    for (final s in [-0.45, 0.45]) {
      canvas.drawLine(Offset(to.$1, to.$2), Offset(to.$1 - len * cos(a + s), to.$2 - len * sin(a + s)), p);
    }
  }

  void _maybeDashed(Canvas canvas, Path path, Paint p, bool dashed) {
    if (!dashed) {
      canvas.drawPath(path, p);
      return;
    }
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, min(d + 8, m.length)), p);
        d += 14;
      }
    }
  }

  @override
  bool shouldRepaint(BoardPainter old) => true;
}

/// Pomocník pro zpožděné ukládání (kresba se ukládá nejvýš jednou za 800 ms).
class Debouncer {
  Debouncer(this.delay);
  final Duration delay;
  Timer? _t;
  void call(VoidCallback fn) {
    _t?.cancel();
    _t = Timer(delay, fn);
  }

  void flush(VoidCallback fn) {
    if (_t?.isActive ?? false) {
      _t!.cancel();
      fn();
    }
  }

  void cancel() => _t?.cancel();
}

/// Rozměr textu (při psaní a změně velikosti se podle něj mění rámeček).
Size measureText(String text, double fontSize, String font, double lineHeight) {
  final tp = TextPainter(
    text: TextSpan(
      text: text.isEmpty ? ' ' : text,
      style: TextStyle(fontSize: fontSize, height: lineHeight, fontFamily: font),
    ),
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: 4000);
  return Size(max(tp.width, fontSize * 0.5), tp.height);
}
