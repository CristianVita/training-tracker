// What to say when an archived sport is taken up again. Never a reproach: the trainings in between are
// only an estimate (the program or the holidays may have changed), and after a long pause only its
// length is said.
import 'schedule.dart';

/// From this many whole months on, the trainings are no longer counted.
const _longPauseMonths = 6;

/// The message for resuming [activity] on [from], or null when no training was missed.
String? welcomeBack(Activity activity, LocalDate from) {
  if (!activity.archived) return null;
  LocalDate? last;
  for (final e in activity.entries) {
    if (e.status == Status.present && e.date.isBefore(from)) last = e.date;
  }
  // Without any training attended, the pause itself is all there is to measure.
  final since = last ?? activity.program.periods.last.from!;

  var months = (from.year - since.year) * 12 + from.month - since.month;
  if (from.day < since.day) months--;
  if (months >= _longPauseMonths) {
    final years = months ~/ 12;
    final length = years == 0 ? _count(months, 'o lună', 'luni') : _count(years, 'un an', 'ani');
    return 'Bine ai revenit după $length!';
  }

  final days = activity.program.lastDays;
  var missed = 0;
  for (var day = since.plusDays(1); day.isBefore(from); day = day.plusDays(1)) {
    if (days.containsKey(day.weekday) && activity.entryOn(day)?.status != Status.notHeld) missed++;
  }
  if (missed == 0) return null;

  final count = missed == 1
      ? 'De atunci a fost un antrenament.'
      : 'De atunci au fost ~${_count(missed, '', 'antrenamente')}.';
  if (last == null) return 'Bine ai revenit! $count';
  final date = '${formatDay(last)}${last.year == from.year ? '' : ' ${last.year}'}';
  return 'Bine ai revenit! Ultimul tău antrenament a fost $date. $count';
}

/// Romanian puts "de" before the noun from 20 on: "19 ani", "20 de ani", "101 ani".
String _count(int n, String one, String many) {
  if (n == 1) return one;
  final rest = n % 100;
  return n >= 20 && (rest == 0 || rest >= 20) ? '$n de $many' : '$n $many';
}
