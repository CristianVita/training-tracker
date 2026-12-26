// The training program: which weekdays have training, and when. It changes over time, so it is a list
// of periods, each with the date it applies from; a change never rewrites what came before it.
//
// Each activity (sport) has its own. A later period with no days is a pause: an archived activity.
import 'dates.dart';

/// The hours of one training day.
class Slot {
  final LocalTime start;
  final LocalTime end;

  const Slot(this.start, this.end);

  static const _lastMinute = 24 * 60 - 1;

  static LocalTime _time(int minutes) => LocalTime(minutes ~/ 60, minutes % 60);

  /// [minutes] of training from [start], cut short at midnight.
  factory Slot.starting(LocalTime start, int minutes) {
    final from = (start.hour * 60 + start.minute).clamp(0, _lastMinute - 1);
    return Slot(_time(from), _time((from + minutes).clamp(from + 1, _lastMinute)));
  }

  /// [minutes] of training up to [end], cut short at midnight.
  factory Slot.ending(LocalTime end, int minutes) {
    final to = end.hour * 60 + end.minute;
    if (to == 0) return Slot.starting(end, minutes);
    return Slot(_time((to - minutes).clamp(0, to - 1)), end);
  }

  bool overlaps(Slot other) => start.isBefore(other.end) && other.start.isBefore(end);

  int get minutes => end.hour * 60 + end.minute - (start.hour * 60 + start.minute);

  /// Training doesn't run past midnight.
  bool get isValid => start.isBefore(end);

  @override
  bool operator ==(Object other) => other is Slot && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => '$start–$end';
}

class Period {
  /// The first day it applies to; null for the first period, which covers everything before the rest.
  final LocalDate? from;

  /// By weekday, 1 = Monday … 7 = Sunday. Empty only in a pause, never in the first period.
  final Map<int, Slot> days;

  const Period(this.from, this.days);

  bool sameDays(Period other) =>
      other.days.length == days.length && days.entries.every((e) => other.days[e.key] == e.value);

  /// "L, Mi, V 20:00–21:00", one line for each set of hours.
  String describe() {
    if (days.isEmpty) return 'Pauză';
    final byHours = <Slot, List<int>>{};
    for (final day in days.keys.toList()..sort()) {
      byHours.putIfAbsent(days[day]!, () => []).add(day);
    }
    return [
      for (final MapEntry(:key, :value) in byHours.entries) '${value.map(shortWeekday).join(', ')} $key',
    ].join('\n');
  }

  @override
  bool operator ==(Object other) => other is Period && other.from == from && sameDays(other);

  @override
  int get hashCode =>
      Object.hash(from, Object.hashAllUnordered([for (final e in days.entries) Object.hash(e.key, e.value)]));

  @override
  String toString() => 'Period($from, $days)';
}

class Program {
  static const _usual = Slot(LocalTime(20, 0), LocalTime(21, 0));

  /// Monday, Wednesday and Friday, 20:00–21:00.
  static const standard = Program._([
    Period(null, {DateTime.monday: _usual, DateTime.wednesday: _usual, DateTime.friday: _usual}),
  ]);

  /// Oldest first; only the first has no date.
  final List<Period> periods;

  const Program._(this.periods);

  /// Throws if the periods don't make a usable program.
  factory Program(List<Period> periods) {
    final sorted = [...periods]..sort((a, b) {
        if (a.from == null) return b.from == null ? 0 : -1;
        return b.from == null ? 1 : a.from!.compareTo(b.from!);
      });
    if (sorted.isEmpty || sorted.first.from != null) {
      throw const FormatException('Program has no first period');
    }
    if (sorted.skip(1).any((p) => p.from == null) || sorted.map((p) => p.from).toSet().length != sorted.length) {
      throw const FormatException('Program has two periods for the same date');
    }
    for (final period in sorted) {
      if ((period.from == null && period.days.isEmpty) ||
          period.days.entries.any((e) => e.key < DateTime.monday || e.key > DateTime.sunday || !e.value.isValid)) {
        throw const FormatException('Program has an invalid period');
      }
    }
    return Program._(List.unmodifiable(sorted));
  }

  Period periodOn(LocalDate date) =>
      periods.lastWhere((p) => p.from == null || !p.from!.isAfter(date), orElse: () => periods.first);

  /// The training hours on [date], or null when it isn't a training day.
  Slot? slotOn(LocalDate date) => periodOn(date).days[date.weekday];

  bool isTrainingDay(LocalDate date) => slotOn(date) != null;

  /// With [days] from [from] on, up to the next period. A period that would change nothing is left out.
  Program withPeriod(LocalDate from, Map<int, Slot> days) {
    final added = Period(from, Map.unmodifiable(days));
    final others = periods.where((p) => p.from != from).toList();
    final before = Program._(others).periodOn(from.plusDays(-1));
    return Program([...others, if (!added.sameDays(before)) added]);
  }

  /// Whether it ends in a pause.
  bool get isPaused => periods.last.days.isEmpty;

  /// No training from [today] on; anything planned after it is dropped.
  Program paused(LocalDate today) => Program([
        ...periods.where((p) => p.from == null || p.from!.isBefore(today)),
        Period(today, const {}),
      ]);

  /// The days it had before the pause, if it is in one.
  Map<int, Slot> get lastDays => periods.lastWhere((p) => p.days.isNotEmpty).days;

  /// Ends the pause on [from], with [days] or those it had before.
  Program resumed(LocalDate from, [Map<int, Slot>? days]) {
    if (!isPaused) return this;
    final kept = Program(periods.where((p) => p.from == null || p.from!.isBefore(from)).toList());
    return kept.withPeriod(from, days ?? lastDays);
  }

  /// Without the period that starts on [from]; the one before it takes over its days.
  Program without(LocalDate from) => Program(periods.where((p) => p.from != from).toList());

  @override
  bool operator ==(Object other) {
    if (other is! Program || other.periods.length != periods.length) return false;
    for (var i = 0; i < periods.length; i++) {
      if (other.periods[i] != periods[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(periods);

  @override
  String toString() => 'Program($periods)';
}
