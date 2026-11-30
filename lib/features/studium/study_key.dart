import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/study/study.dart';
import '../../theme/cm_theme.dart';
import '../../widgets/cm_widgets.dart';

/// Je uložený klíč ke Google Gemini?
final geminiKeyProvider = FutureProvider<bool>((ref) async => (await ref.read(geminiProvider).key()) != null);

/// Nastavení → Studium s AI: vlastní klíč ke Google Gemini.
class StudyKeyCard extends ConsumerStatefulWidget {
  const StudyKeyCard({super.key});

  @override
  ConsumerState<StudyKeyCard> createState() => _StudyKeyCardState();
}

class _StudyKeyCardState extends ConsumerState<StudyKeyCard> {
  final _key = TextEditingController();
  bool _busy = false;
  String? _msg;
  bool _ok = false;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final k = _key.text.trim();
    if (k.isEmpty) return;
    setState(() {
      _busy = true;
      _msg = null;
    });
    final ai = ref.read(geminiProvider);
    final err = await ai.test(k);
    if (err == null) {
      await ai.setKey(k);
      _key.clear();
      ref.invalidate(geminiKeyProvider);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _ok = err == null;
      _msg = err ?? 'Klíč funguje a je uložený.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final has = ref.watch(geminiKeyProvider).value ?? false;
    return CmCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(
          'Studium tvoří souhrny, kartičky a procvičování k testům pomocí Google Gemini. Potřebuješ vlastní klíč, je zdarma. '
          'Při vytváření sady se do Googlu posílá zadání testu a tvoje poznámky k předmětu. Klíč je uložený šifrovaně jen v tomhle zařízení.',
          style: TextStyle(fontSize: 13, color: cm.c.muted),
        ),
        const SizedBox(height: 12),
        if (has)
          Row(children: [
            Expanded(child: Text('Klíč je uložený.', style: TextStyle(fontWeight: FontWeight.w600, color: cm.c.text))),
            CmButton(
              label: 'Odebrat klíč',
              onPressed: () async {
                await ref.read(geminiProvider).setKey(null);
                ref.invalidate(geminiKeyProvider);
                setState(() => _msg = null);
              },
            ),
          ])
        else ...[
          CmField(controller: _key, label: 'Klíč ke Google Gemini (API key)', hint: 'AIza…', obscure: true, onSubmitted: (_) => _save()),
          const SizedBox(height: 10),
          Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            CmButton(label: _busy ? 'Ověřuji…' : 'Uložit klíč', primary: true, onPressed: _busy ? null : _save),
            CmButton(label: 'Získat klíč zdarma', onPressed: () => launchUrl(Uri.parse('https://aistudio.google.com/apikey'), mode: LaunchMode.externalApplication)),
          ]),
        ],
        if (_msg != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_msg!, style: TextStyle(fontSize: 13, color: _ok ? cm.c.accent : cm.c.danger))),
      ]),
    );
  }
}
