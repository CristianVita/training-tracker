// The stretches in which a sport was archived. They are only ever told about, never counted against
// anyone: nothing here goes into the percentages.
import 'schedule.dart';

/// From this many whole months on, the trainings are no longer counted.
const _longPauseMonths = 6;

class Pause {
  /// The first day without training.
  final LocalDate from;

  /// The first day back; null while it lasts.
  final LocalDate? until;

  /// The days trained before it.
  final Map<int, Slot> days;

  const Pause(this.from, this.until, this.days);

  bool covers(LocalDate first, LocalDate last) =>
      !from.isAfter(last) && (until == null || until!.isAfter(first));
}

List<Pause> pausesOf(Program program) {
  final periods = program.periods;
  return [
    for (var i = 1; i < periods.length; i++)
      if (periods[i].days.isEmpty)
        Pause(periods[i].from!, i + 1 < periods.length ? periods[i + 1].from : null, periods[i - 1].days),
  ];
}

/// The length of a long pause between the two days ("8 luni", "11 ani"), or null for a short one.
String? longPause(LocalDate from, LocalDate to) {
  var months = (to.year - from.year) * 12 + to.month - from.month;
  if (to.day < from.day) months--;
  if (months < _longPauseMonths) return null;
  final years = months ~/ 12;
  return years == 0 ? countOf(months, 'o lună', 'luni') : countOf(years, 'un an', 'ani');
}

/// Romanian puts "de" before the noun from 20 on: "19 ani", "20 de ani", "101 ani".
String countOf(int n, String one, String many) {
  if (n == 1) return one;
  final rest = n % 100;
  return n >= 20 && (rest == 0 || rest >= 20) ? '$n de $many' : '$n $many';
}

/// What the calendar says under a month that falls in a pause.
List<String> pauseLabels(Activity activity, YearMonth month, LocalDate today) => [
      for (final p in pausesOf(activity.program))
        if (!p.from.isAfter(today) && p.covers(month.atDay(1), month.atEndOfMonth()))
          p.until == null
              ? 'Pauză din ${formatDate(p.from)}'
              : 'Pauză: ${formatDate(p.from)} – ${formatDate(p.until!.plusDays(-1))}',
    ];

/// The year's rows about pauses: the length of a long one, or roughly how many trainings fell in the
/// year's part of a short one.
List<String> yearPauses(Activity activity, int year, LocalDate today) {
  final first = LocalDate(year, 1, 1);
  final last = LocalDate(year, 12, 31);
  final rows = <String>[];
  for (final p in pausesOf(activity.program)) {
    if (p.from.isAfter(today) || !p.covers(first, last)) continue;
    // A pause still going on is measured up to today.
    final end = p.until != null && p.until!.isBefore(today) ? p.until! : today;
    final length = longPause(p.from, end);
    if (length != null) {
      rows.add('Pauză de $length');
      continue;
    }
    var missed = 0;
    for (var day = p.from.isBefore(first) ? first : p.from;
        day.isBefore(end) && !day.isAfter(last);
        day = day.plusDays(1)) {
      final status = activity.entryOn(day)?.status;
      if (p.days.containsKey(day.weekday) && status == null) missed++;
    }
    if (missed > 0) rows.add('În pauză: ~${countOf(missed, 'un antrenament', 'antrenamente')}');
  }
  return rows;
}
