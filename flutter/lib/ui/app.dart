// Port of the Kotlin app's ui/AikidoApp.kt: the theme, the three tabs and the add button.
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../data/auto_backup.dart';
import '../data/backup_files.dart';
import '../data/store.dart';
import '../domain/schedule.dart';
import '../reminder/planning.dart';
import '../reminder/reminders.dart';
import 'calendar_screen.dart';
import 'dialogs.dart';
import 'home_screen.dart';
import 'settings_screen.dart';
import 'theme.dart';

class AikidoApp extends StatelessWidget {
  final Store store;
  final BackupFiles files;
  final Reminders reminders;

  /// Null where there is no automatic backup (iOS).
  final AutoBackup? autoBackup;

  /// Asks for access to the phone's calendar. Null hides the calendar check.
  final Future<bool> Function()? requestCalendar;

  /// The events of a day, for asking about clashes in the app too. Null never asks.
  final Future<List<CalendarEvent>> Function(LocalDate day)? calendarEvents;

  /// The clock, replaced in tests.
  final DateTime Function() clock;

  const AikidoApp({
    super.key,
    required this.store,
    this.files = const PickerBackupFiles(),
    this.reminders = const NoReminders(),
    this.autoBackup,
    this.requestCalendar,
    this.calendarEvents,
    this.clock = DateTime.now,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Tracker antrenamente',
      debugShowCheckedModeBanner: false,
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      locale: const Locale('ro'),
      supportedLocales: const [Locale('ro')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: _Shell(this),
    );
  }
}

class _Shell extends StatefulWidget {
  final AikidoApp app;

  const _Shell(this.app);

  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> {
  int _tab = 0;
  late DateTime _now = widget.app.clock();
  late final AppLifecycleListener _lifecycle;
  final _background = ReceivePort();

  /// Today's "are you still going?", one per sport, while they wait for an answer.
  List<(int, String)> _conflicts = const [];

  /// Today's trainings that overlap and still wait for a choice.
  List<List<Activity>> _overlaps = const [];

  /// To tell when the alarms have to move.
  late Map<int, Program> _programs = _readPrograms();
  int _conflictLookup = 0;

  @override
  void initState() {
    super.initState();
    // Re-read the clock and the database when returning to the app.
    _lifecycle = AppLifecycleListener(onResume: _resume);
    // An answer given from a notification while the app is open arrives through this port.
    IsolateNameServer.removePortNameMapping(storeChangedPort);
    IsolateNameServer.registerPortWithName(_background.sendPort, storeChangedPort);
    _background.listen((_) => widget.app.store.reload());
    _programs;
    widget.app.store.activities.addListener(_dataChanged);
    _lookForConflict();
  }

  @override
  void dispose() {
    widget.app.store.activities.removeListener(_dataChanged);
    IsolateNameServer.removePortNameMapping(storeChangedPort);
    _background.close();
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _resume() async {
    await widget.app.store.reload();
    await widget.app.reminders.schedule();
    if (!mounted) return;
    setState(() => _now = widget.app.clock());
    await _lookForConflict();
  }

  Map<int, Program> _readPrograms() => {for (final a in widget.app.store.activities.value) a.id: a.program};

  /// Other sports, days or hours move the alarms; any change may affect what is being shown.
  Future<void> _dataChanged() async {
    final programs = _readPrograms();
    if (!mapEquals(programs, _programs)) {
      _programs = programs;
      await widget.app.reminders.schedule();
    }
    await widget.app.reminders.syncActive();
    await _lookForConflict();
  }

  Future<void> _lookForConflict() async {
    final store = widget.app.store;
    final lookup = ++_conflictLookup;
    final now = widget.app.clock();
    final overlaps = Schedule.openOverlaps(store.activities.value, now);
    if (mounted) setState(() => _overlaps = overlaps);
    final events = widget.app.calendarEvents;
    if (events == null) return;
    final asked = {for (final group in overlaps) for (final a in group) a.id};
    final questions = <(int, String)>[];
    if (store.calendarCheck) {
      final today = await events(LocalDate.fromDateTime(now));
      final activities = store.activities.value;
      for (final a in activities.where((a) => !a.archived && !asked.contains(a.id))) {
        final question = Schedule.conflictToAsk(a.entries, today, now, a.program, a.conflictAnsweredOn,
            sport: sportName(a, activities));
        if (question != null) questions.add((a.id, question));
      }
    }
    // A later lookup may have finished first.
    if (mounted && lookup == _conflictLookup) setState(() => _conflicts = questions);
  }

  Future<void> _answerConflict(int activity, bool going) async {
    await widget.app.store.answerConflict(activity, LocalDate.fromDateTime(_now), going: going);
  }

  Future<void> _chooseSport(int activity) async {
    await widget.app.store.chooseSport(activity, LocalDate.fromDateTime(_now));
  }

  Future<void> _cancelTraining(int activity) async {
    await widget.app.store.setStatus(activity, LocalDate.fromDateTime(_now), Status.notHeld);
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.app.store;
    return Scaffold(
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([store.activities, store.backupStatus]),
          builder: (context, _) => switch (_tab) {
            0 => HomeScreen(
                store: store,
                now: _now,
                conflicts: _conflicts,
                onConflictAnswer: _answerConflict,
                overlaps: _overlaps,
                onChooseSport: _chooseSport,
                onCancelTraining: _cancelTraining,
              ),
            1 => CalendarScreen(store: store, now: _now),
            _ => SettingsScreen(
                store: store,
                today: LocalDate.fromDateTime(_now),
                files: widget.app.files,
                reminders: widget.app.reminders,
                autoBackup: widget.app.autoBackup,
                requestCalendar: widget.app.requestCalendar,
              ),
          },
        ),
      ),
      floatingActionButton: ListenableBuilder(
        listenable: store.activities,
        builder: (context, _) => _tab == 2 || store.activities.value.every((a) => a.archived)
            ? const SizedBox.shrink()
            : FloatingActionButton(
                tooltip: 'Adaugă eveniment',
                onPressed: () => showEventDialog(context, store, LocalDate.fromDateTime(_now)),
                child: const Icon(Icons.add),
              ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (tab) => setState(() {
          _tab = tab;
          _now = widget.app.clock();
          _lookForConflict();
        }),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home), label: 'Acasă'),
          NavigationDestination(icon: Icon(Icons.date_range), label: 'Calendar'),
          NavigationDestination(icon: Icon(Icons.settings), label: 'Setări'),
        ],
      ),
    );
  }
}
