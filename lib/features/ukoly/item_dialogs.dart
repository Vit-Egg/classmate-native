import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/personal/personal_store.dart';
import '../../data/subjects.dart';
import '../../theme/cm_theme.dart';
import '../../util/dates.dart';
import '../../widgets/cm_widgets.dart';

/// Konec školního roku pro opakování (30. 6. toho školního roku).
String schoolYearEnd(String iso) {
  final d = parseIso(iso);
  return '${d.month >= 7 ? d.year + 1 : d.year}-06-30';
}

/// .modal-card s nadpisem a tlačítky dole.
class CmModal extends StatelessWidget {
  const CmModal({super.key, required this.title, required this.children, required this.actions});
  final String title;
  final List<Widget> children;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final mobile = context.isMobile;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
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
                Text(title, style: TextStyle(fontFamily: fontDisplay, fontSize: mobile ? 26 : 30, fontWeight: FontWeight.w800, letterSpacing: -0.04 * 30, color: cm.c.text)),
                const SizedBox(height: 20),
                ...children,
                const SizedBox(height: 22),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  for (var i = 0; i < actions.length; i++) ...[if (i > 0) const SizedBox(width: 10), actions[i]],
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

Widget _label(BuildContext context, String t) =>
    Padding(padding: const EdgeInsets.only(left: 1, bottom: 7), child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: context.cm.c.muted)));

/// Výběr předmětu: ze stálého rozvrhu; bez Bakalářů jde napsat název ručně.
class _SubjectField extends StatelessWidget {
  const _SubjectField({required this.options, required this.value, required this.onChanged, required this.allowNone, required this.manual});
  final List<SubjectOption> options;
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool allowNone;
  final TextEditingController manual;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    if (options.isEmpty) return CmField(controller: manual, label: allowNone ? 'Předmět (nepovinné)' : 'Předmět');
    final names = options.map((o) => o.name).toList();
    if (value != null && !names.contains(value)) names.insert(0, value!);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _label(context, 'Předmět'),
      Container(
        height: 50,
        padding: const EdgeInsets.symmetric(horizontal: 17),
        decoration: BoxDecoration(color: cm.c.surface2, borderRadius: BorderRadius.circular(16)),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String?>(
            value: value,
            isExpanded: true,
            borderRadius: BorderRadius.circular(16),
            dropdownColor: cm.c.surface,
            style: TextStyle(fontSize: 15, color: cm.c.text, fontFamily: fontBody),
            items: [
              if (allowNone) const DropdownMenuItem(value: null, child: Text('Bez předmětu')),
              for (final n in names) DropdownMenuItem(value: n, child: Text(n, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: onChanged,
          ),
        ),
      ),
    ]);
  }
}

/// Pole s datem: klepnutí otevře kalendář.
class DateField extends StatelessWidget {
  const DateField({super.key, required this.label, required this.value, required this.onChanged, this.optional = false});
  final String label;
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool optional;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final today = todayIso();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _label(context, label),
      Row(children: [
        Expanded(
          child: GestureDetector(
            onTap: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: parseIso(value ?? today),
                firstDate: parseIso(addDays(today, -400)),
                lastDate: parseIso(addDays(today, 800)),
                locale: const Locale('cs'),
              );
              if (d != null) onChanged(isoDate(d));
            },
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Container(
                height: 50,
                padding: const EdgeInsets.symmetric(horizontal: 17),
                alignment: Alignment.centerLeft,
                decoration: BoxDecoration(color: cm.c.surface2, borderRadius: BorderRadius.circular(16)),
                child: Text(
                  value == null ? (optional ? 'Bez termínu' : 'Vyber datum') : '${dayName(parseIso(value!).weekday)} ${fmtShort(value!)} ${value!.substring(0, 4)}',
                  style: TextStyle(fontSize: 15, color: value == null ? cm.c.muted : cm.c.text),
                ),
              ),
            ),
          ),
        ),
        if (optional && value != null) ...[
          const SizedBox(width: 8),
          CmButton(label: 'Zrušit termín', onPressed: () => onChanged(null)),
        ],
      ]),
    ]);
  }
}

class _Switch extends StatelessWidget {
  const _Switch({required this.label, this.hint, required this.value, required this.onChanged});
  final String label;
  final String? hint;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(fontWeight: FontWeight.w600, color: cm.c.text)),
          if (hint != null) Text(hint!, style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
        ]),
      ),
      Switch(value: value, onChanged: onChanged, activeTrackColor: cm.c.accent, activeThumbColor: cm.c.accentInk),
    ]);
  }
}

// ------------------------------------------------------------ úkol

Future<void> showTaskDialog(BuildContext context, {PTask? edit, String? defaultDue}) =>
    showDialog<void>(context: context, barrierColor: Colors.black.withValues(alpha: 0.35), builder: (_) => _TaskDialog(edit: edit, defaultDue: defaultDue));

class _TaskDialog extends ConsumerStatefulWidget {
  const _TaskDialog({this.edit, this.defaultDue});
  final PTask? edit;
  final String? defaultDue;

  @override
  ConsumerState<_TaskDialog> createState() => _TaskDialogState();
}

class _TaskDialogState extends ConsumerState<_TaskDialog> {
  late final title = TextEditingController(text: widget.edit?.title ?? '');
  late final note = TextEditingController(text: widget.edit?.note ?? '');
  late final manual = TextEditingController(text: widget.edit?.subject ?? '');
  late String? subject = widget.edit?.subject;
  late String? due = widget.edit?.due ?? widget.defaultDue;
  String? error;

  @override
  void dispose() {
    title.dispose();
    note.dispose();
    manual.dispose();
    super.dispose();
  }

  void _save() {
    if (title.text.trim().isEmpty) {
      setState(() => error = 'Napiš, co je potřeba udělat.');
      return;
    }
    final options = ref.read(subjectOptionsProvider);
    final s = options.isEmpty ? (manual.text.trim().isEmpty ? null : manual.text.trim()) : subject;
    final store = ref.read(personalProvider.notifier);
    final e = widget.edit;
    if (e == null) {
      store.addTask(title: title.text, subject: s, due: due, note: note.text);
    } else {
      store.updateTask(e.copyWith(title: title.text.trim(), subject: () => s, due: () => due, note: note.text.trim()));
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final options = ref.watch(subjectOptionsProvider);
    return CmModal(
      title: widget.edit == null ? 'Nový úkol' : 'Upravit úkol',
      actions: [
        CmButton(label: 'Zrušit', onPressed: () => Navigator.of(context).pop()),
        CmButton(label: widget.edit == null ? 'Přidat úkol' : 'Uložit', primary: true, onPressed: _save),
      ],
      children: [
        CmField(controller: title, label: 'Co je potřeba udělat'),
        const SizedBox(height: 14),
        _SubjectField(options: options, value: subject, allowNone: true, manual: manual, onChanged: (v) => setState(() => subject = v)),
        const SizedBox(height: 14),
        DateField(label: 'Termín', value: due, optional: true, onChanged: (v) => setState(() => due = v)),
        const SizedBox(height: 14),
        _label(context, 'Poznámka'),
        TextField(
          controller: note,
          minLines: 3,
          maxLines: 8,
          maxLength: 2000,
          style: TextStyle(fontSize: 15, color: cm.c.text, height: 1.5),
          cursorColor: cm.c.accent,
          decoration: InputDecoration(
            filled: true,
            fillColor: cm.c.surface2,
            counterText: '',
            contentPadding: const EdgeInsets.all(17),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: cm.c.accent)),
          ),
        ),
        if (error != null) Text(error!, style: TextStyle(fontSize: 13, color: cm.c.danger)),
      ],
    );
  }
}

// ------------------------------------------------------------ test / zkoušení

Future<void> showTestDialog(BuildContext context, {PTest? edit, String? defaultDate}) =>
    showDialog<void>(context: context, barrierColor: Colors.black.withValues(alpha: 0.35), builder: (_) => _TestDialog(edit: edit, defaultDate: defaultDate));

class _TestDialog extends ConsumerStatefulWidget {
  const _TestDialog({this.edit, this.defaultDate});
  final PTest? edit;
  final String? defaultDate;

  @override
  ConsumerState<_TestDialog> createState() => _TestDialogState();
}

class _TestDialogState extends ConsumerState<_TestDialog> {
  late final topic = TextEditingController(text: widget.edit?.topic ?? '');
  late final manual = TextEditingController(text: widget.edit?.subject ?? '');
  String? subject;
  late String date = widget.edit?.date ?? widget.defaultDate ?? todayIso();
  late bool oral = widget.edit?.oral ?? false;
  late bool makeup = widget.edit?.makeup ?? false;
  bool outside = false;
  bool repeat = false;
  String? until;
  String? error;

  @override
  void initState() {
    super.initState();
    subject = widget.edit?.subject;
  }

  @override
  void dispose() {
    topic.dispose();
    manual.dispose();
    super.dispose();
  }

  void _save(List<SubjectOption> options) {
    final s = options.isEmpty ? manual.text.trim() : (subject ?? options.first.name);
    if (s.isEmpty) {
      setState(() => error = 'Vyber předmět.');
      return;
    }
    final dow = parseIso(date).weekday;
    if (dow > 5) {
      setState(() => error = 'Test ani zkoušení nejde zadat na víkend.');
      return;
    }
    final opt = options.where((o) => o.name == s).firstOrNull;
    if (opt != null && !opt.days.contains(dow) && !outside) {
      setState(() => error = 'Potvrď, že tento den je opravdu test nebo zkoušení.');
      return;
    }
    final store = ref.read(personalProvider.notifier);
    final e = widget.edit;
    if (e == null) {
      store.addTest(subject: s, date: date, topic: topic.text, oral: oral, makeup: makeup, weeklyUntil: repeat ? (until ?? schoolYearEnd(date)) : null);
    } else {
      store.updateTest(e.copyWith(subject: s, date: date, topic: topic.text.trim(), oral: oral, makeup: makeup));
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final options = ref.watch(subjectOptionsProvider);
    final s = options.isEmpty ? null : (subject ?? options.first.name);
    final opt = options.where((o) => o.name == s).firstOrNull;
    final dow = parseIso(date).weekday;
    final offDay = opt != null && !opt.days.contains(dow);
    const short = ['Po', 'Út', 'St', 'Čt', 'Pá'];
    return CmModal(
      title: widget.edit == null ? 'Nový test nebo zkoušení' : 'Upravit test nebo zkoušení',
      actions: [
        CmButton(label: 'Zrušit', onPressed: () => Navigator.of(context).pop()),
        CmButton(label: widget.edit == null ? 'Přidat' : 'Uložit', primary: true, onPressed: () => _save(options)),
      ],
      children: [
        _SubjectField(options: options, value: s, allowNone: false, manual: manual, onChanged: (v) => setState(() {
              subject = v;
              outside = false;
            })),
        const SizedBox(height: 14),
        DateField(label: 'Datum', value: date, onChanged: (v) => setState(() {
              date = v ?? date;
              outside = false;
              until = null;
            })),
        if (dow > 5) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Test ani zkoušení nejde zadat na víkend.', style: TextStyle(fontSize: 13, color: cm.c.danger))),
        if (offDay && dow <= 5) ...[
          const SizedBox(height: 10),
          Text('${opt.name} se v ${dayName(dow).toLowerCase()} podle stálého rozvrhu neučí (učí se: ${opt.days.map((d) => short[d - 1]).join(', ')}).',
              style: TextStyle(fontSize: 12.5, color: cm.c.muted)),
          _Switch(label: 'Tento den je opravdu test nebo zkoušení', hint: 'Např. písemka v jiný den, než se předmět učí', value: outside, onChanged: (v) => setState(() => outside = v)),
        ],
        const SizedBox(height: 14),
        _label(context, 'Druh'),
        Align(alignment: Alignment.centerLeft, child: CmSeg<bool>(value: oral, options: const {false: 'Test', true: 'Zkoušení'}, onChanged: (v) => setState(() => oral = v))),
        const SizedBox(height: 14),
        _Switch(label: 'Náhradní termín', hint: 'Píše ho jen ten, kdo původní termín nepsal', value: makeup, onChanged: (v) => setState(() => makeup = v)),
        if (widget.edit == null) ...[
          const SizedBox(height: 8),
          _Switch(label: 'Opakovat každý týden', hint: 'Termín se vytvoří vždy ve stejný den v týdnu', value: repeat, onChanged: (v) => setState(() => repeat = v)),
          if (repeat) ...[
            const SizedBox(height: 8),
            DateField(label: 'Opakovat do', value: until ?? schoolYearEnd(date), onChanged: (v) => setState(() => until = v)),
            Padding(padding: const EdgeInsets.only(top: 4), child: Text('Výchozí je konec školního roku (30. 6.).', style: TextStyle(fontSize: 12, color: cm.c.muted))),
          ],
        ],
        const SizedBox(height: 14),
        CmField(controller: topic, label: 'Téma (nepovinné)'),
        if (error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(error!, style: TextStyle(fontSize: 13, color: cm.c.danger))),
      ],
    );
  }
}

/// Potvrzení smazání.
Future<bool> confirmDelete(BuildContext context, String what) async {
  final ok = await showDialog<bool>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (ctx) => CmModal(
      title: 'Smazat $what?',
      actions: [
        CmButton(label: 'Zrušit', onPressed: () => Navigator.of(ctx).pop(false)),
        CmButton(label: 'Smazat', danger: true, onPressed: () => Navigator.of(ctx).pop(true)),
      ],
      children: [Text('Smaže se jen v tomhle zařízení.', style: TextStyle(color: ctx.cm.c.muted))],
    ),
  );
  return ok ?? false;
}
