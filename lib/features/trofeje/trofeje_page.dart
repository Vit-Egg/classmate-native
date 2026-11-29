import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/shell.dart';
import '../../data/bakalari/providers.dart';
import '../../data/notes/note_doc.dart' show wordCount;
import '../../data/notes/notes_store.dart';
import '../../data/personal/personal_store.dart';
import '../../data/settings.dart';
import '../../theme/cm_icon.dart';
import '../../theme/cm_theme.dart';
import '../../theme/hues.dart';
import '../../util/dates.dart';
import '../../widgets/cm_widgets.dart';
import '../znamky/marks_widgets.dart' show CmChip, CmRows;
import 'achievements.dart';

/// Zapíše dnešní den mezi dny, kdy byla aplikace otevřená (volá se při spuštění).
void recordActiveDay(SharedPreferences p) {
  final today = todayIso();
  final days = p.getStringList('active_days') ?? const [];
  if (!days.contains(today)) p.setStringList('active_days', [...days.where((d) => d.compareTo(addDays(today, -800)) >= 0), today]);
  if (p.getString('first_use') == null) p.setString('first_use', today);
}

/// Fakta z poznámek pro trofeje (slova, obrázky, připnutí, čas vzniku).
final noteFactsProvider = Provider.autoDispose<List<NoteFacts>>((ref) {
  return [
    for (final n in ref.watch(notesProvider).where((n) => n.deletedAt == null))
      NoteFacts(createdAt: n.createdAt, words: wordCount('${n.title} ${n.text}'), images: n.images, pinned: n.pinned),
  ];
});

/// Vyhodnocené trofeje; nově odemčené se uloží (zůstávají navždy).
final achievementsProvider = Provider.autoDispose<List<({Achievement a, Meter meter, int? unlockedAt})>>((ref) {
  final p = ref.watch(sharedPrefsProvider);
  final s = collectStats(
    marks: ref.watch(marksProvider).value?.data,
    absence: ref.watch(absenceProvider).value?.data,
    personal: ref.watch(personalProvider),
    activeDays: p.getStringList('active_days') ?? const [],
    firstUse: p.getString('first_use'),
    bakalari: ref.watch(bakalariStatusProvider).connected,
    notes: ref.watch(noteFactsProvider),
  );
  Map<String, int> unlocked;
  try {
    unlocked = (jsonDecode(p.getString('ach_unlocked') ?? '{}') as Map).map((k, v) => MapEntry(k as String, (v as num).toInt()));
  } catch (_) {
    unlocked = {};
  }
  final before = unlocked.length;
  final items = evaluate(s, unlocked);
  if (unlocked.length != before) p.setString('ach_unlocked', jsonEncode(unlocked));
  return items;
});

int earnedPoints(List<({Achievement a, Meter meter, int? unlockedAt})> items) => items.where((i) => i.unlockedAt != null).fold(0, (n, i) => n + i.a.points);

Color catColor(CmColors c, Category cat) => switch (cat) {
      Category.marks => c.hGreen,
      Category.attendance => c.hBlue,
      Category.homework => c.accent,
      Category.notes => c.hPurple,
      Category.classWorld => c.hAmber,
      Category.app => c.hGray,
      Category.secret => c.hPurple,
    };

const _newMs = 3 * 86400000;

String _when(int ms, int now) {
  final d = (now - ms) ~/ 86400000;
  if (d < 1) return 'dnes';
  if (d == 1) return 'včera';
  if (d < 7) return 'před $d dny';
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${t.day}. ${t.month}. ${t.year}';
}

String _cs(num n) {
  final s = n.round().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
    b.write(s[i]);
  }
  return b.toString();
}

enum _View { all, got, left }

class TrofejePage extends ConsumerStatefulWidget {
  const TrofejePage({super.key});

  @override
  ConsumerState<TrofejePage> createState() => _TrofejePageState();
}

class _TrofejePageState extends ConsumerState<TrofejePage> {
  Category? cat;
  _View view = _View.all;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final items = ref.watch(achievementsProvider);
    final now = DateTime.now().millisecondsSinceEpoch;
    final got = items.where((i) => i.unlockedAt != null).toList();
    final pts = earnedPoints(items);
    final lvl = levelOf(pts);
    final toNext = lvl.next == null ? 1.0 : ((pts - lvl.level.from) / (lvl.next!.from - lvl.level.from)).clamp(0.0, 1.0);
    final recent = ([...got]..sort((a, b) => b.unlockedAt!.compareTo(a.unlockedAt!))).firstOrNull;

    double frac(({Achievement a, Meter meter, int? unlockedAt}) i) => fracOf(i.meter, i.unlockedAt != null);
    final near = items
        .where((i) => (cat == null || i.a.cat == cat) && i.unlockedAt == null && !i.a.secret && !i.a.meta && frac(i) > 0 && frac(i) < 1 && !(i.meter.goal == 1 && i.meter.frac == null))
        .toList()
      ..sort((a, b) => frac(b).compareTo(frac(a)));
    final starters = near.isNotEmpty
        ? const <({Achievement a, Meter meter, int? unlockedAt})>[]
        : (items.where((i) => (cat == null || i.a.cat == cat) && i.unlockedAt == null && !i.a.secret && !i.a.meta).toList()..sort((a, b) => a.a.tier.compareTo(b.a.tier)));
    final nearShown = (near.isNotEmpty ? near : starters).take(3).toList();

    List<({Achievement a, Meter meter, int? unlockedAt})> shown(Category c) =>
        items.where((i) => i.a.cat == c && (view == _View.got ? i.unlockedAt != null : view == _View.left ? i.unlockedAt == null : true)).toList();
    final sections = categories.where((c) => cat == null || c.id == cat).map((c) => (c: c, list: shown(c.id))).where((s) => s.list.isNotEmpty).toList();

    return CmPage(wide: true, children: [
      CmPageHead(
        title: 'Trofeje',
        subtitle: 'Tvoje úspěchy v Classmate. Které trofeje máš, vidíš jen ty.',
        actions: [CmSeg<_View>(value: view, options: const {_View.all: 'Vše', _View.got: 'Získané', _View.left: 'Zbývá'}, onChanged: (v) => setState(() => view = v))],
      ),
      // .ach-hero
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
        margin: const EdgeInsets.only(bottom: 18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(cmRadius),
          border: Border.all(color: cm.c.border),
          gradient: LinearGradient(colors: [mix(cm.c.accent, 0.09, cm.c.surface), cm.c.surface], stops: const [0, 0.65], begin: Alignment.topLeft, end: Alignment.bottomRight),
        ),
        child: Row(children: [
          SizedBox(
            width: 88,
            height: 88,
            child: Stack(alignment: Alignment.center, children: [
              Positioned.fill(
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: toNext),
                  duration: const Duration(milliseconds: 900),
                  curve: const Cubic(0.2, 0.7, 0.2, 1),
                  builder: (_, v, _) => CustomPaint(painter: _Ring(v, cm.c.accent, cm.c.surface2, 7)),
                ),
              ),
              Text('${lvl.index + 1}', style: TextStyle(fontFamily: fontDisplay, fontSize: 32, fontWeight: FontWeight.w800, color: cm.c.text)),
            ]),
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(lvl.level.name, style: TextStyle(fontFamily: fontDisplay, fontSize: 24, fontWeight: FontWeight.w800, color: cm.c.text)),
              Text(lvl.level.line, style: TextStyle(fontSize: 14, color: cm.c.muted)),
              const SizedBox(height: 8),
              Wrap(spacing: 22, runSpacing: 4, children: [
                _stat(cm, '${got.length}', 'z ${items.length} trofejí'),
                _stat(cm, _cs(pts), 'bodů'),
                if (recent != null) Text.rich(TextSpan(style: TextStyle(fontSize: 13, color: cm.c.muted), children: [
                  const TextSpan(text: 'Naposledy: '),
                  TextSpan(text: recent.a.name, style: TextStyle(fontWeight: FontWeight.w700, color: cm.c.text)),
                  TextSpan(text: ' · ${_when(recent.unlockedAt!, now)}'),
                ])),
                Text.rich(TextSpan(style: TextStyle(fontSize: 13, color: cm.c.muted), children: [
                  if (lvl.next != null) ...[
                    TextSpan(text: 'Do stupně „${lvl.next!.name}“ chybí '),
                    TextSpan(text: _cs(lvl.next!.from - pts), style: TextStyle(fontWeight: FontWeight.w700, color: cm.c.text)),
                  ] else
                    const TextSpan(text: 'Nejvyšší stupeň'),
                ])),
              ]),
            ]),
          ),
        ]),
      ),
      // kategorie
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          _CatTab(label: 'Vše', count: '${got.length}/${items.length}', on: cat == null, onTap: () => setState(() => cat = null)),
          for (final c in categories) ...[
            const SizedBox(width: 8),
            () {
              final all = items.where((i) => i.a.cat == c.id).toList();
              return _CatTab(label: c.label, count: '${all.where((i) => i.unlockedAt != null).length}/${all.length}', on: cat == c.id, onTap: () => setState(() => cat = c.id));
            }(),
          ],
        ]),
      ),
      const SizedBox(height: 18),
      if (view != _View.got && nearShown.isNotEmpty) ...[
        CmSectionHead(near.isNotEmpty ? 'Skoro tam' : 'Od čeho začít'),
        LayoutBuilder(builder: (context, c) {
          final cols = context.isMobile ? 1 : 3;
          final w = (c.maxWidth - (cols - 1) * 12) / cols;
          return Wrap(spacing: 12, runSpacing: 12, children: [
            for (final i in nearShown)
              SizedBox(
                width: w,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(color: cm.c.surface, border: Border.all(color: cm.c.border), borderRadius: BorderRadius.circular(18)),
                  child: Row(children: [
                    _Tile(icon: iconOf(i.a), frac: frac(i), got: false, hue: catColor(cm.c, i.a.cat)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(i.a.name, style: TextStyle(fontWeight: FontWeight.w700, color: cm.c.text)),
                        Text(i.meter.text ?? '${_cs(math.min(i.meter.cur, i.meter.goal))} z ${_cs(i.meter.goal)}', style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
                      ]),
                    ),
                    Text('${(frac(i) * 100).round()} %', style: TextStyle(fontWeight: FontWeight.w700, color: catColor(cm.c, i.a.cat))),
                  ]),
                ),
              ),
          ]);
        }),
        const SizedBox(height: 26),
      ],
      if (sections.isEmpty)
        CmEmpty(view == _View.got ? 'Zatím nic. První trofej je za rohem.' : 'Tady už máš všechno.')
      else
        for (final sct in sections) ...[
          () {
            final all = items.where((i) => i.a.cat == sct.c.id).toList();
            final n = all.where((i) => i.unlockedAt != null).length;
            final hue = catColor(cm.c, sct.c.id);
            return Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: Row(children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: mix(hue, 0.18, cm.c.surface), borderRadius: BorderRadius.circular(8)),
                  child: CmIcon(sct.c.icon, size: 15, color: hue),
                ),
                const SizedBox(width: 9),
                Text(sct.c.label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: cm.c.text)),
                if (n == all.length) ...[const SizedBox(width: 8), CmChip('Hotovo', hue: hue)],
                const Spacer(),
                Text('$n/${all.length}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: cm.c.muted)),
              ]),
            );
          }(),
          CmRows(children: [for (final i in sct.list) _Row(i: i, now: now)]),
          const SizedBox(height: 26),
        ],
      Text(
        'Trofeje se počítají z toho, co Classmate v tomhle zařízení o tobě ví. Odemčená ti zůstane, i kdyby se údaj později změnil. Jsou jen doplněk: nemají žádný vliv na známky ani na nic ve škole a nechodí o nich upozornění.',
        style: TextStyle(fontSize: 12.5, color: cm.c.muted),
      ),
    ]);
  }

  Widget _stat(CmTheme cm, String big, String label) => Text.rich(TextSpan(children: [
        TextSpan(text: '$big ', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: cm.c.text)),
        TextSpan(text: label, style: TextStyle(fontSize: 13, color: cm.c.muted)),
      ]));
}

class _CatTab extends StatelessWidget {
  const _CatTab({required this.label, required this.count, required this.on, required this.onTap});
  final String label;
  final String count;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final fg = on ? cm.c.surface : cm.c.muted;
    return GestureDetector(
      onTap: onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
          decoration: BoxDecoration(color: on ? cm.c.text : cm.c.surface, borderRadius: BorderRadius.circular(999), border: Border.all(color: on ? cm.c.text : cm.c.borderStrong)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: fg)),
            const SizedBox(width: 7),
            Text(count, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg.withValues(alpha: 0.65))),
          ]),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.i, required this.now});
  final ({Achievement a, Meter meter, int? unlockedAt}) i;
  final int now;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final a = i.a;
    final got = i.unlockedAt != null;
    final hidden = a.secret && !got;
    final fresh = got && now - i.unlockedAt! < _newMs;
    final m = i.meter;
    return Container(
      decoration: fresh ? BoxDecoration(gradient: LinearGradient(colors: [cm.c.accent.withValues(alpha: 0.10), Colors.transparent], stops: const [0, 0.6])) : null,
      padding: EdgeInsets.symmetric(horizontal: context.isMobile ? 14 : 20, vertical: context.isMobile ? 13 : 16),
      child: Row(children: [
        _Tile(icon: hidden ? CmIcons.lock : iconOf(a), frac: fracOf(m, got), got: got, hue: catColor(cm.c, a.cat), big: got && a.tier >= 4),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(hidden ? 'Tajná trofej' : a.name, style: TextStyle(fontWeight: FontWeight.w600, color: got ? cm.c.text : cm.c.muted)),
              if (fresh) CmChip('nové', hue: cm.c.accent),
              if (a.bad && !hidden) const CmChip('Kuriozita', plain: true),
            ]),
            const SizedBox(height: 2),
            Text(hidden ? 'Ukáže se, až ji získáš.' : a.desc, style: TextStyle(fontSize: 13, height: 1.4, color: cm.c.muted)),
            if (got && a.flavor != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(a.flavor!, style: TextStyle(fontSize: 13, fontStyle: FontStyle.italic, color: cm.c.text))),
            if (!got && !hidden)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(m.text ?? (m.goal > 1 ? '${_cs(math.min(m.cur, m.goal))} z ${_cs(m.goal)}' : 'Zatím ne'), style: TextStyle(fontSize: 12, color: cm.c.muted)),
              ),
          ]),
        ),
        const SizedBox(width: 12),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Tooltip(
            message: '${tierNames[a.tier]}, ${a.points} bodů',
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              for (var n = 1; n <= 5; n++) ...[
                if (n > 1) const SizedBox(width: 3),
                Container(width: 6, height: 6, decoration: BoxDecoration(shape: BoxShape.circle, color: n <= a.tier ? cm.c.accent : cm.c.borderStrong)),
              ],
            ]),
          ),
          const SizedBox(height: 6),
          Text(got ? _when(i.unlockedAt!, now) : '${a.points} b.', style: TextStyle(fontSize: 12, color: cm.c.muted)),
        ]),
      ]),
    );
  }
}

/// .ach-ring – kruhový ukazatel kolem ikony.
class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.frac, required this.got, required this.hue, this.big = false});
  final String icon;
  final double frac;
  final bool got;
  final Color hue;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return Container(
      width: 44,
      height: 44,
      decoration: big ? BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: hue.withValues(alpha: 0.45), blurRadius: 14)]) : null,
      child: Stack(alignment: Alignment.center, children: [
        if (got) Container(width: 34, height: 34, decoration: BoxDecoration(shape: BoxShape.circle, color: mix(hue, 0.16, cm.c.surface))),
        Positioned.fill(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: got ? 1 : frac),
            duration: const Duration(milliseconds: 800),
            curve: const Cubic(0.2, 0.7, 0.2, 1),
            builder: (_, v, _) => CustomPaint(painter: _Ring(v, hue, cm.c.border, 3)),
          ),
        ),
        CmIcon(icon, size: 18, color: got ? hue : cm.c.muted),
      ]),
    );
  }
}

class _Ring extends CustomPainter {
  _Ring(this.v, this.color, this.track, this.width);
  final double v;
  final Color color;
  final Color track;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(width / 2, width / 2, size.width - width, size.height - width);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    canvas.drawArc(r, 0, math.pi * 2, false, p..color = track);
    if (v > 0) canvas.drawArc(r, -math.pi / 2, math.pi * 2 * v, false, p..color = color..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(_Ring o) => o.v != v || o.color != color || o.track != track;
}
