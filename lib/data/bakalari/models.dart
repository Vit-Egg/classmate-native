/// Data z Bakalářů po normalizaci – odpovídá `lib/types.ts` starého Classmate.
library;

enum ChangeKind { cancelled, substitution, room, other }

class LessonChange {
  const LessonChange(this.kind, this.label, [this.text]);
  final ChangeKind kind;
  final String label;
  final String? text;
}

class Lesson {
  const Lesson({
    required this.day,
    required this.hour,
    required this.subject,
    required this.subjectId,
    required this.room,
    required this.teacher,
    required this.groups,
    required this.cycles,
    this.change,
    this.theme,
    this.teacherName,
    this.roomName,
    this.groupLabels = const [],
  });

  /// 1 = pondělí … 7 = neděle
  final int day;
  final int hour;
  final String subject;

  /// Id předmětu v Bakalářích, prázdné u zrušené hodiny
  final String subjectId;
  final String room;
  final String teacher;
  final List<String> groups;

  /// názvy cyklů (sudý / lichý týden)
  final List<String> cycles;
  final LessonChange? change;
  final String? theme;
  final String? teacherName;
  final String? roomName;
  final List<String> groupLabels;
}

class TtHour {
  const TtHour(this.hour, this.begin, this.end);
  final int hour;
  final String begin;
  final String end;
}

class TtDay {
  const TtDay(this.day, {this.date, this.description});
  final int day;

  /// YYYY-MM-DD (u stálého rozvrhu chybí)
  final String? date;
  final String? description;
}

class BkSubject {
  const BkSubject(this.id, this.name, this.abbrev);
  final String id;
  final String name;
  final String abbrev;
}

class BkGroup {
  const BkGroup(this.id, this.abbrev, this.name);
  final String id;
  final String abbrev;
  final String name;
}

class Timetable {
  const Timetable({required this.hours, required this.days, required this.lessons, required this.subjects, required this.groups});
  final List<TtHour> hours;
  final List<TtDay> days;
  final List<Lesson> lessons;
  final List<BkSubject> subjects;
  final List<BkGroup> groups;
}

class Mark {
  const Mark({
    required this.id,
    required this.subjectId,
    required this.subject,
    required this.caption,
    required this.theme,
    required this.text,
    required this.value,
    required this.percent,
    required this.weight,
    required this.date,
    required this.isNew,
  });

  final String id;
  final String subjectId;
  final String subject;
  final String caption;
  final String theme;
  final String text;

  /// "1-" → 1.5, "N" → null
  final double? value;

  /// procenta / body přepočtené na 0–100
  final double? percent;
  final double weight;

  /// YYYY-MM-DD
  final String date;
  final bool isNew;
}

class MarksSubject {
  const MarksSubject({required this.id, required this.name, required this.averageText, required this.marks, this.temporary = '', this.temporaryNote = ''});
  final String id;
  final String name;
  final String averageText;
  final String temporary;
  final String temporaryNote;
  final List<Mark> marks;
}

class MarksData {
  const MarksData(this.subjects);
  final List<MarksSubject> subjects;
}

class FinalMark {
  const FinalMark(this.subject, this.text, this.date);
  final String subject;
  final String text;
  final String date;
}

class FinalTerm {
  const FinalTerm({
    required this.year,
    required this.semester,
    required this.semesterName,
    required this.closed,
    required this.average,
    required this.achievement,
    required this.absent,
    required this.notExcused,
    required this.date,
    required this.marks,
  });
  final String year;
  final String semester;
  final String semesterName;
  final bool closed;
  final double? average;
  final String achievement;
  final int absent;
  final int notExcused;
  final String date;
  final List<FinalMark> marks;
}

class AbsenceDay {
  const AbsenceDay({required this.date, required this.missed, required this.excused, required this.unsolved, required this.late, required this.soon, required this.school});
  final String date;
  final int missed;
  final int excused;
  final int unsolved;
  final int late;
  final int soon;
  final int school;

  /// zameškané hodiny dne = neomluvené + omluvené + nevyřízené
  int get hours => missed + excused + unsolved;
}

class AbsenceSubject {
  const AbsenceSubject({required this.name, required this.lessons, required this.missed, required this.late, required this.soon, required this.school});
  final String name;
  final int lessons;
  final int missed;
  final int late;
  final int soon;
  final int school;
}

class AbsenceData {
  const AbsenceData({required this.threshold, required this.days, required this.subjects});

  /// podíl zameškaných hodin, od kterého hrozí neklasifikace (0.25 = 25 %)
  final double threshold;
  final List<AbsenceDay> days;
  final List<AbsenceSubject> subjects;
}

class BkAttachment {
  const BkAttachment(this.id, this.name, this.size);
  final String id;
  final String name;
  final int? size;
}

class HomeworkItem {
  const HomeworkItem({
    required this.id,
    required this.subjectId,
    required this.subject,
    required this.teacher,
    required this.content,
    required this.notice,
    required this.start,
    required this.end,
    required this.hour,
    required this.done,
    required this.closed,
    required this.attachments,
  });
  final String id;
  final String subjectId;
  final String subject;
  final String teacher;
  final String content;
  final String notice;
  final String start;
  final String end;
  final int hour;
  final bool done;
  final bool closed;
  final List<BkAttachment> attachments;
}

enum KomensBox { received, noticeboard, sent }

class KomensMessage {
  const KomensMessage({
    required this.id,
    required this.title,
    required this.text,
    required this.sentAt,
    required this.sender,
    required this.read,
    required this.attachments,
    required this.kind,
    required this.canConfirm,
    required this.confirmed,
  });
  final String id;
  final String title;
  final String text;
  final String sentAt;
  final String sender;
  final bool read;
  final List<BkAttachment> attachments;
  final String kind;
  final bool canConfirm;
  final bool confirmed;

  KomensMessage markRead() => KomensMessage(
      id: id, title: title, text: text, sentAt: sentAt, sender: sender, read: true, attachments: attachments, kind: kind, canConfirm: canConfirm, confirmed: confirmed);
}

enum KomensSelection { none, one, many }

class KomensRecipient {
  const KomensRecipient(this.code, this.name, this.isDefault);
  final String code;
  final String name;
  final bool isDefault;
}

class KomensGroup {
  const KomensGroup({required this.code, required this.name, required this.selection, required this.recipients});
  final String code;
  final String name;
  final KomensSelection selection;
  final List<KomensRecipient> recipients;
}

/// Typ zprávy, který smí uživatel poslat (/api/3/komens/message-types).
class KomensType {
  const KomensType({required this.code, required this.name, required this.hasTitle, required this.canEmail, required this.canConfirm, required this.groups});
  final String code;
  final String name;
  final bool hasTitle;
  final bool canEmail;
  final bool canConfirm;
  final List<KomensGroup> groups;
}

class BkUser {
  const BkUser({required this.fullName, required this.classAbbrev, required this.schoolName, required this.userType});
  final String fullName;
  final String classAbbrev;
  final String schoolName;
  final String userType;
}
