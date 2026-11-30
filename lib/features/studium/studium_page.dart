import 'dart:math' as math;

import 'package:flutter/material.dart' hide Card;
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/shell.dart';
import '../../data/classroom/class_client.dart';
import '../../data/personal/personal_store.dart';
import '../../data/study/study.dart';
import '../../data/sync/sync_controller.dart';
import '../../theme/cm_theme.dart';
import '../../theme/hues.dart';
import '../../util/dates.dart';
import '../../widgets/cm_widgets.dart';
import 'study_key.dart';

String _plural(int n, String one, String few, String many) => n == 1 ? one : (n >= 2 && n <= 4 ? few : many);

/// Nadcházející testy (vlastní i třídní), ke kterým jde vytvořit studijní sadu.
final studyTestsProvider = Provider.autoDispose<List<StudyTest>>((ref) {
  final today = todayIso();
  final out = <StudyTest>[
    for (final t in ref.watch(personalProvider).tests.where((t) => t.date.compareTo(today) >= 0))
      StudyTest(key: 'p:${t.remoteId != null ? 'r${t.remoteId}' : t.id}', subject: t.subject, date: t.date, topic: t.topic, oral: t.oral, makeup: t.makeup),
  ];
  final synced = ref.watch(personalSyncProvider).enabled;
  if (ref.watch(classStatusProvider).connected) {
    for (final t in listOf(ref.watch(classTestsProvider).value?.data, 'tests')) {
      if (synced && t['private'] == true) continue; // soukromé jsou už mezi vlastními
      final date = '${t['date'] ?? ''}';
      if (date.compareTo(today) < 0) continue;
      out.add(StudyTest(key: 'c:${t['id']}', subject: '${t['subject'] ?? ''}', date: date, topic: '${t['topic'] ?? ''}', oral: t['oral'] == true, makeup: t['makeup'] == true));
    }
  }
  out.sort((a, b) => a.date.compareTo(b.date));
  return out;
});

class StudiumPage extends ConsumerWidget {
  const StudiumPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cm = context.cm;
    final tests = ref.watch(studyTestsProvider);
    final st = ref.watch(studyProvider);
    final hasKey = ref.watch(geminiKeyProvider).value ?? false;
    final today = todayIso();
    final ready = tests.where((t) => st.sets.containsKey(t.key)).length;

    return CmPage(children: [
      const CmPageHead(title: 'Studium', subtitle: 'Vyber test nebo zkoušení a nauč se na něj: souhrn, kartičky a procvičování'),
      if (!hasKey)
        CmCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Studium tvoří umělá inteligence Google Gemini', style: TextStyle(fontWeight: FontWeight.w600, color: cm.c.text)),
            const SizedBox(height: 6),
            Text('Potřebuješ vlastní klíč (zdarma z Google AI Studio). Vložíš ho v Nastavení → Studium s AI.', style: TextStyle(color: cm.c.muted)),
            const SizedBox(height: 12),
            CmButton(label: 'Otevřít Nastavení', primary: true, onPressed: () => context.go('/nastaveni')),
          ]),
        )
      else if (tests.isEmpty)
        CmCard(
          child: Column(children: [
            Text('Žádný test ani zkoušení na obzoru', style: TextStyle(fontFamily: fontDisplay, fontWeight: FontWeight.w700, fontSize: 20, color: cm.c.text)),
            const SizedBox(height: 6),
            Text('Jakmile si zapíšeš test nebo zkoušení, můžeš si k němu tady nechat vytvořit souhrn, kartičky a procvičování.', textAlign: TextAlign.center, style: TextStyle(color: cm.c.muted)),
            const SizedBox(height: 14),
            CmButton(label: 'Přidat test nebo zkoušení', primary: true, onPressed: () => context.go('/testy-a-zkouseni')),
          ]),
        )
      else ...[
        Wrap(spacing: 12, runSpacing: 12, children: [
          _Stat('Nadcházející testy a zkoušení', '${tests.length}'),
          _Stat('Nejbližší', relativeDay(tests.first.date, today)),
          _Stat('Hotové sady', '$ready z ${tests.length}'),
        ]),
        const SizedBox(height: 18),
        Wrap(spacing: 14, runSpacing: 14, children: [
          for (final t in tests)
            SizedBox(
              width: context.isMobile ? double.infinity : 340,
              child: _TestCard(t: t, set: st.sets[t.key], step: st.generating[t.key], error: st.errors[t.key], today: today),
            ),
        ]),
        const SizedBox(height: 14),
        Text('Sady vznikají ze zadání testu a z tvých poznámek k předmětu. Při vytváření se posílají do Google Gemini; sady i tvůj postup zůstávají jen v zařízení a po termínu testu zmizí.',
            style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
      ],
    ]);
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return Container(
      constraints: const BoxConstraints(minWidth: 200),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(color: cm.c.surface, border: Border.all(color: cm.c.border), borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
        const SizedBox(height: 4),
        Text(value, style: TextStyle(fontFamily: fontDisplay, fontWeight: FontWeight.w800, fontSize: 24, color: cm.c.text)),
      ]),
    );
  }
}

const _steps = ['Souhrn', 'Kartičky', 'Procvičování'];

class _TestCard extends ConsumerWidget {
  const _TestCard({required this.t, required this.set, required this.step, required this.error, required this.today});
  final StudyTest t;
  final StudySet? set;
  final int? step;
  final String? error;
  final String today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cm = context.cm;
    final hue = cm.c.hue(hueFor(t.subject));
    final s = set;
    final pct = s == null || s.cards.isEmpty ? 0.0 : s.known.length / s.cards.length;
    return GestureDetector(
      onTap: () => s != null ? context.go('/studium/${Uri.encodeComponent(t.key)}') : (step == null ? ref.read(studyProvider.notifier).generate(t) : null),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: cm.c.surface, border: Border.all(color: cm.c.border), borderRadius: BorderRadius.circular(18)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 10, height: 10, decoration: BoxDecoration(color: hue, shape: BoxShape.circle)),
              const SizedBox(width: 10),
              Expanded(child: Text(t.subject, style: TextStyle(fontFamily: fontDisplay, fontWeight: FontWeight.w700, fontSize: 19, color: cm.c.text))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(color: cm.c.danger.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(999)),
                child: Text(relativeDay(t.date, today), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: cm.c.danger)),
              ),
            ]),
            const SizedBox(height: 6),
            Text([t.oral ? 'Zkoušení' : 'Test', fmtShort(t.date), if (t.makeup) 'náhradní termín', if (t.topic.isNotEmpty) t.topic].join(' · '),
                maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, color: cm.c.muted)),
            const SizedBox(height: 14),
            if (step != null) ...[
              Text('Připravuji: ${_steps[step!]} (${step! + 1}/3)…', style: TextStyle(fontWeight: FontWeight.w600, color: cm.c.accent)),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: (step! + 0.5) / 3, color: cm.c.accent, backgroundColor: cm.c.surface2, minHeight: 6, borderRadius: BorderRadius.circular(6)),
            ] else if (s != null) ...[
              ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: pct, color: cm.c.accent, backgroundColor: cm.c.surface2, minHeight: 6)),
              const SizedBox(height: 6),
              Text('${s.known.length} z ${s.cards.length} ${_plural(s.cards.length, 'kartičky', 'kartiček', 'kartiček')}', style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
              const SizedBox(height: 6),
              Text(s.quizBest != null ? 'Procvičování nejlépe ${s.quizBest} %' : 'Pokračovat ve studiu →', style: TextStyle(fontWeight: FontWeight.w600, color: cm.c.accent)),
            ] else ...[
              Text('+ Vytvořit studijní sadu', style: TextStyle(fontWeight: FontWeight.w600, color: cm.c.accent)),
              if (error != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(error!, style: TextStyle(fontSize: 12.5, color: cm.c.danger))),
            ],
          ]),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ detail sady

class StudySetPage extends ConsumerStatefulWidget {
  const StudySetPage({super.key, required this.testKey});
  final String testKey;

  @override
  ConsumerState<StudySetPage> createState() => _StudySetPageState();
}

class _StudySetPageState extends ConsumerState<StudySetPage> {
  int tab = 0;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final st = ref.watch(studyProvider);
    final s = st.sets[widget.testKey];
    final step = st.generating[widget.testKey];
    if (s == null) {
      return CmPage(children: [
        _Back(),
        const CmPageHead(title: 'Studium'),
        CmEmpty(step != null ? 'Sada se připravuje: ${_steps[step]} (${step + 1}/3)…' : 'Tahle sada neexistuje nebo už test proběhl.'),
      ]);
    }
    final store = ref.read(studyProvider.notifier);
    final stale = store.stale(s);
    final t = s.test;
    return CmPage(children: [
      _Back(),
      CmPageHead(
        title: t.subject,
        subtitle: [t.oral ? 'Zkoušení' : 'Test', fmtShort(t.date), relativeDay(t.date, todayIso()), if (t.topic.isNotEmpty) t.topic].join(' · '),
      ),
      if (stale || step != null || st.errors[widget.testKey] != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: CmCard(
            child: Row(children: [
              Expanded(
                child: Text(
                  step != null
                      ? 'Vytvářím novou sadu: ${_steps[step]} (${step + 1}/3). Tahle zůstává, dokud nebude nová hotová.'
                      : st.errors[widget.testKey] ?? 'Zadání testu nebo tvoje poznámky se od vytvoření sady změnily.',
                  style: TextStyle(color: st.errors[widget.testKey] != null && step == null ? cm.c.danger : cm.c.text),
                ),
              ),
              if (step == null) ...[const SizedBox(width: 12), CmButton(label: 'Vytvořit znovu', onPressed: () => store.generate(t))],
            ]),
          ),
        ),
      CmSeg<int>(value: tab, options: const {0: 'Souhrn', 1: 'Kartičky', 2: 'Procvičování'}, onChanged: (v) => setState(() => tab = v)),
      const SizedBox(height: 18),
      switch (tab) {
        0 => CmCard(child: StudyText(s.summary)),
        1 => _Cards(set: s),
        _ => _Quiz(set: s),
      },
    ]);
  }
}

class _Back extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: GestureDetector(onTap: () => context.go('/studium'), child: Text('← Studium', style: TextStyle(fontSize: 13, color: context.cm.c.muted))),
        ),
      );
}

/// Text souhrnu: „## nadpis“, odrážky „- “, **tučné** a vzorce $…$.
class StudyText extends StatelessWidget {
  const StudyText(this.text, {super.key, this.size = 15});
  final String text;
  final double size;

  static List<InlineSpan> inline(String s, TextStyle style) {
    final out = <InlineSpan>[];
    final re = RegExp(r'\*\*(.+?)\*\*|\$([^$\n]+?)\$');
    var pos = 0;
    for (final m in re.allMatches(s)) {
      if (m.start > pos) out.add(TextSpan(text: s.substring(pos, m.start)));
      if (m.group(1) != null) {
        out.add(TextSpan(text: m.group(1), style: const TextStyle(fontWeight: FontWeight.w700)));
      } else {
        out.add(WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Math.tex(m.group(2)!, textStyle: style, onErrorFallback: (_) => Text('\$${m.group(2)}\$', style: style)),
        ));
      }
      pos = m.end;
    }
    if (pos < s.length) out.add(TextSpan(text: s.substring(pos)));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final base = TextStyle(fontSize: size, height: 1.55, color: cm.c.text);
    final blocks = <Widget>[];
    for (final raw in text.split('\n')) {
      final line = raw.trimRight();
      if (line.trim().isEmpty) continue;
      if (line.startsWith('#')) {
        final h = line.replaceFirst(RegExp(r'^#+\s*'), '');
        blocks.add(Padding(
          padding: EdgeInsets.only(top: blocks.isEmpty ? 0 : 18, bottom: 6),
          child: Text(h, style: TextStyle(fontFamily: fontDisplay, fontWeight: FontWeight.w700, fontSize: size + 5, letterSpacing: -0.4, color: cm.c.text)),
        ));
      } else if (RegExp(r'^\s*[-*•]\s+').hasMatch(line)) {
        final body = line.replaceFirst(RegExp(r'^\s*[-*•]\s+'), '');
        blocks.add(Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('•  ', style: base.copyWith(color: cm.c.accent)),
            Expanded(child: Text.rich(TextSpan(style: base, children: inline(body, base)))),
          ]),
        ));
      } else {
        blocks.add(Padding(padding: const EdgeInsets.only(bottom: 8), child: Text.rich(TextSpan(style: base, children: inline(line, base)))));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: blocks);
  }
}

/// Kartičky: klikni pro otočení, pak „Umím“ / „Ještě ne“. Neznámé chodí znovu.
class _Cards extends ConsumerStatefulWidget {
  const _Cards({required this.set});
  final StudySet set;

  @override
  ConsumerState<_Cards> createState() => _CardsState();
}

class _CardsState extends ConsumerState<_Cards> {
  int i = 0;
  bool flipped = false;
  bool onlyUnknown = false;

  List<int> get order => [for (var k = 0; k < widget.set.cards.length; k++) if (!onlyUnknown || !widget.set.known.contains(k)) k];

  void _next() => setState(() {
        flipped = false;
        final o = order;
        i = o.isEmpty ? 0 : (i + 1) % o.length;
      });

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final s = widget.set;
    final o = order;
    final store = ref.read(studyProvider.notifier);
    if (o.isEmpty) {
      return CmCard(
        child: Column(children: [
          Text('Umíš všechny kartičky!', style: TextStyle(fontFamily: fontDisplay, fontWeight: FontWeight.w700, fontSize: 22, color: cm.c.text)),
          const SizedBox(height: 12),
          CmButton(label: 'Projít všechny znovu', onPressed: () => setState(() => onlyUnknown = false)),
        ]),
      );
    }
    final idx = o[i.clamp(0, o.length - 1)];
    final c = s.cards[idx];
    final known = s.known.contains(idx);
    final style = TextStyle(fontSize: flipped ? 18 : 22, height: 1.4, fontWeight: flipped ? FontWeight.w500 : FontWeight.w700, color: cm.c.text);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Text('Kartička ${i.clamp(0, o.length - 1) + 1} z ${o.length} · umíš ${s.known.length} z ${s.cards.length}', style: TextStyle(color: cm.c.muted, fontSize: 13.5)),
        const Spacer(),
        Text('Jen neznámé', style: TextStyle(color: cm.c.muted, fontSize: 13.5)),
        Switch(value: onlyUnknown, onChanged: (v) => setState(() {
              onlyUnknown = v;
              i = 0;
              flipped = false;
            }), activeTrackColor: cm.c.accent, activeThumbColor: cm.c.accentInk),
      ]),
      const SizedBox(height: 10),
      GestureDetector(
        onTap: () => setState(() => flipped = !flipped),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            constraints: const BoxConstraints(minHeight: 240),
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: flipped ? cm.c.accentSoft : cm.c.surface,
              border: Border.all(color: flipped ? cm.c.accent.withValues(alpha: 0.4) : cm.c.border),
              borderRadius: BorderRadius.circular(22),
            ),
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(flipped ? 'Odpověď' : (known ? 'Otázka · umíš' : 'Otázka'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: flipped ? cm.c.accent : cm.c.muted)),
                const SizedBox(height: 12),
                Text.rich(TextSpan(style: style, children: StudyText.inline(flipped ? c.a : c.q, style)), textAlign: TextAlign.center),
                if (!flipped) ...[const SizedBox(height: 16), Text('Klikni pro odpověď', style: TextStyle(fontSize: 12.5, color: cm.c.muted))],
              ]),
            ),
          ),
        ),
      ),
      const SizedBox(height: 14),
      Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: [
        CmButton(label: 'Ještě ne', onPressed: () {
          store.setKnown(s.test.key, idx, false);
          _next();
        }),
        CmButton(label: 'Umím', primary: true, onPressed: () {
          store.setKnown(s.test.key, idx, true);
          _next();
        }),
      ]),
    ]);
  }
}

/// Procvičování: otázky se čtyřmi možnostmi, po odpovědi vysvětlení, na konci výsledek (nejlepší se ukládá).
class _Quiz extends ConsumerStatefulWidget {
  const _Quiz({required this.set});
  final StudySet set;

  @override
  ConsumerState<_Quiz> createState() => _QuizState();
}

class _QuizState extends ConsumerState<_Quiz> {
  int i = 0;
  int right = 0;
  int? picked;
  late List<int> order = _shuffle();

  List<int> _shuffle() => [for (var k = 0; k < widget.set.quiz.length; k++) k]..shuffle(math.Random());

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final s = widget.set;
    if (i >= order.length) {
      final pct = (right * 100 / math.max(1, order.length)).round();
      return CmCard(
        child: Column(children: [
          Text('$pct %', style: TextStyle(fontFamily: fontDisplay, fontWeight: FontWeight.w800, fontSize: 48, color: pct >= 75 ? cm.c.accent : cm.c.text)),
          Text('Správně $right z ${order.length}${s.quizBest != null ? ' · nejlépe ${s.quizBest} %' : ''}', style: TextStyle(color: cm.c.muted)),
          const SizedBox(height: 14),
          CmButton(label: 'Zkusit znovu', primary: true, onPressed: () => setState(() {
                i = 0;
                right = 0;
                picked = null;
                order = _shuffle();
              })),
        ]),
      );
    }
    final q = s.quiz[order[i]];
    final base = TextStyle(fontSize: 15.5, height: 1.45, color: cm.c.text);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Otázka ${i + 1} z ${order.length} · správně $right', style: TextStyle(color: cm.c.muted, fontSize: 13.5)),
      const SizedBox(height: 10),
      CmCard(child: Text.rich(TextSpan(style: base.copyWith(fontSize: 19, fontWeight: FontWeight.w700), children: StudyText.inline(q.q, base.copyWith(fontSize: 19))))),
      const SizedBox(height: 10),
      for (var k = 0; k < 4; k++)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: GestureDetector(
            onTap: picked != null
                ? null
                : () => setState(() {
                      picked = k;
                      if (k == q.correct) right++;
                    }),
            child: MouseRegion(
              cursor: picked == null ? SystemMouseCursors.click : SystemMouseCursors.basic,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                decoration: BoxDecoration(
                  color: picked == null
                      ? cm.c.surface
                      : (k == q.correct ? cm.c.accent.withValues(alpha: 0.16) : (k == picked ? cm.c.danger.withValues(alpha: 0.14) : cm.c.surface)),
                  border: Border.all(color: picked != null && k == q.correct ? cm.c.accent : (picked == k ? cm.c.danger : cm.c.border)),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text.rich(TextSpan(style: base, children: [TextSpan(text: '${'ABCD'[k]})  ', style: TextStyle(fontWeight: FontWeight.w700, color: cm.c.muted)), ...StudyText.inline(q.options[k], base)])),
              ),
            ),
          ),
        ),
      if (picked != null) ...[
        const SizedBox(height: 4),
        Text(picked == q.correct ? 'Správně!' : 'Špatně.', style: TextStyle(fontWeight: FontWeight.w700, color: picked == q.correct ? cm.c.accent : cm.c.danger)),
        if (q.why.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text.rich(TextSpan(style: base.copyWith(color: cm.c.muted), children: StudyText.inline(q.why, base)))),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: CmButton(
            label: i + 1 < order.length ? 'Další otázka' : 'Výsledek',
            primary: true,
            onPressed: () => setState(() {
              if (i + 1 >= order.length) ref.read(studyProvider.notifier).quizDone(s.test.key, right, order.length);
              i++;
              picked = null;
            }),
          ),
        ),
      ],
    ]);
  }
}
