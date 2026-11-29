import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/shell.dart';
import '../../data/bakalari/models.dart';
import '../../data/bakalari/normalize.dart';
import '../../data/bakalari/providers.dart';
import '../../data/bakalari/repository.dart';
import '../../data/settings.dart';
import '../../theme/cm_theme.dart';
import '../../theme/hues.dart';
import '../../widgets/cm_widgets.dart';
import 'marks_widgets.dart';
import 'predictor.dart';

enum MarksTab { latest, subjects, predictor, final_ }

enum MarksSort { bakalari, best, worst, newest, abc }

const _sortLabels = {
  MarksSort.bakalari: 'Jak je v Bakalářích',
  MarksSort.best: 'Od nejlepšího průměru',
  MarksSort.worst: 'Od nejhoršího průměru',
  MarksSort.newest: 'Podle nejnovější známky',
  MarksSort.abc: 'Podle abecedy',
};

/// Zobrazit N – pamatuje se v zařízení (na webu pref „marks_n“).
final showNProvider = NotifierProvider<_ShowN, bool>(_ShowN.new);

class _ShowN extends Notifier<bool> {
  @override
  bool build() => ref.read(sharedPrefsProvider).getBool('marks_n') ?? true;
  void set(bool v) {
    ref.read(sharedPrefsProvider).setBool('marks_n', v);
    state = v;
  }
}

final finalMarksProvider = StreamProvider.autoDispose<BkResult<List<FinalTerm>>>((ref) {
  ref.watch(bakalariStatusProvider);
  return ref.watch(bakalariRepoProvider).finalMarks();
});

/// Známka bez číselné hodnoty (N a podobné); procenta a body N nejsou.
bool isN(Mark m) => m.value == null && m.percent == null;

/// Průměr předmětu: z Bakalářů (AverageText), jinak vážený z vypsaných známek.
double? subjectAverage(MarksSubject s) {
  final t = double.tryParse(s.averageText.replaceAll(',', '.'));
  return t ?? weightedAverage(s.marks);
}

class ZnamkyPage extends ConsumerStatefulWidget {
  const ZnamkyPage({super.key});

  @override
  ConsumerState<ZnamkyPage> createState() => _ZnamkyPageState();
}

class _ZnamkyPageState extends ConsumerState<ZnamkyPage> {
  MarksTab tab = MarksTab.latest;
  MarksSort sort = MarksSort.bakalari;
  String? subject;
  int? grade; // 1–5, 0 = N a ostatní
  final search = TextEditingController();
  final expanded = <String>{};

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  bool get filtering => search.text.trim().isNotEmpty || subject != null || grade != null;

  /// Bez diakritiky a malými písmeny (fold() na webu).
  static String fold(String s) {
    const from = 'áčďéěíňóřšťúůýžÁČĎÉĚÍŇÓŘŠŤÚŮÝŽ';
    const to = 'acdeeinorstuuyzACDEEINORSTUUYZ';
    final b = StringBuffer();
    for (final ch in s.split('')) {
      final i = from.indexOf(ch);
      b.write(i >= 0 ? to[i] : ch);
    }
    return b.toString().toLowerCase();
  }

  @override
  Widget build(BuildContext context) {
    final bk = ref.watch(bakalariStatusProvider);
    final showN = ref.watch(showNProvider);
    final cm = context.cm;

    if (!bk.connected) {
      return CmPage(children: [
        const CmPageHead(title: 'Známky', subtitle: 'Tvoje známky a průměry'),
        CmCard(
          child: Row(children: [
            Expanded(child: Text('Známky se načítají z Bakalářů. Přihlas se k nim v Nastavení.', style: TextStyle(color: cm.c.text))),
            const SizedBox(width: 12),
            CmButton(label: 'Otevřít Nastavení', primary: true, onPressed: () => context.go('/nastaveni')),
          ]),
        ),
      ]);
    }

    final result = ref.watch(marksProvider);
    final finals = ref.watch(finalMarksProvider).value?.data ?? const <FinalTerm>[];
    final r = result.value;
    final data = r?.data;
    final hasN = data?.subjects.any((s) => s.marks.any(isN)) ?? false;
    final all = [
      for (final s in data?.subjects ?? const <MarksSubject>[])
        MarksSubject(
          id: s.id,
          name: s.name,
          averageText: s.averageText,
          temporary: s.temporary,
          temporaryNote: s.temporaryNote,
          marks: showN ? s.marks : s.marks.where((m) => !isN(m)).toList(),
        ),
    ].where((s) => s.marks.isNotEmpty).toList();
    final terms = finals.where((t) => t.marks.isNotEmpty).toList();
    if (tab == MarksTab.final_ && terms.isEmpty) tab = MarksTab.latest;

    final avgs = [for (final s in all) subjectAverage(s)].whereType<double>().where((a) => a.isFinite).toList();
    final myOverall = avgs.isEmpty ? null : avgs.reduce((a, b) => a + b) / avgs.length;

    final children = <Widget>[
      CmPageHead(
        title: 'Známky',
        subtitle: 'Tvoje známky a průměry',
        actions: [
          if (hasN)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Text('Zobrazit N', style: TextStyle(fontSize: 13.5, color: cm.c.muted)),
              const SizedBox(width: 6),
              Switch(value: showN, onChanged: (v) => ref.read(showNProvider.notifier).set(v), activeTrackColor: cm.c.accent, activeThumbColor: cm.c.accentInk),
            ]),
        ],
      ),
      if (r?.error != null) Padding(padding: const EdgeInsets.only(bottom: 20), child: SyncNotice(error: r!.error!, hasData: data != null)),
      if (result.isLoading && r == null) const _Skeleton(),
      if (data != null && all.isEmpty) const CmEmpty('Zatím žádné známky.'),
    ];

    if (all.isNotEmpty) {
      if (myOverall != null) {
        children.add(Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Wrap(spacing: 8, children: [
            Tooltip(
              message: 'Průměr z průměrů všech předmětů',
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(color: cm.c.surface, border: Border.all(color: cm.c.border), borderRadius: BorderRadius.circular(999)),
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: 'Můj průměr  ', style: TextStyle(fontSize: 12, color: cm.c.muted)),
                  TextSpan(text: cs2(myOverall), style: TextStyle(fontFamily: fontDisplay, fontSize: 16, fontWeight: FontWeight.w700, color: cm.c.text)),
                ])),
              ),
            ),
          ]),
        ));
      }
      children.add(_Tabs(
        value: tab,
        tabs: {MarksTab.latest: 'Nejnovější', MarksTab.subjects: 'Podle předmětů', MarksTab.predictor: 'Předvídač', if (terms.isNotEmpty) MarksTab.final_: 'Vysvědčení'},
        onChanged: (t) => setState(() => tab = t),
      ));
      children.add(const SizedBox(height: 18));
      switch (tab) {
        case MarksTab.latest:
          children.addAll(_latest(context, all));
        case MarksTab.subjects:
          children.addAll(_bySubject(context, all, showN));
        case MarksTab.predictor:
          children.add(MarkPredictor(subjects: all));
        case MarksTab.final_:
          children.addAll(_final(context, terms));
      }
    }
    return CmPage(wide: true, children: children);
  }

  List<Widget> _latest(BuildContext context, List<MarksSubject> all) {
    final latest = all.expand((s) => s.marks).toList()
      ..sort((a, b) {
        final d = b.date.compareTo(a.date);
        return d != 0 ? d : (int.tryParse(b.id) ?? 0).compareTo(int.tryParse(a.id) ?? 0);
      });
    final rows = latest.take(8).toList();
    return [
      const CmSectionHead('Poslední známky'),
      // .card.rows.split: na širokém okně dlaždice vedle sebe (min. 440 px)
      LayoutBuilder(builder: (context, c) {
        if (context.isMobile) return CmRows(children: [for (final m in rows) MarkRow(mark: m, showSubject: true)]);
        final cols = (c.maxWidth / 440).floor().clamp(1, 4);
        final w = (c.maxWidth - (cols - 1) * 12) / cols;
        return Wrap(spacing: 12, runSpacing: 12, children: [
          for (final m in rows) SizedBox(width: w, child: CmRows(children: [MarkRow(mark: m, showSubject: true)])),
        ]);
      }),
    ];
  }

  List<Widget> _bySubject(BuildContext context, List<MarksSubject> all, bool showN) {
    final cm = context.cm;
    final q = fold(search.text.trim());
    bool matches(Mark m, String subject) => q.isEmpty || fold('${m.caption} ${m.theme} $subject ${m.text}').contains(q);
    int g(Mark m) => m.value == null ? (m.percent == null ? 0 : -1) : gradeOf(m.value)!;

    var subjects = [
      for (final s in all)
        if (subject == null || s.name == subject)
          (s, s.marks.where((m) => matches(m, s.name) && (grade == null || g(m) == grade)).toList()),
    ].where((x) => x.$2.isNotEmpty).toList();

    String newest(List<Mark> ms) => ms.fold('', (a, m) => m.date.compareTo(a) > 0 ? m.date : a);
    switch (sort) {
      case MarksSort.best:
        subjects.sort((a, b) => (subjectAverage(a.$1) ?? 9).compareTo(subjectAverage(b.$1) ?? 9));
      case MarksSort.worst:
        subjects.sort((a, b) => (subjectAverage(b.$1) ?? 0).compareTo(subjectAverage(a.$1) ?? 0));
      case MarksSort.abc:
        subjects.sort((a, b) => _ZnamkyPageState.fold(a.$1.name).compareTo(_ZnamkyPageState.fold(b.$1.name)));
      case MarksSort.newest:
        subjects.sort((a, b) => newest(b.$2).compareTo(newest(a.$2)));
      case MarksSort.bakalari:
        break;
    }

    Widget dropdown<T>(String label, T? value, Map<T?, String> options, ValueChanged<T?> onChanged) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(left: 1, bottom: 7), child: Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: cm.c.muted))),
          Container(
            height: 44,
            constraints: const BoxConstraints(minWidth: 180),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(color: cm.c.surface2, borderRadius: BorderRadius.circular(14)),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<T?>(
                value: value,
                borderRadius: BorderRadius.circular(14),
                dropdownColor: cm.c.surface,
                style: TextStyle(fontSize: 14, color: cm.c.text, fontFamily: fontBody),
                items: [for (final e in options.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: onChanged,
              ),
            ),
          ),
        ]);

    final out = <Widget>[
      SizedBox(
        height: 50,
        child: TextField(
          controller: search,
          onChanged: (_) => setState(() {}),
          style: TextStyle(fontSize: 15, color: cm.c.text),
          cursorColor: cm.c.accent,
          decoration: InputDecoration(
            hintText: 'Hledat známku, předmět nebo téma…',
            hintStyle: TextStyle(color: cm.c.muted.withValues(alpha: 0.8)),
            filled: true,
            fillColor: cm.c.surface2,
            contentPadding: const EdgeInsets.symmetric(horizontal: 17, vertical: 15),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: cm.c.accent)),
          ),
        ),
      ),
      const SizedBox(height: 22),
      Wrap(spacing: 12, runSpacing: 12, children: [
        dropdown<MarksSort>('Řadit předměty', sort, {for (final e in _sortLabels.entries) e.key: e.value}, (v) => setState(() => sort = v ?? MarksSort.bakalari)),
        dropdown<String>('Předmět', subject, {null: 'Vše', for (final s in all) s.name: s.name}, (v) => setState(() => subject = v)),
        dropdown<int>('Známka', grade, {null: 'Vše', for (final n in [1, 2, 3, 4, 5]) n: '$n', if (showN) 0: 'N a ostatní'}, (v) => setState(() => grade = v)),
      ]),
      const SizedBox(height: 26),
    ];
    if (subjects.isEmpty) out.add(const CmEmpty('Nic takového jsem nenašel.'));

    for (final (s, marks) in subjects) {
      final hue = cm.c.hue(hueFor(s.name));
      final avg = subjectAverage(s);
      final sorted = [...marks]..sort((a, b) => b.date.compareTo(a.date));
      final open = filtering || expanded.contains(s.id);
      final shown = open ? sorted : sorted.take(3).toList();
      out.add(Padding(
        padding: const EdgeInsets.only(bottom: 26),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // .subject-head
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              Container(width: 9, height: 9, decoration: BoxDecoration(color: hue, shape: BoxShape.circle)),
              const SizedBox(width: 9),
              Flexible(child: Text(s.name, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: fontDisplay, fontSize: 17, fontWeight: FontWeight.w700, color: cm.c.text))),
              if (s.temporary.isNotEmpty) ...[
                const SizedBox(width: 9),
                Tooltip(
                  message: s.temporaryNote.isNotEmpty ? 'Předběžná známka: ${s.temporaryNote}' : 'Předběžná (čtvrtletní) známka zapsaná učitelem',
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(3, 2, 10, 2),
                    decoration: BoxDecoration(color: cm.c.surface, borderRadius: BorderRadius.circular(999), border: Border.all(color: cm.c.borderStrong)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      MarkTile(text: s.temporary, grade: int.tryParse(s.temporary.replaceAll(RegExp(r'[^\d]'), '')), size: 24),
                      const SizedBox(width: 6),
                      Text(s.temporaryNote.isNotEmpty ? s.temporaryNote : 'čtvrtletí', style: TextStyle(fontSize: 12, color: cm.c.muted)),
                    ]),
                  ),
                ),
              ],
              const Spacer(),
              GradeStrip(marks: s.marks),
              const SizedBox(width: 10),
              if (avg != null && avg.isFinite) ...[
                Text('průměr', style: TextStyle(fontSize: 12, color: cm.c.muted)),
                const SizedBox(width: 3),
                Text(cs2(avg), style: TextStyle(fontFamily: fontDisplay, fontSize: 17, fontWeight: FontWeight.w700, color: cm.c.text)),
              ],
            ]),
          ),
          CmRows(children: [
            for (final m in shown) MarkRow(mark: m),
            if (!filtering && sorted.length > 3) _MoreRows(open: open, count: sorted.length - 3, onTap: () => setState(() => open ? expanded.remove(s.id) : expanded.add(s.id))),
          ]),
        ]),
      ));
    }
    return out;
  }

  List<Widget> _final(BuildContext context, List<FinalTerm> terms) {
    final cm = context.cm;
    return [
      const CmSectionHead('Vysvědčení'),
      for (var i = 0; i < terms.length; i++)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: _FinalTerm(term: terms[i], initiallyOpen: i == 0, cm: cm),
        ),
    ];
  }
}

class _FinalTerm extends StatefulWidget {
  const _FinalTerm({required this.term, required this.initiallyOpen, required this.cm});
  final FinalTerm term;
  final bool initiallyOpen;
  final CmTheme cm;

  @override
  State<_FinalTerm> createState() => _FinalTermState();
}

class _FinalTermState extends State<_FinalTerm> {
  late bool open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final t = widget.term;
    return CmCard(
      padded: false,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GestureDetector(
          onTap: () => setState(() => open = !open),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              child: Wrap(spacing: 12, runSpacing: 8, alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text('${t.year} · ${t.semesterName.isNotEmpty ? t.semesterName : t.semester} pololetí', style: TextStyle(fontWeight: FontWeight.w700, color: cm.c.text)),
                Wrap(spacing: 6, children: [
                  if (t.average != null) CmChip('Ø ${cs2(t.average!)}'),
                  if (t.achievement.isNotEmpty) CmChip(t.achievement, plain: true),
                  if (!t.closed) const CmChip('Neuzavřeno', plain: true),
                ]),
              ]),
            ),
          ),
        ),
        if (open) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
            child: LayoutBuilder(builder: (context, c) {
              final cols = (c.maxWidth / 236).floor().clamp(1, 6);
              final w = (c.maxWidth - (cols - 1) * 16) / cols;
              return Wrap(spacing: 16, runSpacing: 8, children: [
                for (final m in t.marks)
                  SizedBox(
                    width: w,
                    child: Row(children: [
                      MarkTile(text: m.text, grade: int.tryParse(m.text.replaceAll(RegExp(r'[^\d]'), '')), size: 34),
                      const SizedBox(width: 10),
                      Expanded(child: Text(m.subject, style: TextStyle(fontSize: 14.5, color: cm.c.text))),
                    ]),
                  ),
              ]);
            }),
          ),
          if (t.absent > 0 || t.notExcused > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
              child: Text('Zameškáno ${t.absent} hod., z toho neomluveno ${t.notExcused}.', style: TextStyle(fontSize: 13, color: cm.c.muted)),
            ),
        ],
      ]),
    );
  }
}

/// .more-rows – „Další známky (n)“ s + / –
class _MoreRows extends StatefulWidget {
  const _MoreRows({required this.open, required this.count, required this.onTap});
  final bool open;
  final int count;
  final VoidCallback onTap;

  @override
  State<_MoreRows> createState() => _MoreRowsState();
}

class _MoreRowsState extends State<_MoreRows> {
  bool hover = false;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final color = hover ? cm.c.text : cm.c.muted;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => hover = true),
      onExit: (_) => setState(() => hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          color: hover ? cm.c.text.withValues(alpha: 0.035) : Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Row(children: [
            Expanded(child: Text(widget.open ? 'Méně známek' : 'Další známky (${widget.count})', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: color))),
            Text(widget.open ? '–' : '+', style: TextStyle(fontSize: 18, height: 1, color: color)),
          ]),
        ),
      ),
    );
  }
}

/// .mtabs – záložky jako pilulky; vybraná je plná (barva textu).
class _Tabs<T> extends StatelessWidget {
  const _Tabs({required this.value, required this.tabs, required this.onChanged});
  final T value;
  final Map<T, String> tabs;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final mobile = context.isMobile;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        for (final e in tabs.entries) ...[
          if (e.key != tabs.keys.first) const SizedBox(width: 8),
          GestureDetector(
            onTap: () => onChanged(e.key),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: EdgeInsets.symmetric(horizontal: mobile ? 15 : 18, vertical: mobile ? 8 : 9),
                decoration: BoxDecoration(
                  color: e.key == value ? cm.c.text : cm.c.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: e.key == value ? cm.c.text : cm.c.borderStrong),
                ),
                child: Text(e.value, style: TextStyle(fontSize: mobile ? 13.5 : 14, fontWeight: FontWeight.w600, color: e.key == value ? cm.c.surface : cm.c.muted)),
              ),
            ),
          ),
        ],
      ]),
    );
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) {
    final c = context.cm.c;
    return Column(children: [
      for (var i = 0; i < 5; i++)
        Container(height: 68, margin: const EdgeInsets.only(bottom: 8), decoration: BoxDecoration(color: mix(c.surface2, 0.7, c.bg), borderRadius: BorderRadius.circular(16))),
    ]);
  }
}
