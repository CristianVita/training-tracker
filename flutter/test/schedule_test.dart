// Port of the Kotlin app's ScheduleTest.kt. Its two backup tests are in data_test.dart.
import 'package:antrenamente/domain/schedule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const program = Program.standard;
  const usual = Slot(LocalTime(20, 0), LocalTime(21, 0));
  final start = LocalDate(2026, 11, 3); // Tuesday
  final wed = LocalDate(2026, 11, 4);
  final thu = LocalDate(2026, 11, 5);
  final fri = LocalDate(2026, 11, 6);
  final sat = LocalDate(2026, 11, 7);
  final sun = LocalDate(2026, 11, 8);
  final mon = LocalDate(2026, 11, 9);

  List<LocalDate> pendingDays(List<Entry> entries, LocalDate today) =>
      Schedule.pending(entries, start, today, program).map((q) => q.date).toList();

  Entry answered(LocalDate date) => Entry(date, Kind.training, Status.present, null);

  test('training days are Monday, Wednesday, Friday', () {
    expect(
      [for (var i = 0; i < 7; i++) program.isTrainingDay(mon.plusDays(i))],
      [true, false, true, false, true, false, false],
    );
  });

  test('asks about today on a training day', () {
    expect(pendingDays([answered(wed)], fri), [fri]);
  });

  test('unanswered day is asked again on the next day', () {
    expect(pendingDays([], thu), [wed]);
  });

  test('Friday still open on the weekend and Monday is added', () {
    final entries = [answered(wed)];
    expect(pendingDays(entries, sat), [fri]);
    expect(pendingDays(entries, sun), [fri]);
    expect(pendingDays(entries, mon), [fri, mon]);
  });

  test('today is not asked before the question time', () {
    const questionTime = LocalTime(21, 0);
    List<LocalDate> days(int hour, int minute) => Schedule.due([], start, fri.atTime(LocalTime(hour, minute)), questionTime, program)
        .map((q) => q.date)
        .toList();
    expect(days(1, 23), [wed]);
    expect(days(20, 59), [wed]);
    expect(days(21, 0), [wed, fri]);
  });

  test('yesterday is asked from midnight', () {
    final questions = Schedule.due([answered(wed)], start, sat.atTime(const LocalTime(0, 5)), const LocalTime(21, 0), program);
    expect(questions.map((q) => q.date), [fri]);
  });

  test('stage today also waits for the question time', () {
    final stage = Entry(sat, Kind.stage, null, 'Stagiu');
    final entries = [answered(wed), answered(fri), stage];
    const time = LocalTime(21, 0);
    expect(Schedule.due(entries, start, sat.atTime(const LocalTime(10, 0)), time, program), isEmpty);
    expect(Schedule.due(entries, start, sat.atTime(const LocalTime(21, 30)), time, program).map((q) => q.date), [sat]);
  });

  test('nothing asked on a rest day when everything is answered', () {
    expect(pendingDays([answered(wed), answered(fri)], sat), isEmpty);
  });

  test('days before tracking start are never asked', () {
    expect(pendingDays([], start), isEmpty);
  });

  test('stage on a random day is asked only once it arrives', () {
    final stage = Entry(sat, Kind.stage, null, 'Stagiu Perpelici');
    final entries = [answered(wed), answered(fri), stage];
    expect(pendingDays(entries, fri), isEmpty);
    final question = Schedule.pending(entries, start, sat, program).single;
    expect(question.date, sat);
    expect(question.text(sat), contains('Stagiu Perpelici'));
  });

  test('question says "azi" only for today', () {
    final training = Question(fri, Kind.training, null);
    expect(training.text(fri), 'Ai fost azi la antrenament?');
    expect(training.text(sat), 'Ai fost la antrenament vineri, 6 noiembrie?');
    final stage = Question(sat, Kind.stage, 'Stagiu');
    expect(stage.text(sat), 'Ai fost azi la „Stagiu”?');
    expect(stage.text(mon), 'Ai fost la „Stagiu” sâmbătă, 7 noiembrie?');
  });

  test('stage on a training day produces one question', () {
    final stage = Entry(fri, Kind.stage, null, 'Stagiu');
    final questions = Schedule.pending([answered(wed), stage], start, fri, program);
    expect(questions.single.title, 'Stagiu');
  });

  test('not held counts as answered but not in stats', () {
    final entries = [
      answered(wed),
      Entry(fri, Kind.training, Status.notHeld, null),
      Entry(mon, Kind.training, Status.absent, null),
    ];
    expect(pendingDays(entries, mon), isEmpty);
    final stats = Schedule.stats(entries, start, mon, program);
    expect(stats.present, 1);
    expect(stats.absent, 1);
    expect(stats.percent, 50);
    // Friday was not held, so only Wednesday and Monday are sessions.
    expect(stats.scheduled, 2);
  });

  test('month counts every session including future ones', () {
    // September 2026 has 13 Mondays, Wednesdays and Fridays; only the first week is answered.
    const sep = YearMonth(2026, 9);
    final entries = [
      Entry(sep.atDay(2), Kind.training, Status.present, null),
      Entry(sep.atDay(4), Kind.training, Status.absent, null),
    ];
    final stats = Schedule.monthStats(entries, sep, program);
    expect(stats.scheduled, 13);
    expect(stats.present, 1);
    expect(stats.percent, 50);
  });

  test('stage on a rest day counts and not held does not', () {
    const feb = YearMonth(2026, 2); // 12 Mondays, Wednesdays and Fridays
    final entries = [
      Entry(feb.atDay(2), Kind.training, Status.present, null),
      Entry(feb.atDay(14), Kind.stage, Status.present, 'Stagiu'), // Saturday
      Entry(feb.atDay(27), Kind.training, Status.notHeld, null), // Friday
    ];
    expect(Schedule.monthStats(entries, feb, program).scheduled, 12);
  });

  test('days before the first recorded day are not counted', () {
    final entries = [Entry(LocalDate(2026, 2, 2), Kind.training, Status.present, null)];
    expect(Schedule.monthStats(entries, const YearMonth(2026, 1), program).scheduled, 0);
    // Mondays, Wednesdays and Fridays from 2 February to 31 December 2026.
    expect(Schedule.yearStats(entries, 2026, program).scheduled, 143);
  });

  test('Romanian count wording', () {
    expect(trainingCount(1), '1 antrenament');
    expect(trainingCount(13), '13 antrenamente');
    expect(trainingCount(20), '20 de antrenamente');
    expect(trainingCount(101), '101 antrenamente');
    expect(trainingCount(120), '120 de antrenamente');
  });

  test('next training skips rest days', () {
    expect(Schedule.nextTraining([], fri, program), mon);
    expect(Schedule.nextTraining([], wed, program), fri);
    expect(program.isTrainingDay(sat), isFalse);
  });

  test('next training skips days marked not held', () {
    final vacationMonday = Entry(mon, Kind.vacation, Status.notHeld, 'Vacanță');
    // Monday (the vacation day) is skipped, landing on Wednesday instead.
    expect(Schedule.nextTraining([vacationMonday], fri, program), mon.plusDays(2));
  });

  test('vacation days are never asked about, even later', () {
    final vacation = [
      Entry(fri, Kind.vacation, Status.notHeld, 'Vacanță'),
      Entry(mon, Kind.vacation, Status.notHeld, 'Vacanță'),
    ];
    // Other unanswered training days in the window are expected to stay pending; only the
    // vacation days themselves must never show up, whether checked right away or much later.
    expect(pendingDays(vacation, mon).where((d) => d == fri || d == mon), isEmpty);
    expect(pendingDays(vacation, mon.plusDays(14)).where((d) => d == fri || d == mon), isEmpty);
  });

  test('vacation is excluded from stats and upcoming events', () {
    const feb = YearMonth(2026, 2); // 12 Mondays, Wednesdays and Fridays
    final entries = [
      Entry(feb.atDay(2), Kind.training, Status.present, null),
      Entry(feb.atDay(4), Kind.vacation, Status.notHeld, 'Vacanță'),
      Entry(feb.atDay(6), Kind.vacation, Status.notHeld, 'Vacanță'),
    ];
    final stats = Schedule.monthStats(entries, feb, program);
    expect(stats.scheduled, 10); // 12 sessions minus the two vacation days
    expect(stats.present, 1);

    final upcoming = Schedule.upcomingEvents(entries, feb.atDay(1));
    expect(upcoming.where((e) => e.kind == Kind.vacation), isEmpty);
  });

  CalendarEvent event(String title, String from, String to, [LocalDate? day]) {
    final d = day ?? mon;
    return CalendarEvent(title, d.atTime(LocalTime.parse(from)), d.atTime(LocalTime.parse(to)));
  }

  test('only events overlapping the training hour conflict', () {
    final events = [
      event('Înainte', '18:00', '20:00'), // ends exactly when training starts
      event('Ședință', '19:30', '20:30'),
      event('Cină', '20:45', '22:00'),
      event('După', '21:00', '22:00'), // starts exactly when training ends
    ];
    expect(Schedule.conflicts(events, mon, usual).map((e) => e.title), ['Ședință', 'Cină']);
  });

  test('event covering the whole training conflicts', () {
    expect(Schedule.conflicts([event('Concert', '19:00', '23:00')], mon, usual).length, 1);
  });

  test('calendar is checked only on plain unanswered training days', () {
    expect(Schedule.checksCalendar([], mon, program), isTrue);
    expect(Schedule.checksCalendar([], sat, program), isFalse);
    expect(Schedule.checksCalendar([answered(mon)], mon, program), isFalse);
    expect(Schedule.checksCalendar([Entry(mon, Kind.vacation, Status.notHeld, 'Vacanță')], mon, program), isFalse);
    expect(Schedule.checksCalendar([Entry(mon, Kind.stage, null, 'Stagiu')], mon, program), isFalse);
  });

  test('conflict question wording', () {
    final meeting = event('Ședință', '19:30', '20:30');
    expect(Schedule.conflictQuestion([meeting], mon), 'Ai „Ședință” la 19:30. Mai mergi la antrenament azi?');
    expect(
      Schedule.conflictQuestion([meeting, meeting, meeting], mon),
      'Ai „Ședință” la 19:30 și încă 2 evenimente. Mai mergi la antrenament azi?',
    );
    final trip = CalendarEvent('Deplasare', sun.atTime(const LocalTime(10, 0)), mon.atTime(const LocalTime(23, 0)));
    expect(Schedule.conflictQuestion([trip], mon), 'Ai „Deplasare”. Mai mergi la antrenament azi?');
  });

  group('a changed program', () {
    const morning = Slot(LocalTime(9, 0), LocalTime(10, 30));
    const late = Slot(LocalTime(20, 0), LocalTime(22, 0));
    final tue = mon.plusDays(1);
    final changed = program.withPeriod(mon, {DateTime.tuesday: morning, DateTime.thursday: late});

    test('applies from its date and leaves the past alone', () {
      expect(changed.slotOn(fri), usual);
      expect(changed.slotOn(mon), isNull);
      expect(changed.slotOn(tue), morning);
      expect(Schedule.pending([], start, tue.plusDays(1), changed).map((q) => q.date), [wed, fri, tue]);
      expect(Schedule.nextTraining([], fri, changed), tue);
      expect(Schedule.monthStats([answered(wed)], const YearMonth(2026, 11), changed).scheduled, 8);
      expect(Schedule.stats([answered(wed)], start, sun, changed).scheduled,
          Schedule.stats([answered(wed)], start, sun, program).scheduled);
    });

    test('asks when the training ends, and at the reminder time only on days without one', () {
      const reminder = LocalTime(21, 0);
      expect(Schedule.questionTimeOn(tue, reminder, changed), const LocalTime(10, 30));
      expect(Schedule.questionTimeOn(thu.plusDays(7), reminder, changed), const LocalTime(22, 0));
      expect(Schedule.questionTimeOn(sat.plusDays(7), reminder, changed), reminder);
      final day = thu.plusDays(7);
      List<LocalDate> due(int hour) =>
          Schedule.due([], day, day.atTime(LocalTime(hour, 0)), reminder, changed).map((q) => q.date).toList();
      expect(due(21), isEmpty);
      expect(due(22), [day]);
    });

    test('the calendar check and the conflicts follow the hours of the day', () {
      expect(Schedule.conflictCheckTime(morning), const LocalTime(8, 0));
      expect(Schedule.conflictCheckTime(const Slot(LocalTime(0, 30), LocalTime(2, 0))), const LocalTime(0, 0));
      final events = [event('Dimineața', '10:00', '11:00', tue), event('Seara', '20:00', '21:00', tue)];
      expect(Schedule.conflicts(events, tue, morning).map((e) => e.title), ['Dimineața']);
      expect(Schedule.checksCalendar([], mon, changed), isFalse);
      expect(Schedule.checksCalendar([], tue, changed), isTrue);
    });

    test('the same date replaces the period, and going back removes it', () {
      final again = changed.withPeriod(mon, {DateTime.saturday: morning});
      expect(again.periods.length, 2);
      expect(again.slotOn(sat.plusDays(7)), morning);
      expect(again.withPeriod(mon, program.periods.first.days), program);
      expect(program.withPeriod(mon, program.periods.first.days), program);
      expect(changed.without(mon), program);
    });

    test('a later period stays when an earlier one is added', () {
      final both = changed.withPeriod(wed, {DateTime.sunday: morning});
      expect(both.periods.map((p) => p.from), [null, wed, mon]);
      expect(both.slotOn(sun), morning);
      expect(both.slotOn(tue), morning);
    });

    test('is described by hours', () {
      expect(program.periods.first.describe(), 'L, Mi, V 20:00–21:00');
      expect(changed.periods.last.describe(), 'Ma 09:00–10:30\nJ 20:00–22:00');
    });

    test('a period without days or with reversed hours is refused', () {
      // Only the first period needs days; a later one without any is a pause.
      expect(() => Program([const Period(null, {})]), throwsFormatException);
      expect(program.withPeriod(mon, {}).isPaused, isTrue);
      expect(() => program.withPeriod(mon, {1: const Slot(LocalTime(21, 0), LocalTime(21, 0))}), throwsFormatException);
      expect(() => LocalTime.parse('24:00'), throwsFormatException);
    });
  });

  group('several sports', () {
    test('a question and a clash name the sport', () {
      expect(Question(fri, Kind.training, null).text(fri, sport: 'Judo'), 'Ai fost azi la Judo?');
      expect(Question(fri, Kind.training, null).text(sat, sport: 'Judo'), 'Ai fost la Judo vineri, 6 noiembrie?');
      expect(Question(sat, Kind.stage, 'Stagiu').text(sat, sport: 'Judo'), 'Ai fost azi la „Stagiu” (Judo)?');
      expect(Schedule.conflictQuestion([event('Cină', '20:00', '21:00')], mon, sport: 'Judo'),
          'Ai „Cină” la 20:00. Mai mergi la Judo azi?');
    });

    test('an archived sport has no training and asks nothing, until resumed', () {
      final paused = program.paused(thu);
      expect(paused.isPaused, isTrue);
      expect(paused.isTrainingDay(wed), isTrue);
      expect(paused.isTrainingDay(fri), isFalse);
      expect(Schedule.nextTraining([], wed, paused), isNull);
      expect(Schedule.nextTraining([], mon.plusDays(30), paused), isNull);
      expect(paused.periods.last.describe(), 'Pauză');

      final activity = Activity(id: 1, name: 'Aikido', trackingStart: start, program: paused);
      expect(Schedule.dueFor(activity, mon.atTime(const LocalTime(23, 0)), const LocalTime(21, 0)), isEmpty);

      final resumed = paused.resumed(mon);
      expect(resumed.isPaused, isFalse);
      expect(resumed.isTrainingDay(fri), isFalse);
      expect(resumed.slotOn(mon), usual);
      // Resumed the day it was archived: as if it never was.
      expect(paused.resumed(thu), program);
    });

    test('archiving drops what was planned after it', () {
      final later = program.withPeriod(mon, {DateTime.tuesday: usual});
      final paused = later.paused(thu);
      expect(paused.periods.map((p) => p.from), [null, thu]);
    });

    test('a sport added later is not counted before the day it was added', () {
      final added = mon.plusDays(21); // 30 November: one session left in the month
      expect(Schedule.monthStats([], const YearMonth(2026, 11), program, since: added).scheduled, 1);
      expect(Schedule.monthStats([], const YearMonth(2026, 10), program, since: added).scheduled, 0);
    });
  });

  // Extra checks for the Dart-only date helpers that replace java.time.
  test('dates cross month and year ends and parse strictly', () {
    expect(LocalDate(2026, 12, 31).plusDays(1), LocalDate(2027, 1, 1));
    expect(const YearMonth(2028, 2).atEndOfMonth(), LocalDate(2028, 2, 29));
    expect(LocalDate.parse('2026-11-03'), start);
    expect(start.toString(), '2026-11-03');
    expect(() => LocalDate.parse('nope'), throwsFormatException);
    expect(() => LocalDate.parse('2026-02-30'), throwsFormatException);
    // A daylight saving change (last Sunday of October in Romania) doesn't skip or repeat a day.
    expect(LocalDate(2026, 10, 25).plusDays(1), LocalDate(2026, 10, 26));
  });

  test('month formatting is capitalized Romanian', () {
    expect(formatMonth(LocalDate(2026, 11, 9)), 'Noiembrie 2026');
    expect(formatMonthName(LocalDate(2026, 3, 1)), 'Martie');
    expect(formatDay(LocalDate(2026, 12, 7)), 'luni, 7 decembrie');
  });

  test('the other end of a session follows from its length and stays within the day', () {
    expect(Slot.starting(const LocalTime(20, 0), 90), const Slot(LocalTime(20, 0), LocalTime(21, 30)));
    expect(Slot.starting(const LocalTime(23, 30), 60), const Slot(LocalTime(23, 30), LocalTime(23, 59)));
    expect(Slot.starting(const LocalTime(23, 59), 60), const Slot(LocalTime(23, 58), LocalTime(23, 59)));
    expect(Slot.ending(const LocalTime(17, 0), 60), const Slot(LocalTime(16, 0), LocalTime(17, 0)));
    expect(Slot.ending(const LocalTime(0, 30), 60), const Slot(LocalTime(0, 0), LocalTime(0, 30)));
    expect(Slot.ending(const LocalTime(0, 0), 60), const Slot(LocalTime(0, 0), LocalTime(1, 0)));
  });

  test('trainings that run into each other are one tangle, back to back ones are not', () {
    Activity sport(int id, int hour, int minute) => Activity(
          id: id,
          name: 'S$id',
          trackingStart: LocalDate(2026, 11, 2),
          program: Program([
            Period(null, {1: Slot.starting(LocalTime(hour, minute), 60)}),
          ]),
        );
    final monday = LocalDate(2026, 11, 9);
    final sports = [sport(1, 20, 0), sport(2, 20, 30), sport(3, 21, 30), sport(4, 9, 0)];
    expect(Schedule.overlaps(sports, monday).map((g) => [for (final a in g) a.id]), [
      [1, 2],
    ]);
    expect(Schedule.overlapQuestion(Schedule.overlaps(sports, monday).single, monday),
        'Azi S1 (20:00) și S2 (20:30) se suprapun. La care mergi?');
    expect(Schedule.openOverlaps(sports, DateTime(2026, 11, 9, 19, 59)), hasLength(1));
    expect(Schedule.openOverlaps(sports, DateTime(2026, 11, 9, 20)), isEmpty);
    expect(Schedule.overlaps(sports, LocalDate(2026, 11, 10)), isEmpty);
  });
}
