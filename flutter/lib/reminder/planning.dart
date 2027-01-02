// When the next notifications are due. No Flutter imports, tested in test/planning_test.dart.
//
// Each sport is asked about when its training ends. What stays unanswered is asked again, every day,
// at the reminder time.
import '../domain/schedule.dart';

/// A notification prepared in advance, for iOS.
class Planned {
  final DateTime at;
  final int activity;
  final LocalDate date;
  final String text;

  const Planned(this.at, this.activity, this.date, this.text);
}

/// How sports are named in questions: only when there is more than one to tell apart.
String? sportName(Activity activity, List<Activity> activities) =>
    activities.where((a) => !a.archived).length > 1 ? activity.name : null;

/// The moments of [day] at which something may be due, oldest first.
List<DateTime> questionMoments(LocalDate day, LocalTime reminderTime, List<Activity> activities) {
  final times = {
    reminderTime,
    for (final a in activities)
      if (!a.archived) Schedule.questionTimeOn(day, reminderTime, a.program),
  }.toList()
    ..sort();
  return [for (final time in times) day.atTime(time)];
}

/// The first moment after [now] at which a question is due.
DateTime nextQuestionTime(DateTime now, LocalTime reminderTime, List<Activity> activities) {
  var day = LocalDate.fromDateTime(now);
  while (true) {
    for (final at in questionMoments(day, reminderTime, activities)) {
      if (at.isAfter(now)) return at;
    }
    day = day.plusDays(1);
  }
}

/// The latest question moment at or before [now].
DateTime lastQuestionTime(DateTime now, LocalTime reminderTime, List<Activity> activities) {
  var day = LocalDate.fromDateTime(now);
  while (true) {
    for (final at in questionMoments(day, reminderTime, activities).reversed) {
      if (!at.isAfter(now)) return at;
    }
    day = day.plusDays(-1);
  }
}

/// Whether a question moment passed without its notification: the alarm was dropped (the app was
/// killed or updated) or replaced by the next one before it rang, which opening the app does.
bool missedQuestion(DateTime now, LocalTime reminderTime, List<Activity> activities, DateTime? askedAt) =>
    askedAt == null || askedAt.isBefore(lastQuestionTime(now, reminderTime, activities));

/// Whether [activity] has something to ask that it didn't have at [since], so its notification
/// should ring again: a training just ended, or the reminder time came with older days open. One
/// already on screen is otherwise updated silently.
bool newsSince(Activity activity, DateTime? since, DateTime now, LocalTime reminderTime) {
  // Never asked, or the clock went back.
  if (since == null || since.isAfter(now)) return true;
  final due = Schedule.dueFor(activity, now, reminderTime);
  bool within(DateTime at) => at.isAfter(since) && !at.isAfter(now);
  var day = LocalDate.fromDateTime(now);
  // A week back is enough: by then the reminder time has passed several times.
  for (var i = 0; i < 7 && !day.isBefore(LocalDate.fromDateTime(since)); i++, day = day.plusDays(-1)) {
    final today = day.atTime(Schedule.questionTimeOn(day, reminderTime, activity.program));
    if (within(today) && due.any((q) => q.date == day)) return true;
    if (within(day.atTime(reminderTime)) && due.any((q) => q.date.isBefore(day))) return true;
  }
  return false;
}

/// The next calendar check on a training day; null when no sport has one.
DateTime? nextConflictCheck(DateTime now, List<Activity> activities) {
  DateTime? next;
  for (final activity in activities) {
    if (activity.archived) continue;
    var day = LocalDate.fromDateTime(now);
    while (true) {
      final slot = activity.program.slotOn(day);
      if (slot != null) {
        final at = day.atTime(Schedule.conflictCheckTime(slot));
        if (at.isAfter(now)) {
          if (next == null || at.isBefore(next)) next = at;
          break;
        }
      }
      day = day.plusDays(1);
    }
  }
  return next;
}

/// When to ask which of [group] the user goes to: an hour before the first one.
DateTime overlapTime(List<Activity> group, LocalDate day) =>
    day.atTime(Schedule.conflictCheckTime(group.first.program.slotOn(day)!));

/// The next overlap to ask about; null when the coming two weeks have none.
DateTime? nextOverlapCheck(DateTime now, List<Activity> activities) {
  var day = LocalDate.fromDateTime(now);
  for (var i = 0; i < 15; i++, day = day.plusDays(1)) {
    final times = [
      for (final group in Schedule.overlaps(activities, day))
        if (overlapTime(group, day).isAfter(now)) overlapTime(group, day),
    ]..sort();
    if (times.isNotEmpty) return times.first;
  }
  return null;
}

/// The question to show for each sport on each of the coming days, if nothing is answered until
/// then: the oldest one open on that day. Soonest first.
List<Planned> plannedQuestions(
  List<Activity> activities,
  DateTime now,
  LocalTime reminderTime, {
  int days = 30,
}) {
  final planned = <Planned>[];
  for (final activity in activities) {
    if (activity.archived) continue;
    var day = LocalDate.fromDateTime(now);
    if (!day.atTime(Schedule.questionTimeOn(day, reminderTime, activity.program)).isAfter(now)) day = day.plusDays(1);
    for (var i = 0; i < days; i++, day = day.plusDays(1)) {
      final at = day.atTime(Schedule.questionTimeOn(day, reminderTime, activity.program));
      final due = Schedule.dueFor(activity, at, reminderTime);
      if (due.isEmpty) continue;
      final text = due.first.text(day, sport: sportName(activity, activities));
      planned.add(Planned(at, activity.id, due.first.date, text));
    }
  }
  return planned..sort((a, b) => a.at.compareTo(b.at));
}

/// The days of the next two weeks whose calendar check is still ahead.
List<LocalDate> plannedCheckDays(Activity activity, DateTime now, {int days = 14}) {
  final today = LocalDate.fromDateTime(now);
  final program = activity.program;
  return [
    for (var i = 0; i < days; i++)
      if (Schedule.checksCalendar(activity.entries, today.plusDays(i), program) &&
          today.plusDays(i).atTime(Schedule.conflictCheckTime(program.slotOn(today.plusDays(i))!)).isAfter(now))
        today.plusDays(i),
  ];
}

// Notification ids. The first sport keeps those from when it was the only one.
int questionId(int activity) => activity == 1 ? 1 : 1000 + activity;
int conflictId(int activity) => activity == 1 ? 2 : 100000 + activity;

/// The sport of a question notification's [id], or null if it is something else.
int? questionActivity(int id) => id == 1
    ? 1
    : id > 1001 && id < 100000
        ? id - 1000
        : null;

/// The sport of a calendar notification's [id], or null if it is something else.
int? conflictActivity(int id) => id == 2
    ? 1
    : id > 100001 && id < 200000
        ? id - 100000
        : null;

/// One notification per tangle of overlapping sports, numbered after its first one.
int overlapId(List<Activity> group) => 200000 + group.first.id;

bool isOverlapId(int id) => id > 200000;

/// What a notification carries, so its buttons know what they answer.
String payloadFor(int activity, LocalDate date) => '$activity|$date';

/// Also reads a bare date, from a notification shown before an update.
(int, LocalDate) parsePayload(String payload) {
  final parts = payload.split('|');
  return parts.length == 1 ? (1, LocalDate.parse(parts.single)) : (int.parse(parts[0]), LocalDate.parse(parts[1]));
}
