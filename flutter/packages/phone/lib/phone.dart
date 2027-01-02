import 'package:flutter/services.dart';

/// A timed event from the phone's calendars.
class PhoneEvent {
  final String? title;
  final DateTime start;
  final DateTime end;

  const PhoneEvent(this.title, this.start, this.end);
}

/// Calls into the native code of this plugin. The calendar works on Android and iOS; the backup
/// file and alarm methods only on Android.
class Phone {
  static const _channel = MethodChannel('phone');

  const Phone();

  Future<bool> hasCalendarPermission() async => await _channel.invokeMethod<bool>('hasCalendarPermission') ?? false;

  /// Asks the user, if needed. Only works while the app is on screen.
  Future<bool> requestCalendarPermission() async =>
      await _channel.invokeMethod<bool>('requestCalendarPermission') ?? false;

  /// Timed events between [from] and [to]; all-day, cancelled and declined events are left out.
  /// Empty without permission.
  Future<List<PhoneEvent>> calendarEvents(DateTime from, DateTime to) async {
    final rows = await _channel.invokeListMethod<Map<Object?, Object?>>('calendarEvents', {
      'from': from.millisecondsSinceEpoch,
      'to': to.millisecondsSinceEpoch,
    });
    DateTime time(Object? millis) => DateTime.fromMillisecondsSinceEpoch(millis as int);
    return [
      for (final row in rows ?? const <Map<Object?, Object?>>[])
        PhoneEvent(row['title'] as String?, time(row['start']), time(row['end'])),
    ];
  }

  /// Lets the user create a file the app may keep writing to. Null if cancelled; throws if the
  /// chosen place doesn't allow keeping access to it.
  Future<String?> createBackupFile(String name) => _channel.invokeMethod<String>('createBackupFile', {'name': name});

  /// Replaces the contents of a file from [createBackupFile].
  Future<void> writeFile(String uri, String text) => _channel.invokeMethod('writeFile', {'uri': uri, 'text': text});

  Future<void> releaseFile(String uri) => _channel.invokeMethod('releaseFile', {'uri': uri});

  /// Runs the top-level [function] of [library] around [at], also with the app closed and the
  /// phone asleep. It gets the [id] as its only argument and must end with [alarmDone]. Replaces
  /// the alarm with the same id.
  Future<void> setAlarm(int id, DateTime at, {required String library, required String function}) =>
      _channel.invokeMethod('setAlarm', {
        'id': id,
        'at': at.millisecondsSinceEpoch,
        'library': library,
        'function': function,
      });

  Future<void> cancelAlarm(int id) => _channel.invokeMethod('cancelAlarm', {'id': id});

  Future<void> alarmDone() => _channel.invokeMethod('alarmDone');
}
