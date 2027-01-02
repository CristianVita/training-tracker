// Port of the Kotlin app's domain/Schedule.kt. Keep the two in step: rules about days and questions
// live here, without Flutter imports, and are tested in test/schedule_test.dart.
import 'dates.dart';
import 'program.dart';

export 'dates.dart';
export 'program.dart';

enum Kind { training, stage, exam, vacation }

enum Status { present, absent, notHeld }

/// One recorded day. A row with no status is a planned stage or exam waiting for an answer.
class Entry {
  final LocalDate date;
  final Kind kind;
  final Status? status;
  final String? title;

  const Entry(this.date, this.kind, this.status, this.title);

  @override
  bool operator ==(Object other) =>
      other is Entry && other.date == date && other.kind == kind && other.status == status && other.title == title;

  @override
  int get hashCode => Object.hash(date, kind, status, title);

  @override
  String toString() => 'Entry($date, $kind, $status, $title)';
}

/// One sport, with its own program and history.
class Activity {
  /// What a new install, the history before there were several, and the Kotlin app's copies are called.
  static const defaultName = 'Aikido';

  final int id;
  final String name;

  /// Trainings before this day are never asked about.
  final LocalDate trackingStart;
  final Program program;

  /// One per day, oldest first.
  final List<Entry> entries;

  /// The last day whose "are you still going?" got an answer. Not part of the backup.
  final LocalDate? conflictAnsweredOn;

  const Activity({
    required this.id,
    required this.name,
    required this.trackingStart,
    this.program = Program.standard,
    this.entries = const [],
    this.conflictAnsweredOn,
  });

  /// Archived activities keep their history, but nothing is asked about them.
  bool get archived => program.isPaused;

  /// The first day there is anything to show or count for.
  LocalDate get since {
    var first = trackingStart;
    for (final e in entries) {
      if (e.date.isBefore(first)) first = e.date;
    }
    return first;
  }

  Entry? entryOn(LocalDate date) {
    for (final e in entries) {
      if (e.date == date) return e;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is Activity &&
      other.id == id &&
      other.name == name &&
      other.trackingStart == trackingStart &&
      other.program == program &&
      other.entries.length == entries.length &&
      Iterable<int>.generate(entries.length).every((i) => other.entries[i] == entries[i]);

  @override
  int get hashCode => Object.hash(id, name, trackingStart, program, Object.hashAll(entries));

  @override
  String toString() => 'Activity($id, $name, $trackingStart, $program, $entries)';
}

class Question {
  final LocalDate date;
  final Kind kind;
  final String? title;

  const Question(this.date, this.kind, this.title);

  /// [sport] names it when there are several.
  String text(LocalDate today, {String? sport}) {
    final what = title == null
        ? 'la ${sport ?? 'antrenament'}'
        : sport == null
            ? 'la „$title”'
            : 'la „$title” ($sport)';
    return date == today ? 'Ai fost azi $what?' : 'Ai fost $what ${formatDay(date)}?';
  }

  @override
  bool operator ==(Object other) =>
      other is Question && other.date == date && other.kind == kind && other.title == title;

  @override
  int get hashCode => Object.hash(date, kind, title);
}

/// A timed event from the phone's calendar. [start] and [end] are local times.
class CalendarEvent {
  final String title;
  final DateTime start;
  final DateTime end;

  const CalendarEvent(this.title, this.start, this.end);
}

/// [scheduled] counts every session in the period, past and future, so the user sees how many they
/// attended out of all of them. [percent] only uses answered days, so it stays fair mid-month.
class Stats {
  final int present;
  final int absent;
  final int scheduled;

  const Stats(this.present, this.absent, this.scheduled);

  int get answered => present + absent;
  int get percent => answered == 0 ? 0 : (present * 100 / answered).round();
}

/// "1 antrenament", "13 antrenamente", "20 de antrenamente" (Romanian needs "de" from 20 up).
String trainingCount(int n) {
  if (n == 1) return '1 antrenament';
  if (n % 100 >= 20 || (n >= 100 && n % 100 == 0)) return '$n de antrenamente';
  return '$n antrenamente';
}

abstract final class Schedule {
  /// The calendar is checked one hour before training starts, or at midnight for one before 01:00.
  static LocalTime conflictCheckTime(Slot slot) =>
      slot.start.hour == 0 ? const LocalTime(0, 0) : slot.start.minusHours(1);

  /// When [day] can be asked about: when its training ends, or at [reminderTime] on a day without
  /// one (a stage or exam). Days left unanswered are asked again at [reminderTime].
  static LocalTime questionTimeOn(LocalDate day, LocalTime reminderTime, Program program) =>
      program.slotOn(day)?.end ?? reminderTime;

  /// Only a plain training day with nothing recorded yet is checked: a vacation, an answer or a
  /// stage/exam (whose hours aren't known) all skip it.
  static bool checksCalendar(List<Entry> entries, LocalDate day, Program program) =>
      program.isTrainingDay(day) && !entries.any((e) => e.date == day);

  /// The sports whose trainings on [day] overlap, one list per tangle, each earliest first. A day
  /// that already has a record (answered, vacation, event) is not part of it.
  static List<List<Activity>> overlaps(List<Activity> activities, LocalDate day) {
    Slot slot(Activity a) => a.program.slotOn(day)!;
    final training = [
      for (final a in activities)
        if (!a.archived && checksCalendar(a.entries, day, a.program)) a,
    ]..sort((a, b) => slot(a).start.compareTo(slot(b).start));
    final groups = <List<Activity>>[];
    LocalTime? end;
    for (final a in training) {
      // Sorted by start, so it belongs to the last tangle only if it begins before that one ends.
      if (end != null && slot(a).start.isBefore(end)) {
        groups.last.add(a);
        if (end.isBefore(slot(a).end)) end = slot(a).end;
      } else {
        groups.add([a]);
        end = slot(a).end;
      }
    }
    return groups.where((g) => g.length > 1).toList();
  }

  /// The overlaps of today that can still be chosen between: none of them has started.
  static List<List<Activity>> openOverlaps(List<Activity> activities, DateTime now) {
    final today = LocalDate.fromDateTime(now);
    final time = LocalTime.fromDateTime(now);
    return overlaps(activities, today).where((g) => time.isBefore(g.first.program.slotOn(today)!.start)).toList();
  }

  static String overlapQuestion(List<Activity> group, LocalDate day) {
    final names = [for (final a in group) '${a.name} (${a.program.slotOn(day)!.start})'];
    final list = '${names.sublist(0, names.length - 1).join(', ')} și ${names.last}';
    return 'Azi $list se suprapun. La care mergi?';
  }

  /// Events that overlap [day]'s training, earliest first.
  static List<CalendarEvent> conflicts(List<CalendarEvent> events, LocalDate day, Slot slot) {
    final start = day.atTime(slot.start);
    final end = day.atTime(slot.end);
    return events.where((e) => e.start.isBefore(end) && e.end.isAfter(start)).toList()
      ..sort((a, b) => a.start.compareTo(b.start));
  }

  /// The question about today's clashing events, or null when there is nothing to ask: already
  /// answered, a day with a record, no training, or one that has started.
  static String? conflictToAsk(
    List<Entry> entries,
    List<CalendarEvent> events,
    DateTime now,
    Program program,
    LocalDate? answeredOn, {
    String? sport,
  }) {
    final today = LocalDate.fromDateTime(now);
    final slot = program.slotOn(today);
    if (answeredOn == today || slot == null || !LocalTime.fromDateTime(now).isBefore(slot.start)) return null;
    if (!checksCalendar(entries, today, program)) return null;
    final found = conflicts(events, today, slot);
    return found.isEmpty ? null : conflictQuestion(found, today, sport: sport);
  }

  static String conflictQuestion(List<CalendarEvent> conflicts, LocalDate day, {String? sport}) {
    final first = conflicts.first;
    final time = LocalDate.fromDateTime(first.start) == day ? ' la ${formatTime(first.start)}' : '';
    final n = conflicts.length - 1;
    final others = switch (n) {
      0 => '',
      1 => ' și încă un eveniment',
      _ => ' și încă $n evenimente',
    };
    return 'Ai „${first.title}”$time$others. Mai mergi la ${sport ?? 'antrenament'} azi?';
  }

  /// Everything still unanswered up to and including [today], oldest first: planned events, plus
  /// every training day since [trackingStart] with no row. A day stays here until it is answered,
  /// which is what makes a missed Monday come back on Tuesday (and later, if still ignored).
  static List<Question> pending(List<Entry> entries, LocalDate trackingStart, LocalDate today, Program program) {
    final recorded = {for (final e in entries) e.date};
    final questions = [
      for (final e in entries)
        if (e.status == null && !e.date.isAfter(today)) Question(e.date, e.kind, e.title),
    ];
    for (var day = trackingStart; !day.isAfter(today); day = day.plusDays(1)) {
      if (program.isTrainingDay(day) && !recorded.contains(day)) questions.add(Question(day, Kind.training, null));
    }
    // List.sort isn't stable, unlike Kotlin's sortedBy; that's fine because each date appears once.
    questions.sort((a, b) => a.date.compareTo(b.date));
    return questions;
  }

  /// The questions to actually ask at [now]. Today's only counts from [questionTimeOn] onwards,
  /// because before that the training may not have happened yet.
  static List<Question> due(
    List<Entry> entries,
    LocalDate trackingStart,
    DateTime now,
    LocalTime reminderTime,
    Program program,
  ) {
    final today = LocalDate.fromDateTime(now);
    final todayIsDue = !LocalTime.fromDateTime(now).isBefore(questionTimeOn(today, reminderTime, program));
    return pending(entries, trackingStart, today, program).where((q) => q.date != today || todayIsDue).toList();
  }

  /// Stages and exams after [today], soonest first.
  static List<Entry> upcomingEvents(List<Entry> entries, LocalDate today) =>
      entries.where((e) => e.kind != Kind.training && e.kind != Kind.vacation && e.date.isAfter(today)).toList()
        ..sort((a, b) => a.date.compareTo(b.date));

  /// The next regular training after [today], skipping days already marked as not held (vacation
  /// included). Null once the program ends in a pause.
  static LocalDate? nextTraining(List<Entry> entries, LocalDate today, Program program) {
    final byDate = {for (final e in entries) e.date: e};
    final last = program.periods.last.from;
    var day = today.plusDays(1);
    while (!program.isTrainingDay(day) || byDate[day]?.status == Status.notHeld) {
      if (program.isPaused && last != null && !day.isBefore(last)) return null;
      day = day.plusDays(1);
    }
    return day;
  }

  /// Statistics for [from]..[to] inclusive. A day is a session when it is a regular training day or
  /// has a stage, exam or answer, unless it was not held. Days before the first recorded day (or
  /// [since], if that is earlier) are left out, since there is no data for them.
  static Stats stats(List<Entry> entries, LocalDate from, LocalDate to, Program program, {LocalDate? since}) {
    final byDate = {for (final e in entries) e.date: e};
    final known = [...entries.map((e) => e.date), ?since];
    final firstKnown = known.isEmpty ? from : known.reduce((a, b) => a.isBefore(b) ? a : b);
    var present = 0;
    var absent = 0;
    var scheduled = 0;
    for (var day = from.isAfter(firstKnown) ? from : firstKnown; !day.isAfter(to); day = day.plusDays(1)) {
      final entry = byDate[day];
      if (entry?.status == Status.present) present++;
      if (entry?.status == Status.absent) absent++;
      final isSession = entry?.status != Status.notHeld && (entry != null || program.isTrainingDay(day));
      if (isSession) scheduled++;
    }
    return Stats(present, absent, scheduled);
  }

  static Stats monthStats(List<Entry> entries, YearMonth month, Program program, {LocalDate? since}) =>
      stats(entries, month.atDay(1), month.atEndOfMonth(), program, since: since);

  static Stats yearStats(List<Entry> entries, int year, Program program, {LocalDate? since}) =>
      stats(entries, LocalDate(year, 1, 1), LocalDate(year, 12, 31), program, since: since);

  /// [due] for one activity; nothing for an archived one.
  static List<Question> dueFor(Activity activity, DateTime now, LocalTime reminderTime) => activity.archived
      ? const []
      : due(activity.entries, activity.trackingStart, now, reminderTime, activity.program);
}
