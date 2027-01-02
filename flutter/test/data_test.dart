// Backup format and database tests. The first two are ported from the Kotlin ScheduleTest.kt; the
// rest check compatibility with the Kotlin app's backups and the Store rules from Store.kt.
import 'dart:convert';
import 'dart:io';

import 'package:antrenamente/data/backup.dart';
import 'package:antrenamente/data/store.dart';
import 'package:antrenamente/domain/schedule.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  final start = LocalDate(2026, 11, 3); // Tuesday
  final wed = LocalDate(2026, 11, 4);
  final thu = LocalDate(2026, 11, 5);
  final fri = LocalDate(2026, 11, 6);
  final sat = LocalDate(2026, 11, 7);
  final sun = LocalDate(2026, 11, 8);
  final mon = LocalDate(2026, 11, 9);

  Entry answered(LocalDate date) => Entry(date, Kind.training, Status.present, null);

  group('BackupCodec', () {
    test('backup round trip keeps every field', () {
      final backup = Backup.single(start, [
        answered(wed),
        Entry(fri, Kind.training, Status.notHeld, null),
        Entry(sat, Kind.stage, null, 'Stagiu „Dorin” Marchis'),
      ]);
      expect(BackupCodec.decode(BackupCodec.encode(backup)), backup);
    });

    test('malformed backup is rejected', () {
      expect(
        () => BackupCodec.decode('{"trackingStart":"2026-11-03","entries":[{"date":"nope"}]}'),
        throwsFormatException,
      );
    });

    test('reads a backup written by the Kotlin app', () {
      final text = File('test/fixtures/kotlin_backup.json').readAsStringSync();
      expect(
        BackupCodec.decode(text),
        Backup.single(start, [
          answered(wed),
          Entry(fri, Kind.training, Status.notHeld, null),
          Entry(sat, Kind.stage, null, 'Stagiu „Dorin” Marchis 1/2'),
          Entry(mon, Kind.exam, Status.absent, 'Examen'),
          Entry(LocalDate(2026, 11, 11), Kind.vacation, Status.notHeld, 'Vacanță'),
        ]),
      );
    });

    test('writes the same layout as the Kotlin app', () {
      final kotlin = File('test/fixtures/kotlin_backup.json').readAsStringSync();
      // Android's org.json escapes "/" as "\/"; both forms are the same JSON string.
      expect(BackupCodec.encode(BackupCodec.decode(kotlin)), kotlin.trim().replaceAll(r'\/', '/'));
    });

    test('entries are written sorted by date', () {
      final text = BackupCodec.encode(Backup.single(start, [answered(fri), answered(wed)]));
      expect(text.indexOf('2026-11-04') < text.indexOf('2026-11-06'), isTrue);
    });

    test('unknown kind, status or missing trackingStart are rejected', () {
      for (final bad in [
        '{"trackingStart":"2026-11-03","entries":[{"date":"2026-11-04","kind":"PARTY"}]}',
        '{"trackingStart":"2026-11-03","entries":[{"date":"2026-11-04","kind":"TRAINING","status":"notHeld"}]}',
        '{"entries":[]}',
        '{"trackingStart":"2026-11-03"}',
        '[]',
        'not json',
      ]) {
        expect(() => BackupCodec.decode(bad), throwsFormatException, reason: bad);
      }
    });

    test('the program is written only once changed, and reads back', () {
      const morning = Slot(LocalTime(9, 0), LocalTime(10, 30));
      final program = Program.standard.withPeriod(mon, {DateTime.tuesday: morning});
      final backup = Backup.single(start, [answered(wed)], program);
      final text = BackupCodec.encode(backup);
      expect(text, contains('"program"'));
      expect(BackupCodec.decode(text), backup);
      expect(BackupCodec.encode(Backup.single(start, [answered(wed)])), isNot(contains('"program"')));
    });

    test('a broken program is rejected', () {
      const usual = '{"from":null,"days":[{"day":1,"start":"20:00","end":"21:00"}]}';
      for (final bad in [
        '{}',
        '[]',
        '[{"from":"2026-11-09","days":[{"day":1,"start":"20:00","end":"21:00"}]}]',
        '[$usual,$usual]',
        '[{"from":null,"days":[]}]',
        '[{"from":null,"days":[{"day":8,"start":"20:00","end":"21:00"}]}]',
        '[{"from":null,"days":[{"day":1,"start":"21:00","end":"20:00"}]}]',
        '[{"from":null,"days":[{"day":1,"start":"20:00","end":"25:00"}]}]',
      ]) {
        expect(
          () => BackupCodec.decode('{"trackingStart":"2026-11-03","entries":[],"program":$bad}'),
          throwsFormatException,
          reason: bad,
        );
      }
    });

    test('bundled history template is a valid backup', () {
      final backup = BackupCodec.decode(File('assets/history.json').readAsStringSync());
      expect(backup.activities.single.entries, isEmpty);
    });
  });

  group('BackupCodec with several sports', () {
    const morning = Slot(LocalTime(9, 0), LocalTime(10, 30));
    final two = Backup([
      Activity(id: 1, name: 'Aikido', trackingStart: start, entries: [answered(wed)]),
      Activity(
        id: 2,
        name: 'Judo',
        trackingStart: mon,
        program: Program([const Period(null, {DateTime.tuesday: morning})]).paused(LocalDate(2026, 12, 1)),
        entries: [Entry(wed, Kind.training, Status.absent, null)],
      ),
    ]);

    test('round trip in version 2', () {
      final text = BackupCodec.encode(two);
      expect(text, contains('"version": 2'));
      expect(BackupCodec.decode(text), two);
    });

    test('one sport with another name keeps its name', () {
      final backup = Backup([Activity(id: 1, name: 'Judo', trackingStart: start)]);
      expect(BackupCodec.decode(BackupCodec.encode(backup)), backup);
    });

    test('broken activity lists are rejected', () {
      for (final bad in [
        '[]',
        '{}',
        '[1]',
        '[{"name":" ","trackingStart":"2026-11-03","entries":[]}]',
        '[{"trackingStart":"2026-11-03","entries":[]}]',
        '[{"name":"Judo","entries":[]}]',
      ]) {
        expect(() => BackupCodec.decode('{"version":2,"activities":$bad}'), throwsFormatException, reason: bad);
      }
    });
  });

  group('Store', () {
    sqfliteFfiInit();
    late Store store;

    Future<Store> openStore([String history = '{"trackingStart":"2026-11-03","entries":[]}']) =>
        Store.open(inMemoryDatabasePath, loadHistory: () async => history, factory: databaseFactoryFfiNoIsolate);

    setUp(() async => store = await openStore());
    tearDown(() => store.close());

    test('new database starts from the history file', () async {
      await store.close();
      store = await openStore(BackupCodec.encode(Backup.single(wed, [answered(fri)])));
      expect(store.activity(1)!.trackingStart, wed);
      expect(store.activity(1)!.entries, [answered(fri)]);
    });

    test('an empty bundled history starts on the day of the install', () {
      const template = '{"version":1,"trackingStart":"2026-11-03","entries":[]}';
      expect(BackupCodec.decode(Store.seed(template, fri)), Backup.single(fri, const []));
      final filled = BackupCodec.encode(Backup.single(wed, [answered(fri)]));
      expect(Store.seed(filled, thu), filled);
    });

    test('settings have defaults and are saved', () async {
      expect(store.reminderTime, const LocalTime(21, 0));
      expect(store.calendarCheck, isFalse);
      await store.setReminderTime(const LocalTime(20, 45));
      await store.setCalendarCheck(true);
      expect(store.reminderTime, const LocalTime(20, 45));
      expect(store.calendarCheck, isTrue);
    });

    test('clearing an answer removes a plain training row', () async {
      await store.setStatus(1, wed, Status.present);
      expect(store.activity(1)!.entries, [answered(wed)]);
      await store.setStatus(1, wed, null);
      expect(store.activity(1)!.entries, isEmpty);
    });

    test('clearing an answer keeps the event', () async {
      await store.putEvent(1, sat, sun, Kind.stage, 'Stagiu');
      await store.setStatus(1, sat, Status.present);
      await store.setStatus(1, sat, null);
      expect(store.activity(1)!.entries, [
        Entry(sat, Kind.stage, null, 'Stagiu'),
        Entry(sun, Kind.stage, null, 'Stagiu'),
      ]);
    });

    test('putEvent keeps answers already given', () async {
      await store.setStatus(1, fri, Status.absent);
      await store.putEvent(1, thu, fri, Kind.exam, 'Examen');
      expect(store.activity(1)!.entries, [
        Entry(thu, Kind.exam, null, 'Examen'),
        Entry(fri, Kind.exam, Status.absent, 'Examen'),
      ]);
    });

    test('removeEvent keeps the answer only on a regular training day', () async {
      await store.putEvent(1, fri, sat, Kind.stage, 'Stagiu');
      await store.setStatus(1, fri, Status.present);
      await store.setStatus(1, sat, Status.present);
      await store.removeEvent(1, fri);
      await store.removeEvent(1, sat);
      expect(store.activity(1)!.entries, [answered(fri)]);
    });

    test('vacation overwrites days and is removed as a whole block', () async {
      await store.setStatus(1, wed, Status.present);
      await store.setVacation([1], wed, fri);
      await store.setVacation([1], mon, mon); // separate block, after a gap
      expect(store.activity(1)!.entries.map((e) => e.kind).toSet(), {Kind.vacation});
      expect(store.activity(1)!.entries.every((e) => e.status == Status.notHeld), isTrue);

      await store.removeVacation(1, thu);
      expect(store.activity(1)!.entries, [Entry(mon, Kind.vacation, Status.notHeld, 'Vacanță')]);
    });

    test('removeVacation ignores other days', () async {
      await store.setStatus(1, wed, Status.present);
      await store.removeVacation(1, wed);
      expect(store.activity(1)!.entries, [answered(wed)]);
    });

    test('import replaces everything, export gives the same backup back', () async {
      await store.setStatus(1, mon, Status.absent);
      final text = File('test/fixtures/kotlin_backup.json').readAsStringSync();
      await store.importBackup(text);
      expect(store.activity(1)!.trackingStart, start);
      expect(BackupCodec.decode(store.exportBackup()), BackupCodec.decode(text));
    });

    test('the program is saved, exported, and replaced by a restore', () async {
      const morning = Slot(LocalTime(9, 0), LocalTime(10, 30));
      final changed = Program.standard.withPeriod(mon, {DateTime.tuesday: morning});
      expect(store.activity(1)!.program, Program.standard);
      await store.setProgram(1, changed);
      await store.reload();
      expect(store.activity(1)!.program, changed);
      final text = store.exportBackup();

      // A copy without a program, as the Kotlin app writes it, goes back to the usual one.
      await store.importBackup('{"trackingStart":"2026-11-03","entries":[]}');
      await store.reload();
      expect(store.activity(1)!.program, Program.standard);

      await store.importBackup(text);
      expect(store.activity(1)!.program, changed);
      await store.reload();
      expect(store.activity(1)!.program, changed);
    });

    test('removeEvent follows the program of that day', () async {
      const morning = Slot(LocalTime(9, 0), LocalTime(10, 30));
      await store.setProgram(1, Program.standard.withPeriod(sat, {DateTime.saturday: morning}));
      await store.putEvent(1, sat, sat, Kind.stage, 'Stagiu');
      await store.setStatus(1, sat, Status.present);
      await store.removeEvent(1, sat);
      expect(store.activity(1)!.entries, [answered(sat)]);
    });

    test('a bad backup changes nothing', () async {
      await store.setStatus(1, wed, Status.present);
      await expectLater(store.importBackup('{"entries":[]}'), throwsFormatException);
      expect(store.activity(1)!.entries, [answered(wed)]);
      expect(store.activity(1)!.trackingStart, start);
    });

    test('backup status follows target and results', () async {
      expect(store.backupStatus.value.uri, isNull);
      await store.setBackupTarget('content://file');
      await store.recordBackupResult(false);
      expect(store.backupStatus.value.failed, isTrue);
      await store.recordBackupResult(true);
      expect(store.backupStatus.value.failed, isFalse);
      expect(store.backupStatus.value.lastSuccess, isNotNull);
      await store.setBackupTarget(null);
      final status = store.backupStatus.value;
      expect([status.uri, status.lastSuccess, status.failed], [null, null, false]);
    });

    test('each sport has its own days, and deleting one leaves the others', () async {
      final judo = await store.addActivity('Judo', thu, {DateTime.friday: Program.standard.slotOn(fri)!});
      await store.setStatus(1, fri, Status.present);
      await store.setStatus(judo, fri, Status.absent);
      expect(store.activity(1)!.entries, [answered(fri)]);
      expect(store.activity(judo)!.entries, [Entry(fri, Kind.training, Status.absent, null)]);
      expect(store.activity(judo)!.trackingStart, thu);

      await store.setVacation([judo], sat, sun);
      expect(store.activity(1)!.entries.length, 1);
      await store.removeVacation(1, sat);
      expect(store.activity(judo)!.entries.length, 3);

      await store.renameActivity(judo, 'Ju-jitsu');
      final text = store.exportBackup();
      await store.deleteActivity(judo);
      expect(store.activities.value.map((a) => a.name), ['Aikido']);
      await expectLater(store.deleteActivity(1), throwsStateError);

      // A new sport doesn't take over the id, so nor the notifications, of the deleted one.
      expect(await store.addActivity('Yoga', thu, {1: Program.standard.slotOn(mon)!}), greaterThan(judo));

      await store.importBackup(text);
      expect(store.activities.value.map((a) => a.name), ['Aikido', 'Ju-jitsu']);
      expect(store.activities.value.last.entries.length, 3);
    });

    test('archiving and resuming keeps the history', () async {
      await store.setStatus(1, wed, Status.present);
      await store.archive(1, thu);
      expect(store.activity(1)!.archived, isTrue);
      await store.resume(1, mon);
      expect(store.activity(1)!.archived, isFalse);
      expect(store.activity(1)!.entries, [answered(wed)]);
      expect(store.activity(1)!.program.isTrainingDay(fri), isFalse);
      expect(store.activity(1)!.program.isTrainingDay(mon), isTrue);
    });

    test('listeners hear about every change', () async {
      var calls = 0;
      store.activities.addListener(() => calls++);
      await store.setStatus(1, wed, Status.present);
      await store.setVacation([1], fri, fri);
      expect(calls, 2);
    });
  });

  /// A database as version 0.4 left it.
  Future<String> oldDatabase(Directory folder, Map<String, String> meta, List<List<String?>> rows) async {
    final path = '${folder.path}/aikido.db';
    final db = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) async {
          await db.execute('CREATE TABLE entries (date TEXT PRIMARY KEY, kind TEXT NOT NULL, status TEXT, title TEXT)');
          await db.execute('CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
          for (final e in meta.entries) {
            await db.insert('meta', {'key': e.key, 'value': e.value});
          }
          for (final r in rows) {
            await db.insert('entries', {'date': r[0], 'kind': r[1], 'status': r[2], 'title': r[3]});
          }
        },
      ),
    );
    await db.close();
    return path;
  }

  Future<Store> upgrade(String path) => Store.open(path,
      loadHistory: () async => fail('not a new database'), factory: databaseFactoryFfi);

  test('the single history of the old database becomes the first sport', () async {
    final folder = await Directory.systemTemp.createTemp('aikido');
    addTearDown(() => folder.delete(recursive: true));
    const program = '[{"from":null,"days":[{"day":2,"start":"18:00","end":"19:30"}]}]';
    final path = await oldDatabase(folder, {
      'tracking_start': '2026-11-03',
      'program': program,
      'reminder_time': '20:45',
      'calendar_check': '1',
      'backup_uri': 'content://file',
      'asked_on': '2026-11-06',
      'conflict_answered_on': '2026-11-04',
    }, [
      ['2026-02-02', 'TRAINING', 'PRESENT', null],
      ['2026-11-04', 'TRAINING', 'ABSENT', null],
      ['2026-11-07', 'STAGE', null, 'Stagiu „Dorin”'],
      ['2026-11-11', 'VACATION', 'NOT_HELD', 'Vacanță'],
    ]);

    var store = await upgrade(path);
    final activity = store.activities.value.single;
    expect(activity.id, 1);
    expect(activity.name, 'Aikido');
    expect(activity.trackingStart, start);
    expect(activity.program, BackupCodec.programFromJson(jsonDecode(program)));
    expect(activity.conflictAnsweredOn, wed);
    expect(activity.entries, [
      Entry(LocalDate(2026, 2, 2), Kind.training, Status.present, null),
      Entry(wed, Kind.training, Status.absent, null),
      Entry(sat, Kind.stage, null, 'Stagiu „Dorin”'),
      Entry(LocalDate(2026, 11, 11), Kind.vacation, Status.notHeld, 'Vacanță'),
    ]);
    expect(store.reminderTime, const LocalTime(20, 45));
    expect(store.calendarCheck, isTrue);
    expect(store.backupStatus.value.uri, 'content://file');
    expect(store.askedAt, DateTime(2026, 11, 6, 23, 59));
    await store.close();

    // Opened again, nothing more to do; a new sport gets the next id.
    store = await upgrade(path);
    expect(store.activities.value.single, activity);
    expect(await store.addActivity('Judo', mon, Program.standard.periods.first.days), 2);
    await store.close();
  });

  test('an old database that never changed anything upgrades too', () async {
    final folder = await Directory.systemTemp.createTemp('aikido');
    addTearDown(() => folder.delete(recursive: true));
    final store = await upgrade(await oldDatabase(folder, {'tracking_start': '2026-11-03'}, []));
    expect(store.activities.value.single,
        Activity(id: 1, name: 'Aikido', trackingStart: start, entries: const []));
    expect(store.askedAt, isNull);
    await store.close();
  });

  test('an answer about a clashing event is remembered after a restart', () async {
    final folder = await Directory.systemTemp.createTemp('aikido');
    addTearDown(() => folder.delete(recursive: true));
    Future<Store> open() => Store.open('${folder.path}/a.db',
        loadHistory: () async => '{"version": 1, "trackingStart": "2026-11-02", "entries": []}',
        factory: databaseFactoryFfi);
    var store = await open();
    await store.answerConflict(1, LocalDate(2026, 11, 4), going: true);
    await store.close();
    store = await open();
    expect(store.activity(1)!.conflictAnsweredOn, LocalDate(2026, 11, 4));
    expect(store.activity(1)!.entries, isEmpty);
    await store.close();
  });
}
