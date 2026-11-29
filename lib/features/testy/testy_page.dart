import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/shell.dart';
import '../../data/personal/personal_store.dart';
import '../../theme/cm_icon.dart';
import '../../theme/cm_theme.dart';
import '../../theme/hues.dart';
import '../../util/dates.dart';
import '../../widgets/cm_widgets.dart';
import '../../widgets/items.dart';
import '../trida/class_pages.dart' show ClassTestsSection;
import '../ukoly/item_dialogs.dart';
import '../ukoly/ukoly_page.dart' show SplitRows;
import '../znamky/marks_widgets.dart' show CmChip, CmRows;

/// Nadpis skupiny podle týdne: „Tento týden“, „Příští týden“, „Týden od 7. 12.“
String weekLabel(String date, String today) {
  final m = mondayOf(date), thisWeek = mondayOf(today);
  if (m == thisWeek) return 'Tento týden';
  if (m == addDays(thisWeek, 7)) return 'Příští týden';
  return 'Týden od ${fmtShort(m)}';
}

class TestyPage extends ConsumerStatefulWidget {
  const TestyPage({super.key});

  @override
  ConsumerState<TestyPage> createState() => _TestyPageState();
}

class _TestyPageState extends ConsumerState<TestyPage> {
  bool history = false;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final today = todayIso();
    final tests = ref.watch(personalProvider).tests;
    final upcoming = tests.where((t) => t.date.compareTo(today) >= 0).toList()..sort((a, b) => a.date.compareTo(b.date));
    final past = tests.where((t) => t.date.compareTo(today) < 0).toList()..sort((a, b) => b.date.compareTo(a.date));

    final groups = <String, List<PTest>>{};
    for (final t in upcoming) {
      (groups[weekLabel(t.date, today)] ??= []).add(t);
    }

    Widget item(PTest t, {required bool isPast}) => CmItem(
          leading: DateBadge(t.date),
          title: t.subject,
          meta: [
            CmChip(isPast ? '${fmtShort(t.date)} · ${relativeDay(t.date, today)}' : relativeDay(t.date, today), hue: cm.c.hue(hueFor(t.subject))),
            CmChip(t.oral ? 'Zkoušení' : 'Test'),
            if (t.makeup) const CmChip('Náhradní termín', plain: true),
          ],
          body: t.topic.isEmpty ? null : CmClamp(t.topic),
          actions: [
            if (!isPast) CmIconButton(icon: CmIcons.pen, tooltip: 'Upravit', onTap: () => showTestDialog(context, edit: t)),
            CmIconButton(
              icon: CmIcons.trash,
              tooltip: 'Smazat test nebo zkoušení',
              danger: true,
              onTap: () async {
                if (await confirmDelete(context, t.oral ? 'zkoušení' : 'test')) ref.read(personalProvider.notifier).deleteTest(t.id);
              },
            ),
          ],
        );

    return CmPage(wide: true, children: [
      CmPageHead(
        title: 'Testy a zkoušení',
        subtitle: history ? 'Co už proběhlo' : 'Co tě čeká',
        actions: [CmButton(label: 'Nový test nebo zkoušení', primary: true, onPressed: () => showTestDialog(context))],
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: CmSeg<bool>(value: history, options: const {false: 'Nadcházející', true: 'Historie'}, onChanged: (v) => setState(() => history = v)),
      ),
      if (!history) const ClassTestsSection(),
      if (history)
        past.isEmpty
            ? const CmEmpty('Historie je zatím prázdná. Proběhlé testy a zkoušení se tu schovají, nic se nemaže.')
            : CmRows(children: [for (final t in past) item(t, isPast: true)])
      else if (upcoming.isEmpty)
        const CmEmpty('Žádné testy ani zkoušení. Klid před bouří.')
      else
        for (final e in groups.entries) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
            child: Text(e.key,
                style: TextStyle(fontFamily: fontDisplay, fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: -0.02 * 17, color: e.key == 'Tento týden' ? cm.c.accent : cm.c.text)),
          ),
          SplitRows(children: [for (final t in e.value) item(t, isPast: false)]),
          const SizedBox(height: 28),
        ],
    ]);
  }
}
