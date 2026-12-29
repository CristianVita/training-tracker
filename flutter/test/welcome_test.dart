import 'package:antrenamente/domain/schedule.dart';
import 'package:antrenamente/domain/welcome.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Monday, Wednesday and Friday, paused from Saturday 7 November 2026.
  Activity paused(List<Entry> entries) => Activity(
        id: 1,
        name: 'Aikido',
        trackingStart: LocalDate(2026, 11, 2),
        program: Program.standard.paused(LocalDate(2026, 11, 7)),
        entries: entries,
      );
  Entry day(int d, Status status) => Entry(LocalDate(2026, 11, d), Kind.training, status, null);
  final attended = [day(4, Status.present), day(6, Status.absent)];

  test('a short pause counts the trainings since the last one attended', () {
    expect(
      welcomeBack(paused(attended), LocalDate(2026, 11, 16)),
      'Bine ai revenit! Ultimul tău antrenament a fost miercuri, 4 noiembrie. De atunci au fost ~4 antrenamente.',
    );
  });

  test('cancelled days are not counted, and the year is said once it changes', () {
    final message = welcomeBack(paused([...attended, day(9, Status.notHeld)]), LocalDate(2027, 1, 4))!;
    expect(message, contains('4 noiembrie 2026.'));
    expect(message, endsWith('~24 de antrenamente.'));
  });

  test('a long pause only says how long it was', () {
    expect(welcomeBack(paused(attended), LocalDate(2027, 5, 4)), 'Bine ai revenit după 6 luni!');
    expect(welcomeBack(paused(attended), LocalDate(2028, 1, 1)), 'Bine ai revenit după un an!');
    expect(welcomeBack(paused(attended), LocalDate(2037, 11, 4)), 'Bine ai revenit după 11 ani!');
    expect(welcomeBack(paused(attended), LocalDate(2046, 11, 4)), 'Bine ai revenit după 20 de ani!');
  });

  test('without any training attended, it counts from the pause', () {
    expect(welcomeBack(paused(const []), LocalDate(2026, 11, 11)), 'Bine ai revenit! De atunci a fost un antrenament.');
  });

  test('nothing is said when nothing was missed, or for a sport that is not archived', () {
    expect(welcomeBack(paused(attended), LocalDate(2026, 11, 6)), isNull);
    final active = Activity(id: 1, name: 'Aikido', trackingStart: LocalDate(2026, 11, 2));
    expect(welcomeBack(active, LocalDate(2027, 11, 6)), isNull);
  });
}
