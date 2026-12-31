/// A calendar day with no time or time zone, like java.time.LocalDate.
///
/// Arithmetic goes through UTC so that adding days never trips over daylight saving changes.
class LocalDate implements Comparable<LocalDate> {
  final int year;
  final int month;
  final int day;

  const LocalDate._(this.year, this.month, this.day);

  factory LocalDate(int year, int month, int day) {
    final d = DateTime.utc(year, month, day);
    return LocalDate._(d.year, d.month, d.day);
  }

  factory LocalDate.fromDateTime(DateTime t) => LocalDate(t.year, t.month, t.day);

  /// Parses `yyyy-MM-dd`, the format used in backups and in the database. Throws on anything else.
  factory LocalDate.parse(String text) {
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text);
    if (match == null) throw FormatException('Not a date: $text');
    final year = int.parse(match[1]!);
    final month = int.parse(match[2]!);
    final day = int.parse(match[3]!);
    final date = LocalDate(year, month, day);
    if (date.year != year || date.month != month || date.day != day) {
      throw FormatException('Not a date: $text');
    }
    return date;
  }

  DateTime get _utc => DateTime.utc(year, month, day);

  /// 1 = Monday … 7 = Sunday, as in [DateTime.weekday].
  int get weekday => _utc.weekday;

  LocalDate plusDays(int days) => LocalDate(year, month, day + days);

  bool isBefore(LocalDate other) => compareTo(other) < 0;
  bool isAfter(LocalDate other) => compareTo(other) > 0;

  /// A local [DateTime] on this day at [time].
  DateTime atTime(LocalTime time) => DateTime(year, month, day, time.hour, time.minute);

  @override
  int compareTo(LocalDate other) =>
      year != other.year ? year - other.year : month != other.month ? month - other.month : day - other.day;

  @override
  bool operator ==(Object other) =>
      other is LocalDate && other.year == year && other.month == month && other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);

  /// `yyyy-MM-dd`.
  @override
  String toString() =>
      '${year.toString().padLeft(4, '0')}-${_two(month)}-${_two(day)}';
}

/// A time of day, like java.time.LocalTime (minute precision is all the app needs).
class LocalTime implements Comparable<LocalTime> {
  final int hour;
  final int minute;

  const LocalTime(this.hour, this.minute);

  factory LocalTime.fromDateTime(DateTime t) => LocalTime(t.hour, t.minute);

  /// Parses `HH:mm`.
  factory LocalTime.parse(String text) {
    final match = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$').firstMatch(text);
    if (match == null) throw FormatException('Not a time: $text');
    return LocalTime(int.parse(match[1]!), int.parse(match[2]!));
  }

  int get _minutes => hour * 60 + minute;

  LocalTime minusHours(int hours) {
    final m = (_minutes - hours * 60) % (24 * 60);
    return LocalTime(m ~/ 60, m % 60);
  }

  bool isBefore(LocalTime other) => _minutes < other._minutes;

  @override
  int compareTo(LocalTime other) => _minutes - other._minutes;

  @override
  bool operator ==(Object other) => other is LocalTime && other._minutes == _minutes;

  @override
  int get hashCode => _minutes;

  /// `HH:mm`.
  @override
  String toString() => '${_two(hour)}:${_two(minute)}';
}

/// The first and last day of a month.
class YearMonth {
  final int year;
  final int month;

  const YearMonth(this.year, this.month);

  LocalDate atDay(int day) => LocalDate(year, month, day);
  LocalDate atEndOfMonth() => LocalDate(year, month + 1, 0);
}

String _two(int n) => n.toString().padLeft(2, '0');

const _weekdays = ['luni', 'marți', 'miercuri', 'joi', 'vineri', 'sâmbătă', 'duminică'];
const _months = [
  'ianuarie', 'februarie', 'martie', 'aprilie', 'mai', 'iunie',
  'iulie', 'august', 'septembrie', 'octombrie', 'noiembrie', 'decembrie',
];

const _shortWeekdays = ['L', 'Ma', 'Mi', 'J', 'V', 'S', 'D'];

/// "Mi" for 3, as in [DateTime.weekday].
String shortWeekday(int weekday) => _shortWeekdays[weekday - 1];

/// "Miercuri".
String weekdayName(int weekday) => _capitalize(_weekdays[weekday - 1]);

String _capitalize(String s) => s[0].toUpperCase() + s.substring(1);

/// "vineri, 6 noiembrie".
String formatDay(LocalDate date) => '${_weekdays[date.weekday - 1]}, ${date.day} ${_months[date.month - 1]}';

/// "6 noiembrie 2026".
String formatDate(LocalDate date) => '${date.day} ${_months[date.month - 1]} ${date.year}';

/// "Noiembrie 2026".
String formatMonth(LocalDate date) => '${formatMonthName(date)} ${date.year}';

/// "Noiembrie".
String formatMonthName(LocalDate date) => _capitalize(_months[date.month - 1]);

/// "19:30".
String formatTime(DateTime t) => LocalTime.fromDateTime(t).toString();
