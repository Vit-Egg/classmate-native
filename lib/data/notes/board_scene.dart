/// Tabule v poznámce – stejný formát jako na webu Classmate (Excalidraw):
/// prázdný řetězec, jedna scéna Excalidraw (starší poznámky), nebo obálka {"type":"classmate-boards","boards":[{id,name,scene}]},
/// kde scene je scéna jako text. Prvky, které aplikace neumí kreslit (např. obrázky), se zachovají beze změny.
library;

import 'dart:convert';
import 'dart:math';

const maxBoards = 20;
const defaultBoardName = 'Tabule';

final _rnd = Random();
String _id() => List.generate(20, (_) => 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'[_rnd.nextInt(62)]).join();
int _seed() => _rnd.nextInt(1 << 31);

/// Jedna tabule: prvky scény (jako mapy, aby se neztratilo nic, čemu aplikace nerozumí), pozadí a soubory (obrázky).
class BoardPage {
  BoardPage({required this.id, required this.name, List<Map<String, dynamic>>? elements, Map<String, dynamic>? appState, Map<String, dynamic>? files})
    : elements = elements ?? [],
      appState = appState ?? {'viewBackgroundColor': '#ffffff'},
      files = files ?? {};

  final String id;
  String name;
  List<Map<String, dynamic>> elements;
  final Map<String, dynamic> appState;
  final Map<String, dynamic> files;

  Iterable<Map<String, dynamic>> get live => elements.where((e) => e['isDeleted'] != true);
  bool get isEmpty => live.isEmpty;
  String get background => (appState['viewBackgroundColor'] as String?) ?? '#ffffff';

  BoardPage copy() => BoardPage(
    id: id,
    name: name,
    elements: [for (final e in elements) _deepCopy(e)],
    appState: Map.of(appState),
    files: files, // soubory se v aplikaci nemění
  );

  static BoardPage fromScene(String id, String name, String scene) {
    if (scene.trim().isEmpty) return BoardPage(id: id, name: name);
    try {
      final j = jsonDecode(scene);
      if (j is Map) {
        return BoardPage(
          id: id,
          name: name,
          elements: [
            for (final e in (j['elements'] as List? ?? const []))
              if (e is Map) e.cast<String, dynamic>(),
          ],
          appState: {'viewBackgroundColor': (j['appState'] is Map ? (j['appState'] as Map)['viewBackgroundColor'] : null) ?? '#ffffff'},
          files: j['files'] is Map ? (j['files'] as Map).cast<String, dynamic>() : {},
        );
      }
    } catch (_) {}
    return BoardPage(id: id, name: name);
  }

  /// Scéna ve formátu, který web otevře (serializeAsJSON z Excalidraw): smazané prvky se nezapisují.
  String toScene() {
    if (isEmpty) return '';
    return jsonEncode({
      'type': 'excalidraw',
      'version': 2,
      'source': 'classmate-native',
      'elements': live.toList(),
      'appState': {'viewBackgroundColor': background, 'gridSize': null},
      'files': files,
    });
  }
}

Map<String, dynamic> _deepCopy(Map<String, dynamic> m) => (jsonDecode(jsonEncode(m)) as Map).cast<String, dynamic>();

List<BoardPage> parseBoards(String raw) {
  if (raw.isEmpty) return [BoardPage(id: _shortId(), name: defaultBoardName)];
  try {
    final j = jsonDecode(raw);
    if (j is Map && j['type'] == 'classmate-boards' && j['boards'] is List) {
      final list = [
        for (final b in j['boards'] as List)
          if (b is Map && b['id'] is String && b['scene'] is String)
            BoardPage.fromScene(b['id'] as String, (b['name'] is String && (b['name'] as String).trim().isNotEmpty) ? (b['name'] as String) : defaultBoardName, b['scene'] as String),
      ];
      if (list.isNotEmpty) return list;
    }
  } catch (_) {}
  return [BoardPage.fromScene('1', defaultBoardName, raw)]; // jedna starší scéna
}

/// Stejná pravidla jako serializeBoards na serveru.
String serializeBoards(List<BoardPage> list) {
  if (list.length == 1 && list.first.isEmpty && list.first.name == defaultBoardName) return '';
  if (list.length == 1 && list.first.name == defaultBoardName && list.first.id == '1') return list.first.toScene();
  return jsonEncode({
    'type': 'classmate-boards',
    'boards': [
      for (final b in list) {'id': b.id, 'name': b.name, 'scene': b.toScene()},
    ],
  });
}

bool hasDrawing(String raw) => raw.isNotEmpty && parseBoards(raw).any((b) => !b.isEmpty);

String _shortId() => _rnd.nextInt(1 << 31).toRadixString(36).padLeft(6, '0');
BoardPage newBoardPage(String name) => BoardPage(id: _shortId(), name: name);

// ------------------------------------------------------------ nové prvky (pole jako v Excalidraw 0.17+)

Map<String, dynamic> _base(String type, double x, double y, double w, double h, String stroke, double strokeWidth, {String bg = 'transparent'}) {
  final now = DateTime.now().millisecondsSinceEpoch;
  return {
    'id': _id(),
    'type': type,
    'x': x,
    'y': y,
    'width': w,
    'height': h,
    'angle': 0,
    'strokeColor': stroke,
    'backgroundColor': bg,
    'fillStyle': 'solid',
    'strokeWidth': strokeWidth,
    'strokeStyle': 'solid',
    'roughness': 0,
    'opacity': 100,
    'groupIds': <String>[],
    'frameId': null,
    'roundness': null,
    'seed': _seed(),
    'version': 1,
    'versionNonce': _seed(),
    'isDeleted': false,
    'boundElements': null,
    'updated': now,
    'link': null,
    'locked': false,
  };
}

/// Body v souřadnicích scény → prvek s body relativně k levému hornímu rohu (jak to Excalidraw ukládá).
Map<String, dynamic> newFreedraw(List<(double, double)> pts, String color, double strokeWidth) {
  final x0 = pts.first.$1, y0 = pts.first.$2;
  final rel = [
    for (final p in pts) [p.$1 - x0, p.$2 - y0],
  ];
  final b = _bounds(rel);
  return {..._base('freedraw', x0, y0, b.$3 - b.$1, b.$4 - b.$2, color, strokeWidth), 'points': rel, 'pressures': <double>[], 'simulatePressure': true, 'lastCommittedPoint': rel.last};
}

Map<String, dynamic> newShape(String type, double x1, double y1, double x2, double y2, String color, double strokeWidth) {
  final x = min(x1, x2), y = min(y1, y2);
  return {
    ..._base(type, x, y, (x2 - x1).abs(), (y2 - y1).abs(), color, strokeWidth),
    if (type == 'rectangle') 'roundness': {'type': 3},
  };
}

Map<String, dynamic> newLinear(String type, double x1, double y1, double x2, double y2, String color, double strokeWidth) => {
  ..._base(type, x1, y1, (x2 - x1).abs(), (y2 - y1).abs(), color, strokeWidth),
  'points': [
    [0.0, 0.0],
    [x2 - x1, y2 - y1],
  ],
  'lastCommittedPoint': null,
  'startBinding': null,
  'endBinding': null,
  'startArrowhead': null,
  'endArrowhead': type == 'arrow' ? 'arrow' : null,
  if (type == 'arrow') 'elbowed': false,
};

Map<String, dynamic> newText(double x, double y, String text, String color, double fontSize) {
  final lines = text.split('\n');
  final w = lines.map((l) => l.length).fold<int>(0, max) * fontSize * 0.55;
  final h = lines.length * fontSize * 1.25;
  return {
    ..._base('text', x, y, w, h, color, 1),
    'text': text,
    'originalText': text,
    'fontSize': fontSize,
    'fontFamily': 5, // Excalifont; aplikace kreslí vlastním písmem
    'textAlign': 'left',
    'verticalAlign': 'top',
    'containerId': null,
    'lineHeight': 1.25,
    'autoResize': true,
  };
}

(double, double, double, double) _bounds(List<List<double>> pts) {
  var a = double.infinity, b = double.infinity, c = -double.infinity, d = -double.infinity;
  for (final p in pts) {
    a = min(a, p[0]);
    b = min(b, p[1]);
    c = max(c, p[0]);
    d = max(d, p[1]);
  }
  return (a, b, c, d);
}

/// Body prvku (freedraw, line, arrow) v souřadnicích scény.
List<(double, double)> elementPoints(Map<String, dynamic> e) {
  final x = (e['x'] as num?)?.toDouble() ?? 0, y = (e['y'] as num?)?.toDouble() ?? 0;
  return [
    for (final p in (e['points'] as List? ?? const []))
      if (p is List && p.length >= 2) (x + (p[0] as num).toDouble(), y + (p[1] as num).toDouble()),
  ];
}

/// Obdélník prvku (x, y, šířka, výška) – pro gumu a výběr.
(double, double, double, double) elementRect(Map<String, dynamic> e) {
  final pts = elementPoints(e);
  if (pts.isNotEmpty) {
    var a = double.infinity, b = double.infinity, c = -double.infinity, d = -double.infinity;
    for (final p in pts) {
      a = min(a, p.$1);
      b = min(b, p.$2);
      c = max(c, p.$1);
      d = max(d, p.$2);
    }
    return (a, b, c - a, d - b);
  }
  return ((e['x'] as num?)?.toDouble() ?? 0, (e['y'] as num?)?.toDouble() ?? 0, (e['width'] as num?)?.toDouble() ?? 0, (e['height'] as num?)?.toDouble() ?? 0);
}

double _segDist(double px, double py, double ax, double ay, double bx, double by) {
  final dx = bx - ax, dy = by - ay;
  final l2 = dx * dx + dy * dy;
  var t = l2 == 0 ? 0.0 : ((px - ax) * dx + (py - ay) * dy) / l2;
  t = t.clamp(0.0, 1.0);
  final qx = ax + t * dx, qy = ay + t * dy;
  return sqrt((px - qx) * (px - qx) + (py - qy) * (py - qy));
}

/// Je bod (ve scéně) blízko prvku? Pro gumu.
bool hitElement(Map<String, dynamic> e, double px, double py, double tol) {
  final type = e['type'];
  if (type == 'freedraw' || type == 'line' || type == 'arrow') {
    final pts = elementPoints(e);
    if (pts.length == 1) return (pts.first.$1 - px).abs() < tol && (pts.first.$2 - py).abs() < tol;
    for (var i = 1; i < pts.length; i++) {
      if (_segDist(px, py, pts[i - 1].$1, pts[i - 1].$2, pts[i].$1, pts[i].$2) < tol) return true;
    }
    return false;
  }
  final (x, y, w, h) = elementRect(e);
  final inside = px >= x - tol && px <= x + w + tol && py >= y - tol && py <= y + h + tol;
  if (!inside) return false;
  if (type == 'text' || type == 'image') return true;
  final filled = (e['backgroundColor'] ?? 'transparent') != 'transparent';
  if (filled) return true;
  // obrys tvaru
  final nearEdge = (px - x).abs() < tol || (px - x - w).abs() < tol || (py - y).abs() < tol || (py - y - h).abs() < tol;
  if (type == 'rectangle') return nearEdge;
  // elipsa a kosočtverec přibližně: vzdálenost od obrysu elipsy
  final cx = x + w / 2, cy = y + h / 2, rx = max(w / 2, 1), ry = max(h / 2, 1);
  final k = sqrt(pow((px - cx) / rx, 2) + pow((py - cy) / ry, 2));
  return (k - 1).abs() * min(rx, ry) < tol;
}

/// Guma po oblasti: z čáry (tah, čára, šipka) se vymaže jen část uvnitř kruhu (cx, cy, r),
/// zbytek zůstane jako samostatné kusy. Vrátí null, když se kruh prvku nedotkl; jinak seznam zbylých kusů (může být prázdný).
List<Map<String, dynamic>>? eraseFromPolyline(Map<String, dynamic> e, double cx, double cy, double r) {
  final pts = elementPoints(e);
  if (pts.isEmpty) return null;
  if (pts.length == 1) return (pts.first.$1 - cx).abs() < r && (pts.first.$2 - cy).abs() < r && sqrt(pow(pts.first.$1 - cx, 2) + pow(pts.first.$2 - cy, 2)) < r ? [] : null;
  var touched = false;
  for (var i = 1; i < pts.length && !touched; i++) {
    touched = _segDist(cx, cy, pts[i - 1].$1, pts[i - 1].$2, pts[i].$1, pts[i].$2) < r;
  }
  if (!touched) return null;

  // zhustí body kolem gumy, ať se řez dá udělat i uprostřed dlouhé úsečky
  final dense = <(double, double)>[pts.first];
  final step = max(r * 0.3, 0.5);
  for (var i = 1; i < pts.length; i++) {
    final a = pts[i - 1], b = pts[i];
    if (_segDist(cx, cy, a.$1, a.$2, b.$1, b.$2) < r * 1.6) {
      final len = sqrt(pow(b.$1 - a.$1, 2) + pow(b.$2 - a.$2, 2));
      final n = min(300, (len / step).ceil());
      for (var k = 1; k < n; k++) {
        dense.add((a.$1 + (b.$1 - a.$1) * k / n, a.$2 + (b.$2 - a.$2) * k / n));
      }
    }
    dense.add(b);
  }
  bool gone((double, double) p) => sqrt(pow(p.$1 - cx, 2) + pow(p.$2 - cy, 2)) < r;

  final runs = <List<(double, double)>>[];
  final runStart = <int>[];
  List<(double, double)>? cur;
  for (var i = 0; i < dense.length; i++) {
    if (gone(dense[i])) {
      cur = null;
    } else {
      if (cur == null) {
        cur = [];
        runs.add(cur);
        runStart.add(i);
      }
      cur.add(dense[i]);
    }
  }
  final type = e['type'];
  final out = <Map<String, dynamic>>[];
  for (var k = 0; k < runs.length; k++) {
    final run = runs[k];
    if (run.length < 2) continue;
    final copy = _deepCopy(e);
    final x0 = run.first.$1, y0 = run.first.$2;
    final rel = [
      for (final p in run) [p.$1 - x0, p.$2 - y0],
    ];
    final b = _bounds(rel);
    copy
      ..['id'] = _id()
      ..['x'] = x0
      ..['y'] = y0
      ..['width'] = b.$3 - b.$1
      ..['height'] = b.$4 - b.$2
      ..['points'] = rel
      ..['seed'] = _seed()
      ..['versionNonce'] = _seed()
      ..['version'] = ((e['version'] as num?)?.toInt() ?? 1) + 1
      ..['updated'] = DateTime.now().millisecondsSinceEpoch;
    if (type == 'freedraw') {
      copy['pressures'] = <double>[];
      copy['lastCommittedPoint'] = rel.last;
    } else {
      final first = runStart[k] == 0, last = runStart[k] + run.length == dense.length;
      if (!first) copy['startArrowhead'] = null;
      if (!last) copy['endArrowhead'] = null;
      copy['startBinding'] = null;
      copy['endBinding'] = null;
    }
    out.add(copy);
  }
  return out;
}
