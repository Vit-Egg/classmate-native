/// Převod odpovědí Bakalářů na modely – 1:1 s `lib/normalize.ts` a `lib/komens.ts` starého Classmate.
library;

import 'dart:math' as math;

import 'models.dart';

typedef J = Map<String, dynamic>;

List<J> _list(dynamic v) => v is List ? v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList() : const [];
String _str(dynamic v) => v == null ? '' : (v is String ? v : v.toString());
int _int(dynamic v) => v is num ? v.toInt() : int.tryParse(_str(v)) ?? 0;
double _dbl(dynamic v) => v is num ? v.toDouble() : double.tryParse(_str(v)) ?? 0;
String _date(dynamic v) {
  final s = _str(v);
  return s.length >= 10 ? s.substring(0, 10) : s;
}

Map<String, J> _byId(dynamic list) => {for (final x in _list(list)) _str(x['Id']): x};

LessonChange? _changeOf(dynamic raw) {
  if (raw is! Map) return null;
  final c = raw.cast<String, dynamic>();
  final type = _str(c['ChangeType']).toLowerCase();
  var kind = ChangeKind.other;
  var label = _str(c['Description']).isNotEmpty ? _str(c['Description']) : (_str(c['TypeName']).isNotEmpty ? _str(c['TypeName']) : 'Změna');
  if (RegExp('cancel|remov').hasMatch(type)) {
    kind = ChangeKind.cancelled;
    label = 'Odpadá';
  } else if (RegExp('substit|added').hasMatch(type)) {
    kind = ChangeKind.substitution;
    label = 'Suplování';
  } else if (type.contains('room')) {
    kind = ChangeKind.room;
    label = 'Změna učebny';
  }
  final text = _str(c['Description']).trim();
  return LessonChange(kind, label, text.isNotEmpty && text != label ? text : null);
}

Timetable normalizeTimetable(J raw) {
  final subjects = _byId(raw['Subjects']);
  final teachers = _byId(raw['Teachers']);
  final rooms = _byId(raw['Rooms']);
  final cycles = _byId(raw['Cycles']);
  final groupLabel = {
    for (final g in _list(raw['Groups'])) _str(g['Id']): _str(g['Name']) == _str(g['Abbrev']) ? 'celá třída' : '${_str(g['Abbrev'])} ${_str(g['Name'])}',
  };
  final hourById = <String, int>{};
  final hours = <TtHour>[];
  for (final h in _list(raw['Hours'])) {
    final n = int.tryParse(_str(h['Caption'])) ?? _int(h['Id']);
    hourById[_str(h['Id'])] = n;
    hours.add(TtHour(n, _str(h['BeginTime']), _str(h['EndTime'])));
  }

  final days = <TtDay>[];
  final lessons = <Lesson>[];
  for (final d in _list(raw['Days'])) {
    final day = _int(d['DayOfWeek']);
    if (day < 1 || day > 7) continue;
    days.add(TtDay(day, date: d['Date'] != null ? _date(d['Date']) : null, description: _str(d['DayDescription']).isEmpty ? null : _str(d['DayDescription'])));
    for (final a in _list(d['Atoms'])) {
      final subj = subjects[_str(a['SubjectId'])];
      final change = _changeOf(a['Change']);
      final rawChange = a['Change'] is Map ? (a['Change'] as Map) : const {};
      final teacher = teachers[_str(a['TeacherId'])];
      final room = rooms[_str(a['RoomId'])];
      final groupIds = (a['GroupIds'] is List ? a['GroupIds'] as List : const []).map(_str).toList();
      lessons.add(Lesson(
        day: day,
        hour: hourById[_str(a['HourId'])] ?? _int(a['HourId']),
        subject: subj != null
            ? _str(subj['Name'])
            : (change?.kind == ChangeKind.cancelled ? 'Zrušeno' : (_str(rawChange['ChangeSubject']).isNotEmpty ? _str(rawChange['ChangeSubject']) : 'Hodina')),
        subjectId: _str(a['SubjectId']),
        room: _str(room?['Abbrev']),
        teacher: _str(teacher?['Abbrev']),
        groups: groupIds,
        cycles: (a['CycleIds'] is List ? a['CycleIds'] as List : const [])
            .map((id) => _str(cycles[_str(id)]?['Name']).isNotEmpty ? _str(cycles[_str(id)]?['Name']) : _str(cycles[_str(id)]?['Abbrev']))
            .where((s) => s.isNotEmpty)
            .toList(),
        change: change,
        theme: _str(a['Theme']).isEmpty ? null : _str(a['Theme']),
        teacherName: _str(teacher?['Name']).isEmpty ? null : _str(teacher?['Name']),
        roomName: _str(room?['Name']).isEmpty ? null : _str(room?['Name']),
        groupLabels: groupIds.map((id) => groupLabel[id]).whereType<String>().toList(),
      ));
    }
  }
  return Timetable(
    hours: hours,
    days: days,
    lessons: lessons,
    subjects: [for (final s in _list(raw['Subjects'])) BkSubject(_str(s['Id']), _str(s['Name']), _str(s['Abbrev']))],
    groups: [for (final g in _list(raw['Groups'])) BkGroup(_str(g['Id']), _str(g['Abbrev']), _str(g['Name']))],
  );
}

/// "1-" → 1.5, "N" → null
double? markValue(String text) {
  final m = RegExp(r'^(\d)(-)?$').firstMatch(text.trim());
  if (m == null) return null;
  return int.parse(m.group(1)!) + (m.group(2) != null ? 0.5 : 0);
}

double _num(dynamic v) {
  final s = _str(v).replaceAll(',', '.').replaceAll(RegExp(r'[^\d.]'), '');
  return double.tryParse(s) ?? double.nan;
}

double _round1(double v) => (v * 10).round() / 10;

/// Výsledek v procentech nebo v bodech ("85 %", 18 z 20 bodů).
({double? percent, String points}) percentOf(J m) {
  final text = _str(m['MarkText']).trim();
  final pts = _str(m['PointsText']).trim();
  final max = _dbl(m['MaxPoints']);
  final isPoints = m['IsPoints'] == true;
  final pct = RegExp(r'^\d+([.,]\d+)?\s*%$');
  if (pct.hasMatch(text)) return (percent: _round1(_num(text)), points: '');
  if (pct.hasMatch(pts)) return (percent: _round1(_num(pts)), points: pts.replaceAll(RegExp(r'\s+'), ''));
  if (isPoints && pts.isNotEmpty && max > 0 && _num(pts).isFinite) {
    return (percent: (_num(pts) / max * 1000).round() / 10, points: '$pts/${max == max.roundToDouble() ? max.toInt() : max}');
  }
  return (percent: null, points: isPoints && pts.isNotEmpty ? pts : '');
}

MarksData normalizeMarks(J raw) => MarksData([
      for (final s in _list(raw['Subjects']))
        () {
          final subj = s['Subject'] is Map ? (s['Subject'] as Map).cast<String, dynamic>() : const <String, dynamic>{};
          final id = _str(subj['Id']);
          final name = _str(subj['Name']);
          return MarksSubject(
            id: id,
            name: name,
            averageText: _str(s['AverageText']),
            temporary: _str(s['TemporaryMark']).trim(),
            temporaryNote: _str(s['TemporaryMarkNote']).trim(),
            marks: [
              for (final m in _list(s['Marks']))
                () {
                  final p = percentOf(m);
                  final caption = _str(m['Caption']).isNotEmpty ? _str(m['Caption']) : (_str(m['Theme']).isNotEmpty ? _str(m['Theme']) : 'Známka');
                  return Mark(
                    id: _str(m['Id']),
                    subjectId: id,
                    subject: name,
                    caption: caption,
                    theme: _str(m['Theme']),
                    text: p.points.isNotEmpty ? p.points : _str(m['MarkText']),
                    value: m['IsPoints'] == true ? markValue(_str(m['CalculatedMarkText'])) : markValue(_str(m['MarkText'])),
                    percent: p.percent,
                    weight: _dbl(m['Weight']) > 0 ? _dbl(m['Weight']) : 1,
                    date: _date(m['MarkDate']),
                    isNew: m['IsNew'] == true,
                  );
                }(),
            ],
          );
        }(),
    ]);

/// Vážený průměr; známky bez hodnoty (N, procenta) se nepočítají.
double? weightedAverage(Iterable<Mark> marks) {
  var sum = 0.0, w = 0.0;
  for (final m in marks) {
    if (m.value == null) continue;
    sum += m.value! * m.weight;
    w += m.weight;
  }
  return w > 0 ? sum / w : null;
}

AbsenceData normalizeAbsence(J raw) {
  final threshold = _dbl(raw['PercentageThreshold']);
  final days = [
    for (final a in _list(raw['Absences']))
      AbsenceDay(
        date: _date(a['Date']),
        missed: _int(a['Missed']),
        excused: _int(a['Ok']),
        unsolved: _int(a['Unsolved']),
        late: _int(a['Late']),
        soon: _int(a['Soon']),
        school: _int(a['School']),
      ),
  ].where((d) => d.date.isNotEmpty).toList()
    ..sort((a, b) => b.date.compareTo(a.date));
  return AbsenceData(
    threshold: threshold > 0 ? threshold : 0.25,
    days: days,
    // hodina bez předmětu (obvykle třídnická) se v přehledu po předmětech neukazuje
    subjects: [
      for (final s in _list(raw['AbsencesPerSubject']))
        if (_str(s['SubjectName']).trim().isNotEmpty)
          AbsenceSubject(name: _str(s['SubjectName']), lessons: _int(s['LessonsCount']), missed: _int(s['Base']), late: _int(s['Late']), soon: _int(s['Soon']), school: _int(s['School'])),
    ],
  );
}

List<HomeworkItem> normalizeHomework(J raw) {
  final items = <HomeworkItem>[];
  for (final h in _list(raw['Homeworks'])) {
    final subj = h['Subject'] is Map ? (h['Subject'] as Map).cast<String, dynamic>() : const <String, dynamic>{};
    final teacher = h['Teacher'] is Map ? (h['Teacher'] as Map).cast<String, dynamic>() : const <String, dynamic>{};
    final item = HomeworkItem(
      id: _str(h['ID']),
      subjectId: _str(subj['Id']),
      subject: _str(subj['Name']).isNotEmpty ? _str(subj['Name']) : _str(subj['Abbrev']),
      teacher: _str(teacher['Name']),
      content: _str(h['Content']).trim(),
      notice: _str(h['Notice']).trim(),
      start: _date(h['DateStart']),
      end: _date(h['DateEnd']),
      hour: _int(h['Hour']),
      done: h['Done'] == true || h['Finished'] == true,
      closed: h['Closed'] == true,
      attachments: [
        for (final a in _list(h['Attachments']))
          if (_str(a['Id']).isNotEmpty) BkAttachment(_str(a['Id']), _str(a['Name']).isNotEmpty ? _str(a['Name']) : 'příloha', _int(a['Size'])),
      ],
    );
    if (item.id.isNotEmpty && item.end.isNotEmpty) items.add(item);
  }
  return items..sort((a, b) => a.end.compareTo(b.end));
}

List<FinalTerm> normalizeFinal(J raw) {
  final terms = <FinalTerm>[];
  for (final t in _list(raw['CertificateTerms'])) {
    final names = {for (final s in _list(t['Subjects'])) _str(s['Id']): _str(s['Name'])};
    final avg = t['MarksAverage'];
    terms.add(FinalTerm(
      year: _str(t['SchoolYear']),
      semester: _str(t['Semester']),
      semesterName: _str(t['SemesterName']),
      closed: t['Closed'] == true,
      average: avg is num && avg > 0 ? avg.toDouble() : null,
      achievement: _str(t['AchievementText']).trim(),
      absent: _int(t['AbsentHours']),
      notExcused: _int(t['NotExcusedHours']),
      date: _date(t['CertificateDate']),
      marks: [
        for (final m in _list(t['FinalMarks']))
          if ((names[_str(m['SubjectId'])] ?? '').isNotEmpty && _str(m['MarkText']).isNotEmpty) FinalMark(names[_str(m['SubjectId'])]!, _str(m['MarkText']), _date(m['MarkDate'])),
      ],
    ));
  }
  return terms
    ..sort((a, b) {
      final y = b.year.compareTo(a.year);
      return y != 0 ? y : b.semester.compareTo(a.semester);
    });
}

// ------------------------------------------------------------ Komens

const _entities = {'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': ' '};

String _decode(String t) => t.replaceAllMapped(RegExp(r'&(#x?[0-9a-f]+|[a-z]+);', caseSensitive: false), (m) {
      final e = m.group(1)!;
      if (e.startsWith('#')) {
        final code = e[1].toLowerCase() == 'x' ? int.tryParse(e.substring(2), radix: 16) : int.tryParse(e.substring(1));
        return code == null ? m.group(0)! : String.fromCharCode(math.min(code, 0x10FFFF));
      }
      return _entities[e.toLowerCase()] ?? m.group(0)!;
    });

/// HTML zprávy → prostý text s odstavci (do aplikace se nikdy nevkládá cizí HTML).
String toPlainText(String raw) {
  var s = raw;
  if (RegExp(r'&lt;/?[a-z]', caseSensitive: false).hasMatch(s)) s = _decode(s);
  s = s
      .replaceAll(RegExp(r'<\s*br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</(p|div|li|h[1-6]|tr)>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<li[^>]*>', caseSensitive: false), '• ')
      .replaceAll(RegExp(r'<(script|style)[\s\S]*?</\1>', caseSensitive: false), '')
      .replaceAll(RegExp(r'<[^>]+>'), '');
  return _decode(s).replaceAll(' ', ' ').replaceAll(RegExp(r'[ \t]+\n'), '\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}

KomensMessage normalizeKomens(J m) => KomensMessage(
      id: _str(m['Id']),
      title: _str(m['Title']).trim().isEmpty ? '(bez předmětu)' : _str(m['Title']).trim(),
      text: toPlainText(_str(m['Text'])),
      sentAt: _str(m['SentDate']),
      sender: m['Sender'] is Map ? _str((m['Sender'] as Map)['Name']) : '',
      read: m['Read'] != false,
      attachments: [
        for (final a in _list(m['Attachments']))
          if (_str(a['Id']).isNotEmpty)
            BkAttachment(_str(a['Id']), _str(a['Name']).isNotEmpty ? _str(a['Name']) : (_str(a['FileName']).isNotEmpty ? _str(a['FileName']) : 'priloha'), a['Size'] is num ? (a['Size'] as num).toInt() : null),
      ],
      kind: _str(m['Type']),
      canConfirm: m['CanConfirm'] == true,
      confirmed: m['Confirmed'] == true,
    );

List<KomensMessage> normalizeKomensList(J raw) => [for (final m in _list(raw['Messages'])) normalizeKomens(m)]..sort((a, b) => b.sentAt.compareTo(a.sentAt));

/// Typy zpráv v Komens (komensTypes() v komens.ts): jen „Message“, se skupinami a příjemci.
List<KomensType> normalizeKomensTypes(J raw) => [
      for (final t in _list(raw['MessageTypes']))
        if (_str(t['Abbreviation']).isNotEmpty && (_str(t['SuperType']).isEmpty ? 'Message' : _str(t['SuperType'])) == 'Message')
          KomensType(
            code: _str(t['Abbreviation']),
            name: _str(t['Name']).isNotEmpty ? _str(t['Name']) : _str(t['Abbreviation']),
            hasTitle: t['HasTitle'] != false,
            canEmail: t['ShowEmailNotification'] == true,
            canConfirm: t['ShowConfirmation'] == true,
            groups: [
              for (final g in _list(t['RecipientsTypes']))
                if (_str(g['Code']).isNotEmpty)
                  KomensGroup(
                    code: _str(g['Code']),
                    name: _str(g['Name']).isNotEmpty ? _str(g['Name']) : _str(g['Code']),
                    selection: switch (_str(g['TypeOfSelection'])) { 'ZERO' => KomensSelection.none, 'ONE' => KomensSelection.one, _ => KomensSelection.many },
                    recipients: [
                      for (final r in _list(g['Recipients']))
                        if (_str(r['Code']).isNotEmpty)
                          KomensRecipient(
                            _str(r['Code']),
                            _str(r['DisplayName']).isNotEmpty ? _str(r['DisplayName']) : (_str(r['Name']).isNotEmpty ? _str(r['Name']) : _str(r['Code'])),
                            r['IsDefault'] == true,
                          ),
                    ],
                  ),
            ],
          ),
    ];

BkUser normalizeUser(J raw) {
  final cls = raw['Class'] is Map ? (raw['Class'] as Map) : const {};
  return BkUser(
    fullName: _str(raw['FullName']),
    classAbbrev: _str(cls['Abbrev']),
    schoolName: _str(raw['SchoolOrganizationName']),
    userType: _str(raw['UserType']),
  );
}
