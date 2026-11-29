import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/shell.dart';
import '../../data/bakalari/client.dart';
import '../../data/bakalari/models.dart';
import '../../data/bakalari/providers.dart';
import '../../theme/cm_icon.dart';
import '../../theme/cm_theme.dart';
import '../../theme/hues.dart';
import '../../widgets/cm_widgets.dart';
import 'compose.dart';

const _tabs = {KomensBox.received: 'Komens', KomensBox.noticeboard: 'Nástěnka', KomensBox.sent: 'Odeslané'};

/// "27. 11. 2026 19:20"
String fmtDateTime(String iso) {
  final d = DateTime.tryParse(iso)?.toLocal();
  if (d == null) return '';
  return '${d.day}. ${d.month}. ${d.year} ${d.hour}:${d.minute.toString().padLeft(2, '0')}';
}

String preview(String s, [int n = 140]) => s.length > n ? '${s.substring(0, n).trimRight()}…' : s;

class KomunikacePage extends ConsumerStatefulWidget {
  const KomunikacePage({super.key});

  @override
  ConsumerState<KomunikacePage> createState() => _KomunikacePageState();
}

class _KomunikacePageState extends ConsumerState<KomunikacePage> {
  KomensBox box = KomensBox.received;
  String? openId;
  KomensMessage? detail;
  bool loadingDetail = false;
  final readNow = <String>{};

  Future<void> _open(KomensMessage m) async {
    setState(() {
      openId = m.id;
      detail = m;
      loadingDetail = true;
    });
    try {
      final d = await ref.read(bakalariRepoProvider).komensDetail(box, m.id);
      if (!mounted || openId != m.id) return;
      setState(() {
        detail = d ?? m;
        readNow.add(m.id);
      });
    } catch (_) {
      // detail se nepodařilo stáhnout – zůstane to, co je v seznamu
    } finally {
      if (mounted && openId == m.id) setState(() => loadingDetail = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final bk = ref.watch(bakalariStatusProvider);
    final head = CmPageHead(
      title: 'Komunikace',
      subtitle: 'Komens a nástěnka z Bakalářů',
      actions: [if (bk.connected) CmButton(label: 'Nová zpráva', primary: true, onPressed: () => showCompose(context, ref))],
    );
    if (!bk.connected) {
      return CmPage(children: [
        head,
        CmCard(
          child: Row(children: [
            Expanded(child: Text('Nejdřív propoj Bakaláře v Nastavení.', style: TextStyle(color: cm.c.text))),
            const SizedBox(width: 12),
            CmButton(label: 'Otevřít Nastavení', primary: true, onPressed: () => context.go('/nastaveni')),
          ]),
        ),
      ]);
    }

    int unread(KomensBox b) {
      if (b == KomensBox.sent) return 0;
      final list = ref.watch(komensProvider(b)).value?.data ?? const [];
      return list.where((m) => !m.read && !readNow.contains(m.id)).length;
    }

    final result = ref.watch(komensProvider(box));
    final r = result.value;
    final list = (r?.data ?? const <KomensMessage>[]).map((m) => readNow.contains(m.id) ? m.markRead() : m).toList();
    final wide = MediaQuery.sizeOf(context).width > 1000;

    final listView = list.isEmpty
        ? CmEmpty(r?.error != null
            ? (r!.error.toString().endsWith('disconnected') ? 'Bakaláři odpojeni, propoj je znovu v Nastavení.' : 'Bakaláři teď nejsou dostupné, zkus to za chvíli.')
            : box == KomensBox.noticeboard
                ? 'Na nástěnce nic není.'
                : box == KomensBox.sent
                    ? 'Zatím jsi v Komens nic neodeslal(a).'
                    : (result.isLoading ? 'Načítám…' : 'Žádné zprávy.'))
        : Container(
            decoration: BoxDecoration(color: cm.c.surface, border: Border.all(color: cm.c.border), borderRadius: BorderRadius.circular(cmRadius), boxShadow: cm.shadow),
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              for (var i = 0; i < list.length; i++)
                _Item(m: list[i], sent: box == KomensBox.sent, active: list[i].id == openId, first: i == 0, onTap: () => _open(list[i])),
            ]),
          );

    final detailView = detail == null
        ? const CmEmpty('Vyber zprávu vlevo.')
        : _Detail(
            m: detail!,
            box: box,
            loading: loadingDetail,
            showBack: !wide,
            onBack: () => setState(() {
              openId = null;
              detail = null;
            }),
            onReply: () => showCompose(context, ref, replyTo: detail),
          );

    return CmPage(wide: true, children: [
      head,
      Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: _SegCounts(
          value: box,
          options: _tabs,
          counts: {for (final b in _tabs.keys) b: unread(b)},
          onChanged: (b) => setState(() {
            box = b;
            openId = null;
            detail = null;
          }),
        ),
      ),
      if (r?.error != null && list.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 16), child: SyncNotice(error: r!.error!, hasData: true)),
      if (wide)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ConstrainedBox(constraints: const BoxConstraints(minWidth: 300, maxWidth: 400), child: SizedBox(width: 400, child: listView)),
          const SizedBox(width: 20),
          Expanded(child: detailView),
        ])
      else if (detail != null)
        detailView
      else
        listView,
    ]);
  }
}

class _Item extends StatefulWidget {
  const _Item({required this.m, required this.sent, required this.active, required this.first, required this.onTap});
  final KomensMessage m;
  final bool sent;
  final bool active;
  final bool first;
  final VoidCallback onTap;

  @override
  State<_Item> createState() => _ItemState();
}

class _ItemState extends State<_Item> {
  bool hover = false;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final m = widget.m;
    final unread = !m.read;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => hover = true),
      onExit: (_) => setState(() => hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(15, 13, 18, 13),
          decoration: BoxDecoration(
            color: widget.active ? cm.c.accentSoft : (hover ? cm.c.text.withValues(alpha: 0.035) : null),
            border: Border(
              left: BorderSide(color: widget.active ? cm.c.accent : Colors.transparent, width: 3),
              top: widget.first ? BorderSide.none : BorderSide(color: mix(cm.c.border, 0.7, Colors.transparent)),
            ),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(widget.sent ? 'Odesláno' : (m.sender.isNotEmpty ? m.sender : 'Škola'),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: unread ? FontWeight.w800 : FontWeight.w600, color: cm.c.text)),
              ),
              const SizedBox(width: 10),
              Text(fmtDateTime(m.sentAt), style: TextStyle(fontSize: 12, color: cm.c.muted, fontFeatures: const [FontFeature.tabularFigures()])),
            ]),
            const SizedBox(height: 2),
            Row(children: [
              if (unread) ...[Container(width: 8, height: 8, decoration: BoxDecoration(color: cm.c.accent, shape: BoxShape.circle)), const SizedBox(width: 8)],
              Expanded(child: Text(m.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: unread ? FontWeight.w800 : FontWeight.w400, color: cm.c.text))),
            ]),
            if (m.text.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(preview(m.text.replaceAll('\n', ' ')), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: cm.c.muted)),
            ],
          ]),
        ),
      ),
    );
  }
}

class _Detail extends ConsumerWidget {
  const _Detail({required this.m, required this.box, required this.loading, required this.showBack, required this.onBack, required this.onReply});
  final KomensMessage m;
  final KomensBox box;
  final bool loading;
  final bool showBack;
  final VoidCallback onBack;
  final VoidCallback onReply;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cm = context.cm;
    return CmCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (showBack)
          GestureDetector(
            onTap: onBack,
            child: Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('← Zprávy', style: TextStyle(fontSize: 13, color: cm.c.muted))),
          ),
        const SizedBox(height: 8),
        SelectableText(m.title, style: TextStyle(fontFamily: fontDisplay, fontWeight: FontWeight.w800, fontSize: 26, letterSpacing: -0.035 * 26, height: 1.15, color: cm.c.text)),
        const SizedBox(height: 6),
        Text(
          [box == KomensBox.sent ? 'Odesláno' : m.sender, fmtDateTime(m.sentAt)].where((s) => s.isNotEmpty).join(' · '),
          style: TextStyle(fontSize: 13.5, color: cm.c.muted),
        ),
        const SizedBox(height: 18),
        if (loading && m.text.isEmpty) const LinearProgressIndicator(minHeight: 2),
        SelectableText(m.text.isEmpty ? 'Zpráva nemá žádný text.' : m.text, style: TextStyle(fontSize: 15.5, height: 1.6, color: cm.c.text)),
        if (m.attachments.isNotEmpty) ...[
          const SizedBox(height: 18),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final a in m.attachments) _Attachment(a: a)]),
        ],
        const SizedBox(height: 20),
        if (box == KomensBox.received)
          CmButton(label: 'Odpovědět', onPressed: onReply)
        else if (box == KomensBox.noticeboard)
          Text('Na nástěnku se neodpovídá.', style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
      ]),
    );
  }
}

class _Attachment extends ConsumerStatefulWidget {
  const _Attachment({required this.a});
  final BkAttachment a;

  @override
  ConsumerState<_Attachment> createState() => _AttachmentState();
}

class _AttachmentState extends ConsumerState<_Attachment> {
  bool busy = false;

  Future<void> _download() async {
    setState(() => busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final path = await ref.read(bakalariRepoProvider).downloadAttachment(widget.a.id, widget.a.name);
      final opened = await launchUrl(Uri.file(path));
      messenger?.showSnackBar(SnackBar(content: Text(opened ? 'Uloženo: $path' : 'Uloženo do $path')));
    } on BakalariError catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      messenger?.showSnackBar(const SnackBar(content: Text('Přílohu se nepodařilo stáhnout.')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return GestureDetector(
      onTap: busy ? null : _download,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(color: cm.c.surface, borderRadius: BorderRadius.circular(999), border: Border.all(color: cm.c.borderStrong)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            busy ? SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: cm.c.muted)) : CmIcon(CmIcons.file, size: 14, color: cm.c.text),
            const SizedBox(width: 6),
            Text(widget.a.name, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: cm.c.text)),
          ]),
        ),
      ),
    );
  }
}

/// .seg s počtem nepřečtených (.seg-count)
class _SegCounts<T> extends StatelessWidget {
  const _SegCounts({required this.value, required this.options, required this.counts, required this.onChanged});
  final T value;
  final Map<T, String> options;
  final Map<T, int> counts;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return CmSeg<T>(
      value: value,
      options: options,
      onChanged: onChanged,
      badge: (k) {
        final n = counts[k] ?? 0;
        if (n == 0) return null;
        return Container(
          margin: const EdgeInsets.only(left: 7),
          constraints: const BoxConstraints(minWidth: 19),
          height: 19,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: cm.c.accent, borderRadius: BorderRadius.circular(19)),
          child: Text('$n', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: cm.c.accentInk)),
        );
      },
    );
  }
}
