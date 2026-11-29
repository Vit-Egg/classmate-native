import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/shell.dart';
import '../../data/bakalari/models.dart';
import '../../data/bakalari/providers.dart';
import '../../data/bakalari/repository.dart';
import '../../data/personal/personal_store.dart';
import '../../theme/cm_icon.dart';
import '../../theme/cm_theme.dart';
import '../../theme/hues.dart';
import '../../util/dates.dart';
import '../../widgets/cm_widgets.dart';
import '../../widgets/items.dart';
import '../znamky/marks_widgets.dart' show CmChip, CmRows;
import '../trida/class_pages.dart' show ClassTasksSection;
import 'item_dialogs.dart';

enum TaskView { open, done, history }

final homeworkProvider = StreamProvider.autoDispose<BkResult<List<HomeworkItem>>>((ref) {
  ref.watch(bakalariStatusProvider);
  return ref.watch(bakalariRepoProvider).homework();
});

/// Rozložení .card.rows.split: na širokém okně dlaždice vedle sebe (min. 440 px), na telefonu jedna karta s řádky.
class SplitRows extends StatelessWidget {
  const SplitRows({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (context.isMobile) return CmRows(children: children);
    return LayoutBuilder(builder: (context, c) {
      final cols = (c.maxWidth / 452).floor().clamp(1, 4);
      if (cols == 1) return CmRows(children: children);
      final w = (c.maxWidth - (cols - 1) * 12) / cols;
      return Wrap(spacing: 12, runSpacing: 12, children: [for (final ch in children) SizedBox(width: w, child: CmRows(children: [ch]))]);
    });
  }
}

class UkolyPage extends ConsumerStatefulWidget {
  const UkolyPage({super.key});

  @override
  ConsumerState<UkolyPage> createState() => _UkolyPageState();
}

class _UkolyPageState extends ConsumerState<UkolyPage> {
  TaskView view = TaskView.open;
  String? subject; // '-' = bez předmětu
  String? until;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final today = todayIso();
    final data = ref.watch(personalProvider);
    final bk = ref.watch(bakalariStatusProvider);
    final hw = bk.connected ? (ref.watch(homeworkProvider).value?.data ?? const <HomeworkItem>[]) : const <HomeworkItem>[];

    bool bySubject(String? s) => subject == null || (subject == '-' ? s == null || s.isEmpty : s == subject);
    bool byUntil(String? d) => until == null || (d != null && d.compareTo(until!) <= 0);

    // otevřené: nehotové a nepropadlé déle než týden; hotové; historie: po termínu (nehotové starší než týden)
    final weekAgo = addDays(today, -7);
    final tasks = data.tasks.where((t) {
      final past = t.due != null && t.due!.compareTo(weekAgo) < 0;
      final inView = switch (view) {
        TaskView.open => !t.done && !past,
        TaskView.done => t.done,
        TaskView.history => !t.done && past,
      };
      return inView && bySubject(t.subject) && byUntil(t.due);
    }).toList()
      ..sort((a, b) {
        if (a.due == null && b.due == null) return a.createdAt.compareTo(b.createdAt);
        if (a.due == null) return 1;
        if (b.due == null) return -1;
        return view == TaskView.history ? b.due!.compareTo(a.due!) : a.due!.compareTo(b.due!);
      });
    final homework = hw
        .where((h) =>
            (view == TaskView.history ? false : view == TaskView.done ? h.done : !h.done && h.end.compareTo(weekAgo) >= 0) &&
            (subject == null || (subject != '-' && h.subject == subject)) &&
            byUntil(h.end))
        .toList();

    final subjects = {for (final t in data.tasks) ?t.subject, for (final h in hw) if (h.subject.isNotEmpty) h.subject}.toList()..sort();
    final filtered = subject != null || until != null;

    return CmPage(wide: true, children: [
      CmPageHead(
        title: 'Úkoly',
        subtitle: view == TaskView.history ? 'Úkoly, jejichž termín už uplynul' : 'Co ještě zbývá udělat',
        actions: [CmButton(label: 'Nový úkol', primary: true, onPressed: () => showTaskDialog(context))],
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: CmSeg<TaskView>(
          value: view,
          options: const {TaskView.open: 'Otevřené', TaskView.done: 'Hotové', TaskView.history: 'Historie'},
          onChanged: (v) => setState(() => view = v),
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: 22),
        child: Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.end, children: [
          _Drop<String?>(
            label: 'Předmět',
            value: subject,
            items: {null: 'Vše', for (final s in subjects) s: s, '-': 'Bez předmětu'},
            onChanged: (v) => setState(() => subject = v),
          ),
          _Drop<String?>(
            label: 'Termín do',
            value: until,
            items: {
              null: 'Kdykoli',
              addDays(mondayOf(today), 6): 'Tento týden',
              addDays(today, 14): '14 dní',
              addDays(today, 31): 'Měsíc',
            },
            onChanged: (v) => setState(() => until = v),
          ),
        ]),
      ),
      if (tasks.isNotEmpty)
        SplitRows(children: [
          for (final t in tasks)
            CmItem(
              done: t.done,
              leading: CmCheck(done: t.done, onTap: () => ref.read(personalProvider.notifier).toggleTask(t.id)),
              title: t.title,
              meta: [
                if (t.subject != null && t.subject!.isNotEmpty) CmChip(t.subject!, hue: cm.c.hue(hueFor(t.subject!))),
                if (t.due != null) DueLabel(date: t.due!, done: t.done),
              ],
              body: t.note.isEmpty ? null : CmClamp(t.note),
              actions: [
                CmIconButton(icon: CmIcons.pen, tooltip: 'Upravit', onTap: () => showTaskDialog(context, edit: t)),
                CmIconButton(
                  icon: CmIcons.trash,
                  tooltip: 'Smazat úkol',
                  danger: true,
                  onTap: () async {
                    if (await confirmDelete(context, 'úkol')) ref.read(personalProvider.notifier).deleteTask(t.id);
                  },
                ),
              ],
            ),
        ])
      else if (homework.isEmpty)
        CmEmpty(filtered
            ? 'Filtru nic neodpovídá.'
            : view == TaskView.history
                ? 'Historie je zatím prázdná. Úkoly po termínu se tu schovají, nic se nemaže.'
                : view == TaskView.done
                    ? 'Zatím nemáš nic hotového.'
                    : 'Žádné úkoly. Užij si volno!'),
      if (view != TaskView.history) ClassTasksSection(done: view == TaskView.done),
      if (homework.isNotEmpty) ...[
        SizedBox(height: tasks.isNotEmpty ? 28 : 0),
        const CmSectionHead('Domácí úkoly z Bakalářů'),
        SplitRows(children: [for (final h in homework) _HomeworkItem(h: h)]),
        Padding(
          padding: const EdgeInsets.only(top: 7),
          child: Text('Domácí úkoly se jen čtou z Bakalářů. Odškrtnout nebo upravit je můžeš v Bakalářích.', style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
        ),
      ],
    ]);
  }
}

class _HomeworkItem extends StatelessWidget {
  const _HomeworkItem({required this.h});
  final HomeworkItem h;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final first = h.content.split('\n').first;
    final long = h.content.contains('\n') || h.content.length > 140 || h.notice.isNotEmpty;
    return CmItem(
      done: h.done,
      leading: Tooltip(
        message: 'Z Bakalářů, jen ke čtení',
        child: SizedBox(width: 22, height: 22, child: Center(child: CmIcon(CmIcons.book, size: 18, color: cm.c.muted))),
      ),
      title: first.isEmpty ? 'Domácí úkol' : (first.length > 140 ? first.substring(0, 140) : first),
      meta: [
        if (h.subject.isNotEmpty) CmChip(h.subject, hue: cm.c.hue(hueFor(h.subject))),
        const CmChip('Bakaláři', plain: true),
        if (h.teacher.isNotEmpty) Text('· ${h.teacher}', style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
        DueLabel(date: h.end, done: h.done),
      ],
      body: long ? CmClamp([h.content, h.notice].where((s) => s.isNotEmpty).join('\n\n')) : null,
    );
  }
}

class _Drop<T> extends StatelessWidget {
  const _Drop({required this.label, required this.value, required this.items, required this.onChanged});
  final String label;
  final T value;
  final Map<T, String> items;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Padding(padding: const EdgeInsets.only(left: 1, bottom: 7), child: Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: cm.c.muted))),
      Container(
        height: 44,
        constraints: const BoxConstraints(minWidth: 170),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(color: cm.c.surface2, borderRadius: BorderRadius.circular(14)),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: items.containsKey(value) ? value : items.keys.first,
            borderRadius: BorderRadius.circular(14),
            dropdownColor: cm.c.surface,
            style: TextStyle(fontSize: 14, color: cm.c.text, fontFamily: fontBody),
            items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => onChanged(v as T),
          ),
        ),
      ),
    ]);
  }
}
