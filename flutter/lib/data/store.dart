// Port of the Kotlin app's data/Store.kt: same stored values and rules for what each change does to
// the rows. Version 2 of the database keeps them per activity.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../domain/schedule.dart';
import 'backup.dart';

class BackupStatus {
  final String? uri;
  final DateTime? lastSuccess;
  final bool failed;

  const BackupStatus(this.uri, this.lastSuccess, this.failed);
}

/// Single store shared by the whole app. [activities] and [backupStatus] notify listeners on every
/// change, so the UI redraws as soon as an answer is saved.
///
/// Meta values are cached in memory, so the settings read synchronously; every write is async.
class Store {
  static const _keyReminderTime = 'reminder_time';
  static const _keyBackupUri = 'backup_uri';
  static const _keyBackupLast = 'backup_last';
  static const _keyBackupFailed = 'backup_failed';
  static const _keyCalendarCheck = 'calendar_check';
  static const _keyAskedAt = 'asked_at';
  static const _keyCheckedAt = 'conflict_checked_at';
  static const defaultReminderTime = LocalTime(21, 0);

  final Database _db;
  final Map<String, String> _meta;

  /// In the order they were added.
  final ValueNotifier<List<Activity>> activities;
  final ValueNotifier<BackupStatus> backupStatus;

  Store._(this._db, this._meta, List<Activity> initial)
      : activities = ValueNotifier(initial),
        backupStatus = ValueNotifier(const BackupStatus(null, null, false)) {
    backupStatus.value = _readBackupStatus();
  }

  static Future<Store>? _instance;

  /// What a new database starts from: the bundled history, or, when that is the empty template, a
  /// history that begins on [today], so nobody is asked about days before they installed the app.
  static String seed(String bundled, LocalDate today) {
    final history = BackupCodec.decode(bundled);
    final empty = history.activities.every((a) => a.entries.isEmpty);
    return empty ? BackupCodec.encode(Backup.single(today, const [])) : bundled;
  }

  /// The app's store, in `aikido.db`, filled from [seed] the first time.
  static Future<Store> get instance => _instance ??= () async {
        final path = p.join(await getDatabasesPath(), 'aikido.db');
        return open(
          path,
          loadHistory: () async =>
              seed(await rootBundle.loadString('assets/history.json'), LocalDate.fromDateTime(DateTime.now())),
        );
      }();

  /// Opens (or creates) the database at [path]. [loadHistory] gives the backup-format JSON that a
  /// new database starts from. [factory] is only for tests, which run without a device.
  static Future<Store> open(
    String path, {
    required Future<String> Function() loadHistory,
    DatabaseFactory? factory,
  }) async {
    final db = await (factory ?? databaseFactory).openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 2,
        onCreate: (db, version) async {
          await _createActivities(db);
          await _createEntries(db);
          await db.execute('CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
          await _writeBackup(db, BackupCodec.decode(await loadHistory()));
        },
        onUpgrade: (db, from, to) => _addActivities(db),
      ),
    );
    return Store._(db, await _readMeta(db), await _readActivities(db));
  }

  static Future<void> _createActivities(DatabaseExecutor db) => db.execute(
        // AUTOINCREMENT, so a new activity never gets the notifications of a deleted one.
        'CREATE TABLE activities (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, '
        'tracking_start TEXT NOT NULL, program TEXT, conflict_answered_on TEXT)',
      );

  static Future<void> _createEntries(DatabaseExecutor db) => db.execute(
        'CREATE TABLE entries (activity INTEGER NOT NULL, date TEXT NOT NULL, kind TEXT NOT NULL, '
        'status TEXT, title TEXT, PRIMARY KEY (activity, date))',
      );

  /// From version 1, which had a single history: it becomes the first activity. Runs in the
  /// transaction of the upgrade, so it happens entirely or not at all.
  static Future<void> _addActivities(DatabaseExecutor db) async {
    final meta = await _readMeta(db);
    await _createActivities(db);
    await db.insert('activities', {
      'id': 1,
      'name': Activity.defaultName,
      'tracking_start': meta['tracking_start']!,
      'program': meta['program'],
      'conflict_answered_on': meta['conflict_answered_on'],
    });
    await db.execute('ALTER TABLE entries RENAME TO entries_1');
    await _createEntries(db);
    await db.execute(
      'INSERT INTO entries (activity, date, kind, status, title) SELECT 1, date, kind, status, title FROM entries_1',
    );
    await db.execute('DROP TABLE entries_1');
    final askedOn = meta['asked_on'];
    if (askedOn != null) {
      // Only the day was kept: its question went out, whatever the hour.
      final at = LocalDate.parse(askedOn).atTime(const LocalTime(23, 59));
      await db.insert('meta', {'key': _keyAskedAt, 'value': at.toIso8601String()});
    }
    await db.delete('meta',
        where: 'key IN (?, ?, ?, ?)', whereArgs: ['tracking_start', 'program', 'conflict_answered_on', 'asked_on']);
  }

  static Future<Map<String, String>> _readMeta(DatabaseExecutor db) async => {
        for (final row in await db.query('meta')) row['key'] as String: row['value'] as String,
      };

  Future<void> close() => _db.close();

  /// Reads the database again, after another isolate (a notification button, an alarm) changed it.
  Future<void> reload() async {
    final meta = await _readMeta(_db);
    _meta
      ..clear()
      ..addAll(meta);
    await _refresh();
    backupStatus.value = _readBackupStatus();
  }

  /// Null if there is none with this [id] (anymore).
  Activity? activity(int id) {
    for (final a in activities.value) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// When the days left unanswered are asked about again, and a stage or exam on a day without training.
  LocalTime get reminderTime {
    final text = _meta[_keyReminderTime];
    return text == null ? defaultReminderTime : LocalTime.parse(text);
  }

  Future<void> setReminderTime(LocalTime value) => _setMeta(_keyReminderTime, value.toString());

  /// Whether to look for calendar events that clash with training. Off until the user turns it on.
  bool get calendarCheck => _meta[_keyCalendarCheck] == '1';

  Future<void> setCalendarCheck(bool value) => _setMeta(_keyCalendarCheck, value ? '1' : '0');

  /// Adds a sport with these training [days], asked about from [from] on. Returns its id.
  Future<int> addActivity(String name, LocalDate from, Map<int, Slot> days) async {
    final program = Program([Period(null, days)]);
    final id = await _db.insert('activities', {
      'name': name,
      'tracking_start': from.toString(),
      'program': _programText(program),
    });
    await _refresh();
    return id;
  }

  Future<void> renameActivity(int id, String name) => _updateActivity(id, {'name': name});

  Future<void> setProgram(int id, Program program) => _updateActivity(id, {'program': _programText(program)});

  /// Stops asking about a sport, keeping its history.
  Future<void> archive(int id, LocalDate today) => setProgram(id, activity(id)!.program.paused(today));

  Future<void> resume(int id, LocalDate from, [Map<int, Slot>? days]) =>
      setProgram(id, activity(id)!.program.resumed(from, days));

  /// Removes a sport and its history. There is always at least one left.
  Future<void> deleteActivity(int id) async {
    if (activities.value.length < 2) throw StateError('The only activity');
    await _db.transaction((txn) async {
      await txn.delete('entries', where: 'activity = ?', whereArgs: [id]);
      await txn.delete('activities', where: 'id = ?', whereArgs: [id]);
    });
    await _refresh();
  }

  /// The day whose question moments were last handled by a notification, and the hour. Not part of
  /// the backup.
  DateTime? get askedAt => _time(_keyAskedAt);

  Future<void> setAskedAt(DateTime value) => _setMeta(_keyAskedAt, value.toIso8601String());

  /// When the calendar was last checked for clashes. Not part of the backup.
  DateTime? get conflictCheckedAt => _time(_keyCheckedAt);

  Future<void> setConflictCheckedAt(DateTime value) => _setMeta(_keyCheckedAt, value.toIso8601String());

  DateTime? _time(String key) {
    final text = _meta[key];
    return text == null ? null : DateTime.parse(text);
  }

  /// "Merg" records nothing about the day, the usual question still comes; "Nu merg" is an absence.
  Future<void> answerConflict(int id, LocalDate date, {required bool going}) async {
    await _db.update('activities', {'conflict_answered_on': date.toString()}, where: 'id = ?', whereArgs: [id]);
    if (going) {
      await _refresh();
    } else {
      await setStatus(id, date, Status.absent);
    }
  }

  /// The answer to two overlapping trainings: nothing is recorded for [chosen], the usual question
  /// comes after it; each sport at the same hours is an absence.
  Future<void> chooseSport(int chosen, LocalDate date) async {
    final slot = activity(chosen)?.program.slotOn(date);
    if (slot == null) return;
    final others = [
      for (final group in Schedule.overlaps(activities.value, date))
        if (group.any((a) => a.id == chosen))
          for (final a in group)
            if (a.id != chosen && a.program.slotOn(date)!.overlaps(slot)) a.id,
    ];
    await answerConflict(chosen, date, going: true);
    for (final id in others) {
      await setStatus(id, date, Status.absent);
    }
  }

  /// Records or clears the answer for a day. A plain training row with no answer is removed.
  Future<void> setStatus(int id, LocalDate date, Status? status) async {
    final current = activity(id)?.entryOn(date);
    final kind = current?.kind ?? Kind.training;
    if (status == null && kind == Kind.training) {
      await _delete(_db, id, date);
    } else {
      await _insert(_db, id, Entry(date, kind, status, current?.title));
    }
    await _refresh();
  }

  /// Adds or edits a stage or exam on each day of a range, keeping answers already given.
  Future<void> putEvent(int id, LocalDate from, LocalDate to, Kind kind, String title) async {
    final current = activity(id);
    await _db.transaction((txn) async {
      for (var day = from; !day.isAfter(to); day = day.plusDays(1)) {
        await _insert(txn, id, Entry(day, kind, current?.entryOn(day)?.status, title));
      }
    });
    await _refresh();
  }

  /// Removes the event label. An answer stays only if the day is a regular training anyway.
  Future<void> removeEvent(int id, LocalDate date) async {
    final of = activity(id);
    final current = of?.entryOn(date);
    if (current == null) return;
    if (current.status != null && of!.program.isTrainingDay(date)) {
      await _insert(_db, id, Entry(date, Kind.training, current.status, null));
    } else {
      await _delete(_db, id, date);
    }
    await _refresh();
  }

  /// Marks every day in [from]..[to] as vacation for these sports: no question is ever asked about
  /// these days (not even later), and they don't count in statistics. Overwrites any existing answer
  /// or event on those days.
  Future<void> setVacation(Iterable<int> ids, LocalDate from, LocalDate to) async {
    await _db.transaction((txn) async {
      for (final id in ids) {
        for (var day = from; !day.isAfter(to); day = day.plusDays(1)) {
          await _insert(txn, id, Entry(day, Kind.vacation, Status.notHeld, 'Vacanță'));
        }
      }
    });
    await _refresh();
  }

  /// Clears the whole vacation block that [date] belongs to (every contiguous vacation day around
  /// it), so those days can be asked about normally again.
  Future<void> removeVacation(int id, LocalDate date) async {
    final of = activity(id);
    bool vacation(LocalDate day) => of?.entryOn(day)?.kind == Kind.vacation;
    if (!vacation(date)) return;
    var start = date;
    while (vacation(start.plusDays(-1))) {
      start = start.plusDays(-1);
    }
    var end = date;
    while (vacation(end.plusDays(1))) {
      end = end.plusDays(1);
    }
    await _db.transaction((txn) async {
      for (var day = start; !day.isAfter(end); day = day.plusDays(1)) {
        await _delete(txn, id, day);
      }
    });
    await _refresh();
  }

  String exportBackup() => BackupCodec.encode(Backup(activities.value));

  /// Replaces every activity with the backup's. Throws, changing nothing, if [text] is not a valid
  /// backup.
  Future<void> importBackup(String text) async {
    final backup = BackupCodec.decode(text);
    await _db.transaction((txn) async {
      await txn.delete('entries');
      await txn.delete('activities');
      await _writeBackup(txn, backup);
    });
    await _refresh();
  }

  /// Sets the automatic backup file, or turns automatic backups off when null.
  Future<void> setBackupTarget(String? uri) async {
    await _db.delete(
      'meta',
      where: 'key IN (?, ?, ?)',
      whereArgs: [_keyBackupUri, _keyBackupLast, _keyBackupFailed],
    );
    _meta
      ..remove(_keyBackupUri)
      ..remove(_keyBackupLast)
      ..remove(_keyBackupFailed);
    if (uri != null) await _setMeta(_keyBackupUri, uri);
    backupStatus.value = _readBackupStatus();
  }

  Future<void> recordBackupResult(bool success) async {
    if (success) {
      await _setMeta(_keyBackupLast, DateTime.now().toIso8601String());
      await _db.delete('meta', where: 'key = ?', whereArgs: [_keyBackupFailed]);
      _meta.remove(_keyBackupFailed);
    } else {
      await _setMeta(_keyBackupFailed, '1');
    }
    backupStatus.value = _readBackupStatus();
  }

  BackupStatus _readBackupStatus() {
    final last = _meta[_keyBackupLast];
    return BackupStatus(
      _meta[_keyBackupUri],
      last == null ? null : DateTime.parse(last),
      _meta.containsKey(_keyBackupFailed),
    );
  }

  Future<void> _refresh() async {
    activities.value = await _readActivities(_db);
  }

  Future<void> _updateActivity(int id, Map<String, Object?> values) async {
    await _db.update('activities', values, where: 'id = ?', whereArgs: [id]);
    await _refresh();
  }

  Future<void> _setMeta(String key, String value) async {
    await _db.insert('meta', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
    _meta[key] = value;
  }

  static String? _programText(Program program) =>
      program == Program.standard ? null : jsonEncode(BackupCodec.programToJson(program));

  static Future<void> _writeBackup(DatabaseExecutor db, Backup backup) async {
    for (final activity in backup.activities) {
      await db.insert('activities', {
        'id': activity.id,
        'name': activity.name,
        'tracking_start': activity.trackingStart.toString(),
        'program': _programText(activity.program),
      });
      for (final entry in activity.entries) {
        await _insert(db, activity.id, entry);
      }
    }
  }

  static Future<void> _insert(DatabaseExecutor db, int activity, Entry entry) => db.insert(
        'entries',
        {
          'activity': activity,
          'date': entry.date.toString(),
          'kind': kindNames[entry.kind],
          'status': entry.status == null ? null : statusNames[entry.status],
          'title': entry.title,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  static Future<void> _delete(DatabaseExecutor db, int activity, LocalDate date) =>
      db.delete('entries', where: 'activity = ? AND date = ?', whereArgs: [activity, date.toString()]);

  static Future<List<Activity>> _readActivities(DatabaseExecutor db) async {
    final entries = <int, List<Entry>>{};
    for (final row in await db.rawQuery('SELECT activity, date, kind, status, title FROM entries ORDER BY date')) {
      entries.putIfAbsent(row['activity'] as int, () => []).add(Entry(
            LocalDate.parse(row['date'] as String),
            kindFromName(row['kind'] as String),
            row['status'] == null ? null : statusFromName(row['status'] as String),
            row['title'] as String?,
          ));
    }
    return [
      for (final row in await db.query('activities', orderBy: 'id'))
        Activity(
          id: row['id'] as int,
          name: row['name'] as String,
          trackingStart: LocalDate.parse(row['tracking_start'] as String),
          program: row['program'] == null
              ? Program.standard
              : BackupCodec.programFromJson(jsonDecode(row['program'] as String)),
          entries: entries[row['id']] ?? const [],
          conflictAnsweredOn: row['conflict_answered_on'] == null
              ? null
              : LocalDate.parse(row['conflict_answered_on'] as String),
        ),
    ];
  }
}
