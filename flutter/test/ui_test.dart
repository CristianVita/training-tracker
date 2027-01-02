// Widget tests for the screens, on a real Store over an in-memory database.
import 'package:antrenamente/data/auto_backup.dart';
import 'package:antrenamente/data/backup_files.dart';
import 'package:antrenamente/data/store.dart';
import 'package:antrenamente/domain/schedule.dart';
import 'package:antrenamente/reminder/reminders.dart';
import 'package:antrenamente/ui/app.dart';
import 'package:antrenamente/ui/calendar_screen.dart';
import 'package:antrenamente/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class FakeFiles implements BackupFiles {
  String? toPick;
  String? saved;

  @override
  Future<bool> save(String name, String text) async {
    saved = text;
    return true;
  }

  @override
  Future<String?> pick() async => toPick;
}

class FakeReminders implements Reminders {
  int scheduled = 0;
  int synced = 0;

  @override
  Future<void> schedule() async => scheduled++;

  @override
  Future<void> syncActive() async => synced++;
}

class FakeAutoBackup implements AutoBackup {
  final Store store;

  FakeAutoBackup(this.store);

  @override
  Future<bool> start() async {
    await store.setBackupTarget('content://file');
    return true;
  }

  @override
  Future<void> stop() => store.setBackupTarget(null);
}

// 2026-11-02 is a Monday, 11-04 a Wednesday, 11-06 a Friday.
const history = '{"version": 1, "trackingStart": "2026-11-02", "entries": []}';

void main() {
  sqfliteFfiInit();

  late Store store;
  late FakeFiles files;
  late FakeReminders reminders;

  setUp(() async {
    store = await Store.open(inMemoryDatabasePath, loadHistory: () async => history, factory: databaseFactoryFfiNoIsolate);
    files = FakeFiles();
    reminders = FakeReminders();
  });
  tearDown(() => store.close());

  var calendarAllowed = true;
  var events = <CalendarEvent>[];
  setUp(() => events = []);

  Future<void> start(WidgetTester tester, DateTime now) async {
    tester.view.physicalSize = const Size(1080, 4200);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AikidoApp(
      store: store,
      files: files,
      reminders: reminders,
      autoBackup: FakeAutoBackup(store),
      requestCalendar: () async => calendarAllowed,
      calendarEvents: (day) async => events,
      clock: () => now,
    ));
    await tester.pumpAndSettle();
  }

  // Database writes finish outside the test's fake clock, one step per round.
  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    for (var round = 0; round < 5; round++) {
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    await tester.pumpAndSettle();
  }

  Entry? entry(int day) => store.activity(1)!.entries.where((e) => e.date == LocalDate(2026, 11, day)).firstOrNull;

  testWidgets('home asks about past days and waits until the set hour for today', (tester) async {
    await start(tester, DateTime(2026, 11, 4, 10));
    expect(find.text('Ai fost la antrenament luni, 2 noiembrie?'), findsOneWidget);
    expect(find.text('Azi ai antrenament'), findsOneWidget);
    expect(find.text('Te întreb cum a fost după ora 21:00.'), findsOneWidget);

    await tap(tester, find.text('Am fost'));
    expect(entry(2)?.status, Status.present);
    expect(find.text('Ai fost la antrenament luni, 2 noiembrie?'), findsNothing);
    expect(find.text('100%'), findsNWidgets(2));
  });

  testWidgets('calendar day dialog answers and clears a day', (tester) async {
    await start(tester, DateTime(2026, 11, 4, 10));
    await tap(tester, find.text('Calendar'));
    expect(find.text('Noiembrie 2026'), findsOneWidget);

    await tap(tester, find.byKey(ValueKey(LocalDate(2026, 11, 2))));
    await tap(tester, find.widgetWithText(FilterChip, 'N-am fost'));
    expect(entry(2)?.status, Status.absent);
    await tap(tester, find.text('Șterge răspunsul'));
    expect(entry(2), isNull);
  });

  testWidgets('an exam is added with the button, shown gold, and removed', (tester) async {
    await start(tester, DateTime(2026, 11, 4, 10));
    await tap(tester, find.text('Calendar'));
    await tap(tester, find.byType(FloatingActionButton));
    await tap(tester, find.widgetWithText(FilterChip, 'Eveniment important'));
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'Salvează')).onPressed, isNull);
    await tester.enterText(find.byType(TextField), ' 5 kyu ');
    await tester.pump();
    await tap(tester, find.text('Salvează'));
    expect(entry(4), Entry(LocalDate(2026, 11, 4), Kind.exam, null, '5 kyu'));

    final cell = find.byKey(ValueKey(LocalDate(2026, 11, 4)));
    expect(tester.widget<Material>(find.descendant(of: cell, matching: find.byType(Material))).color, examColor);

    await tap(tester, cell);
    await tap(tester, find.text('Șterge evenimentul'));
    expect(entry(4), isNull);
  });

  testWidgets('a vacation is saved from the dialog and removed from its day', (tester) async {
    await start(tester, DateTime(2026, 11, 4, 22));
    await tap(tester, find.byType(FloatingActionButton));
    await tap(tester, find.widgetWithText(FilterChip, 'Vacanță'));
    await tap(tester, find.text('Salvează'));
    expect(entry(4)?.kind, Kind.vacation);
    expect(find.text('Ai fost azi la antrenament?'), findsNothing);

    await tap(tester, find.text('Calendar'));
    final cell = find.byKey(ValueKey(LocalDate(2026, 11, 4)));
    expect(tester.widget<DayCell>(cell).sports.single.entry?.kind, Kind.vacation);
    await tap(tester, cell);
    await tap(tester, find.text('Șterge vacanța'));
    expect(entry(4), isNull);
  });

  testWidgets('settings saves a copy and restores one only after confirmation', (tester) async {
    await start(tester, DateTime(2026, 11, 4, 10));
    await tap(tester, find.text('Setări'));
    await tester.ensureVisible(find.text('Salvează o copie'));
    await tap(tester, find.text('Salvează o copie'));
    expect(files.saved, contains('"trackingStart": "2026-11-02"'));

    files.toPick = '{"version": 1, "trackingStart": "2026-11-03", "entries": '
        '[{"date": "2026-11-04", "kind": "TRAINING", "status": "PRESENT", "title": null}]}';
    await tester.ensureVisible(find.text('Restaurează dintr-o copie'));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Restaurează dintr-o copie'));
    await tap(tester, find.text('Renunță'));
    expect(entry(4), isNull);

    await tester.ensureVisible(find.text('Restaurează dintr-o copie'));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Restaurează dintr-o copie'));
    await tap(tester, find.text('Înlocuiește'));
    expect(entry(4)?.status, Status.present);
    expect(find.text('Datele au fost restaurate'), findsOneWidget);
  });

  testWidgets('an invalid copy changes nothing', (tester) async {
    await start(tester, DateTime(2026, 11, 4, 10));
    await tap(tester, find.text('Setări'));
    files.toPick = 'not json';
    await tester.ensureVisible(find.text('Restaurează dintr-o copie'));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Restaurează dintr-o copie'));
    await tap(tester, find.text('Înlocuiește'));
    expect(find.text('Fișierul nu este o copie validă'), findsOneWidget);
    expect(store.activity(1)!.trackingStart, LocalDate(2026, 11, 2));
  });

  testWidgets('the program is changed from today, and the period can be removed', (tester) async {
    await start(tester, DateTime(2026, 11, 4, 10));
    await tap(tester, find.text('Setări'));
    expect(find.text('L, Mi, V 20:00–21:00'), findsOneWidget);

    await tester.ensureVisible(find.text('Schimbă programul'));
    await tap(tester, find.text('Schimbă programul'));
    for (final day in [1, 3, 5]) {
      await tap(tester, find.byKey(ValueKey('day-$day')));
    }
    expect(find.text('Alege cel puțin o zi.'), findsOneWidget);
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'Salvează')).onPressed, isNull);
    await tap(tester, find.byKey(const ValueKey('day-2')));
    await tap(tester, find.text('Salvează'));
    expect(store.activity(1)!.program.periods.length, 2);
    expect(store.activity(1)!.program.slotOn(LocalDate(2026, 11, 10)), const Slot(LocalTime(20, 0), LocalTime(21, 0)));
    expect(store.activity(1)!.program.slotOn(LocalDate(2026, 11, 9)), isNull);
    // Monday was before the change, so it is still asked about.
    expect(store.activity(1)!.program.isTrainingDay(LocalDate(2026, 11, 2)), isTrue);
    expect(reminders.scheduled, 1);

    await tester.ensureVisible(find.byTooltip('Șterge perioada'));
    await tap(tester, find.byTooltip('Șterge perioada'));
    await tap(tester, find.text('Șterge'));
    expect(store.activity(1)!.program, Program.standard);
    expect(reminders.scheduled, 2);
  });

  testWidgets('the length of a session moves the end of every ticked day', (tester) async {
    await start(tester, DateTime(2026, 11, 4, 10));
    await tap(tester, find.text('Setări'));
    await tester.ensureVisible(find.text('Schimbă programul'));
    await tap(tester, find.text('Schimbă programul'));

    await tester.enterText(find.byKey(const ValueKey('duration')), '90');
    await tester.pump();
    expect(find.text('21:30'), findsNWidgets(3));
    await tap(tester, find.text('Salvează'));
    expect(store.activity(1)!.program.slotOn(LocalDate(2026, 11, 9)), const Slot(LocalTime(20, 0), LocalTime(21, 30)));
  });

  group('a clashing event', () {
    const question = 'Ai „Ședință” la 20:00. Mai mergi la antrenament azi?';
    setUp(() async {
      events = [CalendarEvent('Ședință', DateTime(2026, 11, 4, 20), DateTime(2026, 11, 4, 22))];
      await store.setCalendarCheck(true);
    });

    testWidgets('is asked about on the home screen; "Merg" records nothing', (tester) async {
      await start(tester, DateTime(2026, 11, 4, 19, 30));
      expect(find.text(question), findsOneWidget);
      await tap(tester, find.text('Merg'));
      expect(find.text(question), findsNothing);
      expect(entry(4), isNull);
      expect(store.activity(1)!.conflictAnsweredOn, LocalDate(2026, 11, 4));
      expect(reminders.synced, 1);
      // Still gone after leaving the screen and coming back.
      await tap(tester, find.text('Setări'));
      await tap(tester, find.text('Acasă'));
      expect(find.text(question), findsNothing);
      expect(find.text('Azi ai antrenament'), findsOneWidget);
    });

    testWidgets('"Nu merg" is an absence, and clearing it does not ask again', (tester) async {
      await start(tester, DateTime(2026, 11, 4, 10));
      await tap(tester, find.text('Nu merg'));
      expect(entry(4)?.status, Status.absent);
      expect(find.text(question), findsNothing);
      await tester.runAsync(() => store.setStatus(1, LocalDate(2026, 11, 4), null));
      await tester.pumpAndSettle();
      expect(find.text(question), findsNothing);
    });

    testWidgets('answered from the notification takes the card away', (tester) async {
      await start(tester, DateTime(2026, 11, 4, 19, 30));
      await tester.runAsync(() => store.answerConflict(1, LocalDate(2026, 11, 4), going: true));
      await tester.pumpAndSettle();
      expect(find.text(question), findsNothing);
    });

    testWidgets('is not asked about once training started', (tester) async {
      await start(tester, DateTime(2026, 11, 4, 20));
      expect(find.text(question), findsNothing);
    });

    testWidgets('is not asked about with the check turned off', (tester) async {
      await tester.runAsync(() => store.setCalendarCheck(false));
      await start(tester, DateTime(2026, 11, 4, 19, 30));
      expect(find.text(question), findsNothing);
    });
  });

  testWidgets('the calendar check turns on only with permission', (tester) async {
    await start(tester, DateTime(2026, 11, 4, 10));
    await tap(tester, find.text('Setări'));
    calendarAllowed = false;
    await tap(tester, find.text('Pornește verificarea calendarului'));
    expect(store.calendarCheck, isFalse);

    calendarAllowed = true;
    await tap(tester, find.text('Pornește verificarea calendarului'));
    expect(store.calendarCheck, isTrue);
    expect(reminders.scheduled, 1);
    expect(find.text('Oprește verificarea calendarului'), findsOneWidget);
  });

  testWidgets('the automatic backup is turned on and off, and answers reach the notifications', (tester) async {
    await start(tester, DateTime(2026, 11, 4, 10));
    await tap(tester, find.text('Am fost'));
    expect(reminders.synced, 1);

    await tap(tester, find.text('Setări'));
    await tester.ensureVisible(find.text('Pornește copia automată'));
    await tap(tester, find.text('Pornește copia automată'));
    expect(find.text('Se salvează prima copie…'), findsOneWidget);
    await tester.ensureVisible(find.text('Oprește copia automată'));
    await tap(tester, find.text('Oprește copia automată'));
    expect(store.backupStatus.value.uri, isNull);
  });

  group('two sports', () {
    const morning = Slot(LocalTime(7, 0), LocalTime(8, 0));
    late int judo;
    setUp(() async {
      judo = await store.addActivity('Judo', LocalDate(2026, 11, 2), {DateTime.monday: morning, DateTime.wednesday: morning});
    });

    Entry? judoOn(int day) => store.activity(judo)!.entryOn(LocalDate(2026, 11, day));
    Finder onDay(int day) => find.byKey(ValueKey(LocalDate(2026, 11, day)));

    const clash = 'Azi Tenis (19:30) și Aikido (20:00) se suprapun. La care mergi?';
    Future<int> addTennis() => store.addActivity(
        'Tenis', LocalDate(2026, 11, 2), {DateTime.wednesday: const Slot(LocalTime(19, 30), LocalTime(20, 30))});

    testWidgets('that overlap ask which one, and the other is an absence', (tester) async {
      final tennis = await addTennis();
      await start(tester, DateTime(2026, 11, 4, 12));
      expect(find.text(clash), findsOneWidget);

      await tap(tester, find.widgetWithText(FilledButton, 'Aikido'));
      expect(find.text(clash), findsNothing);
      expect(entry(4), isNull);
      expect(store.activity(tennis)!.entryOn(LocalDate(2026, 11, 4))?.status, Status.absent);
    });

    testWidgets('that overlap leave the other alone when one is cancelled', (tester) async {
      final tennis = await addTennis();
      await start(tester, DateTime(2026, 11, 4, 12));
      await tap(tester, find.text('Tenis nu se ține'));
      expect(find.text(clash), findsNothing);
      expect(entry(4), isNull);
      expect(store.activity(tennis)!.entryOn(LocalDate(2026, 11, 4))?.status, Status.notHeld);
    });

    testWidgets('that would overlap are pointed out in the program, without blocking', (tester) async {
      await addTennis();
      await start(tester, DateTime(2026, 11, 2, 9));
      await tap(tester, find.text('Setări'));
      await tester.ensureVisible(find.text('Schimbă programul').first);
      await tap(tester, find.text('Schimbă programul').first);
      expect(find.text('Miercuri se suprapune cu Tenis (19:30–20:30).'), findsOneWidget);
      expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'Salvează')).onPressed, isNotNull);
    });

    testWidgets('are asked about separately, each by name and after its own hour', (tester) async {
      await start(tester, DateTime(2026, 11, 2, 9));
      expect(find.text('Ai fost azi la Judo?'), findsOneWidget);
      expect(find.text('Azi ai Aikido'), findsOneWidget);
      expect(find.text('Te întreb cum a fost după ora 21:00.'), findsOneWidget);

      await tap(tester, find.text('Am fost'));
      expect(judoOn(2)?.status, Status.present);
      expect(entry(2), isNull);
      expect(find.text('Ai fost azi la Judo?'), findsNothing);
      // Its own statistics.
      expect(find.text('100%'), findsNWidgets(2));
      expect(find.text('0%'), findsNWidgets(2));
    });

    testWidgets('share a calendar day in stripes, answered one by one', (tester) async {
      await start(tester, DateTime(2026, 11, 4, 22));
      await tap(tester, find.text('Calendar'));
      await tap(tester, onDay(2));
      await tap(tester, find.byKey(const ValueKey('present-1')));
      await tap(tester, find.byKey(ValueKey('absent-$judo')));
      await tap(tester, find.text('Gata'));

      final cell = tester.widget<DayCell>(onDay(2));
      expect(cell.sports.map((s) => s.fill), [presentColor, absentColor]);
      // Friday is Aikido's alone.
      expect(tester.widget<DayCell>(onDay(6)).sports.length, 1);
      expect(find.textContaining('de la stânga la dreapta: Aikido, Judo'), findsOneWidget);
      expect(find.text('Pe luni în 2026 · Judo'), findsOneWidget);

      await tap(tester, find.byKey(ValueKey('filter-$judo')));
      expect(tester.widget<DayCell>(onDay(2)).sports.single.fill, absentColor);
      expect(tester.widget<DayCell>(onDay(6)).sports, isEmpty);
      expect(find.text('Pe luni în 2026'), findsOneWidget);
    });

    testWidgets('a vacation covers both unless one is unticked', (tester) async {
      await start(tester, DateTime(2026, 11, 4, 10));
      await tap(tester, find.byType(FloatingActionButton));
      await tap(tester, find.widgetWithText(FilterChip, 'Vacanță'));
      await tap(tester, find.text('Salvează'));
      expect(entry(4)?.kind, Kind.vacation);
      expect(judoOn(4)?.kind, Kind.vacation);

      await tap(tester, find.text('Calendar'));
      await tap(tester, onDay(4));
      await tap(tester, find.text('Șterge vacanța la toate'));
      expect(entry(4), isNull);
      expect(judoOn(4), isNull);

      await tap(tester, find.byType(FloatingActionButton));
      await tap(tester, find.widgetWithText(FilterChip, 'Vacanță'));
      await tap(tester, find.byKey(const ValueKey('away-1')));
      await tap(tester, find.text('Salvează'));
      expect(entry(4), isNull);
      expect(judoOn(4)?.kind, Kind.vacation);
    });

    testWidgets('an event goes to the chosen sport', (tester) async {
      await start(tester, DateTime(2026, 11, 4, 10));
      await tap(tester, find.byType(FloatingActionButton));
      await tap(tester, find.byKey(ValueKey('sport-$judo')));
      await tester.enterText(find.byType(TextField), 'Cupa');
      await tester.pump();
      await tap(tester, find.text('Salvează'));
      expect(judoOn(4)?.title, 'Cupa');
      expect(entry(4), isNull);
    });

    testWidgets('one is archived, resumed and deleted from settings', (tester) async {
      await start(tester, DateTime(2026, 11, 4, 10));
      await tap(tester, find.text('Setări'));
      Future<void> menu(String item) async {
        await tester.ensureVisible(find.byTooltip('Opțiuni pentru Judo'));
        await tap(tester, find.byTooltip('Opțiuni pentru Judo'));
        await tap(tester, find.text(item));
      }

      await menu('Arhivează');
      await tap(tester, find.widgetWithText(TextButton, 'Arhivează'));
      expect(store.activity(judo)!.archived, isTrue);
      expect(reminders.scheduled, 1);

      await tester.ensureVisible(find.text('Reia activitatea'));
      await tap(tester, find.text('Reia activitatea'));
      expect(find.text('Reia „Judo”'), findsOneWidget);
      await tap(tester, find.text('Salvează'));
      // Resumed the day it was archived: nothing was missed, so nothing is said.
      expect(find.textContaining('Bine ai revenit'), findsNothing);
      expect(store.activity(judo)!.archived, isFalse);
      expect(store.activity(judo)!.program.slotOn(LocalDate(2026, 11, 9)), morning);

      // The copy is offered first; a copy that isn't made keeps the sport.
      await menu('Șterge');
      await tap(tester, find.text('Șterge definitiv'));
      expect(files.saved, contains('"Judo"'));
      expect(store.activity(judo), isNull);
      // The last one can't be deleted.
      await tap(tester, find.byTooltip('Opțiuni pentru Aikido'));
      expect(find.text('Șterge'), findsNothing);
    });

    testWidgets('one that is resumed after a while says what was missed', (tester) async {
      await tester.runAsync(() => store.archive(judo, LocalDate(2026, 11, 4)));
      await start(tester, DateTime(2026, 11, 18, 10));
      await tap(tester, find.text('Setări'));
      await tester.ensureVisible(find.text('Reia activitatea'));
      await tap(tester, find.text('Reia activitatea'));
      await tap(tester, find.text('Salvează'));
      expect(find.text('Bine ai revenit! De atunci au fost ~3 antrenamente.'), findsOneWidget);
      await tap(tester, find.text('OK'));
      expect(find.textContaining('Bine ai revenit'), findsNothing);
    });
  });

  testWidgets('a sport is added with a new name, its days and a start date', (tester) async {
    await start(tester, DateTime(2026, 11, 4, 10));
    await tap(tester, find.text('Setări'));
    await tester.ensureVisible(find.text('Adaugă sport'));
    await tap(tester, find.text('Adaugă sport'));
    TextButton save() => tester.widget<TextButton>(find.widgetWithText(TextButton, 'Salvează'));
    await tap(tester, find.byKey(const ValueKey('day-2')));
    expect(save().onPressed, isNull);
    await tester.enterText(find.widgetWithText(TextField, 'Numele sportului'), 'aikido');
    await tester.pump();
    expect(find.text('Ai deja un sport cu numele ăsta.'), findsOneWidget);
    expect(save().onPressed, isNull);
    await tester.enterText(find.widgetWithText(TextField, 'Numele sportului'), 'Yoga');
    await tester.pump();
    await tap(tester, find.text('Salvează'));
    final yoga = store.activities.value.last;
    expect((yoga.name, yoga.trackingStart), ('Yoga', LocalDate(2026, 11, 4)));
    expect(yoga.program.periods.single.days.keys, [2]);
    expect(reminders.scheduled, 1);
  });
}
