import 'package:antrenamente/domain/schedule.dart';
import 'package:antrenamente/reminder/planning.dart';
import 'package:flutter_test/flutter_test.dart';

// 2026-11-02 is a Monday.
final monday = LocalDate(2026, 11, 2);
const time = LocalTime(21, 0);
const program = Program.standard;

Activity sport(int id, String name, Program program, {List<Entry> entries = const [], LocalDate? from}) =>
    Activity(id: id, name: name, trackingStart: from ?? monday, program: program, entries: entries);

List<Activity> aikido([Program of = program, List<Entry> entries = const []]) =>
    [sport(1, 'Aikido', of, entries: entries)];

/// Mornings of Monday and Tuesday.
final judo = Program([
  const Period(null, {
    DateTime.monday: Slot(LocalTime(7, 0), LocalTime(8, 0)),
    DateTime.tuesday: Slot(LocalTime(7, 0), LocalTime(8, 0)),
  }),
]);

Entry present(LocalDate date) => Entry(date, Kind.training, Status.present, null);

void main() {
  test('a training day is asked about when the training ends, older days at the reminder time', () {
    const late = LocalTime(22, 0);
    expect(nextQuestionTime(DateTime(2026, 11, 2, 20, 59), late, aikido()), DateTime(2026, 11, 2, 21));
    expect(nextQuestionTime(DateTime(2026, 11, 2, 21), late, aikido()), DateTime(2026, 11, 2, 22));
    expect(nextQuestionTime(DateTime(2026, 11, 2, 22), late, aikido()), DateTime(2026, 11, 3, 22));
  });

  test('every sport has its own question moment', () {
    final both = [...aikido(), sport(2, 'Judo', judo)];
    expect(nextQuestionTime(DateTime(2026, 11, 2, 6), time, both), DateTime(2026, 11, 2, 8));
    expect(nextQuestionTime(DateTime(2026, 11, 2, 8), time, both), DateTime(2026, 11, 2, 21));
    expect(lastQuestionTime(DateTime(2026, 11, 2, 20), time, both), DateTime(2026, 11, 2, 8));
    expect(lastQuestionTime(DateTime(2026, 11, 2, 7), time, both), DateTime(2026, 11, 1, 21));
  });

  test('an archived sport has no moments, checks or planned questions', () {
    final archived = [...aikido(), sport(2, 'Judo', judo.paused(monday))];
    expect(nextQuestionTime(DateTime(2026, 11, 2, 6), time, archived), DateTime(2026, 11, 2, 21));
    expect(nextConflictCheck(DateTime(2026, 11, 2, 5), archived), DateTime(2026, 11, 2, 19));
    expect(plannedQuestions(archived, DateTime(2026, 11, 2, 6), time, days: 3).map((p) => p.activity).toSet(), {1});
    expect(sportName(archived.first, archived), isNull);
  });

  test('the calendar is checked on training days only, for whichever sport is first', () {
    expect(nextConflictCheck(DateTime(2026, 11, 2, 12), aikido()), DateTime(2026, 11, 2, 19));
    expect(nextConflictCheck(DateTime(2026, 11, 2, 19), aikido()), DateTime(2026, 11, 4, 19));
    final both = [...aikido(), sport(2, 'Judo', judo)];
    expect(nextConflictCheck(DateTime(2026, 11, 2, 19), both), DateTime(2026, 11, 3, 6));
  });

  test('planned questions ask for the oldest open day, as each day would see it', () {
    final planned = plannedQuestions(aikido(), DateTime(2026, 11, 2, 10), time, days: 3);
    expect(planned.map((p) => p.at.day), [2, 3, 4]);
    expect(planned.map((p) => p.date), [monday, monday, monday]);
    expect(planned.first.text, 'Ai fost azi la antrenament?');
    expect(planned[1].text, 'Ai fost la antrenament luni, 2 noiembrie?');
  });

  test('two sports are planned separately, each by name and at its hour', () {
    final both = [...aikido(), sport(2, 'Judo', judo)];
    final planned = plannedQuestions(both, DateTime(2026, 11, 2, 6), time, days: 1);
    expect(planned.map((p) => (p.activity, p.at.hour, p.text)), [
      (2, 8, 'Ai fost azi la Judo?'),
      (1, 21, 'Ai fost azi la Aikido?'),
    ]);
  });

  test('no question is planned for a day with nothing left to ask', () {
    final planned = plannedQuestions(aikido(program, [present(monday)]), DateTime(2026, 11, 2, 10), time, days: 3);
    expect(planned.map((p) => p.at.day), [4]);
  });

  test('notifications follow the days and hours of a changed program', () {
    const late = Slot(LocalTime(20, 30), LocalTime(22, 15));
    final changed = program.withPeriod(monday.plusDays(1), {DateTime.tuesday: late});
    final tuesday = monday.plusDays(1);
    final sports = [sport(1, 'Aikido', changed, from: tuesday)];
    expect(nextQuestionTime(DateTime(2026, 11, 3, 21, 30), time, sports), DateTime(2026, 11, 3, 22, 15));
    expect(nextConflictCheck(DateTime(2026, 11, 2, 19), sports), DateTime(2026, 11, 3, 19, 30));
    expect(plannedCheckDays(sports.single, DateTime(2026, 11, 2, 19), days: 9), [tuesday, tuesday.plusDays(7)]);
    final planned = plannedQuestions(sports, DateTime(2026, 11, 3, 10), time, days: 2);
    expect(planned.map((p) => p.at), [DateTime(2026, 11, 3, 22, 15), DateTime(2026, 11, 4, 21)]);
  });

  group('a notification rings only with news', () {
    final wednesday = monday.plusDays(2);
    bool news(Activity a, DateTime? since, DateTime now) => newsSince(a, since, now, const LocalTime(22, 0));

    test('when the training ends', () {
      final open = sport(1, 'Aikido', program);
      final since = monday.atTime(const LocalTime(12, 0));
      expect(news(open, since, monday.atTime(const LocalTime(20, 59))), isFalse);
      expect(news(open, since, monday.atTime(const LocalTime(21, 0))), isTrue);
      // Asked then; the reminder time of the same day adds nothing.
      expect(news(open, monday.atTime(const LocalTime(21, 0)), monday.atTime(const LocalTime(22, 0))), isFalse);
      expect(news(open, null, monday.atTime(const LocalTime(10, 0))), isTrue);
    });

    test('at the reminder time, while older days are open', () {
      final open = sport(1, 'Aikido', program);
      final since = monday.atTime(const LocalTime(22, 0));
      expect(news(open, since, monday.plusDays(1).atTime(const LocalTime(21, 59))), isFalse);
      expect(news(open, since, monday.plusDays(1).atTime(const LocalTime(22, 0))), isTrue);
      final answered = sport(1, 'Aikido', program, entries: [present(monday)]);
      expect(news(answered, since, monday.plusDays(1).atTime(const LocalTime(22, 0))), isFalse);
    });

    test('not for one sport because another one ended', () {
      final open = sport(1, 'Aikido', program);
      final morning = wednesday.atTime(const LocalTime(7, 0));
      expect(news(open, morning, wednesday.atTime(const LocalTime(8, 0))), isFalse);
    });
  });

  group('every training day gets its notification', () {
    // Late hours, a training ending at the last minute, a morning one, then another week altogether.
    final changing = program
        .withPeriod(LocalDate(2026, 11, 9), {
          DateTime.tuesday: const Slot(LocalTime(22, 0), LocalTime(23, 59)),
          DateTime.saturday: const Slot(LocalTime(7, 0), LocalTime(8, 0)),
        })
        .withPeriod(LocalDate(2026, 11, 23), {
          DateTime.monday: const Slot(LocalTime(0, 30), LocalTime(1, 30)),
          DateTime.sunday: const Slot(LocalTime(20, 0), LocalTime(22, 30)),
        });
    final end = LocalDate(2026, 12, 14);
    final sports = [sport(1, 'Aikido', changing), sport(2, 'Judo', judo)];
    Set<(int, LocalDate)> trainings(LocalDate until) => {
          for (final a in sports)
            for (var day = monday; day.isBefore(until); day = day.plusDays(1))
              if (a.program.isTrainingDay(day)) (a.id, day),
        };

    // Android: each alarm arms the next one from the moment it actually rang.
    Set<(int, LocalDate)> askedByTheAlarms(Duration delay) {
      final asked = <(int, LocalDate)>{};
      final answers = {for (final a in sports) a.id: <Entry>[]};
      List<Activity> current() => [for (final a in sports) sport(a.id, a.name, a.program, entries: answers[a.id]!)];
      var now = monday.atTime(const LocalTime(0, 0));
      while (true) {
        final rang = nextQuestionTime(now, time, current()).add(delay);
        if (!LocalDate.fromDateTime(rang).isBefore(end.plusDays(1))) return asked;
        for (final a in current()) {
          for (final question in Schedule.dueFor(a, rang, time)) {
            asked.add((a.id, question.date));
            answers[a.id]!.add(present(question.date));
          }
        }
        now = rang;
      }
    }

    test('on Android, with the alarm on time or up to an hour late', () {
      for (final delay in [Duration.zero, const Duration(minutes: 30), const Duration(hours: 1)]) {
        expect(askedByTheAlarms(delay).containsAll(trainings(end)), isTrue, reason: '$delay');
      }
    });

    test('on iOS, planned ahead: one each day and sport, even with older days open', () {
      final now = DateTime(2026, 11, 2, 5);
      final planned = plannedQuestions(sports, now, time);
      final days = {for (final p in planned) (p.activity, LocalDate.fromDateTime(p.at))};
      expect(days.containsAll(trainings(monday.plusDays(30))), isTrue);
      expect(planned.length, 60);
      for (final p in planned) {
        final day = LocalDate.fromDateTime(p.at);
        final of = sports.firstWhere((a) => a.id == p.activity);
        expect(p.at, day.atTime(Schedule.questionTimeOn(day, time, of.program)));
      }
    });

    test('a moment that passed without a notification is noticed', () {
      final day = LocalDate(2026, 11, 10);
      final one = [sport(1, 'Aikido', changing)];
      bool missed(DateTime now, DateTime? askedAt) => missedQuestion(now, time, one, askedAt);
      final evening = day.plusDays(-1).atTime(const LocalTime(21, 0));
      expect(missed(day.atTime(const LocalTime(20, 0)), evening), isFalse);
      expect(missed(day.atTime(const LocalTime(21, 0)), evening), isTrue);
      expect(missed(day.atTime(const LocalTime(23, 59)), day.atTime(const LocalTime(21, 0))), isTrue);
      // Opened just after midnight, before the late alarm rang.
      expect(missed(day.plusDays(1).atTime(const LocalTime(0, 10)), day.atTime(const LocalTime(21, 0))), isTrue);
      expect(missed(day.plusDays(1).atTime(const LocalTime(0, 10)), day.atTime(const LocalTime(23, 59))), isFalse);
      expect(missed(day.atTime(const LocalTime(12, 0)), null), isTrue);
    });
  });

  test('calendar checks skip recorded days and checks already past', () {
    final vacation = [Entry(LocalDate(2026, 11, 4), Kind.vacation, Status.notHeld, 'Vacanță')];
    expect(plannedCheckDays(aikido(program, vacation).single, DateTime(2026, 11, 2, 19, 30), days: 5),
        [LocalDate(2026, 11, 6)]);
  });

  test('the first sport keeps its notification ids, and payloads say the sport', () {
    expect([questionId(1), conflictId(1), questionId(2), conflictId(2)], [1, 2, 1002, 100002]);
    for (final sport in [1, 2, 57]) {
      expect(questionActivity(questionId(sport)), sport);
      expect(conflictActivity(conflictId(sport)), sport);
      expect(questionActivity(conflictId(sport)), isNull);
      expect(conflictActivity(questionId(sport)), isNull);
    }
    expect(parsePayload(payloadFor(3, monday)), (3, monday));
    expect(parsePayload('2026-11-02'), (1, monday));
  });
}
