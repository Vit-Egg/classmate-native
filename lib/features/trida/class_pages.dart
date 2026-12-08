import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart' show GoRouterHelper;
import 'package:url_launcher/url_launcher.dart';

import '../../app/shell.dart';
import '../../data/sync/sync_controller.dart';
import '../../data/classroom/class_client.dart';
import '../../theme/cm_theme.dart';
import '../../theme/hues.dart';
import '../../util/dates.dart';
import '../../widgets/cm_widgets.dart';
import '../../widgets/items.dart';
import '../znamky/marks_widgets.dart' show CmChip, CmRows;

String _s(dynamic v) => v == null ? '' : '$v';

/// Nastavení → Třída: přihlášení k serveru třídního Classmate.
class ClassCard extends ConsumerStatefulWidget {
  const ClassCard({super.key});

  @override
  ConsumerState<ClassCard> createState() => _ClassCardState();
}

class _ClassCardState extends ConsumerState<ClassCard> {
  final url = TextEditingController(text: 'https://app.classmate.buzz');
  bool busy = false;
  String? error;

  @override
  void dispose() {
    url.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref.read(classStatusProvider.notifier).login(url.text, (u) => launchUrl(u, mode: LaunchMode.externalApplication));
    } on ClassError catch (e) {
      error = e.message;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final st = ref.watch(classStatusProvider);
    if (st.connected) {
      final u = st.user;
      final sync = ref.watch(personalSyncProvider);
      final syncCtl = ref.read(personalSyncProvider.notifier);
      final when = sync.lastOk == null ? null : '${sync.lastOk!.hour}:${sync.lastOk!.minute.toString().padLeft(2, '0')}';
      return CmCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(u?.name ?? 'Připojeno', style: TextStyle(fontWeight: FontWeight.w600, color: cm.c.text)),
                Text([if (u?.className.isNotEmpty == true) u!.className, if (u?.school.isNotEmpty == true) u!.school, st.url ?? ''].where((s) => s.isNotEmpty).join(' · '),
                    style: TextStyle(fontSize: 13, color: cm.c.muted)),
              ]),
            ),
            CmButton(label: 'Odpojit', onPressed: () => ref.read(classStatusProvider.notifier).logout()),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Synchronizovat moje poznámky, úkoly, testy a události', style: TextStyle(color: cm.c.text)),
                Text('Uloží se na server třídy jako soukromé (spolužáci je neuvidí, dokud poznámku nesdílíš) a uvidíš je i na webu a v dalších zařízeních. Poznámky i s tabulemi a obrázky.',
                    style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
              ]),
            ),
            Switch(value: sync.enabled, onChanged: syncCtl.setEnabled, activeTrackColor: cm.c.accent, activeThumbColor: cm.c.accentInk),
          ]),
          if (sync.enabled) ...[
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: Text(
                  sync.running ? 'Synchronizuji…' : sync.error ?? (when != null ? 'Naposledy synchronizováno v $when' : 'Zatím nesynchronizováno'),
                  style: TextStyle(fontSize: 12.5, color: sync.error != null ? cm.c.danger : cm.c.muted),
                ),
              ),
              CmButton(label: 'Synchronizovat teď', onPressed: sync.running ? null : syncCtl.run),
            ]),
            if (sync.report != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(sync.report!, style: TextStyle(fontSize: 12, color: cm.c.muted))),
          ],
        ]),
      );
    }
    return CmCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Připoj se ke Classmate své třídy a uvidíš tu úkoly a testy třídy, nástěnku, pokladnu, služby a spolužáky. Stačí adresa stránek třídy, přihlásíš se v prohlížeči.',
            style: TextStyle(fontSize: 13, color: cm.c.muted)),
        const SizedBox(height: 14),
        CmField(controller: url, label: 'Adresa Classmate třídy', keyboardType: TextInputType.url, onSubmitted: (_) => busy ? null : _go()),
        if (busy) ...[
          const SizedBox(height: 10),
          Text('Dokonči přihlášení v prohlížeči a pak se vrať sem.', style: TextStyle(fontSize: 13, color: cm.c.text)),
        ],
        if (error != null) ...[const SizedBox(height: 10), Text(error!, style: TextStyle(fontSize: 13, color: cm.c.danger))],
        const SizedBox(height: 14),
        Align(alignment: Alignment.centerLeft, child: CmButton(label: busy ? 'Čekám na prohlížeč…' : 'Přihlásit v prohlížeči', primary: true, onPressed: busy ? null : _go)),
      ]),
    );
  }
}

/// Společné: stránka třídy, když třída není připojená nebo data chybí.
Widget _notConnected(BuildContext context, String title) => CmPage(children: [
      CmPageHead(title: title),
      CmCard(
        child: Row(children: [
          Expanded(child: Text('Tahle stránka je ze serveru třídy. Připoj se ke třídě v Nastavení.', style: TextStyle(color: context.cm.c.text))),
          const SizedBox(width: 12),
          CmButton(label: 'Otevřít Nastavení', primary: true, onPressed: () => context.go('/nastaveni')),
        ]),
      ),
    ]);

Widget _state(BuildContext context, AsyncValue<ClassResult<dynamic>> r) {
  final e = r.value?.error;
  if (e != null) return Padding(padding: const EdgeInsets.only(bottom: 16), child: Text(e, style: TextStyle(color: context.cm.c.warn)));
  return const SizedBox.shrink();
}

// ------------------------------------------------------------ Nástěnka

class NastenkaPage extends ConsumerWidget {
  const NastenkaPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(classStatusProvider).connected) return _notConnected(context, 'Nástěnka');
    final cm = context.cm;
    final r = ref.watch(boardProvider);
    final j = r.value?.data;
    final posts = listOf(j, 'posts');
    final cats = {for (final c in listOf(j, 'categories')) _s(c['id']): _s(c['label'])};
    return CmPage(children: [
      const CmPageHead(title: 'Nástěnka', subtitle: 'Oznámení, akce a ankety třídy'),
      _state(context, r),
      if (j == null && r.isLoading) const Center(child: CircularProgressIndicator()),
      if (j != null && posts.isEmpty) const CmEmpty('Na nástěnce zatím nic není.'),
      for (final p in posts) ...[
        CmCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (p['pinned'] == true) CmChip('Připnuto', hue: cm.c.accent),
              CmChip(cats[_s(p['category'])] ?? _s(p['category']), plain: true),
              Text([_s(p['author']), _date(_s(p['createdAt']))].where((x) => x.isNotEmpty).join(' · '), style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
            ]),
            const SizedBox(height: 8),
            Text(_s(p['title']), style: TextStyle(fontFamily: fontDisplay, fontSize: 19, fontWeight: FontWeight.w800, color: cm.c.text)),
            if (_s(p['body']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: SelectableText(_s(p['body']), style: TextStyle(fontSize: 15, height: 1.5, color: cm.c.text))),
            if (_s(p['link']).isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: GestureDetector(
                  onTap: () => launchUrl(Uri.parse(_s(p['link']))),
                  child: Text(_s(p['link']), style: TextStyle(color: cm.c.accent, decoration: TextDecoration.underline)),
                ),
              ),
            for (final o in listOf(p, 'options'))
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(children: [
                  Expanded(child: Text(_s(o['label']), style: TextStyle(color: cm.c.text))),
                  Text('${o['votes'] ?? 0} hlasů', style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
                ]),
              ),
            if (listOf(p, 'comments').isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 8), child: Text('${listOf(p, 'comments').length} komentářů', style: TextStyle(fontSize: 12.5, color: cm.c.muted))),
          ]),
        ),
        const SizedBox(height: 14),
      ],
    ]);
  }
}

String _date(String iso) {
  final d = DateTime.tryParse(iso)?.toLocal();
  return d == null ? '' : '${d.day}. ${d.month}. ${d.year}';
}

// ------------------------------------------------------------ Pokladna

class PokladnaPage extends ConsumerWidget {
  const PokladnaPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(classStatusProvider).connected) return _notConnected(context, 'Pokladna');
    final cm = context.cm;
    final r = ref.watch(cashProvider);
    final mine = listOf(r.value?.data, 'mine');
    const status = {'unpaid': 'K zaplacení', 'paid': 'Zaplaceno', 'exempt': 'Osvobozeno'};
    return CmPage(children: [
      const CmPageHead(title: 'Pokladna', subtitle: 'Třídní příspěvky'),
      _state(context, r),
      if (r.value?.data != null && mine.isEmpty) const CmEmpty('Nic k zaplacení.'),
      if (mine.isNotEmpty)
        CmRows(children: [
          for (final p in mine)
            CmItem(
              leading: const SizedBox.shrink(),
              title: _s(p['title']),
              meta: [
                Text(_s(p['amount']), style: TextStyle(fontWeight: FontWeight.w700, color: cm.c.text)),
                CmChip(status[_s(p['status'])] ?? _s(p['status']), hue: _s(p['status']) == 'unpaid' ? cm.c.danger : cm.c.accent),
                if (p['waitingForConfirmation'] == true) const CmChip('čeká na potvrzení', plain: true),
                if (_s(p['due']).isNotEmpty) Text('do ${fmtShort(_s(p['due']))}', style: TextStyle(fontSize: 13, color: cm.c.muted)),
              ],
              body: _s(p['note']).isEmpty ? null : Text(_s(p['note']), style: TextStyle(fontSize: 13, color: cm.c.muted)),
            ),
        ]),
      Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Text('Zaplatit kartou nebo nahlásit platbu jde na webu třídy.', style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
      ),
    ]);
  }
}

// ------------------------------------------------------------ Služby

class SluzbyPage extends ConsumerWidget {
  const SluzbyPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(classStatusProvider).connected) return _notConnected(context, 'Služby');
    final cm = context.cm;
    final r = ref.watch(dutyProvider);
    final j = r.value?.data;
    final mine = j is Map ? j['mine'] : null;
    final weeks = listOf(j, 'weeks');
    return CmPage(children: [
      const CmPageHead(title: 'Služby', subtitle: 'Kdo má tenhle týden službu'),
      _state(context, r),
      if (mine is Map)
        Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: CmCard(child: Text('Máš službu v týdnu od ${fmtShort(_s(mine['weekStart']))}${mine['with'] is List && (mine['with'] as List).isNotEmpty ? ' s: ${(mine['with'] as List).join(', ')}' : ''}.', style: TextStyle(fontWeight: FontWeight.w600, color: cm.c.text))),
        ),
      if (j != null && weeks.isEmpty) const CmEmpty('Rozpis služeb je prázdný.'),
      if (weeks.isNotEmpty)
        CmRows(children: [
          for (final w in weeks)
            Container(
              color: w['current'] == true ? cm.c.accentSoft : null,
              child: CmItem(
                leading: DateBadge(_s(w['from'])),
                title: w['noDuty'] == true ? 'Bez služby' : (w['people'] is List ? (w['people'] as List).join(', ') : ''),
                meta: [Text('${fmtShort(_s(w['from']))} – ${fmtShort(_s(w['to']))}', style: TextStyle(fontSize: 13, color: cm.c.muted)), if (w['current'] == true) CmChip('tento týden', hue: cm.c.accent)],
              ),
            ),
        ]),
    ]);
  }
}

// ------------------------------------------------------------ Spolužáci

class SpoluzaciPage extends ConsumerWidget {
  const SpoluzaciPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(classStatusProvider).connected) return _notConnected(context, 'Spolužáci');
    final cm = context.cm;
    final r = ref.watch(classmatesProvider);
    final j = r.value?.data;
    final people = listOf(j, 'people');
    return CmPage(children: [
      CmPageHead(title: 'Spolužáci', subtitle: j is Map ? 'Třída ${_s(j['class'])}' : null),
      _state(context, r),
      if (people.isNotEmpty)
        CmRows(children: [
          for (final p in people)
            CmItem(
              leading: CircleAvatar(
                radius: 16,
                backgroundColor: mix(cm.c.hue(hueFor(_s(p['name']))), 0.25, cm.c.surface),
                child: Text(_s(p['name']).split(' ').where((w) => w.isNotEmpty).take(2).map((w) => w[0]).join(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: cm.c.text)),
              ),
              title: _s(p['name']) + (p['you'] == true ? ' (ty)' : ''),
              meta: [
                for (final role in (p['roles'] is List ? p['roles'] as List : const [])) CmChip('$role', plain: true),
                if (p['withoutAccount'] == true) Text('bez účtu', style: TextStyle(fontSize: 13, color: cm.c.muted)),
              ],
            ),
        ]),
    ]);
  }
}


// ------------------------------------------------------------ úkoly a testy třídy (do stránek Úkoly a Testy)

class ClassTasksSection extends ConsumerStatefulWidget {
  const ClassTasksSection({super.key, required this.done});
  final bool done;

  @override
  ConsumerState<ClassTasksSection> createState() => _ClassTasksSectionState();
}

class _ClassTasksSectionState extends ConsumerState<ClassTasksSection> {
  final toggled = <String, bool>{};

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(classStatusProvider).connected) return const SizedBox.shrink();
    final cm = context.cm;
    final r = ref.watch(widget.done ? classDoneTasksProvider : classTasksProvider);
    // soukromé úkoly jsou při synchronizaci už mezi osobními – tady by byly dvakrát
    final synced = ref.watch(personalSyncProvider).enabled;
    final tasks = listOf(r.value?.data, 'tasks').where((t) => !(synced && t['private'] == true)).toList();
    if (tasks.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 28),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const CmSectionHead('Úkoly třídy'),
        _state(context, r),
        CmRows(children: [
          for (final t in tasks)
            () {
              final id = _s(t['id']);
              final done = toggled[id] ?? t['done'] == true;
              return CmItem(
                done: done,
                leading: CmCheck(
                  done: done,
                  onTap: () async {
                    setState(() => toggled[id] = !done);
                    try {
                      await ref.read(classClientProvider).put('/tasks/$id/done', {'done': !done});
                    } on ClassError catch (e) {
                      setState(() => toggled.remove(id));
                      if (context.mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(e.message)));
                    }
                  },
                ),
                title: _s(t['title']),
                meta: [
                  if (_s(t['subject']).isNotEmpty) CmChip(_s(t['subject']), hue: cm.c.hue(hueFor(_s(t['subject'])))),
                  if (_s(t['group']).isNotEmpty && t['group'] != 'celá třída') CmChip(_s(t['group']), plain: true),
                  if (_s(t['due']).isNotEmpty) DueLabel(date: _s(t['due']), done: done),
                  if (_s(t['createdBy']).isNotEmpty) Text('· ${_s(t['createdBy'])}', style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
                ],
                body: _s(t['note']).isEmpty ? null : CmClamp(_s(t['note'])),
              );
            }(),
        ]),
      ]),
    );
  }
}

class ClassTestsSection extends ConsumerWidget {
  const ClassTestsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(classStatusProvider).connected) return const SizedBox.shrink();
    final cm = context.cm;
    final r = ref.watch(classTestsProvider);
    final synced = ref.watch(personalSyncProvider).enabled;
    final tests = listOf(r.value?.data, 'tests').where((t) => !(synced && t['private'] == true)).toList();
    if (tests.isEmpty) return const SizedBox.shrink();
    final today = todayIso();
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 28),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const CmSectionHead('Testy a zkoušení třídy'),
        _state(context, r),
        CmRows(children: [
          for (final t in tests)
            CmItem(
              leading: DateBadge(_s(t['date'])),
              title: _s(t['subject']),
              meta: [
                CmChip(relativeDay(_s(t['date']), today), hue: cm.c.hue(hueFor(_s(t['subject'])))),
                CmChip(t['oral'] == true ? 'Zkoušení' : 'Test'),
                if (t['makeup'] == true) const CmChip('Náhradní termín', plain: true),
                if (_s(t['group']).isNotEmpty && t['group'] != 'celá třída') CmChip(_s(t['group']), plain: true),
                if (_s(t['createdBy']).isNotEmpty) Text('· ${_s(t['createdBy'])}', style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
              ],
              body: _s(t['topic']).isEmpty ? null : CmClamp(_s(t['topic'])),
            ),
        ]),
      ]),
    );
  }
}
