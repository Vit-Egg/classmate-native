import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/shell.dart';
import '../../data/bakalari/models.dart';
import '../../data/bakalari/providers.dart';
import '../../data/bakalari/repository.dart';
import '../../data/settings.dart';
import '../../theme/cm_theme.dart';
import '../../theme/hues.dart';
import '../../util/dates.dart';
import '../../widgets/cm_widgets.dart';
import 'timetable_view.dart';

enum TtTab { tento, pristi, staly }

const _tabLabels = {TtTab.tento: 'Tento týden', TtTab.pristi: 'Příští týden', TtTab.staly: 'Stálý rozvrh'};

/// Stav stránky: záložka nebo přesně vybraný týden (šipkami).
class _RozvrhState {
  const _RozvrhState({this.tab, this.picked});
  final TtTab? tab;
  final String? picked;
}

final _rozvrhStateProvider = NotifierProvider<_RozvrhCtl, _RozvrhState>(_RozvrhCtl.new);

class _RozvrhCtl extends Notifier<_RozvrhState> {
  @override
  _RozvrhState build() => const _RozvrhState();
  void tab(TtTab t) => state = _RozvrhState(tab: t);
  void pick(String monday) => state = _RozvrhState(picked: monday);
}

/// Zobrazení na šířku / na výšku – pamatuje se v zařízení (jako cookie tt_view na webu).
final ttVerticalProvider = NotifierProvider<_TtVertical, bool>(_TtVertical.new);

class _TtVertical extends Notifier<bool> {
  @override
  bool build() => ref.read(sharedPrefsProvider).getString('tt_view') == 'v';
  void set(bool v) {
    ref.read(sharedPrefsProvider).setString('tt_view', v ? 'v' : 'h');
    state = v;
  }
}

/// Po konci posledního vyučování v týdnu se bez výslovné volby záložky rovnou ukáže příští týden.
bool weekIsOver(Timetable tt) {
  final real = tt.lessons.where((l) => l.change?.kind != ChangeKind.cancelled && l.subjectId.isNotEmpty).toList();
  if (real.isEmpty) return false;
  final last = real.map((l) => l.day).reduce((a, b) => a > b ? a : b);
  final dow = DateTime.now().weekday;
  if (dow > last) return true;
  if (dow < last) return false;
  final ends = real.where((l) => l.day == last).map((l) => tt.hours.where((h) => h.hour == l.hour).firstOrNull?.end ?? '0:00').map(toMinutes);
  return nowMinutes() >= ends.reduce((a, b) => a > b ? a : b);
}

class RozvrhPage extends ConsumerWidget {
  const RozvrhPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(_rozvrhStateProvider);
    final bk = ref.watch(bakalariStatusProvider);
    final vertical = ref.watch(ttVerticalProvider);
    final today = todayIso();
    final thisMonday = mondayOf(today);
    final nextMonday = addDays(thisMonday, 7);

    if (!bk.connected) {
      return CmPage(children: [
        const CmPageHead(title: 'Rozvrh', subtitle: 'Aktuální rozvrh z Bakalářů včetně změn'),
        _ConnectNotice(onOpen: () => context.go('/nastaveni')),
      ]);
    }

    // bez výslovné volby: tento týden, po konci vyučování příští
    var tab = st.tab ?? TtTab.tento;
    AsyncValue<BkResult<Timetable>> result;
    if (st.picked != null) {
      result = ref.watch(weekTimetableProvider(st.picked!));
    } else if (tab == TtTab.staly) {
      result = ref.watch(permanentTimetableProvider);
    } else {
      result = ref.watch(weekTimetableProvider(tab == TtTab.pristi ? nextMonday : thisMonday));
      final data = result.value?.data;
      if (st.tab == null && tab == TtTab.tento && data != null && weekIsOver(data)) {
        tab = TtTab.pristi;
        result = ref.watch(weekTimetableProvider(nextMonday));
      }
    }

    final permanent = st.picked == null && tab == TtTab.staly;
    final monday = st.picked ?? (permanent ? null : (tab == TtTab.pristi ? nextMonday : thisMonday));
    final pickerMonday = monday ?? thisMonday;
    final min = addDays(today, -365), max = addDays(today, 365);
    final subtitle = st.picked != null
        ? 'Týden ${fmtShort(st.picked!)} – ${fmtShort(addDays(st.picked!, 4))}'
        : permanent
            ? 'Základní rozvrh bez změn a suplování.'
            : 'Aktuální rozvrh z Bakalářů včetně změn';

    final r = result.value;
    final cm = context.cm;

    return CmPage(wide: true, children: [
      CmPageHead(title: 'Rozvrh', subtitle: subtitle),
      // .toolbar
      Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: Wrap(spacing: 12, runSpacing: context.isMobile ? 10 : 12, alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
          CmSeg<TtTab>(
            value: st.picked == null ? tab : null,
            options: _tabLabels,
            onChanged: (t) => ref.read(_rozvrhStateProvider.notifier).tab(t),
          ),
          _WeekPicker(
            monday: pickerMonday,
            active: st.picked != null,
            canPrev: addDays(pickerMonday, -7).compareTo(min) >= 0,
            canNext: addDays(pickerMonday, 7).compareTo(max) <= 0,
            onPick: (m) => ref.read(_rozvrhStateProvider.notifier).pick(m),
            first: parseIso(min),
            last: parseIso(max),
          ),
          if (!context.isMobile)
            CmSeg<bool>(
              value: vertical,
              options: const {false: 'Horizontálně', true: 'Vertikálně'},
              onChanged: (v) => ref.read(ttVerticalProvider.notifier).set(v),
            ),
        ]),
      ),
      if (r?.error != null) Padding(padding: const EdgeInsets.only(bottom: 20), child: SyncNotice(error: r!.error!, hasData: r.data != null)),
      if (result.isLoading && r == null) const _TimetableSkeleton(),
      if (r?.data != null)
        TimetableView(tt: r!.data!, monday: monday, permanent: permanent, vertical: vertical)
      else if (r != null && r.error == null)
        const CmEmpty('V tomhle rozvrhu zatím nic není.'),
      if (r?.fetchedAt != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('Načteno ${_ago(r!.fetchedAt!)}', style: TextStyle(fontSize: 12, color: cm.c.muted)),
        ),
    ]);
  }

  static String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'právě teď';
    if (d.inHours < 1) return 'před ${d.inMinutes} min';
    if (d.inDays < 1) return 'před ${d.inHours} h';
    return '${t.day}. ${t.month}. v ${t.hour}:${t.minute.toString().padLeft(2, '0')}';
  }
}

class _ConnectNotice extends StatelessWidget {
  const _ConnectNotice({required this.onOpen});
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => CmCard(
        child: Row(children: [
          Expanded(child: Text('Rozvrh se načítá z Bakalářů. Přihlas se k nim v Nastavení.', style: TextStyle(color: context.cm.c.text))),
          const SizedBox(width: 12),
          CmButton(label: 'Otevřít Nastavení', primary: true, onPressed: onOpen),
        ]),
      );
}

/// .week-pick: šipky o týden a výběr dne v kalendáři.
class _WeekPicker extends StatelessWidget {
  const _WeekPicker({required this.monday, required this.active, required this.canPrev, required this.canNext, required this.onPick, required this.first, required this.last});
  final String monday;
  final bool active;
  final bool canPrev;
  final bool canNext;
  final ValueChanged<String> onPick;
  final DateTime first;
  final DateTime last;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    Widget arrow(String t, bool enabled, String to, String label) => Tooltip(
          message: label,
          child: GestureDetector(
            onTap: enabled ? () => onPick(to) : null,
            child: MouseRegion(
              cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
              child: SizedBox(
                width: 36,
                height: 36,
                child: Center(child: Text(t, style: TextStyle(fontSize: 20, height: 1, color: enabled ? cm.c.muted : cm.c.muted.withValues(alpha: 0.4)))),
              ),
            ),
          ),
        );
    return Row(mainAxisSize: MainAxisSize.min, children: [
      arrow('‹', canPrev, addDays(monday, -7), 'Předchozí týden'),
      const SizedBox(width: 4),
      GestureDetector(
        onTap: () async {
          final d = await showDatePicker(context: context, initialDate: parseIso(monday), firstDate: first, lastDate: last, locale: const Locale('cs'));
          if (d != null) onPick(mondayOf(isoDate(d)));
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: cm.c.surface2,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: active ? cm.c.accent : Colors.transparent),
            ),
            child: Text('${fmtShort(monday)} – ${fmtShort(addDays(monday, 4))} ${monday.substring(0, 4)}', style: TextStyle(fontSize: 15, color: cm.c.text)),
          ),
        ),
      ),
      const SizedBox(width: 4),
      arrow('›', canNext, addDays(monday, 7), 'Další týden'),
    ]);
  }
}

class _TimetableSkeleton extends StatelessWidget {
  const _TimetableSkeleton();

  @override
  Widget build(BuildContext context) {
    final c = context.cm.c;
    return Column(children: [
      for (var i = 0; i < 6; i++)
        Container(height: 76, margin: const EdgeInsets.only(bottom: 8), decoration: BoxDecoration(color: mix(c.surface2, 0.7, c.bg), borderRadius: BorderRadius.circular(16))),
    ]);
  }
}
