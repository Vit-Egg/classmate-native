import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/notifier.dart';
import '../../app/shell.dart';
import '../../data/settings.dart';
import '../../theme/cm_theme.dart';
import '../../widgets/cm_widgets.dart';
import '../obedy/obedy_page.dart' show StravaCard;
import '../studium/study_key.dart';
import '../trida/class_pages.dart' show ClassCard;
import 'bakalari_card.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final ctl = ref.read(settingsProvider.notifier);
    final cm = context.cm;

    return CmPage(children: [
      const CmPageHead(title: 'Nastavení'),
      const CmSectionHead('Bakaláři'),
      const BakalariCard(),
      if (s.lunch) ...[
        const SizedBox(height: 32),
        const CmSectionHead('Obědy (Strava.cz)'),
        const StravaCard(),
      ],
      if (s.study) ...[
        const SizedBox(height: 32),
        const CmSectionHead('Studium s AI'),
        const StudyKeyCard(),
      ],
      const SizedBox(height: 32),
      const CmSectionHead('Oznámení'),
      Consumer(builder: (context, ref, _) {
        final n = ref.watch(notifyPrefsProvider);
        final nc = ref.read(notifyPrefsProvider.notifier);
        return CmCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Switch(label: 'Nové známky', value: n.marks, onChanged: (v) => nc.set(marks: v)),
            _Switch(label: 'Zprávy v Komens a na nástěnce', value: n.komens, onChanged: (v) => nc.set(komens: v)),
            _Switch(label: 'Suplování a změny v rozvrhu na dnes a zítra', value: n.changes, onChanged: (v) => nc.set(changes: v)),
            const SizedBox(height: 14),
            Text('Jak často se ptát Bakalářů', style: TextStyle(fontWeight: FontWeight.w600, color: cm.c.text)),
            const SizedBox(height: 10),
            CmSeg<int>(value: n.interval, options: {for (final m in checkIntervals) m: '$m min'}, onChanged: (v) => nc.set(interval: v)),
            const SizedBox(height: 6),
            InkWell(
              onTap: () => nc.set(beforeBreaks: !n.beforeBreaks),
              borderRadius: BorderRadius.circular(8),
              child: Row(children: [
                Checkbox(
                  value: n.beforeBreaks,
                  onChanged: (v) => nc.set(beforeBreaks: v ?? false),
                  activeColor: cm.c.accent,
                  checkColor: cm.c.accentInk,
                  side: BorderSide(color: cm.c.borderStrong, width: 2),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
                ),
                Expanded(child: Text('Ve škole navíc 2 minuty před každou přestávkou', style: TextStyle(color: cm.c.text))),
              ]),
            ),
            const SizedBox(height: 4),
            Text(
              'Classmate se ptá, dokud běží (i schovaný v liště nebo na pozadí). Dotazy jsou rozložené v čase, aby školní server nezahlcovaly. '
              'Častější kontrola znamená rychlejší oznámení, ale na telefonu víc baterie a dat; 5 minut je nejkratší rozumný interval.',
              style: TextStyle(fontSize: 12.5, color: cm.c.muted),
            ),
            const SizedBox(height: 10),
            CmButton(label: 'Zkontrolovat teď', onPressed: () => ref.read(notifierProvider).check()),
          ]),
        );
      }),
      const SizedBox(height: 32),
      const CmSectionHead('Vzhled'),
      CmCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Motiv', style: TextStyle(fontWeight: FontWeight.w600, color: cm.c.text)),
          const SizedBox(height: 10),
          CmSeg<ThemeMode>(
            value: s.themeMode,
            options: const {ThemeMode.system: 'Podle zařízení', ThemeMode.light: 'Světlý', ThemeMode.dark: 'Tmavý'},
            onChanged: ctl.setThemeMode,
          ),
          const SizedBox(height: 20),
          Text('Barva', style: TextStyle(fontWeight: FontWeight.w600, color: cm.c.text)),
          const SizedBox(height: 10),
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final a in cmAccents)
              Tooltip(
                message: a.name,
                child: GestureDetector(
                  onTap: () => ctl.setAccent(a.id),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    width: 34,
                    height: 34,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: s.accent == a.id ? cm.c.text : Colors.transparent, width: 2)),
                    child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: cm.dark ? a.dark.color : a.light.color)),
                  ),
                ),
              ),
          ]),
        ]),
      ),
      const SizedBox(height: 32),
      const CmSectionHead('Moduly'),
      CmCard(
        child: Column(children: [
          _Switch(label: 'Obědy (Strava.cz)', value: s.lunch, onChanged: ctl.setLunch),
          _Switch(label: 'Studium s AI', value: s.study, onChanged: ctl.setStudy),
        ]),
      ),
      const SizedBox(height: 32),
      const CmSectionHead('Třída'),
      const ClassCard(),
    ]);
  }
}

class _Switch extends StatelessWidget {
  const _Switch({required this.label, required this.value, required this.onChanged});
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Expanded(child: Text(label, style: TextStyle(color: cm.c.text))),
        Switch(value: value, onChanged: onChanged, activeTrackColor: cm.c.accent, activeThumbColor: cm.c.accentInk),
      ]),
    );
  }
}
