import 'package:antrenamente/domain/pauses.dart';
import 'package:antrenamente/domain/schedule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Monday, Wednesday and Friday, paused from Saturday 7 November 2026.
  final program = Program.standard.paused(LocalDate(2026, 11, 7));
  Activity activity(Program program, [List<Entry> entries = const []]) => Activity(
        id: 1,
        name: 'Aikido',
        trackingStart: LocalDate(2026, 11, 2),
        program: program,
        entries: entries,
      );
  const november = YearMonth(2026, 11);

  test('a month in a pause is labelled, with its ends', () {
    final today = LocalDate(2026, 12, 1);
    expect(pauseLabels(activity(program), november, today), ['Pauză din 7 noiembrie 2026']);
    expect(pauseLabels(activity(program), const YearMonth(2026, 10), today), isEmpty);
    final resumed = activity(program.resumed(LocalDate(2026, 11, 16)));
    expect(pauseLabels(resumed, november, today), ['Pauză: 7 noiembrie 2026 – 15 noiembrie 2026']);
    expect(pauseLabels(resumed, const YearMonth(2026, 12), today), isEmpty);
  });

  test('a short pause says roughly how many trainings fell in it, without the recorded days', () {
    final resumed = program.resumed(LocalDate(2026, 11, 16));
    expect(yearPauses(activity(resumed), 2026, LocalDate(2026, 12, 1)), ['În pauză: ~3 antrenamente']);
    final cancelled = Entry(LocalDate(2026, 11, 9), Kind.training, Status.notHeld, null);
    expect(yearPauses(activity(resumed, [cancelled]), 2026, LocalDate(2026, 12, 1)), ['În pauză: ~2 antrenamente']);
    // Still going on: only the days before today.
    expect(yearPauses(activity(program), 2026, LocalDate(2026, 11, 10)), ['În pauză: ~un antrenament']);
    expect(yearPauses(activity(program), 2026, LocalDate(2026, 11, 7)), isEmpty);
  });

  test('a long pause only says how long, in every year it covers', () {
    final back = activity(program.resumed(LocalDate(2037, 11, 9)));
    final today = LocalDate(2038, 1, 1);
    for (final year in [2026, 2031, 2037]) {
      expect(yearPauses(back, year, today), ['Pauză de 11 ani']);
    }
    expect(yearPauses(back, 2038, today), isEmpty);
    expect(yearPauses(back, 2025, today), isEmpty);
  });
}
