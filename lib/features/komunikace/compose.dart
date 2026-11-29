import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/bakalari/client.dart';
import '../../data/bakalari/models.dart';
import '../../data/bakalari/providers.dart';
import '../../theme/cm_theme.dart';
import '../../widgets/cm_widgets.dart';

/// Nová zpráva v Komens nebo odpověď (Compose.tsx, kanál Komens).
Future<void> showCompose(BuildContext context, WidgetRef ref, {KomensMessage? replyTo}) => showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      builder: (_) => _ComposeDialog(replyTo: replyTo),
    );

final komensTypesProvider = FutureProvider.autoDispose<List<KomensType>>((ref) => ref.watch(bakalariRepoProvider).komensTypes());

class _ComposeDialog extends ConsumerStatefulWidget {
  const _ComposeDialog({this.replyTo});
  final KomensMessage? replyTo;

  @override
  ConsumerState<_ComposeDialog> createState() => _ComposeDialogState();
}

class _ComposeDialogState extends ConsumerState<_ComposeDialog> {
  KomensType? type;
  KomensGroup? group;
  final picked = <String>{};
  late final title = TextEditingController(
      text: widget.replyTo == null ? '' : (RegExp(r'^re:', caseSensitive: false).hasMatch(widget.replyTo!.title) ? widget.replyTo!.title : 'Re: ${widget.replyTo!.title}'));
  final text = TextEditingController();
  bool email = false;
  bool sending = false;
  String? error;

  @override
  void dispose() {
    title.dispose();
    text.dispose();
    super.dispose();
  }

  void _setType(KomensType t) {
    type = t;
    group = t.groups.isEmpty ? null : t.groups.first;
    _defaults();
  }

  void _setGroup(KomensGroup g) {
    group = g;
    _defaults();
  }

  /// Výchozí příjemci; u odpovědi se předvybere odesílatel původní zprávy.
  void _defaults() {
    picked.clear();
    final g = group;
    if (g == null) return;
    final reply = widget.replyTo;
    final byName = reply == null ? null : g.recipients.where((r) => r.name.toLowerCase().contains(reply.sender.toLowerCase()) || reply.sender.toLowerCase().contains(r.name.toLowerCase())).firstOrNull;
    if (byName != null) {
      picked.add(byName.code);
    } else {
      picked.addAll(g.recipients.where((r) => r.isDefault).map((r) => r.code).take(g.selection == KomensSelection.one ? 1 : 999));
    }
  }

  Future<void> _send() async {
    final t = type, g = group;
    if (t == null || g == null) return;
    setState(() {
      sending = true;
      error = null;
    });
    try {
      await ref.read(bakalariRepoProvider).komensSend(
            type: t,
            group: g,
            recipients: picked.toList(),
            title: title.text.trim(),
            text: text.text,
            previousId: widget.replyTo?.id,
            email: email,
          );
      if (!mounted) return;
      ref.invalidate(komensProvider(KomensBox.sent));
      Navigator.of(context).pop();
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Zpráva odeslána.')));
    } on BakalariError catch (e) {
      setState(() => error = e.message);
    } catch (_) {
      setState(() => error = 'Zprávu se nepodařilo odeslat.');
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final mobile = context.isMobile;
    final types = ref.watch(komensTypesProvider);

    Widget label(String t) => Padding(padding: const EdgeInsets.only(left: 1, bottom: 7, top: 14), child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: cm.c.muted)));
    Widget select<T>(T? value, List<T> items, String Function(T) name, ValueChanged<T> onChanged) => Container(
          height: 50,
          padding: const EdgeInsets.symmetric(horizontal: 17),
          decoration: BoxDecoration(color: cm.c.surface2, borderRadius: BorderRadius.circular(16)),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<T>(
              value: value,
              isExpanded: true,
              borderRadius: BorderRadius.circular(16),
              dropdownColor: cm.c.surface,
              style: TextStyle(fontSize: 15, color: cm.c.text, fontFamily: fontBody),
              items: [for (final i in items) DropdownMenuItem(value: i, child: Text(name(i), overflow: TextOverflow.ellipsis))],
              onChanged: (v) => v == null ? null : setState(() => onChanged(v)),
            ),
          ),
        );

    Widget body;
    if (types.isLoading) {
      body = const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()));
    } else if (types.hasError || (types.value?.isEmpty ?? true)) {
      body = Text(types.hasError ? 'Nepodařilo se načíst, komu můžeš psát. Zkus to za chvíli.' : 'Bakaláři ti neumožňují posílat zprávy.', style: TextStyle(color: cm.c.muted));
    } else {
      final list = types.value!;
      if (type == null) _setType(list.first);
      final t = type!, g = group;
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        if (list.length > 1) ...[label('Typ zprávy'), select<KomensType>(t, list, (x) => x.name, _setType)],
        if (t.groups.length > 1) ...[label('Komu'), select<KomensGroup>(g, t.groups, (x) => x.name, _setGroup)],
        if (g != null && g.selection != KomensSelection.none) ...[
          label(g.selection == KomensSelection.one ? 'Příjemce' : 'Příjemci'),
          Container(
            constraints: const BoxConstraints(maxHeight: 200),
            decoration: BoxDecoration(color: cm.c.surface2, borderRadius: BorderRadius.circular(16)),
            child: ListView(shrinkWrap: true, padding: const EdgeInsets.symmetric(vertical: 6), children: [
              for (final r in g.recipients)
                CheckboxListTile(
                  dense: true,
                  value: picked.contains(r.code),
                  activeColor: cm.c.accent,
                  checkColor: cm.c.accentInk,
                  title: Text(r.name, style: TextStyle(fontSize: 14, color: cm.c.text)),
                  onChanged: (v) => setState(() {
                    if (g.selection == KomensSelection.one) picked.clear();
                    v == true ? picked.add(r.code) : picked.remove(r.code);
                  }),
                ),
            ]),
          ),
        ],
        if (t.hasTitle) ...[const SizedBox(height: 4), CmField(controller: title, label: 'Předmět')],
        label('Zpráva'),
        TextField(
          controller: text,
          minLines: 6,
          maxLines: 14,
          style: TextStyle(fontSize: 15, color: cm.c.text, height: 1.5),
          cursorColor: cm.c.accent,
          decoration: InputDecoration(
            filled: true,
            fillColor: cm.c.surface2,
            contentPadding: const EdgeInsets.all(17),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: cm.c.accent)),
          ),
        ),
        if (t.canEmail)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: email,
            activeColor: cm.c.accent,
            checkColor: cm.c.accentInk,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text('Poslat upozornění e-mailem', style: TextStyle(fontSize: 14, color: cm.c.text)),
            onChanged: (v) => setState(() => email = v ?? false),
          ),
        if (error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(error!, style: TextStyle(fontSize: 13, color: cm.c.danger))),
      ]);
    }

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Container(
          padding: mobile ? const EdgeInsets.fromLTRB(18, 22, 18, 22) : const EdgeInsets.fromLTRB(36, 32, 36, 32),
          decoration: BoxDecoration(
            color: cm.c.surface,
            border: Border.all(color: cm.c.border),
            borderRadius: BorderRadius.circular(mobile ? 24 : 32),
            boxShadow: const [BoxShadow(color: Color(0x59000000), offset: Offset(0, 30), blurRadius: 80)],
          ),
          child: DefaultTextStyle(
            style: cm.body,
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                Text(widget.replyTo == null ? 'Nová zpráva' : 'Odpověď',
                    style: TextStyle(fontFamily: fontDisplay, fontSize: mobile ? 26 : 30, fontWeight: FontWeight.w800, letterSpacing: -0.04 * 30, color: cm.c.text)),
                const SizedBox(height: 6),
                Text('Odešle se přes Komens v Bakalářích.', style: TextStyle(fontSize: 13, color: cm.c.muted)),
                body,
                const SizedBox(height: 20),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  CmButton(label: 'Zrušit', onPressed: () => Navigator.of(context).pop()),
                  const SizedBox(width: 10),
                  CmButton(label: sending ? 'Odesílám…' : 'Odeslat', primary: true, onPressed: sending || type == null ? null : _send),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
