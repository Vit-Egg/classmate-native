import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/bakalari/providers.dart';
import '../../theme/cm_theme.dart';
import '../../widgets/cm_widgets.dart';

/// Nastavení → Bakaláři: přihlášení přímo z tohoto zařízení.
class BakalariCard extends ConsumerStatefulWidget {
  const BakalariCard({super.key});

  @override
  ConsumerState<BakalariCard> createState() => _BakalariCardState();
}

class _BakalariCardState extends ConsumerState<BakalariCard> {
  final _url = TextEditingController();
  final _user = TextEditingController();
  final _pass = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_url.text.trim().isEmpty || _user.text.trim().isEmpty || _pass.text.isEmpty) {
      setState(() => _error = 'Vyplň adresu školy, jméno a heslo.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await ref.read(bakalariStatusProvider.notifier).login(_url.text, _user.text, _pass.text);
    if (!mounted) return;
    _pass.clear(); // heslo se nikde nedrží
    setState(() {
      _busy = false;
      _error = err;
    });
  }

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(bakalariStatusProvider);
    final cm = context.cm;

    if (st.connected) {
      final u = st.user;
      return CmCard(
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(u?.fullName.isNotEmpty == true ? u!.fullName : 'Připojeno', style: TextStyle(fontWeight: FontWeight.w600, color: cm.c.text)),
              const SizedBox(height: 2),
              Text([if (u?.classAbbrev.isNotEmpty == true) u!.classAbbrev, if (u?.schoolName.isNotEmpty == true) u!.schoolName, st.baseUrl ?? ''].where((s) => s.isNotEmpty).join(' · '),
                  style: TextStyle(fontSize: 13, color: cm.c.muted)),
            ]),
          ),
          CmButton(label: 'Odpojit', onPressed: () => ref.read(bakalariStatusProvider.notifier).logout()),
        ]),
      );
    }

    return CmCard(
      child: AutofillGroup(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Přihlas se stejně jako do Bakalářů. Heslo se neukládá, aplikace si pamatuje jen přihlášení v zabezpečeném úložišti zařízení.',
              style: TextStyle(fontSize: 13, color: cm.c.muted)),
          const SizedBox(height: 14),
          CmField(controller: _url, label: 'Adresa Bakalářů školy', hint: 'https://bakalari.skola.cz', keyboardType: TextInputType.url, autofill: const [AutofillHints.url]),
          const SizedBox(height: 10),
          CmField(controller: _user, label: 'Uživatelské jméno', autofill: const [AutofillHints.username]),
          const SizedBox(height: 10),
          CmField(controller: _pass, label: 'Heslo', obscure: true, autofill: const [AutofillHints.password], onSubmitted: (_) => _login()),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(fontSize: 13, color: cm.c.danger)),
          ],
          const SizedBox(height: 14),
          Align(alignment: Alignment.centerLeft, child: CmButton(label: _busy ? 'Přihlašuji…' : 'Přihlásit k Bakalářům', primary: true, onPressed: _busy ? null : _login)),
          const SizedBox(height: 10),
          Text('Neoficiální klient (rozhraní mobilní aplikace Bakaláři OnLine). Data zůstávají jen v tomhle zařízení.', style: TextStyle(fontSize: 12, color: cm.c.muted)),
        ]),
      ),
    );
  }
}
