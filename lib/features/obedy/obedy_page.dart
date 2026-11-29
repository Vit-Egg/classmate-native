import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/shell.dart';
import '../../data/strava/strava.dart';
import '../../theme/cm_theme.dart';
import '../../util/dates.dart';
import '../../widgets/cm_widgets.dart';
import '../znamky/marks_widgets.dart' show CmChip, CmRows;

/// "82 Kč", "79,50 Kč"
String kc(double n) => '${n.toStringAsFixed(2).replaceAll('.', ',').replaceAll(',00', '')} Kč';

/// Termín objednávky „27. 11. 23:59“
String deadlineText(String s) {
  final t = DateTime.tryParse(s)?.toLocal();
  if (t == null) return '';
  return '${t.day}. ${t.month}. ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

class ObedyPage extends ConsumerWidget {
  const ObedyPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cm = context.cm;
    final acc = ref.watch(stravaAccountProvider);
    final st = ref.watch(lunchProvider);
    final menu = st.menu;

    if (acc.hasValue && acc.value == null) {
      return CmPage(children: [
        const CmPageHead(title: 'Obědy', subtitle: 'Jídelníček a objednávky ze Strava.cz'),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: CmCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Strava.cz zatím není zapnutá', style: cm.section),
              const SizedBox(height: 6),
              Text('Obědy si zapínáš sám v Nastavení, stačí číslo jídelny a přihlašovací údaje ke Strava.cz.', style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
              const SizedBox(height: 16),
              CmButton(label: 'Zapnout v Nastavení', primary: true, onPressed: () => context.go('/nastaveni')),
            ]),
          ),
        ),
      ]);
    }

    final today = todayIso();
    final upcoming = (menu?.days ?? const <LunchDay>[]).where((d) => d.date.compareTo(today) >= 0 && (d.meals.isNotEmpty || d.closed)).take(21).toList();
    final ordered = upcoming.fold(0, (n, d) => n + d.meals.where((m) => m.ordered).length);

    final children = <Widget>[
      CmPageHead(
        title: 'Obědy',
        subtitle: menu?.canteenName.isNotEmpty == true ? menu!.canteenName : 'Jídelníček a objednávky ze Strava.cz',
        actions: [CmButton(label: st.loading ? 'Načítám…' : 'Obnovit', onPressed: st.loading ? null : () => ref.read(lunchProvider.notifier).refresh(force: true))],
      ),
      if (st.error != null) Padding(padding: const EdgeInsets.only(bottom: 18), child: Text(st.error!, style: TextStyle(color: cm.c.danger))),
    ];
    if (menu == null) {
      children.add(st.loading ? const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator())) : const CmEmpty('Jídelníček se nepodařilo načíst.'));
      return CmPage(wide: true, children: children);
    }
    if (menu.anon) {
      children.add(ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: CmCard(
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Jídelníček bez přihlášení', style: TextStyle(fontWeight: FontWeight.w700, color: cm.c.text)),
                Text('Kredit a objednávky uvidíš po přihlášení ke Strava.cz.', style: TextStyle(fontSize: 13, color: cm.c.muted)),
              ]),
            ),
            CmButton(label: 'Přihlásit se', onPressed: () => context.go('/nastaveni')),
          ]),
        ),
      ));
    } else {
      Widget stat(String l, String v) => Container(
            width: 204,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            decoration: BoxDecoration(color: cm.c.surface, border: Border.all(color: cm.c.border), borderRadius: BorderRadius.circular(20)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: cm.c.muted)),
              const SizedBox(height: 4),
              Text(v, style: TextStyle(fontFamily: fontDisplay, fontSize: 22, fontWeight: FontWeight.w800, color: cm.c.text)),
            ]),
          );
      children.add(Wrap(spacing: 12, runSpacing: 12, children: [stat('Kredit', kc(menu.credit)), stat('Objednáno', '$ordered')]));
    }
    children.add(const SizedBox(height: 28));

    if (upcoming.isEmpty) {
      children.add(const CmEmpty('Jídelníček zatím nic nenabízí.'));
    } else {
      children.add(LayoutBuilder(builder: (context, c) {
        final cols = (c.maxWidth / 488).floor().clamp(1, 4);
        final w = (c.maxWidth - (cols - 1) * 28) / cols;
        return Wrap(spacing: 28, runSpacing: 32, children: [
          for (final d in upcoming)
            SizedBox(
              width: w,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                  child: Text('${dayName(parseIso(d.date).weekday)} ${fmtShort(d.date)}${d.date == today ? ' · dnes' : ''}',
                      style: TextStyle(fontFamily: fontDisplay, fontSize: 17, fontWeight: FontWeight.w700, color: d.date == today ? cm.c.accent : cm.c.text)),
                ),
                if (d.closed || d.meals.isEmpty) const CmEmpty('Jídelna nevaří.') else CmRows(children: [for (final m in d.meals) _MealRow(m: m)]),
              ]),
            ),
        ]);
      }));
    }
    children.add(Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Text('${menu.anon ? '' : 'Jídelny si objednávky předávají s prodlevou, změna se v Strava.cz může propsat později. '}Propojení spravuješ v Nastavení.',
          style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
    ));
    return CmPage(wide: true, children: children);
  }
}

class _MealRow extends ConsumerStatefulWidget {
  const _MealRow({required this.m});
  final Meal m;

  @override
  ConsumerState<_MealRow> createState() => _MealRowState();
}

class _MealRowState extends ConsumerState<_MealRow> {
  bool busy = false;

  Future<void> _toggle() async {
    setState(() => busy = true);
    final err = await ref.read(lunchProvider.notifier).order(widget.m, !widget.m.ordered);
    if (!mounted) return;
    setState(() => busy = false);
    if (err != null) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(err)));
  }

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final m = widget.m;
    final canAct = !m.soup && ((m.ordered && m.canCancel) || (!m.ordered && m.canOrder));
    final meta = TextStyle(fontSize: 13, color: cm.c.muted);
    return Container(
      color: m.ordered ? cm.c.accentSoft : null,
      padding: EdgeInsets.symmetric(horizontal: context.isMobile ? 14 : 20, vertical: context.isMobile ? 13 : 16),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(m.name, style: TextStyle(fontWeight: FontWeight.w600, color: cm.c.text)),
            const SizedBox(height: 4),
            Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              CmChip(m.soup ? 'Polévka' : m.label, plain: true),
              if (m.price > 0) Text(kc(m.price), style: meta),
              if (m.ordered) CmChip('objednáno', hue: cm.c.accent),
              if (m.deadline.isNotEmpty && (m.canOrder || m.canCancel) && deadlineText(m.deadline).isNotEmpty) Text('do ${deadlineText(m.deadline)}', style: meta),
              if (m.allergens.isNotEmpty) Tooltip(message: m.allergens.join(', '), child: Text('alergeny: ${m.allergens.length}', style: meta)),
            ]),
          ]),
        ),
        if (canAct) ...[
          const SizedBox(width: 12),
          CmButton(label: busy ? (m.ordered ? 'Ruším…' : 'Ukládám…') : (m.ordered ? 'Zrušit' : 'Objednat'), primary: !m.ordered, onPressed: busy ? null : _toggle),
        ],
      ]),
    );
  }
}

/// Stručný oběd na Dnes (LunchWidget): dnes, po 14. hodině zítra.
class LunchToday extends ConsumerWidget {
  const LunchToday({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cm = context.cm;
    final menu = ref.watch(lunchProvider).menu;
    if (menu == null) return const SizedBox.shrink();
    final now = DateTime.now();
    final today = isoDate(now);
    final pick = menu.days.where((d) => d.date.compareTo(now.hour >= 14 ? addDays(today, 1) : today) >= 0 && d.meals.isNotEmpty).firstOrNull;
    if (pick == null) return const CmEmpty('Na nejbližší dny jídelníček nic nemá.');
    final meals = pick.meals.where(isLunch).toList();
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
      decoration: BoxDecoration(color: cm.c.surface, border: Border.all(color: cm.c.border), borderRadius: BorderRadius.circular(cmRadius), boxShadow: cm.shadow),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          CmChip(pick.date == today ? 'dnes' : '${dayName(parseIso(pick.date).weekday)} ${fmtShort(pick.date)}'),
          if (!menu.anon) ...[const SizedBox(width: 8), Text('kredit ${kc(menu.credit)}', style: TextStyle(fontSize: 12.5, color: cm.c.muted))],
        ]),
        const SizedBox(height: 10),
        for (var i = 0; i < meals.length; i++)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 9),
            decoration: BoxDecoration(border: i == 0 ? null : Border(top: BorderSide(color: cm.c.border))),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: context.isMobile ? 64 : 84,
                child: Text((meals[i].soup ? 'Polévka' : meals[i].label).toUpperCase(),
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.48, color: meals[i].ordered ? cm.c.accent : cm.c.muted)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(meals[i].name,
                    style: TextStyle(fontSize: 14.5, height: 1.4, fontWeight: meals[i].ordered ? FontWeight.w600 : FontWeight.w400, color: meals[i].soup ? cm.c.muted : cm.c.text)),
              ),
              if (meals[i].price > 0) ...[const SizedBox(width: 12), Text(kc(meals[i].price), style: TextStyle(fontSize: 13, color: cm.c.muted))],
            ]),
          ),
      ]),
    );
  }
}

/// Nastavení → Strava.cz
class StravaCard extends ConsumerStatefulWidget {
  const StravaCard({super.key});

  @override
  ConsumerState<StravaCard> createState() => _StravaCardState();
}

class _StravaCardState extends ConsumerState<StravaCard> {
  final canteen = TextEditingController();
  final user = TextEditingController();
  final pass = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    canteen.dispose();
    user.dispose();
    pass.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    setState(() {
      busy = true;
      error = null;
    });
    final err = await ref.read(lunchProvider.notifier).connect(canteen.text, user.text, pass.text);
    if (!mounted) return;
    pass.clear();
    setState(() {
      busy = false;
      error = err;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final acc = ref.watch(stravaAccountProvider).value;
    if (acc != null) {
      return CmCard(
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(acc.anon ? 'Jídelna ${acc.canteen} (jen jídelníček)' : 'Jídelna ${acc.canteen} · ${acc.username}', style: TextStyle(fontWeight: FontWeight.w600, color: cm.c.text)),
              Text(acc.anon ? 'Pro kredit a objednávky se přihlas jménem a heslem.' : 'Objednávky jdou přímo z aplikace.', style: TextStyle(fontSize: 13, color: cm.c.muted)),
            ]),
          ),
          CmButton(label: 'Odpojit', onPressed: () => ref.read(lunchProvider.notifier).disconnect()),
        ]),
      );
    }
    return CmCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Stačí číslo jídelny (jídelníček). Se jménem a heslem ke Strava.cz uvidíš i kredit a můžeš objednávat. Heslo zůstane jen v zabezpečeném úložišti zařízení.',
            style: TextStyle(fontSize: 13, color: cm.c.muted)),
        const SizedBox(height: 14),
        CmField(controller: canteen, label: 'Číslo jídelny', keyboardType: TextInputType.number),
        const SizedBox(height: 10),
        CmField(controller: user, label: 'Uživatelské jméno (nepovinné)', autofill: const [AutofillHints.username]),
        const SizedBox(height: 10),
        CmField(controller: pass, label: 'Heslo (nepovinné)', obscure: true, autofill: const [AutofillHints.password], onSubmitted: (_) => _connect()),
        if (error != null) ...[const SizedBox(height: 10), Text(error!, style: TextStyle(fontSize: 13, color: cm.c.danger))],
        const SizedBox(height: 14),
        Align(alignment: Alignment.centerLeft, child: CmButton(label: busy ? 'Ověřuji…' : 'Propojit Strava.cz', primary: true, onPressed: busy ? null : _connect)),
      ]),
    );
  }
}
